use serde::{Deserialize, Serialize};
use tree_sitter::Node;

use crate::echo_guard::SyncEpochGuard;
use crate::error::{SyncError, SyncResult};
use crate::sourcemap::{LensMutability, SourceMap, SourceMapEntry, index_r_script, new_r_parser};

/// Structured document mutation emitted by the native `WordCraft` viewer toward the R script.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum ViewerMutation {
    /// User dragged figure handles in `WordCraft` -> patches `width_in` and `height_in`.
    ResizePlot {
        binding_id: String,
        width_in: f64,
        height_in: f64,
    },
    /// User edited a plot title/caption -> patches `alias` or literal label arg.
    UpdatePlotLabel {
        binding_id: String,
        arg_name: String,
        new_text: String,
    },
    /// User edited `ggplot2` labels in `WordCraft` -> patches `labs(title, subtitle, caption, x, y)` in R script.
    UpdateGgplotLabs {
        binding_id: String,
        #[serde(default)]
        title: Option<String>,
        #[serde(default)]
        subtitle: Option<String>,
        #[serde(default)]
        caption: Option<String>,
        #[serde(default)]
        x: Option<String>,
        #[serde(default)]
        y: Option<String>,
    },
    /// User edited literal heading or paragraph text / formatting.
    EditLiteralText {
        binding_id: String,
        new_text: String,
        #[serde(default)]
        bold: Option<bool>,
        #[serde(default)]
        italic: Option<bool>,
    },
    /// User changed table style or column alignment.
    UpdateTableStyle {
        binding_id: String,
        #[serde(default)]
        style: Option<String>,
        #[serde(default)]
        na_string: Option<String>,
    },
    /// Reorder a step inside an `rword` pipe chain (`|>` or `%>%`) with `LensMutability::Structural`.
    ReorderPipeStep {
        binding_id: String,
        target_index: usize,
    },
    /// Delete a non-root, non-locked step inside an `rword` pipe chain (`LensMutability::Structural`).
    DeletePipeStep { binding_id: String },
    /// User attempted to edit a computed statistic (`rword_add_bound_stat`): refused & converted to review note!
    EditComputedValue {
        binding_id: String,
        proposed_text: String,
        author: String,
    },
}

/// Minimal text edit compatible with BOTH `rstudioapi::modifyRange()` (1-based line/col)
/// and LSP `workspace/applyEdit` (`TextEdit[]`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TextEdit {
    pub file: String,
    pub byte_start: usize,
    pub byte_end: usize,
    pub line_start: usize,
    pub col_start: usize,
    pub line_end: usize,
    pub col_end: usize,
    pub new_text: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "status", rename_all = "snake_case")]
pub enum PatchOutcome {
    Applied {
        binding_id: String,
        mutability: LensMutability,
        edits: Vec<TextEdit>,
        new_source: String,
        new_epoch: u64,
        new_file_sha256: String,
    },
    LockedReviewNote {
        binding_id: String,
        reason: String,
        proposed_text: String,
        suggested_comment: String,
    },
    Conflict {
        binding_id: String,
        expected_hash: String,
        actual_hash: String,
    },
}

impl ViewerMutation {
    #[must_use]
    pub fn binding_id(&self) -> &str {
        match self {
            Self::ResizePlot { binding_id, .. }
            | Self::UpdatePlotLabel { binding_id, .. }
            | Self::UpdateGgplotLabs { binding_id, .. }
            | Self::EditLiteralText { binding_id, .. }
            | Self::UpdateTableStyle { binding_id, .. }
            | Self::ReorderPipeStep { binding_id, .. }
            | Self::DeletePipeStep { binding_id }
            | Self::EditComputedValue { binding_id, .. } => binding_id,
        }
    }
}

enum EditPlan {
    Edits {
        edits: Vec<TextEdit>,
        mutability: LensMutability,
    },
    EarlyOutcome(PatchOutcome),
}

