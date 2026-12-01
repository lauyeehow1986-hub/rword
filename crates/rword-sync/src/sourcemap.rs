use chrono::Utc;
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use tree_sitter::{Node, Parser};

use crate::echo_guard::sha256_str;
use crate::error::{SyncError, SyncResult};

/// Bidirectional lens mutability class enforcing scientific integrity.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum LensMutability {
    /// Direct prose / heading string literals & inline bold/italic flags: safe to auto-patch.
    LiteralEditable,
    /// Figure size (`width_in`, `height_in`), plot `labs()`, table style/widths: safe to auto-patch.
    PresentationOnly,
    /// Block reordering or deletion in pipe chains: structural edit with preview/undo.
    Structural,
    /// Computed statistical values (`rword_add_bound_stat`, model outputs): NEVER silently hardcoded.
    ComputedLocked,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SourceMapEntry {
    pub binding_id: String,
    pub file: String,
    pub call_name: String,
    pub byte_start: usize,
    pub byte_end: usize,
    /// 1-based line/column positions for direct `rstudioapi::modifyRange()` compatibility.
    pub line_start: usize,
    pub col_start: usize,
    pub line_end: usize,
    pub col_end: usize,
    pub expr_sha256: String,
    pub mutability: LensMutability,
    pub sync_epoch: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SourceMap {
    pub version: String,
    pub indexed_at_utc: String,
    pub file: String,
    pub file_sha256: String,
    pub entries: Vec<SourceMapEntry>,
}

pub(crate) fn new_r_parser() -> SyncResult<Parser> {
    let mut parser = Parser::new();
    parser
        .set_language(&tree_sitter_r::LANGUAGE.into())
        .map_err(|e| SyncError::ParserInit(e.to_string()))?;
    Ok(parser)
}

/// Classify an `rword_*` R function call into its scientific-integrity lens mutability class.
#[must_use]
pub fn classify_call_mutability(call_name: &str) -> Option<LensMutability> {
    match call_name {
        "rword_add_heading" | "rword_add_paragraph" => Some(LensMutability::LiteralEditable),
        "rword_add_plot" | "rword_send_plot" | "rword_add_table" | "rword_add_bound_table" => {
            Some(LensMutability::PresentationOnly)
        }
        "rword_add_bound_stat" => Some(LensMutability::ComputedLocked),
        _ => None,
    }
}

/// Parse an R script using `tree-sitter-r` and index every syncable `rword_*` call node.
pub fn index_r_script(file: &str, source: &str, sync_epoch: u64) -> SyncResult<SourceMap> {
    let mut parser = new_r_parser()?;
    let tree = parser.parse(source, None).ok_or(SyncError::ParseFailed)?;
    let mut entries = Vec::new();
    let mut auto_counter = 0usize;

    collect_calls(
        tree.root_node(),
        file,
        source,
        sync_epoch,
        &mut auto_counter,
        &mut entries,
    );

    Ok(SourceMap {
        version: "1".to_string(),
        indexed_at_utc: Utc::now().to_rfc3339(),
        file: file.to_string(),
        file_sha256: sha256_str(source),
        entries,
    })
}

fn collect_calls(
    node: Node<'_>,
    file: &str,
    source: &str,
    sync_epoch: u64,
    auto_counter: &mut usize,
    out: &mut Vec<SourceMapEntry>,
) {
    if node.kind() == "call"
        && let Some(func_node) = node.child_by_field_name("function")
    {
        let raw_fn = &source[func_node.byte_range()];
        let call_name = raw_fn.rsplit("::").next().unwrap_or(raw_fn).trim();
        if let Some(mutability) = classify_call_mutability(call_name) {
            *auto_counter += 1;
            let binding_id = extract_binding_id(node, source, call_name)
                .unwrap_or_else(|| format!("{call_name}_{auto_counter}"));
            let start = node.start_position();
            let end = node.end_position();
            let expr_text = &source[node.byte_range()];
            out.push(SourceMapEntry {
                binding_id,
                file: file.to_string(),
                call_name: call_name.to_string(),
                byte_start: node.start_byte(),
                byte_end: node.end_byte(),
                line_start: start.row + 1,
                col_start: start.column + 1,
                line_end: end.row + 1,
                col_end: end.column + 1,
                expr_sha256: sha256_str(expr_text),
                mutability,
                sync_epoch,
            });
        }
    }

    let mut cursor = node.walk();
    for child in node.children(&mut cursor) {
        collect_calls(child, file, source, sync_epoch, auto_counter, out);
    }
}

/// Extract explicit `binding_id = "..."` or the first positional string argument for `rword_add_bound_*` / `rword_add_plot`.
pub(crate) fn extract_binding_id(
    call_node: Node<'_>,
    source: &str,
    call_name: &str,
) -> Option<String> {
    let args_node = call_node.child_by_field_name("arguments")?;
    let mut cursor = args_node.walk();
    let mut positional_strings = Vec::new();

    for child in args_node.children(&mut cursor) {
        if child.kind() == "argument" {
            let name = child
                .child_by_field_name("name")
                .map(|n| source[n.byte_range()].trim());
            let value = child.child_by_field_name("value");
            if name == Some("binding_id") {
                if let Some(v) = value.and_then(|n| unquote_r_string(&source[n.byte_range()])) {
                    return Some(v);
                }
            } else if name.is_none()
                && let Some(v) = value.and_then(|n| unquote_r_string(&source[n.byte_range()]))
            {
                positional_strings.push(v);
            }
        }
    }

    if matches!(
        call_name,
        "rword_add_bound_stat" | "rword_add_bound_table" | "rword_add_plot"
    ) {
        return positional_strings.into_iter().next();
    }
    None
}

pub(crate) fn unquote_r_string(raw: &str) -> Option<String> {
    let trimmed = raw.trim();
    if trimmed.len() >= 2
        && ((trimmed.starts_with('"') && trimmed.ends_with('"'))
            || (trimmed.starts_with('\'') && trimmed.ends_with('\'')))
    {
        Some(trimmed[1..trimmed.len() - 1].to_string())
    } else {
        None
    }
}

/// Compare two versions of an R script using `tree-sitter-r` expression hashes and return ONLY
/// the `binding_id`s whose AST expressions changed (or were newly added).
pub fn diff_dirty_bindings(
    file: &str,
    old_source: &str,
    new_source: &str,
) -> SyncResult<Vec<String>> {
    let old_map = index_r_script(file, old_source, 0)?;
    let new_map = index_r_script(file, new_source, 1)?;

    let old_hashes: BTreeMap<&str, &str> = old_map
        .entries
        .iter()
        .map(|e| (e.binding_id.as_str(), e.expr_sha256.as_str()))
        .collect();

    let mut dirty = Vec::new();
    for entry in &new_map.entries {
        match old_hashes.get(entry.binding_id.as_str()) {
            Some(prev_hash) if *prev_hash == entry.expr_sha256 => {}
            _ => dirty.push(entry.binding_id.clone()),
        }
    }
    Ok(dirty)
}