/// Apply a lens-checked reverse AST patch from a `WordCraft` viewer edit back onto R source code.
/// Preserves surrounding comments, pipe formatting, and indentation, and strictly refuses to
/// silently overwrite `ComputedLocked` statistical expressions.
pub fn apply_viewer_mutation(
    file: &str,
    source: &str,
    mutation: &ViewerMutation,
    expected_expr_hash: Option<&str>,
    guard: &mut SyncEpochGuard,
) -> SyncResult<PatchOutcome> {
    let sm = index_r_script(file, source, guard.current_epoch())?;
    let binding_id = mutation.binding_id();
    let entry = sm
        .entries
        .iter()
        .find(|e| e.binding_id == binding_id)
        .ok_or_else(|| SyncError::BindingNotFound(binding_id.to_string()))?;

    if let Some(exp) = expected_expr_hash
        && !exp.is_empty()
        && entry.expr_sha256 != exp
    {
        return Ok(PatchOutcome::Conflict {
            binding_id: binding_id.to_string(),
            expected_hash: exp.to_string(),
            actual_hash: entry.expr_sha256.clone(),
        });
    }

    // Scientific integrity guardrail: NEVER silently hardcode or delete computed statistical bindings.
    // Reordering a computed step in a pipe chain is permitted as a Structural edit since no value is hardcoded.
    if entry.mutability == LensMutability::ComputedLocked
        && !matches!(mutation, ViewerMutation::ReorderPipeStep { .. })
    {
        return Ok(locked_computed_note(file, entry, mutation));
    }

    let mut parser = new_r_parser()?;
    let tree = parser.parse(source, None).ok_or(SyncError::ParseFailed)?;
    let call_node = find_node_by_span(tree.root_node(), entry.byte_start, entry.byte_end)
        .ok_or_else(|| SyncError::BindingNotFound(binding_id.to_string()))?;

    let (raw_edits, applied_mutability) =
        match plan_mutation_edits(file, source, &sm, entry, call_node, mutation)? {
            EditPlan::Edits { edits, mutability } => (edits, mutability),
            EditPlan::EarlyOutcome(outcome) => return Ok(outcome),
        };

    let edits = merge_and_sort_edits(raw_edits);
    let mut new_source = source.to_string();
    let mut last_start = new_source.len();
    for edit in &edits {
        if edit.byte_start > edit.byte_end
            || edit.byte_end > last_start
            || !new_source.is_char_boundary(edit.byte_start)
            || !new_source.is_char_boundary(edit.byte_end)
        {
            return Err(SyncError::ParseFailed);
        }
        new_source.replace_range(edit.byte_start..edit.byte_end, &edit.new_text);
        last_start = edit.byte_start;
    }
    let (new_epoch, new_file_sha256) = guard.record_reverse_write(file, &new_source);

    Ok(PatchOutcome::Applied {
        binding_id: binding_id.to_string(),
        mutability: applied_mutability,
        edits,
        new_source,
        new_epoch,
        new_file_sha256,
    })
}

fn locked_computed_note(
    file: &str,
    entry: &SourceMapEntry,
    mutation: &ViewerMutation,
) -> PatchOutcome {
    let proposed = match mutation {
        ViewerMutation::EditComputedValue { proposed_text, .. }
        | ViewerMutation::EditLiteralText {
            new_text: proposed_text,
            ..
        } => proposed_text.clone(),
        ViewerMutation::DeletePipeStep { .. } => "(delete computed binding)".to_string(),
        _ => "(non-text edit)".to_string(),
    };
    let binding_id = &entry.binding_id;
    PatchOutcome::LockedReviewNote {
        binding_id: binding_id.clone(),
        reason: format!(
            "Binding '{binding_id}' ({}) is computed_locked; refusing to hardcode or delete computed R output in source code.",
            entry.call_name
        ),
        proposed_text: proposed.clone(),
        suggested_comment: format!(
            "Reviewer proposed changing computed binding '{binding_id}' to '{proposed}'. Verify underlying model/data in {file}:{}.",
            entry.line_start
        ),
    }
}

fn plan_mutation_edits(
    file: &str,
    source: &str,
    sm: &SourceMap,
    entry: &SourceMapEntry,
    call_node: Node<'_>,
    mutation: &ViewerMutation,
) -> SyncResult<EditPlan> {
    let args_node = call_node
        .child_by_field_name("arguments")
        .ok_or_else(|| SyncError::BindingNotFound(entry.binding_id.clone()))?;
    let mutability = entry.mutability;

    match mutation {
        ViewerMutation::ResizePlot {
            width_in,
            height_in,
            ..
        } => {
            let w = format!("{width_in:.2}");
            let h = format!("{height_in:.2}");
            let edits = upsert_multiple_expr_args(
                file,
                source,
                args_node,
                &[("width_in", &w), ("height_in", &h)],
            );
            Ok(EditPlan::Edits { edits, mutability })
        }
        ViewerMutation::UpdatePlotLabel {
            arg_name, new_text, ..
        } => {
            let edits = vec![upsert_named_arg(
                file,
                source,
                args_node,
                arg_name,
                &quote_r_string(new_text),
            )];
            Ok(EditPlan::Edits { edits, mutability })
        }
        ViewerMutation::UpdateGgplotLabs {
            title,
            subtitle,
            caption,
            x,
            y,
            ..
        } => {
            let labels = [
                ("title", title.as_deref()),
                ("subtitle", subtitle.as_deref()),
                ("caption", caption.as_deref()),
                ("x", x.as_deref()),
                ("y", y.as_deref()),
            ];
            let edits = plan_ggplot_labs_edits(file, source, entry, call_node, labels)?;
            Ok(EditPlan::Edits { edits, mutability })
        }
        ViewerMutation::EditLiteralText {
            new_text,
            bold,
            italic,
            ..
        } => {
            let edits = plan_literal_text_edits(file, source, args_node, new_text, *bold, *italic);
            Ok(EditPlan::Edits { edits, mutability })
        }
        ViewerMutation::UpdateTableStyle {
            style, na_string, ..
        } => {
            let edits = plan_table_style_edits(
                file,
                source,
                args_node,
                style.as_deref(),
                na_string.as_deref(),
            );
            Ok(EditPlan::Edits { edits, mutability })
        }
        ViewerMutation::ReorderPipeStep { target_index, .. } => Ok(plan_reorder_pipe_step(
            file,
            source,
            sm,
            entry,
            call_node,
            *target_index,
        )),
        ViewerMutation::DeletePipeStep { .. } => {
            Ok(plan_delete_pipe_step(file, source, sm, entry, call_node))
        }
        ViewerMutation::EditComputedValue { proposed_text, .. } => {
            Ok(EditPlan::EarlyOutcome(PatchOutcome::LockedReviewNote {
                binding_id: entry.binding_id.clone(),
                reason:
                    "Computed value edits are routed to review notes rather than code mutation."
                        .to_string(),
                proposed_text: proposed_text.clone(),
                suggested_comment: format!(
                    "Review proposed value '{proposed_text}' for '{}'.",
                    entry.binding_id
                ),
            }))
        }
    }
}

fn plan_literal_text_edits(
    file: &str,
    source: &str,
    args_node: Node<'_>,
    new_text: &str,
    bold: Option<bool>,
    italic: Option<bool>,
) -> Vec<TextEdit> {
    let mut edits = vec![replace_first_string_arg_or_named(
        file,
        source,
        args_node,
        "text",
        &quote_r_string(new_text),
    )];
    if let Some(b) = bold {
        edits.push(upsert_named_arg(
            file,
            source,
            args_node,
            "bold",
            if b { "TRUE" } else { "FALSE" },
        ));
    }
    if let Some(i) = italic {
        edits.push(upsert_named_arg(
            file,
            source,
            args_node,
            "italic",
            if i { "TRUE" } else { "FALSE" },
        ));
    }
    edits
}

fn plan_table_style_edits(
    file: &str,
    source: &str,
    args_node: Node<'_>,
    style: Option<&str>,
    na_string: Option<&str>,
) -> Vec<TextEdit> {
    let mut edits = Vec::new();
    if let Some(st) = style {
        edits.push(upsert_named_arg(
            file,
            source,
            args_node,
            "style",
            &quote_r_string(st),
        ));
    }
    if let Some(na) = na_string {
        edits.push(upsert_named_arg(
            file,
            source,
            args_node,
            "na_string",
            &quote_r_string(na),
        ));
    }
    edits
}

fn plan_ggplot_labs_edits(
    file: &str,
    source: &str,
    entry: &SourceMapEntry,
    call_node: Node<'_>,
    labels: [(&str, Option<&str>); 5],
) -> SyncResult<Vec<TextEdit>> {
    if !matches!(
        entry.call_name.as_str(),
        "rword_add_plot" | "rword_send_plot"
    ) {
        return Err(SyncError::BindingNotFound(format!(
            "{} (expected rword_add_plot or rword_send_plot)",
            entry.binding_id
        )));
    }
    let some_labels: Vec<(&str, &str)> = labels
        .into_iter()
        .filter_map(|(k, v)| v.map(|val| (k, val)))
        .collect();
    if some_labels.is_empty() {
        return Ok(Vec::new());
    }

    let plot_arg = extract_plot_arg_node(call_node, source, &entry.call_name, &entry.binding_id)
        .ok_or_else(|| {
            SyncError::BindingNotFound(format!("plot arg for '{}'", entry.binding_id))
        })?;
    let unwrapped_arg = unwrap_parens(plot_arg);
    if unwrapped_arg.kind() == "null" {
        return Err(SyncError::BindingNotFound(format!(
            "plot expression for '{}' is NULL",
            entry.binding_id
        )));
    }

    let target_expr = if unwrapped_arg.kind() == "identifier" {
        let ident = source[unwrapped_arg.byte_range()].trim();
        let rhs = find_preceding_assignment_rhs(call_node, ident, source).ok_or_else(|| {
            SyncError::BindingNotFound(format!(
                "assignment for plot '{ident}' in '{}'",
                entry.binding_id
            ))
        })?;
        unwrap_parens(rhs)
    } else {
        unwrapped_arg
    };

    if let Some(labs_call) = find_labs_call(target_expr, source)
        && let Some(labs_args) = labs_call.child_by_field_name("arguments")
    {
        return Ok(upsert_multiple_named_args(
            file,
            source,
            labs_args,
            &some_labels,
        ));
    }

    let parts: Vec<String> = some_labels
        .iter()
        .map(|(k, v)| format!("{k} = {}", quote_r_string(v)))
        .collect();
    let insert_byte = target_expr.end_byte();
    Ok(vec![span_to_edit(
        file,
        source,
        insert_byte,
        insert_byte,
        format!(" + ggplot2::labs({})", parts.join(", ")),
    )])
}

fn upsert_multiple_named_args(
    file: &str,
    source: &str,
    args_node: Node<'_>,
    pairs: &[(&str, &str)],
) -> Vec<TextEdit> {
    let quoted: Vec<(&str, String)> = pairs.iter().map(|&(k, v)| (k, quote_r_string(v))).collect();
    let borrowed: Vec<(&str, &str)> = quoted.iter().map(|(k, v)| (*k, v.as_str())).collect();
    upsert_multiple_expr_args(file, source, args_node, &borrowed)
}

fn upsert_multiple_expr_args(
    file: &str,
    source: &str,
    args_node: Node<'_>,
    pairs: &[(&str, &str)],
) -> Vec<TextEdit> {
    let mut edits = Vec::new();
    let mut missing_parts = Vec::new();
    for &(arg_name, expr_val) in pairs {
        if let Some(val_node) = find_named_arg_value(args_node, source, arg_name) {
            edits.push(node_to_edit(file, val_node, expr_val.to_string()));
        } else {
            missing_parts.push(format!("{arg_name} = {expr_val}"));
        }
    }
    if !missing_parts.is_empty() {
        let insert_byte = args_insert_byte(source, args_node);
        let has_any_arg = args_node.named_child_count() > 0;
        let prefix = if has_any_arg { ", " } else { "" };
        edits.push(span_to_edit(
            file,
            source,
            insert_byte,
            insert_byte,
            format!("{prefix}{}", missing_parts.join(", ")),
        ));
    }
    edits
}

struct PipeStep {
    byte_start: usize,
    byte_end: usize,
    binding_id: Option<String>,
}

fn plan_reorder_pipe_step(
    file: &str,
    source: &str,
    sm: &SourceMap,
    entry: &SourceMapEntry,
    call_node: Node<'_>,
    target_index: usize,
) -> EditPlan {
    let steps = extract_pipe_steps(call_node, source, sm);
    let Some(cur_idx) = steps
        .iter()
        .position(|s| s.binding_id.as_deref() == Some(entry.binding_id.as_str()))
    else {
        return EditPlan::EarlyOutcome(PatchOutcome::LockedReviewNote {
            binding_id: entry.binding_id.clone(),
            reason: "Binding is not part of a pipe chain.".to_string(),
            proposed_text: "(reorder step)".to_string(),
            suggested_comment: format!(
                "Cannot reorder '{}' outside a pipe chain.",
                entry.binding_id
            ),
        });
    };

    if cur_idx == 0 {
        return EditPlan::EarlyOutcome(PatchOutcome::LockedReviewNote {
            binding_id: entry.binding_id.clone(),
            reason: "Cannot move root document constructor past index 0.".to_string(),
            proposed_text: "(reorder root)".to_string(),
            suggested_comment: format!(
                "Root step '{}' must remain at index 0 of the pipe chain.",
                entry.binding_id
            ),
        });
    }

    if steps.len() <= 2 {
        return EditPlan::Edits {
            edits: Vec::new(),
            mutability: LensMutability::Structural,
        };
    }

    let dst_idx = target_index.clamp(1, steps.len() - 1);
    if dst_idx == cur_idx {
        return EditPlan::Edits {
            edits: Vec::new(),
            mutability: LensMutability::Structural,
        };
    }

    let mut reordered: Vec<&str> = steps
        .iter()
        .map(|s| &source[s.byte_start..s.byte_end])
        .collect();
    let moved = reordered.remove(cur_idx);
    reordered.insert(dst_idx, moved);

    let mut edits = Vec::new();
    for (slot, new_slice) in steps.iter().zip(reordered) {
        let old_slice = &source[slot.byte_start..slot.byte_end];
        if new_slice != old_slice {
            edits.push(span_to_edit(
                file,
                source,
                slot.byte_start,
                slot.byte_end,
                new_slice.to_string(),
            ));
        }
    }
    EditPlan::Edits {
        edits,
        mutability: LensMutability::Structural,
    }
}

fn plan_delete_pipe_step(
    file: &str,
    source: &str,
    sm: &SourceMap,
    entry: &SourceMapEntry,
    call_node: Node<'_>,
) -> EditPlan {
    if entry.mutability == LensMutability::ComputedLocked {
        return EditPlan::EarlyOutcome(locked_computed_note(
            file,
            entry,
            &ViewerMutation::DeletePipeStep {
                binding_id: entry.binding_id.clone(),
            },
        ));
    }

    let steps = extract_pipe_steps(call_node, source, sm);
    let Some(cur_idx) = steps
        .iter()
        .position(|s| s.binding_id.as_deref() == Some(entry.binding_id.as_str()))
    else {
        return EditPlan::EarlyOutcome(PatchOutcome::LockedReviewNote {
            binding_id: entry.binding_id.clone(),
            reason: "Binding is not part of a pipe chain.".to_string(),
            proposed_text: "(delete step)".to_string(),
            suggested_comment: format!(
                "Cannot delete '{}' outside a pipe chain.",
                entry.binding_id
            ),
        });
    };

    if cur_idx == 0 || steps.len() < 2 {
        return EditPlan::EarlyOutcome(PatchOutcome::LockedReviewNote {
            binding_id: entry.binding_id.clone(),
            reason: "Cannot delete root document constructor at index 0.".to_string(),
            proposed_text: "(delete root)".to_string(),
            suggested_comment: format!(
                "Root step '{}' cannot be deleted from the pipe chain.",
                entry.binding_id
            ),
        });
    }

    let del_start = steps[cur_idx - 1].byte_end;
    let del_end = steps[cur_idx].byte_end;
    EditPlan::Edits {
        edits: vec![span_to_edit(
            file,
            source,
            del_start,
            del_end,
            String::new(),
        )],
        mutability: LensMutability::Structural,
    }
}

fn find_node_by_span(node: Node<'_>, start: usize, end: usize) -> Option<Node<'_>> {
    if node.start_byte() == start && node.end_byte() == end && node.kind() == "call" {
        return Some(node);
    }
    let mut cursor = node.walk();
    for child in node.children(&mut cursor) {
        if child.start_byte() <= start
            && child.end_byte() >= end
            && let Some(found) = find_node_by_span(child, start, end)
        {
            return Some(found);
        }
    }
    None
}

fn find_named_arg_value<'a>(args_node: Node<'a>, source: &str, arg_name: &str) -> Option<Node<'a>> {
    let mut cursor = args_node.walk();
    for child in args_node.children(&mut cursor) {
        if child.kind() == "argument" {
            let name = child
                .child_by_field_name("name")
                .map(|n| source[n.byte_range()].trim());
            if name == Some(arg_name) {
                return child.child_by_field_name("value");
            }
        }
    }
    None
}

fn upsert_named_arg(
    file: &str,
    source: &str,
    args_node: Node<'_>,
    arg_name: &str,
    new_val_expr: &str,
) -> TextEdit {
    if let Some(val_node) = find_named_arg_value(args_node, source, arg_name) {
        return node_to_edit(file, val_node, new_val_expr.to_string());
    }

    // Not found: insert `, arg_name = new_val_expr` immediately before closing `)`
    let insert_byte = args_insert_byte(source, args_node);
    let has_any_arg = args_node.named_child_count() > 0;
    let prefix = if has_any_arg { ", " } else { "" };
    span_to_edit(
        file,
        source,
        insert_byte,
        insert_byte,
        format!("{prefix}{arg_name} = {new_val_expr}"),
    )
}

fn extract_plot_arg_node<'a>(
    call_node: Node<'a>,
    source: &str,
    call_name: &str,
    binding_id: &str,
) -> Option<Node<'a>> {
    let args_node = call_node.child_by_field_name("arguments")?;
    if let Some(named_plot) = find_named_arg_value(args_node, source, "plot") {
        return Some(named_plot);
    }

    let mut cursor = args_node.walk();
    let mut positional = Vec::new();
    for child in args_node.children(&mut cursor) {
        if child.kind() == "argument"
            && child.child_by_field_name("name").is_none()
            && let Some(val) = child.child_by_field_name("value")
        {
            positional.push(val);
        }
    }

    if call_name == "rword_send_plot" {
        if is_piped_call(call_node, source) {
            if positional.len() >= 2
                && crate::sourcemap::unquote_r_string(&source[positional[0].byte_range()])
                    .as_deref()
                    == Some(binding_id)
            {
                return positional.get(1).copied();
            }
            return positional.first().copied();
        }
        return positional.get(1).copied();
    }

    if !is_piped_call(call_node, source)
        && positional.len() >= 3
        && crate::sourcemap::unquote_r_string(&source[positional[1].byte_range()]).as_deref()
            == Some(binding_id)
    {
        return positional.get(2).copied();
    }
    positional.get(1).copied()
}

fn find_preceding_assignment_rhs<'a>(
    call_node: Node<'a>,
    ident: &str,
    source: &str,
) -> Option<Node<'a>> {
    let cutoff = call_node.start_byte();
    let mut cur = Some(call_node);
    while let Some(node) = cur {
        if matches!(node.kind(), "program" | "braced_expression") {
            let mut cursor = node.walk();
            let mut latest: Option<Node<'a>> = None;
            for child in node.named_children(&mut cursor) {
                if child.end_byte() <= cutoff
                    && let Some(rhs) = match_assignment_rhs(child, ident, source)
                {
                    latest = Some(rhs);
                }
            }
            if latest.is_some() {
                return latest;
            }
        }
        cur = node.parent();
    }
    None
}

fn match_assignment_rhs<'a>(node: Node<'a>, ident: &str, source: &str) -> Option<Node<'a>> {
    let inner = unwrap_parens(node);
    if inner.kind() != "binary_operator" {
        return None;
    }
    let op = inner
        .child_by_field_name("operator")
        .map(|n| source[n.byte_range()].trim())?;
    if !matches!(op, "<-" | "=") {
        return None;
    }
    let lhs = inner.child_by_field_name("lhs")?;
    if lhs.kind() == "identifier" && source[lhs.byte_range()].trim() == ident {
        return inner.child_by_field_name("rhs");
    }
    None
}

fn find_labs_call<'a>(node: Node<'a>, source: &str) -> Option<Node<'a>> {
    let inner = unwrap_parens(node);
    match inner.kind() {
        "binary_operator" => {
            let op = inner
                .child_by_field_name("operator")
                .map(|n| source[n.byte_range()].trim());
            if op == Some("+") {
                if let Some(rhs) = inner.child_by_field_name("rhs")
                    && let Some(found) = find_labs_call(rhs, source)
                {
                    return Some(found);
                }
                if let Some(lhs) = inner.child_by_field_name("lhs") {
                    return find_labs_call(lhs, source);
                }
            }
            None
        }
        "call" => {
            if let Some(func_node) = inner.child_by_field_name("function") {
                let raw_fn = source[func_node.byte_range()].trim();
                if matches!(raw_fn, "labs" | "ggplot2::labs") {
                    return Some(inner);
                }
            }
            None
        }
        _ => None,
    }
}

fn unwrap_parens(mut node: Node<'_>) -> Node<'_> {
    while node.kind() == "parenthesized_expression" {
        let mut cursor = node.walk();
        if let Some(inner) = node.named_children(&mut cursor).next() {
            node = inner;
        } else {
            break;
        }
    }
    node
}

fn is_pipe_op(node: Node<'_>, source: &str) -> bool {
    node.kind() == "binary_operator"
        && node
            .child_by_field_name("operator")
            .is_some_and(|op| matches!(source[op.byte_range()].trim(), "|>" | "%>%"))
}

fn is_piped_call(call_node: Node<'_>, source: &str) -> bool {
    let Some(parent) = call_node.parent() else {
        return false;
    };
    is_pipe_op(parent, source)
        && parent
            .child_by_field_name("rhs")
            .is_some_and(|rhs| rhs.id() == call_node.id())
}

fn extract_pipe_steps(call_node: Node<'_>, source: &str, sm: &SourceMap) -> Vec<PipeStep> {
    let mut root = call_node;
    while let Some(parent) = root.parent() {
        if is_pipe_op(parent, source) {
            root = parent;
        } else {
            break;
        }
    }
    let mut steps = Vec::new();
    if is_pipe_op(root, source) {
        collect_pipe_steps(root, source, sm, &mut steps);
    }
    steps
}

fn collect_pipe_steps(node: Node<'_>, source: &str, sm: &SourceMap, out: &mut Vec<PipeStep>) {
    if is_pipe_op(node, source) {
        if let Some(lhs) = node.child_by_field_name("lhs") {
            collect_pipe_steps(lhs, source, sm, out);
        }
        if let Some(rhs) = node.child_by_field_name("rhs") {
            collect_pipe_steps(rhs, source, sm, out);
        }
        return;
    }
    let start = node.start_byte();
    let end = node.end_byte();
    let binding_id = sm
        .entries
        .iter()
        .find(|e| e.byte_start == start && e.byte_end == end)
        .map(|e| e.binding_id.clone());
    out.push(PipeStep {
        byte_start: start,
        byte_end: end,
        binding_id,
    });
}

fn span_to_edit(
    file: &str,
    source: &str,
    byte_start: usize,
    byte_end: usize,
    new_text: String,
) -> TextEdit {
    let start_pos = byte_to_1based_pos(source, byte_start);
    let end_pos = byte_to_1based_pos(source, byte_end);
    TextEdit {
        file: file.to_string(),
        byte_start,
        byte_end,
        line_start: start_pos.0,
        col_start: start_pos.1,
        line_end: end_pos.0,
        col_end: end_pos.1,
        new_text,
    }
}

fn replace_first_string_arg_or_named(
    file: &str,
    source: &str,
    args_node: Node<'_>,
    arg_name: &str,
    quoted_text: &str,
) -> TextEdit {
    let mut cursor = args_node.walk();
    let mut first_string_val: Option<Node<'_>> = None;
    for child in args_node.children(&mut cursor) {
        if child.kind() == "argument" {
            let name = child
                .child_by_field_name("name")
                .map(|n| source[n.byte_range()].trim());
            if let Some(val_node) = child.child_by_field_name("value") {
                if name == Some(arg_name) {
                    return node_to_edit(file, val_node, quoted_text.to_string());
                }
                if name.is_none() && first_string_val.is_none() && val_node.kind() == "string" {
                    first_string_val = Some(val_node);
                }
            }
        }
    }
    if let Some(v) = first_string_val {
        return node_to_edit(file, v, quoted_text.to_string());
    }
    upsert_named_arg(file, source, args_node, arg_name, quoted_text)
}

fn node_to_edit(file: &str, node: Node<'_>, new_text: String) -> TextEdit {
    let s = node.start_position();
    let e = node.end_position();
    TextEdit {
        file: file.to_string(),
        byte_start: node.start_byte(),
        byte_end: node.end_byte(),
        line_start: s.row + 1,
        col_start: s.column + 1,
        line_end: e.row + 1,
        col_end: e.column + 1,
        new_text,
    }
}

fn clamp_char_boundary(source: &str, idx: usize) -> usize {
    let mut i = idx.min(source.len());
    while i > 0 && !source.is_char_boundary(i) {
        i -= 1;
    }
    i
}

fn args_insert_byte(source: &str, args_node: Node<'_>) -> usize {
    let end = args_node.end_byte().min(source.len());
    if end > args_node.start_byte() && source.as_bytes().get(end - 1) == Some(&b')') {
        end - 1
    } else {
        clamp_char_boundary(source, end)
    }
}

fn byte_to_1based_pos(source: &str, byte_idx: usize) -> (usize, usize) {
    let prefix = &source[..clamp_char_boundary(source, byte_idx)];
    let line = prefix.bytes().filter(|&b| b == b'\n').count() + 1;
    let col = prefix
        .rfind('\n')
        .map_or(prefix.chars().count() + 1, |idx| {
            prefix[idx + 1..].chars().count() + 1
        });
    (line, col)
}

fn quote_r_string(s: &str) -> String {
    let escaped = s
        .replace('\\', "\\\\")
        .replace('"', "\\\"")
        .replace('\n', "\\n");
    format!("\"{escaped}\"")
}

/// Sort edits descending by start offset and coalesce identical zero-width insertions.
fn merge_and_sort_edits(mut edits: Vec<TextEdit>) -> Vec<TextEdit> {
    edits.sort_by_key(|a| std::cmp::Reverse(a.byte_start));
    let mut merged: Vec<TextEdit> = Vec::new();
    for edit in edits {
        if let Some(last) = merged.last_mut()
            && last.byte_start == edit.byte_start
            && last.byte_end == edit.byte_end
            && last.byte_start == last.byte_end
        {
            last.new_text.push_str(&edit.new_text);
            continue;
        }
        merged.push(edit);
    }
    merged
}
