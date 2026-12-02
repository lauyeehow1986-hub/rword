//! Signature `rword` v3/v4 differentiators operating directly on `OOXML` packages:
//! 1. Surgical `<w:sdt>` live-binding refresh (block-level, inline run-level, and `DrawingML` plots)
//!    preserving 100% of prose, comments, and Track Changes.
//! 2. Track Changes (`<w:ins>`, `<w:del>`/`<w:delText>`, `<w:rPrChange>`, `<w:pPrChange>`),
//!    threaded comments (`word/comments.xml` + `word/commentsExtended.xml`), and unified diff
//!    patch export for `.qmd`/`.Rmd` source files.
//! 3. Tamper-evident `SHA-256` `GxP` provenance sealing (`customXml/rword-provenance.xml`).
//! 4. Safe PII / revision sanitization (`sanitize_package`, `sanitize_package_with_options`).
//! 5. Cross-platform metric-compatible font, cross-reference, alt-text & review preflight auditing.

use chrono::Utc;
use regex::Regex;
use roxmltree::{Document as XmlDoc, Node};
use rword_core::{
    BindingKind, Block, BoundImage, InlineContent, MediaFormat, Paragraph, PreflightIssue,
    PreflightReport, ProvenanceSeal, RedlineEvent, RedlineKind, RedlinePatch, Run, SanitizeOptions,
    SanitizeReport,
};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, BTreeSet};
use std::fmt::Write as _;

use crate::opc::{OpcPackage, embed_media_asset, hex_lower};
use crate::reader::{RWORD_TAG_PREFIX, is_w, w_attr};
use crate::writer::{
    ensure_drawing_namespaces, serialize_blocks_fragment, serialize_inline_drawing_xml,
    serialize_run_fragment,
};
use crate::{OoxmlError, OoxmlResult};

pub const PROVENANCE_PART: &str = "customXml/rword-provenance.xml";
pub const BINDINGS_MANIFEST_PART: &str = "customXml/rword-bindings.xml";
pub const SOURCEMAP_PART: &str = "customXml/rword-sourcemap.xml";

const W14_NS: &str = "http://schemas.microsoft.com/office/word/2010/wordml";
const W15_NS: &str = "http://schemas.microsoft.com/office/word/2012/wordml";
const CONTEXT_WINDOW_CHARS: usize = 48;

/// Metric-compatible open substitutes for proprietary Microsoft Windows fonts.
const FONT_SUBSTITUTIONS: &[(&str, &str)] = &[
    ("Calibri", "Carlito"),
    ("Cambria", "Caladea"),
    ("Times New Roman", "Liberation Serif"),
    ("Arial", "Liberation Sans"),
    ("Courier New", "Liberation Mono"),
    ("Consolas", "Inconsolata"),
];

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct BindingManifestEntry {
    id: String,
    kind: String,
    input_sha256: String,
    updated_at_utc: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    media_part: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    rel_id: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    width_emu: Option<i64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    height_emu: Option<i64>,
}

fn sha256_hex(bytes: &[u8]) -> String {
    hex_lower(&Sha256::digest(bytes))
}

fn escape_cdata(input: &str) -> String {
    input.replace("]]>", "]]]]><![CDATA[>")
}

fn escape_xml_attr(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    for ch in input.chars() {
        match ch {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            '\'' => out.push_str("&apos;"),
            _ => out.push(ch),
        }
    }
    out
}

fn collect_element_text(node: Node<'_, '_>) -> String {
    let mut out = String::new();
    for child in node.children().filter(Node::is_text) {
        if let Some(t) = child.text() {
            out.push_str(t);
        }
    }
    out
}

fn attr_any_ns<'a>(node: Node<'a, 'a>, ns: &str, local_name: &str) -> Option<&'a str> {
    node.attribute((ns, local_name)).or_else(|| {
        node.attributes()
            .find(|a| a.name() == local_name)
            .map(|a| a.value())
    })
}

fn is_inline_sdt(sdt_node: Node<'_, '_>) -> bool {
    for ancestor in sdt_node.ancestors().skip(1) {
        if is_w(&ancestor, "p") {
            return true;
        }
        if is_w(&ancestor, "body")
            || is_w(&ancestor, "tc")
            || is_w(&ancestor, "tbl")
            || is_w(&ancestor, "txbxContent")
            || is_w(&ancestor, "hdr")
            || is_w(&ancestor, "ftr")
            || is_w(&ancestor, "footnote")
            || is_w(&ancestor, "endnote")
            || is_w(&ancestor, "comment")
        {
            return false;
        }
    }
    false
}

fn extract_inline_sdt_rpr<'a>(
    xml: &'a str,
    sdt_node: Node<'_, '_>,
    content_node: Node<'_, '_>,
) -> Option<&'a str> {
    if let Some(rpr) = content_node
        .descendants()
        .filter(|n| is_w(n, "r"))
        .find_map(|r| r.children().find(|c| is_w(c, "rPr")))
    {
        return Some(&xml[rpr.range()]);
    }
    sdt_node
        .children()
        .find(|c| is_w(c, "sdtPr"))
        .and_then(|pr| pr.children().find(|c| is_w(c, "rPr")))
        .map(|rpr| &xml[rpr.range()])
}

fn collect_inline_runs<'a>(blocks: &'a [Block], out: &mut Vec<&'a Run>) -> OoxmlResult<()> {
    for block in blocks {
        match block {
            Block::Paragraph(p) => {
                for run in &p.runs {
                    out.push(run);
                }
            }
            Block::Sdt(sdt) => collect_inline_runs(&sdt.content, out)?,
            Block::Table(_) => {
                return Err(OoxmlError::XmlWrite(
                    "cannot insert block table inside inline run-level <w:sdt>".to_string(),
                ));
            }
        }
    }
    Ok(())
}

fn inject_rpr_into_run_xml(run_xml: String, existing_rpr: Option<&str>) -> String {
    if let Some(rpr) = existing_rpr
        && !run_xml.contains("<w:rPr")
        && let Some(rest) = run_xml.strip_prefix("<w:r>")
    {
        return format!("<w:r>{rpr}{rest}");
    }
    run_xml
}

fn serialize_inline_blocks_for_sdt(
    blocks: &[Block],
    existing_rpr: Option<&str>,
) -> OoxmlResult<String> {
    let mut paragraphs_runs: Vec<Vec<&Run>> = Vec::new();
    for block in blocks {
        match block {
            Block::Paragraph(p) => paragraphs_runs.push(p.runs.iter().collect()),
            Block::Sdt(sdt) => {
                let mut nested = Vec::new();
                collect_inline_runs(&sdt.content, &mut nested)?;
                paragraphs_runs.push(nested);
            }
            Block::Table(_) => {
                return Err(OoxmlError::XmlWrite(
                    "cannot insert block table inside inline run-level <w:sdt>".to_string(),
                ));
            }
        }
    }

    let mut out = String::new();
    for (p_idx, runs) in paragraphs_runs.iter().enumerate() {
        if p_idx > 0 {
            let br_run = inject_rpr_into_run_xml("<w:r><w:br/></w:r>".to_string(), existing_rpr);
            out.push_str(&br_run);
        }
        for run in runs {
            let run_xml = serialize_run_fragment(run)?;
            out.push_str(&inject_rpr_into_run_xml(run_xml, existing_rpr));
        }
    }

    if out.is_empty()
        && let Some(rpr) = existing_rpr
    {
        out.push_str("<w:r>");
        out.push_str(rpr);
        out.push_str("<w:t></w:t></w:r>");
    }

    Ok(out)
}

fn infer_blocks_kind(blocks: &[Block], is_inline: bool) -> &'static str {
    if is_inline {
        return "inline_stat";
    }
    for block in blocks {
        match block {
            Block::Table(_) => return "table",
            Block::Paragraph(p)
                if p.runs
                    .iter()
                    .any(|r| matches!(r.content, InlineContent::InlineImage { .. })) =>
            {
                return "plot";
            }
            Block::Sdt(s) => {
                let nested = infer_blocks_kind(&s.content, false);
                if nested != "inline_stat" {
                    return nested;
                }
                if s.kind == BindingKind::Table {
                    return "table";
                }
                if s.kind == BindingKind::Plot {
                    return "plot";
                }
            }
            Block::Paragraph(_) => {}
        }
    }
    "inline_stat"
}

fn apply_non_overlapping_edits(
    mut source: String,
    mut edits: Vec<(std::ops::Range<usize>, String)>,
) -> (String, usize) {
    edits.sort_by_key(|a| (a.0.start, std::cmp::Reverse(a.0.end)));
    let mut non_overlapping: Vec<(std::ops::Range<usize>, String)> = Vec::new();
    for edit in edits {
        if non_overlapping
            .last()
            .is_some_and(|prev| edit.0.start < prev.0.end)
        {
            continue;
        }
        non_overlapping.push(edit);
    }
    non_overlapping.sort_by_key(|a| std::cmp::Reverse(a.0.start));
    let count = non_overlapping.len();
    for (range, replacement) in non_overlapping {
        source.replace_range(range, &replacement);
    }
    (source, count)
}

fn load_existing_binding_entries(pkg: &OpcPackage) -> BTreeMap<String, BindingManifestEntry> {
    let mut map = BTreeMap::new();
    let Some(raw) = pkg.get_utf8(BINDINGS_MANIFEST_PART) else {
        return map;
    };
    let Ok(parsed) = XmlDoc::parse(&raw) else {
        return map;
    };

    for node in parsed.descendants().filter(Node::is_element) {
        if node.tag_name().name() == "binding"
            && let Some(id) = node.attribute("id")
        {
            let entry = BindingManifestEntry {
                id: id.to_string(),
                kind: node.attribute("kind").unwrap_or("inline_stat").to_string(),
                input_sha256: node
                    .attribute("inputSha256")
                    .unwrap_or_default()
                    .to_string(),
                updated_at_utc: node
                    .attribute("updatedAtUtc")
                    .unwrap_or_default()
                    .to_string(),
                media_part: node.attribute("mediaPart").map(ToString::to_string),
                rel_id: node.attribute("relId").map(ToString::to_string),
                width_emu: node
                    .attribute("widthEmu")
                    .and_then(|v| v.parse::<i64>().ok()),
                height_emu: node
                    .attribute("heightEmu")
                    .and_then(|v| v.parse::<i64>().ok()),
            };
            map.insert(id.to_string(), entry);
        }
    }
    map
}

fn write_bindings_manifest(
    pkg: &mut OpcPackage,
    new_entries: Vec<BindingManifestEntry>,
    refreshed_ids: &[String],
    matched_controls: usize,
) -> OoxmlResult<()> {
    let mut all_entries = load_existing_binding_entries(pkg);
    for entry in new_entries {
        all_entries.insert(entry.id.clone(), entry);
    }

    let now = Utc::now().to_rfc3339();
    let manifest_json = serde_json::json!({
        "schema_version": 1,
        "updated_at_utc": now,
        "refreshed_binding_ids": refreshed_ids,
        "matched_controls": matched_controls,
        "bindings": all_entries,
    });
    let json_str =
        serde_json::to_string(&manifest_json).map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    let escaped_json = escape_cdata(&json_str);

    let mut xml = String::from(
        "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\
         <rwordBindings schemaVersion=\"1\" xmlns=\"urn:rword:bindings:v1\">",
    );
    for entry in all_entries.values() {
        let _ = write!(
            xml,
            "<binding id=\"{}\" kind=\"{}\" inputSha256=\"{}\" updatedAtUtc=\"{}\"",
            escape_xml_attr(&entry.id),
            escape_xml_attr(&entry.kind),
            escape_xml_attr(&entry.input_sha256),
            escape_xml_attr(&entry.updated_at_utc),
        );
        if let Some(media_part) = &entry.media_part {
            let _ = write!(xml, " mediaPart=\"{}\"", escape_xml_attr(media_part));
        }
        if let Some(rel_id) = &entry.rel_id {
            let _ = write!(xml, " relId=\"{}\"", escape_xml_attr(rel_id));
        }
        if let Some(w) = entry.width_emu {
            let _ = write!(xml, " widthEmu=\"{w}\"");
        }
        if let Some(h) = entry.height_emu {
            let _ = write!(xml, " heightEmu=\"{h}\"");
        }
        xml.push_str("/>");
    }
    let _ = write!(
        xml,
        "<manifestJson><![CDATA[{escaped_json}]]></manifestJson></rwordBindings>"
    );

    pkg.set_utf8(BINDINGS_MANIFEST_PART, xml);
    Ok(())
}

fn find_matching_sdt<'a>(
    sdt_node: Node<'a, 'a>,
    contains_key: impl Fn(&str) -> bool,
) -> Option<(String, Node<'a, 'a>)> {
    let mut matched_id: Option<String> = None;
    let mut content_node: Option<Node<'a, 'a>> = None;

    for child in sdt_node.children().filter(Node::is_element) {
        if is_w(&child, "sdtPr") {
            for pr in child.children().filter(|n| is_w(n, "tag")) {
                if let Some(val) = w_attr(pr, "val") {
                    let id = val.strip_prefix(RWORD_TAG_PREFIX).unwrap_or(val);
                    if contains_key(id) {
                        matched_id = Some(id.to_string());
                    }
                }
            }
        } else if is_w(&child, "sdtContent") {
            content_node = Some(child);
        }
    }

    match (matched_id, content_node) {
        (Some(id), Some(content)) => Some((id, content)),
        _ => None,
    }
}

/// Surgically replace ONLY the `<w:sdtContent>` of `<w:sdt>` controls whose `<w:tag>` matches
/// `rword:binding:<ID>` (or raw `<ID>`), supporting both block-level and inline run-level `<w:sdt>`
/// controls while leaving all surrounding XML, reviewer prose, Track Changes, comments, themes,
/// and media untouched byte-for-byte.
pub fn refresh_sdt_bindings(
    pkg: &mut OpcPackage,
    updates: &BTreeMap<String, Vec<Block>>,
) -> OoxmlResult<usize> {
    let xml = pkg
        .get_utf8("word/document.xml")
        .ok_or_else(|| OoxmlError::MissingPart("word/document.xml".to_string()))?;
    let parsed = XmlDoc::parse(&xml).map_err(|e| OoxmlError::XmlParse(e.to_string()))?;

    let mut edits: Vec<(std::ops::Range<usize>, String)> = Vec::new();
    let mut entries: Vec<BindingManifestEntry> = Vec::new();
    let now = Utc::now().to_rfc3339();

    for node in parsed.descendants().filter(|n| is_w(n, "sdt")) {
        if let Some((id, content_node)) = find_matching_sdt(node, |k| updates.contains_key(k))
            && let Some(blocks) = updates.get(&id)
        {
            let is_inline = is_inline_sdt(node);
            let inner_xml = if is_inline {
                let existing_rpr = extract_inline_sdt_rpr(&xml, node, content_node);
                serialize_inline_blocks_for_sdt(blocks, existing_rpr)?
            } else {
                serialize_blocks_fragment(blocks)?
            };
            let input_sha256 = sha256_hex(inner_xml.as_bytes());
            let replacement = format!("<w:sdtContent>{inner_xml}</w:sdtContent>");
            edits.push((content_node.range(), replacement));

            entries.push(BindingManifestEntry {
                id,
                kind: infer_blocks_kind(blocks, is_inline).to_string(),
                input_sha256,
                updated_at_utc: now.clone(),
                media_part: None,
                rel_id: None,
                width_emu: None,
                height_emu: None,
            });
        }
    }

    let (updated_xml, count) = apply_non_overlapping_edits(xml, edits);
    pkg.set_utf8("word/document.xml", updated_xml);

    let refreshed_ids: Vec<String> = updates.keys().cloned().collect();
    write_bindings_manifest(pkg, entries, &refreshed_ids, count)?;
    Ok(count)
}

/// Convenience helper: surgically refresh simple text/inline-stat bindings by ID.
pub fn refresh_text_bindings(
    pkg: &mut OpcPackage,
    text_updates: &BTreeMap<String, String>,
) -> OoxmlResult<usize> {
    let mut block_map = BTreeMap::new();
    for (k, v) in text_updates {
        block_map.insert(k.clone(), vec![Block::Paragraph(Paragraph::from_text(v))]);
    }
    refresh_sdt_bindings(pkg, &block_map)
}

/// Surgically embed `BoundImage` assets into `word/media/*` and refresh matching `<w:sdt>`
/// controls with `DrawingML` inline images (`rword_refresh_plot()`).
pub fn refresh_image_bindings(
    pkg: &mut OpcPackage,
    image_updates: &BTreeMap<String, BoundImage>,
) -> OoxmlResult<usize> {
    let xml = pkg
        .get_utf8("word/document.xml")
        .ok_or_else(|| OoxmlError::MissingPart("word/document.xml".to_string()))?;
    if image_updates.is_empty() {
        return Ok(0);
    }

    // Check whether any SDT matches before modifying namespaces on word/document.xml.
    let initial_parsed = XmlDoc::parse(&xml).map_err(|e| OoxmlError::XmlParse(e.to_string()))?;
    let has_match = initial_parsed
        .descendants()
        .filter(|n| is_w(n, "sdt"))
        .any(|n| find_matching_sdt(n, |k| image_updates.contains_key(k)).is_some());
    if !has_match {
        return Ok(0);
    }

    let xml = ensure_drawing_namespaces(&xml);
    let parsed = XmlDoc::parse(&xml).map_err(|e| OoxmlError::XmlParse(e.to_string()))?;

    let mut next_doc_pr_id = parsed
        .descendants()
        .filter(|n| n.is_element() && n.tag_name().name() == "docPr")
        .filter_map(|n| n.attribute("id").and_then(|s| s.parse::<u32>().ok()))
        .max()
        .unwrap_or(0)
        .saturating_add(1)
        .max(1);

    let mut embedded_cache: BTreeMap<String, (String, String)> = BTreeMap::new();
    let mut edits: Vec<(std::ops::Range<usize>, String)> = Vec::new();
    let mut entries: Vec<BindingManifestEntry> = Vec::new();
    let now = Utc::now().to_rfc3339();

    for node in parsed.descendants().filter(|n| is_w(n, "sdt")) {
        if let Some((id, content_node)) = find_matching_sdt(node, |k| image_updates.contains_key(k))
            && let Some(img) = image_updates.get(&id)
        {
            let (rel_id, media_part) = if let Some(cached) = embedded_cache.get(&id) {
                cached.clone()
            } else {
                let name_id = if img.binding_id.is_empty() {
                    id.as_str()
                } else {
                    img.binding_id.as_str()
                };
                let (a, b) = embed_media_asset(
                    pkg,
                    img.format,
                    img.bytes.clone(),
                    Some(&format!("rword_{name_id}")),
                )?;
                let pair = if a.contains('/') && !b.contains('/') {
                    (b, a)
                } else {
                    (a, b)
                };
                embedded_cache.insert(id.clone(), pair.clone());
                pair
            };

            let drawing_xml = serialize_inline_drawing_xml(
                &rel_id,
                img.width,
                img.height,
                &img.alt_text,
                next_doc_pr_id,
                img.format == MediaFormat::Svg,
            )?;
            next_doc_pr_id = next_doc_pr_id.saturating_add(1);

            let is_inline = is_inline_sdt(node);
            let replacement = if is_inline {
                format!("<w:sdtContent><w:r>{drawing_xml}</w:r></w:sdtContent>")
            } else {
                format!("<w:sdtContent><w:p><w:r>{drawing_xml}</w:r></w:p></w:sdtContent>")
            };
            edits.push((content_node.range(), replacement));

            entries.push(BindingManifestEntry {
                id,
                kind: "plot".to_string(),
                input_sha256: sha256_hex(&img.bytes),
                updated_at_utc: now.clone(),
                media_part: Some(media_part),
                rel_id: Some(rel_id),
                width_emu: Some(img.width.0),
                height_emu: Some(img.height.0),
            });
        }
    }

    let (updated_xml, count) = apply_non_overlapping_edits(xml, edits);
    pkg.set_utf8("word/document.xml", updated_xml);

    let refreshed_ids: Vec<String> = image_updates.keys().cloned().collect();
    write_bindings_manifest(pkg, entries, &refreshed_ids, count)?;
    Ok(count)
}

fn tail_chars(s: &str, max_chars: usize) -> String {
    let char_count = s.chars().count();
    if char_count <= max_chars {
        return s.to_string();
    }
    s.chars().skip(char_count - max_chars).collect()
}

fn head_chars(s: &str, max_chars: usize) -> String {
    s.chars().take(max_chars).collect()
}

fn is_inside_revision_skip_context(node: Node<'_, '_>, target_node: Node<'_, '_>) -> bool {
    node.ancestors().any(|anc| {
        anc == target_node
            || is_w(&anc, "del")
            || is_w(&anc, "ins")
            || is_w(&anc, "rPrChange")
            || is_w(&anc, "pPrChange")
    })
}

fn extract_paragraph_context(target_node: Node<'_, '_>) -> (Option<String>, Option<String>) {
    let Some(para) = target_node.ancestors().find(|n| is_w(n, "p")) else {
        return (None, None);
    };
    let target_range = target_node.range();
    let mut before = String::new();
    let mut after = String::new();

    for t_node in para.descendants().filter(|n| is_w(n, "t")) {
        if is_inside_revision_skip_context(t_node, target_node) {
            continue;
        }
        let Some(text) = t_node.text() else {
            continue;
        };
        let r = t_node.range();
        if r.end <= target_range.start {
            before.push_str(text);
        } else if r.start >= target_range.end {
            after.push_str(text);
        }
    }

    let ctx_before = (!before.is_empty()).then(|| tail_chars(&before, CONTEXT_WINDOW_CHARS));
    let ctx_after = (!after.is_empty()).then(|| head_chars(&after, CONTEXT_WINDOW_CHARS));
    (ctx_before, ctx_after)
}

fn collect_descendant_text(node: Node<'_, '_>, tag: &str) -> String {
    let mut out = String::new();
    for n in node.descendants().filter(|n| is_w(n, tag)) {
        if let Some(t) = n.text() {
            out.push_str(t);
        }
    }
    out
}

fn collect_paragraph_plain_text(p_node: Node<'_, '_>) -> String {
    let mut out = String::new();
    for t_node in p_node.descendants().filter(|n| is_w(n, "t")) {
        let in_skip = t_node
            .ancestors()
            .any(|anc| is_w(&anc, "del") || is_w(&anc, "rPrChange") || is_w(&anc, "pPrChange"));
        if !in_skip && let Some(t) = t_node.text() {
            out.push_str(t);
        }
    }
    out
}

fn extract_document_redlines(xml: &str, events: &mut Vec<RedlineEvent>) -> OoxmlResult<()> {
    let parsed = XmlDoc::parse(xml).map_err(|e| OoxmlError::XmlParse(e.to_string()))?;
    for node in parsed.descendants().filter(Node::is_element) {
        if is_w(&node, "ins") {
            let text = collect_descendant_text(node, "t");
            let (context_before, context_after) = extract_paragraph_context(node);
            events.push(RedlineEvent {
                kind: RedlineKind::Insertion,
                id: w_attr(node, "id").unwrap_or_default().to_string(),
                author: w_attr(node, "author").unwrap_or("unknown").to_string(),
                date: w_attr(node, "date").unwrap_or_default().to_string(),
                text,
                para_id: None,
                parent_id: None,
                resolved: None,
                context_before,
                context_after,
            });
        } else if is_w(&node, "del") {
            let text = collect_descendant_text(node, "delText");
            let (context_before, context_after) = extract_paragraph_context(node);
            events.push(RedlineEvent {
                kind: RedlineKind::Deletion,
                id: w_attr(node, "id").unwrap_or_default().to_string(),
                author: w_attr(node, "author").unwrap_or("unknown").to_string(),
                date: w_attr(node, "date").unwrap_or_default().to_string(),
                text,
                para_id: None,
                parent_id: None,
                resolved: None,
                context_before,
                context_after,
            });
        } else if is_w(&node, "rPrChange") {
            let parent_run = node.ancestors().find(|n| is_w(n, "r"));
            let text = parent_run.map_or_else(String::new, |r| {
                let t = collect_descendant_text(r, "t");
                if t.is_empty() {
                    collect_descendant_text(r, "delText")
                } else {
                    t
                }
            });
            let (context_before, context_after) =
                parent_run.map_or((None, None), extract_paragraph_context);
            events.push(RedlineEvent {
                kind: RedlineKind::RunFormatChange,
                id: w_attr(node, "id").unwrap_or_default().to_string(),
                author: w_attr(node, "author").unwrap_or("unknown").to_string(),
                date: w_attr(node, "date").unwrap_or_default().to_string(),
                text,
                para_id: None,
                parent_id: None,
                resolved: None,
                context_before,
                context_after,
            });
        } else if is_w(&node, "pPrChange") {
            let text = node
                .ancestors()
                .find(|n| is_w(n, "p"))
                .map_or_else(String::new, collect_paragraph_plain_text);
            events.push(RedlineEvent {
                kind: RedlineKind::ParagraphFormatChange,
                id: w_attr(node, "id").unwrap_or_default().to_string(),
                author: w_attr(node, "author").unwrap_or("unknown").to_string(),
                date: w_attr(node, "date").unwrap_or_default().to_string(),
                text,
                para_id: None,
                parent_id: None,
                resolved: None,
                context_before: None,
                context_after: None,
            });
        }
    }
    Ok(())
}

type CommentExEntry = (Option<String>, bool);

fn parse_comments_extended(xml: &str) -> OoxmlResult<BTreeMap<String, CommentExEntry>> {
    let parsed = XmlDoc::parse(xml).map_err(|e| OoxmlError::XmlParse(e.to_string()))?;
    let mut map = BTreeMap::new();
    for node in parsed.descendants().filter(Node::is_element) {
        if node.tag_name().name() == "commentEx"
            && let Some(para_id) = attr_any_ns(node, W15_NS, "paraId")
        {
            let parent_id = attr_any_ns(node, W15_NS, "paraIdParent")
                .filter(|s| !s.is_empty())
                .map(ToString::to_string);
            let done = matches!(attr_any_ns(node, W15_NS, "done"), Some("1" | "true"));
            map.insert(para_id.to_string(), (parent_id, done));
        }
    }
    Ok(map)
}

/// Extract all Track Changes (`<w:ins>`, `<w:del>`, `<w:rPrChange>`, `<w:pPrChange>`) from
/// `word/document.xml` (plus headers/footers/notes if present) and threaded comments from
/// `word/comments.xml` enriched with `word/commentsExtended.xml` for reconciliation back into
/// `R` / `Quarto` / `Git` workflows.
pub fn extract_redlines(pkg: &OpcPackage) -> OoxmlResult<Vec<RedlineEvent>> {
    let mut events = Vec::new();

    if let Some(doc_xml) = pkg.get_utf8("word/document.xml") {
        extract_document_redlines(&doc_xml, &mut events)?;
    }

    for part_name in pkg.parts.keys() {
        if is_extra_story_xml_part(part_name)
            && let Some(xml) = pkg.get_utf8(part_name)
        {
            extract_document_redlines(&xml, &mut events)?;
        }
    }

    let comments_ex = if let Some(ext_xml) = pkg.get_utf8("word/commentsExtended.xml") {
        parse_comments_extended(&ext_xml)?
    } else {
        BTreeMap::new()
    };

    if let Some(comments_xml) = pkg.get_utf8("word/comments.xml") {
        let parsed =
            XmlDoc::parse(&comments_xml).map_err(|e| OoxmlError::XmlParse(e.to_string()))?;
        for node in parsed.descendants().filter(|n| is_w(n, "comment")) {
            let text = collect_descendant_text(node, "t");
            let para_ids: Vec<String> = node
                .descendants()
                .filter(|n| is_w(n, "p"))
                .filter_map(|p| attr_any_ns(p, W14_NS, "paraId").map(ToString::to_string))
                .collect();

            let matched_para_id = para_ids
                .iter()
                .find(|pid| comments_ex.contains_key(pid.as_str()))
                .cloned()
                .or_else(|| para_ids.into_iter().next());

            let (parent_id, resolved) = matched_para_id
                .as_ref()
                .and_then(|pid| comments_ex.get(pid))
                .map_or((None, None), |(p, done)| (p.clone(), Some(*done)));

            events.push(RedlineEvent {
                kind: RedlineKind::Comment,
                id: w_attr(node, "id").unwrap_or_default().to_string(),
                author: w_attr(node, "author").unwrap_or("unknown").to_string(),
                date: w_attr(node, "date").unwrap_or_default().to_string(),
                text,
                para_id: matched_para_id,
                parent_id,
                resolved,
                context_before: None,
                context_after: None,
            });
        }
    }

    Ok(events)
}

fn find_unique_match(lines: &[Option<String>], pattern: &str) -> Option<(usize, usize)> {
    if pattern.is_empty() {
        return None;
    }
    let mut found: Option<(usize, usize)> = None;
    for (idx, line_opt) in lines.iter().enumerate() {
        let Some(line) = line_opt else {
            continue;
        };
        let mut search_from = 0;
        while let Some(pos) = line[search_from..].find(pattern) {
            let abs_pos = search_from + pos;
            if found.is_some() {
                return None;
            }
            found = Some((idx, abs_pos));
            search_from = abs_pos + pattern.len();
        }
    }
    found
}

fn apply_deletion_to_lines(lines: &mut [Option<String>], event: &RedlineEvent) -> bool {
    if event.text.is_empty() {
        return false;
    }
    let before = event
        .context_before
        .as_deref()
        .unwrap_or_default()
        .rsplit('\n')
        .next()
        .unwrap_or_default();
    let after = event
        .context_after
        .as_deref()
        .unwrap_or_default()
        .split('\n')
        .next()
        .unwrap_or_default();

    let pattern = format!("{before}{}{after}", event.text);
    if let Some((line_idx, pos)) = find_unique_match(lines, &pattern)
        && let Some(line) = lines[line_idx].as_mut()
    {
        if before.is_empty() && after.is_empty() && line == &event.text {
            lines[line_idx] = None;
            return true;
        }
        let replacement = format!("{before}{after}");
        line.replace_range(pos..pos + pattern.len(), &replacement);
        return true;
    }

    if (!before.is_empty() || !after.is_empty())
        && event.text.trim().len() >= 3
        && let Some((line_idx, pos)) = find_unique_match(lines, &event.text)
        && let Some(line) = lines[line_idx].as_mut()
    {
        if line == &event.text {
            lines[line_idx] = None;
        } else {
            line.replace_range(pos..pos + event.text.len(), "");
        }
        return true;
    }

    false
}

fn apply_insertion_to_lines(lines: &mut [Option<String>], event: &RedlineEvent) -> bool {
    let before = event
        .context_before
        .as_deref()
        .unwrap_or_default()
        .rsplit('\n')
        .next()
        .unwrap_or_default();
    let after = event
        .context_after
        .as_deref()
        .unwrap_or_default()
        .split('\n')
        .next()
        .unwrap_or_default();

    if before.is_empty() && after.is_empty() {
        return false;
    }

    let anchor = format!("{before}{after}");
    if let Some((line_idx, pos)) = find_unique_match(lines, &anchor)
        && let Some(line) = lines[line_idx].as_mut()
    {
        let replacement = format!("{before}{}{after}", event.text);
        line.replace_range(pos..pos + anchor.len(), &replacement);
        return true;
    }

    if before.ends_with(' ') && after.starts_with(' ') {
        let trimmed_after = after.trim_start();
        let compact_anchor = format!("{before}{trimmed_after}");
        if let Some((line_idx, pos)) = find_unique_match(lines, &compact_anchor)
            && let Some(line) = lines[line_idx].as_mut()
        {
            let replacement = format!("{before}{}{trimmed_after}", event.text);
            line.replace_range(pos..pos + compact_anchor.len(), &replacement);
            return true;
        }
    }

    false
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum DiffOp {
    Equal(usize, usize),
    Delete(usize),
    Insert(usize),
}

fn compute_line_ops(orig: &[String], updated: &[String]) -> Vec<DiffOp> {
    let m = orig.len();
    let n = updated.len();
    let mut prefix = 0;
    while prefix < m && prefix < n && orig[prefix] == updated[prefix] {
        prefix += 1;
    }
    let mut suffix = 0;
    while suffix < (m - prefix)
        && suffix < (n - prefix)
        && orig[m - 1 - suffix] == updated[n - 1 - suffix]
    {
        suffix += 1;
    }

    let mut ops = Vec::with_capacity(m + n);
    for i in 0..prefix {
        ops.push(DiffOp::Equal(i, i));
    }

    let mid_orig = &orig[prefix..m - suffix];
    let mid_new = &updated[prefix..n - suffix];
    let mo = mid_orig.len();
    let mn = mid_new.len();

    let mut dp = vec![vec![0usize; mn + 1]; mo + 1];
    for i in (0..mo).rev() {
        for j in (0..mn).rev() {
            if mid_orig[i] == mid_new[j] {
                dp[i][j] = dp[i + 1][j + 1] + 1;
            } else {
                dp[i][j] = dp[i + 1][j].max(dp[i][j + 1]);
            }
        }
    }

    let mut i = 0;
    let mut j = 0;
    while i < mo || j < mn {
        if i < mo && j < mn && mid_orig[i] == mid_new[j] {
            ops.push(DiffOp::Equal(prefix + i, prefix + j));
            i += 1;
            j += 1;
        } else if i < mo && (j == mn || dp[i + 1][j] >= dp[i][j + 1]) {
            ops.push(DiffOp::Delete(prefix + i));
            i += 1;
        } else {
            ops.push(DiffOp::Insert(prefix + j));
            j += 1;
        }
    }

    for k in 0..suffix {
        ops.push(DiffOp::Equal(m - suffix + k, n - suffix + k));
    }
    ops
}

fn format_unified_diff(source_path: &str, orig: &[String], updated: &[String]) -> String {
    const CONTEXT: usize = 3;

    if orig == updated {
        return String::new();
    }

    let ops = compute_line_ops(orig, updated);
    let change_indices: Vec<usize> = ops
        .iter()
        .enumerate()
        .filter_map(|(idx, op)| (!matches!(op, DiffOp::Equal(_, _))).then_some(idx))
        .collect();

    if change_indices.is_empty() {
        return String::new();
    }

    let mut groups: Vec<(usize, usize)> = Vec::new();
    for idx in change_indices {
        if let Some((_, last_end)) = groups.last_mut()
            && idx <= *last_end + CONTEXT * 2 + 1
        {
            *last_end = idx;
        } else {
            groups.push((idx, idx));
        }
    }

    let mut diff = String::new();
    let _ = writeln!(diff, "--- a/{source_path}");
    let _ = writeln!(diff, "+++ b/{source_path}");

    for (group_start, group_end) in groups {
        let hunk_start = group_start.saturating_sub(CONTEXT);
        let hunk_end = (group_end + CONTEXT).min(ops.len() - 1);

        let old_before = ops[..hunk_start]
            .iter()
            .filter(|op| matches!(op, DiffOp::Equal(_, _) | DiffOp::Delete(_)))
            .count();
        let new_before = ops[..hunk_start]
            .iter()
            .filter(|op| matches!(op, DiffOp::Equal(_, _) | DiffOp::Insert(_)))
            .count();

        let old_count = ops[hunk_start..=hunk_end]
            .iter()
            .filter(|op| matches!(op, DiffOp::Equal(_, _) | DiffOp::Delete(_)))
            .count();
        let new_count = ops[hunk_start..=hunk_end]
            .iter()
            .filter(|op| matches!(op, DiffOp::Equal(_, _) | DiffOp::Insert(_)))
            .count();

        let old_start = if old_count == 0 {
            old_before
        } else {
            old_before + 1
        };
        let new_start = if new_count == 0 {
            new_before
        } else {
            new_before + 1
        };

        let _ = writeln!(
            diff,
            "@@ -{old_start},{old_count} +{new_start},{new_count} @@"
        );

        for op in &ops[hunk_start..=hunk_end] {
            match *op {
                DiffOp::Equal(oi, _) => {
                    let _ = writeln!(diff, " {}", orig[oi]);
                }
                DiffOp::Delete(oi) => {
                    let _ = writeln!(diff, "-{}", orig[oi]);
                }
                DiffOp::Insert(ni) => {
                    let _ = writeln!(diff, "+{}", updated[ni]);
                }
            }
        }
    }

    diff
}

fn format_unresolved_note(event: &RedlineEvent) -> String {
    let kind_label = match event.kind {
        RedlineKind::Insertion => "insertion",
        RedlineKind::Deletion => "deletion",
        RedlineKind::Comment => "comment",
        RedlineKind::RunFormatChange => "run_format_change",
        RedlineKind::ParagraphFormatChange => "paragraph_format_change",
    };
    let mut note = format!(
        "[{kind_label}] id={} author={} date={}",
        event.id, event.author, event.date
    );
    if let Some(parent) = &event.parent_id {
        let _ = write!(note, " parent_id={parent}");
    }
    if let Some(resolved) = event.resolved {
        let _ = write!(note, " resolved={resolved}");
    }
    if !event.text.is_empty() {
        let _ = write!(note, ": {}", event.text);
    }
    note
}

/// Generate a unified diff patch targeting `.qmd`/`.Rmd` source files from reviewer
/// `Insertion` / `Deletion` events whose text or `context_before`/`context_after` uniquely
/// locates a line in `source_text`. Comments, formatting changes, and unmatched revisions
/// are routed into `unresolved_notes`.
#[must_use]
pub fn generate_redline_patch(
    source_path: &str,
    source_text: &str,
    events: &[RedlineEvent],
) -> RedlinePatch {
    let orig_lines: Vec<String> = source_text.lines().map(ToString::to_string).collect();
    let mut working_lines: Vec<Option<String>> = orig_lines.iter().cloned().map(Some).collect();
    let mut applied = vec![false; events.len()];
    let mut hunks_applied = 0usize;

    // Pass 1: apply Deletions before Insertions so paired delete+insert edits resolve cleanly.
    for (idx, event) in events.iter().enumerate() {
        if event.kind == RedlineKind::Deletion && apply_deletion_to_lines(&mut working_lines, event)
        {
            applied[idx] = true;
            hunks_applied += 1;
        }
    }

    // Pass 2: apply Insertions.
    for (idx, event) in events.iter().enumerate() {
        if event.kind == RedlineKind::Insertion
            && apply_insertion_to_lines(&mut working_lines, event)
        {
            applied[idx] = true;
            hunks_applied += 1;
        }
    }

    // Pass 3: collect Comments, format changes, and unmatched revisions in original order.
    let mut unresolved_notes = Vec::new();
    for (idx, event) in events.iter().enumerate() {
        if !applied[idx] {
            unresolved_notes.push(format_unresolved_note(event));
        }
    }

    let mut new_lines = Vec::new();
    for line in working_lines.into_iter().flatten() {
        if line.contains('\n') {
            for sub in line.split('\n') {
                new_lines.push(sub.to_string());
            }
        } else {
            new_lines.push(line);
        }
    }

    let unified_diff = if hunks_applied > 0 {
        format_unified_diff(source_path, &orig_lines, &new_lines)
    } else {
        String::new()
    };

    RedlinePatch {
        source_path: source_path.to_string(),
        unified_diff,
        hunks_applied,
        unresolved_notes,
    }
}

fn is_semantic_part(path: &str) -> bool {
    if matches!(
        path,
        "word/document.xml"
            | "word/styles.xml"
            | "word/numbering.xml"
            | "word/fontTable.xml"
            | "word/footnotes.xml"
            | "word/endnotes.xml"
            | BINDINGS_MANIFEST_PART
            | SOURCEMAP_PART
    ) {
        return true;
    }

    if path.starts_with("word/media/") {
        return true;
    }

    if let Some(name) = path.strip_prefix("word/")
        && !name.contains('/')
        && std::path::Path::new(name)
            .extension()
            .is_some_and(|ext| ext.eq_ignore_ascii_case("xml"))
        && (name.starts_with("header")
            || name.starts_with("footer")
            || name.starts_with("comments"))
    {
        return true;
    }

    false
}

fn collect_semantic_digests(pkg: &OpcPackage) -> BTreeMap<String, String> {
    let mut digests = BTreeMap::new();
    for (path, bytes) in &pkg.parts {
        if is_semantic_part(path) {
            digests.insert(path.clone(), sha256_hex(bytes));
        }
    }
    digests
}

/// Embed a tamper-evident `SHA-256` provenance seal into `customXml/rword-provenance.xml`.
pub fn seal_package(
    pkg: &mut OpcPackage,
    r_version: &str,
    source_note: &str,
) -> OoxmlResult<ProvenanceSeal> {
    seal_package_with_env(pkg, r_version, source_note, None, None)
}

/// Embed a hardened `schemaVersion="2"` `SHA-256` `GxP` provenance seal covering all semantic
/// `OOXML` parts plus optional `renv.lock` and `sessionInfo()` digests.
pub fn seal_package_with_env(
    pkg: &mut OpcPackage,
    r_version: &str,
    source_note: &str,
    renv_lock_sha256: Option<String>,
    session_info_sha256: Option<String>,
) -> OoxmlResult<ProvenanceSeal> {
    let doc_hash = pkg
        .sha256_part("word/document.xml")
        .ok_or_else(|| OoxmlError::MissingPart("word/document.xml".to_string()))?;
    let bindings_hash = pkg.sha256_part(BINDINGS_MANIFEST_PART);
    let part_digests = collect_semantic_digests(pkg);

    let seal = ProvenanceSeal {
        schema_version: 2,
        sealed_at_utc: Utc::now().to_rfc3339(),
        document_xml_sha256: doc_hash,
        bindings_xml_sha256: bindings_hash,
        part_digests,
        r_version: r_version.to_string(),
        source_note: source_note.to_string(),
        renv_lock_sha256,
        session_info_sha256,
    };
    let json =
        serde_json::to_string_pretty(&seal).map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    let escaped_json = escape_cdata(&json);
    pkg.set_utf8(
        PROVENANCE_PART,
        format!(
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\
             <rwordProvenance schemaVersion=\"2\" xmlns=\"urn:rword:provenance:v2\">\
             <![CDATA[{escaped_json}]]>\
             </rwordProvenance>"
        ),
    );
    Ok(seal)
}

/// Verify an existing `customXml/rword-provenance.xml` seal against current `OPC` part hashes.
pub fn verify_package_seal(pkg: &OpcPackage) -> OoxmlResult<(bool, ProvenanceSeal)> {
    let raw = pkg
        .get_utf8(PROVENANCE_PART)
        .ok_or_else(|| OoxmlError::MissingPart(PROVENANCE_PART.to_string()))?;
    let parsed = XmlDoc::parse(&raw).map_err(|e| OoxmlError::XmlParse(e.to_string()))?;
    let json_text = collect_element_text(parsed.root_element());
    let seal: ProvenanceSeal =
        serde_json::from_str(&json_text).map_err(|e| OoxmlError::XmlParse(e.to_string()))?;

    let current_doc = pkg
        .sha256_part("word/document.xml")
        .ok_or_else(|| OoxmlError::MissingPart("word/document.xml".to_string()))?;
    let current_bindings = pkg.sha256_part(BINDINGS_MANIFEST_PART);

    let mut intact =
        current_doc == seal.document_xml_sha256 && current_bindings == seal.bindings_xml_sha256;

    if intact && seal.schema_version >= 2 && !seal.part_digests.is_empty() {
        let current_parts = collect_semantic_digests(pkg);
        intact = current_parts == seal.part_digests;
    }

    Ok((intact, seal))
}

fn is_extra_story_xml_part(path: &str) -> bool {
    if matches!(path, "word/footnotes.xml" | "word/endnotes.xml") {
        return true;
    }
    if let Some(name) = path.strip_prefix("word/")
        && !name.contains('/')
        && std::path::Path::new(name)
            .extension()
            .is_some_and(|ext| ext.eq_ignore_ascii_case("xml"))
        && (name.starts_with("header") || name.starts_with("footer"))
    {
        return true;
    }
    false
}

fn is_hidden_run(r_node: Node<'_, '_>) -> bool {
    r_node.children().filter(|c| is_w(c, "rPr")).any(|rpr| {
        rpr.children()
            .filter(|v| is_w(v, "vanish"))
            .any(|v| !matches!(w_attr(v, "val"), Some("0" | "false")))
    })
}

fn escape_xml_text(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    for ch in input.chars() {
        match ch {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            _ => out.push(ch),
        }
    }
    out
}

fn builtin_pii_regexes() -> &'static [Regex] {
    static BUILTINS: std::sync::OnceLock<Vec<Regex>> = std::sync::OnceLock::new();
    BUILTINS.get_or_init(|| {
        [
            r"\b[STFGMstfgm]\d{7}[A-Za-z]\b",
            r"\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b",
            r"\b\d{3}-\d{2}-\d{4}\b",
            r"(?:(?:\b|\+65[\s-]?)[689]\d{3}[\s-]?\d{4}\b|\+\d{1,3}[\s-]?\(?\d{2,4}\)?[\s-]?\d{3,4}[\s-]?\d{3,4}\b)",
        ]
        .iter()
        .map(|pat| Regex::new(pat).expect("valid built-in PII regex"))
        .collect()
    })
}

fn redact_text_with_regexes(
    text: &str,
    regexes: &[&Regex],
    replacement: &str,
) -> Option<(String, usize)> {
    let mut spans: Vec<(usize, usize)> = Vec::new();
    for re in regexes {
        for m in re.find_iter(text) {
            if m.start() < m.end() {
                spans.push((m.start(), m.end()));
            }
        }
    }
    if spans.is_empty() {
        return None;
    }

    spans.sort_by(|a, b| a.0.cmp(&b.0).then_with(|| b.1.cmp(&a.1)));
    let mut merged: Vec<(usize, usize)> = Vec::with_capacity(spans.len());
    for (start, end) in spans {
        if let Some(last) = merged.last_mut()
            && start < last.1
        {
            if end > last.1 {
                last.1 = end;
            }
        } else {
            merged.push((start, end));
        }
    }

    let mut out = String::with_capacity(text.len());
    let mut cursor = 0usize;
    let count = merged.len();
    for (start, end) in merged {
        out.push_str(&text[cursor..start]);
        out.push_str(replacement);
        cursor = end;
    }
    out.push_str(&text[cursor..]);
    Some((out, count))
}

fn redact_xml_text_nodes(
    xml: &str,
    regexes: &[&Regex],
    replacement: &str,
    report: &mut SanitizeReport,
) -> OoxmlResult<String> {
    if regexes.is_empty() {
        return Ok(xml.to_string());
    }
    let parsed = XmlDoc::parse(xml).map_err(|e| OoxmlError::XmlParse(e.to_string()))?;
    let mut edits: Vec<(std::ops::Range<usize>, String)> = Vec::new();

    for node in parsed.descendants().filter(|n| is_w(n, "t")) {
        if node.ancestors().any(|a| is_w(&a, "sdtPr")) {
            continue;
        }
        let raw = &xml[node.range()];
        let (Some(open_end), Some(close_start)) = (raw.find('>'), raw.rfind("</")) else {
            continue;
        };
        if open_end + 1 > close_start {
            continue;
        }
        let decoded = collect_element_text(node);
        if let Some((redacted, count)) = redact_text_with_regexes(&decoded, regexes, replacement) {
            let start = node.range().start + open_end + 1;
            let end = node.range().start + close_start;
            edits.push((start..end, escape_xml_text(&redacted)));
            report.text_redactions += count;
        }
    }

    if edits.is_empty() {
        return Ok(xml.to_string());
    }
    let (cleaned, _) = apply_non_overlapping_edits(xml.to_string(), edits);
    Ok(cleaned)
}

fn sanitize_xml_part(
    xml: &str,
    opts: SanitizeOptions,
    regexes: &[&Regex],
    replacement: &str,
    report: &mut SanitizeReport,
) -> OoxmlResult<String> {
    // Pass 1: strip deletions, format changes, hidden runs, and comment markers.
    let parsed = XmlDoc::parse(xml).map_err(|e| OoxmlError::XmlParse(e.to_string()))?;
    let mut edits: Vec<(std::ops::Range<usize>, String)> = Vec::new();

    for node in parsed.descendants().filter(Node::is_element) {
        if opts.strip_deletions && is_w(&node, "del") {
            edits.push((node.range(), String::new()));
            report.deletions_removed += 1;
        } else if opts.strip_format_changes
            && (is_w(&node, "rPrChange") || is_w(&node, "pPrChange"))
        {
            edits.push((node.range(), String::new()));
            report.format_changes_stripped += 1;
        } else if opts.strip_hidden_text
            && ((is_w(&node, "r") && is_hidden_run(node))
                || (is_w(&node, "vanish")
                    && !matches!(w_attr(node, "val"), Some("0" | "false"))
                    && node.parent().is_some_and(|p| {
                        is_w(&p, "rPr") && p.parent().is_some_and(|pp| is_w(&pp, "pPr"))
                    })))
        {
            edits.push((node.range(), String::new()));
            report.hidden_runs_removed += 1;
        } else if opts.strip_comments
            && (is_w(&node, "commentRangeStart")
                || is_w(&node, "commentRangeEnd")
                || is_w(&node, "commentReference"))
        {
            edits.push((node.range(), String::new()));
        }
    }

    let (mut cleaned, _) = apply_non_overlapping_edits(xml.to_string(), edits);

    // Pass 2: unwrap <w:ins> elements iteratively (handles nested <w:ins>).
    if opts.accept_insertions {
        loop {
            let parsed_ins =
                XmlDoc::parse(&cleaned).map_err(|e| OoxmlError::XmlParse(e.to_string()))?;
            let mut ins_edits: Vec<(std::ops::Range<usize>, String)> = Vec::new();
            for node in parsed_ins.descendants().filter(|n| is_w(n, "ins")) {
                let full = &cleaned[node.range()];
                if full.ends_with("/>") {
                    ins_edits.push((node.range(), String::new()));
                    report.insertions_accepted += 1;
                } else if let (Some(open_end), Some(close_start)) =
                    (full.find('>'), full.rfind("</"))
                {
                    let inner = full[open_end + 1..close_start].to_string();
                    ins_edits.push((node.range(), inner));
                    report.insertions_accepted += 1;
                }
            }
            if ins_edits.is_empty() {
                break;
            }
            let (next_cleaned, _) = apply_non_overlapping_edits(cleaned, ins_edits);
            cleaned = next_cleaned;
        }
    }

    // Pass 3: redact visible body-text PII inside <w:t> nodes when requested.
    if !regexes.is_empty() {
        cleaned = redact_xml_text_nodes(&cleaned, regexes, replacement, report)?;
    }

    Ok(cleaned)
}

fn strip_relationships_matching(
    rels_xml: &str,
    predicate: impl Fn(Option<&str>, Option<&str>) -> bool,
) -> OoxmlResult<String> {
    let parsed = XmlDoc::parse(rels_xml).map_err(|e| OoxmlError::XmlParse(e.to_string()))?;
    let mut edits: Vec<(std::ops::Range<usize>, String)> = Vec::new();
    for node in parsed.descendants().filter(Node::is_element) {
        if node.tag_name().name() == "Relationship"
            && predicate(node.attribute("Type"), node.attribute("Target"))
        {
            edits.push((node.range(), String::new()));
        }
    }
    if edits.is_empty() {
        return Ok(rels_xml.to_string());
    }
    let (cleaned, _) = apply_non_overlapping_edits(rels_xml.to_string(), edits);
    Ok(cleaned)
}

/// Sanitize an `OOXML` package prior to external release using configurable `SanitizeOptions`,
/// optional custom `PII` regular expression, and custom replacement text:
/// - Strips `<w:del>...</w:del>` deleted draft text
/// - Accepts/unwraps `<w:ins ...>...</w:ins>` while preserving accepted content
/// - Strips `<w:rPrChange>` and `<w:pPrChange>` formatting revision histories
/// - Strips hidden `<w:r>` runs containing `<w:vanish/>` (unless `w:val="0"` or `"false"`)
/// - Optionally redacts body-text `PII` (`NRIC`/`FIN`, email, phone, `SSN`, custom regex) inside `<w:t>` runs
/// - Removes comment `XML` parts (`word/comments*.xml`) and comment `<Relationship>` entries
/// - Removes `docProps/core.xml` and `docProps/app.xml` author/company `PII`
pub fn sanitize_package_full(
    pkg: &mut OpcPackage,
    opts: SanitizeOptions,
    custom_pii_pattern: Option<&str>,
    replacement: &str,
) -> OoxmlResult<SanitizeReport> {
    let custom_regex = custom_pii_pattern
        .map(str::trim)
        .filter(|pat| !pat.is_empty())
        .map(|pat| {
            Regex::new(pat)
                .map_err(|e| OoxmlError::XmlParse(format!("Invalid PII regex '{pat}': {e}")))
        })
        .transpose()?;

    let mut active_regexes: Vec<&Regex> = Vec::new();
    if opts.redact_text_pii {
        active_regexes.extend(builtin_pii_regexes().iter());
    }
    if let Some(ref custom) = custom_regex {
        active_regexes.push(custom);
    }

    let doc_xml = pkg
        .get_utf8("word/document.xml")
        .ok_or_else(|| OoxmlError::MissingPart("word/document.xml".to_string()))?;

    let mut report = SanitizeReport::default();
    let cleaned_doc =
        sanitize_xml_part(&doc_xml, opts, &active_regexes, replacement, &mut report)?;
    pkg.set_utf8("word/document.xml", cleaned_doc);

    let extra_parts: Vec<String> = pkg
        .parts
        .keys()
        .filter(|p| is_extra_story_xml_part(p))
        .cloned()
        .collect();
    for part in extra_parts {
        if let Some(xml) = pkg.get_utf8(&part) {
            let cleaned =
                sanitize_xml_part(&xml, opts, &active_regexes, replacement, &mut report)?;
            pkg.set_utf8(part, cleaned);
        }
    }

    if opts.strip_comments {
        for comment_part in [
            "word/comments.xml",
            "word/commentsExtended.xml",
            "word/commentsIds.xml",
            "word/commentsExtensible.xml",
        ] {
            if pkg.parts.remove(comment_part).is_some() {
                report.parts_removed += 1;
            }
        }
        if let Some(rels_xml) = pkg.get_utf8("word/_rels/document.xml.rels") {
            let cleaned_rels = strip_relationships_matching(&rels_xml, |rel_type, target| {
                let type_is_comment =
                    rel_type.is_some_and(|t| t.to_ascii_lowercase().contains("comments"));
                let target_is_comment = target.is_some_and(|t| {
                    let lower = t.to_ascii_lowercase();
                    lower.ends_with("comments.xml")
                        || lower.ends_with("commentsextended.xml")
                        || lower.ends_with("commentsids.xml")
                        || lower.ends_with("commentsextensible.xml")
                });
                type_is_comment || target_is_comment
            })?;
            pkg.set_utf8("word/_rels/document.xml.rels", cleaned_rels);
        }
    }

    if opts.strip_core_props {
        for prop_part in ["docProps/core.xml", "docProps/app.xml"] {
            if pkg.parts.remove(prop_part).is_some() {
                report.parts_removed += 1;
            }
        }
        if let Some(root_rels) = pkg.get_utf8("_rels/.rels") {
            let cleaned_root_rels = strip_relationships_matching(&root_rels, |_, target| {
                target.is_some_and(|t| {
                    t.ends_with("docProps/core.xml") || t.ends_with("docProps/app.xml")
                })
            })?;
            pkg.set_utf8("_rels/.rels", cleaned_root_rels);
        }
    }

    report.total_removed = report.deletions_removed
        + report.insertions_accepted
        + report.format_changes_stripped
        + report.hidden_runs_removed
        + report.parts_removed
        + report.text_redactions;

    Ok(report)
}

/// Sanitize an `OOXML` package prior to external release using configurable `SanitizeOptions`.
pub fn sanitize_package_with_options(
    pkg: &mut OpcPackage,
    opts: SanitizeOptions,
) -> OoxmlResult<SanitizeReport> {
    sanitize_package_full(pkg, opts, None, "[REDACTED]")
}

/// Sanitize an `OOXML` package prior to external release with default options, returning total
/// removed/accepted items.
pub fn sanitize_package(pkg: &mut OpcPackage) -> OoxmlResult<usize> {
    sanitize_package_with_options(pkg, SanitizeOptions::default()).map(|r| r.total_removed)
}

fn collect_rfonts_from_doc(parsed: &XmlDoc<'_>, detected_fonts: &mut BTreeSet<String>) {
    for node in parsed.descendants().filter(|n| is_w(n, "rFonts")) {
        for attr in ["ascii", "hAnsi", "cs", "eastAsia"] {
            if let Some(font) = w_attr(node, attr)
                && !font.trim().is_empty()
            {
                detected_fonts.insert(font.to_string());
            }
        }
    }
}

fn split_field_tokens(instr: &str) -> Vec<String> {
    let mut tokens = Vec::new();
    let mut current = String::new();
    let mut in_quotes = false;

    for ch in instr.chars() {
        match ch {
            '"' => {
                in_quotes = !in_quotes;
            }
            c if c.is_whitespace() && !in_quotes => {
                if !current.is_empty() {
                    tokens.push(std::mem::take(&mut current));
                }
            }
            c => current.push(c),
        }
    }
    if !current.is_empty() {
        tokens.push(current);
    }
    tokens
}

fn parse_bookmark_field_target(instr: &str) -> Option<(&'static str, String)> {
    let tokens = split_field_tokens(instr);
    let first = tokens.first()?.to_ascii_uppercase();
    match first.as_str() {
        "REF" | "PAGEREF" => {
            let kind = if first == "REF" { "REF" } else { "PAGEREF" };
            let target = tokens.iter().skip(1).find(|t| !t.starts_with('\\'))?;
            Some((kind, target.clone()))
        }
        "HYPERLINK" => {
            for (idx, tok) in tokens.iter().enumerate().skip(1) {
                if tok.eq_ignore_ascii_case("\\l")
                    && let Some(target) = tokens.get(idx + 1)
                    && !target.starts_with('\\')
                {
                    return Some(("HYPERLINK \\l", target.clone()));
                }
            }
            None
        }
        _ => None,
    }
}

fn check_field_reference(
    instr: &str,
    bookmarks_lower: &BTreeSet<String>,
    broken_refs: &mut usize,
    issues: &mut Vec<PreflightIssue>,
) {
    if let Some((field_kind, target)) = parse_bookmark_field_target(instr)
        && !target.is_empty()
        && !bookmarks_lower.contains(&target.to_ascii_lowercase())
    {
        *broken_refs += 1;
        issues.push(PreflightIssue {
            severity: "warning".to_string(),
            category: "broken_reference".to_string(),
            message: format!(
                "Broken {field_kind} target '{target}': no matching <w:bookmarkStart> found."
            ),
            recommendation: format!(
                "Restore bookmark '{target}' or update/remove the {field_kind} field."
            ),
        });
    }
}

fn audit_references_and_drawings(
    parsed: &XmlDoc<'_>,
    bookmarks_lower: &BTreeSet<String>,
    broken_refs: &mut usize,
    missing_alt_text: &mut usize,
    issues: &mut Vec<PreflightIssue>,
) {
    // 1. Simple fields <w:fldSimple w:instr="..."/>
    for node in parsed.descendants().filter(|n| is_w(n, "fldSimple")) {
        if let Some(instr) = w_attr(node, "instr") {
            check_field_reference(instr, bookmarks_lower, broken_refs, issues);
        }
    }

    // 2. Complex fields <w:fldChar begin> ... <w:instrText> ... <w:fldChar separate|end>
    let mut field_stack: Vec<(String, bool)> = Vec::new();
    for node in parsed.descendants().filter(Node::is_element) {
        if is_w(&node, "fldChar") {
            match w_attr(node, "fldCharType") {
                Some("begin") => field_stack.push((String::new(), false)),
                Some("separate") => {
                    if let Some((buf, finalized)) = field_stack.last_mut()
                        && !*finalized
                    {
                        check_field_reference(buf, bookmarks_lower, broken_refs, issues);
                        *finalized = true;
                    }
                }
                Some("end") => {
                    if let Some((buf, finalized)) = field_stack.pop()
                        && !finalized
                    {
                        check_field_reference(&buf, bookmarks_lower, broken_refs, issues);
                    }
                }
                _ => {}
            }
        } else if is_w(&node, "instrText")
            && let Some((buf, finalized)) = field_stack.last_mut()
            && !*finalized
            && let Some(txt) = node.text()
        {
            buf.push_str(txt);
        } else if is_w(&node, "hyperlink")
            && let Some(anchor) = w_attr(node, "anchor")
            && !anchor.trim().is_empty()
            && !anchor.eq_ignore_ascii_case("_top")
            && !bookmarks_lower.contains(&anchor.to_ascii_lowercase())
        {
            *broken_refs += 1;
            issues.push(PreflightIssue {
                severity: "warning".to_string(),
                category: "broken_reference".to_string(),
                message: format!(
                    "Broken internal hyperlink anchor '{anchor}': no matching <w:bookmarkStart> found."
                ),
                recommendation: format!("Restore bookmark '{anchor}' or update the hyperlink."),
            });
        }
    }

    // 3. Accessibility alt text on <wp:docPr> inside <w:drawing>
    for drawing in parsed.descendants().filter(|n| is_w(n, "drawing")) {
        for doc_pr in drawing
            .descendants()
            .filter(|n| n.is_element() && n.tag_name().name() == "docPr")
        {
            let has_descr = doc_pr
                .attribute("descr")
                .is_some_and(|d| !d.trim().is_empty());
            if !has_descr {
                *missing_alt_text += 1;
                let name = doc_pr.attribute("name").unwrap_or("unnamed");
                issues.push(PreflightIssue {
                    severity: "warning".to_string(),
                    category: "accessibility_alt_text".to_string(),
                    message: format!(
                        "Drawing object '{name}' is missing accessibility alt text (wp:docPr descr)."
                    ),
                    recommendation:
                        "Provide non-empty alt_text / descr for Section 508 and WCAG accessibility."
                            .to_string(),
                });
            }
        }
    }
}

fn collect_preflight_fonts_and_bookmarks(
    pkg: &OpcPackage,
    doc_xml_opt: Option<&str>,
    extra_story_xmls: &[String],
) -> OoxmlResult<(BTreeSet<String>, BTreeSet<String>)> {
    let mut detected_fonts = BTreeSet::new();
    let mut bookmarks_lower = BTreeSet::new();

    if let Some(doc_xml) = doc_xml_opt {
        let parsed = XmlDoc::parse(doc_xml).map_err(|e| OoxmlError::XmlParse(e.to_string()))?;
        collect_rfonts_from_doc(&parsed, &mut detected_fonts);
        for bm in parsed.descendants().filter(|n| is_w(n, "bookmarkStart")) {
            if let Some(name) = w_attr(bm, "name")
                && !name.trim().is_empty()
            {
                bookmarks_lower.insert(name.to_ascii_lowercase());
            }
        }
    }

    for xml in extra_story_xmls {
        if let Ok(parsed) = XmlDoc::parse(xml) {
            collect_rfonts_from_doc(&parsed, &mut detected_fonts);
            for bm in parsed.descendants().filter(|n| is_w(n, "bookmarkStart")) {
                if let Some(name) = w_attr(bm, "name")
                    && !name.trim().is_empty()
                {
                    bookmarks_lower.insert(name.to_ascii_lowercase());
                }
            }
        }
    }

    if let Some(styles_xml) = pkg.get_utf8("word/styles.xml")
        && let Ok(parsed) = XmlDoc::parse(&styles_xml)
    {
        collect_rfonts_from_doc(&parsed, &mut detected_fonts);
    }

    if let Some(ft_xml) = pkg.get_utf8("word/fontTable.xml")
        && let Ok(parsed) = XmlDoc::parse(&ft_xml)
    {
        for node in parsed.descendants().filter(|n| is_w(n, "font")) {
            if let Some(name) = w_attr(node, "name")
                && !name.trim().is_empty()
            {
                detected_fonts.insert(name.to_string());
            }
        }
    }

    if let Some(theme_xml) = pkg.get_utf8("word/theme/theme1.xml")
        && let Ok(parsed) = XmlDoc::parse(&theme_xml)
    {
        for node in parsed.descendants().filter(Node::is_element) {
            if matches!(node.tag_name().name(), "latin" | "ea" | "cs" | "font")
                && let Some(tf) = node.attribute("typeface")
                && !tf.trim().is_empty()
            {
                detected_fonts.insert(tf.to_string());
            }
        }
    }

    Ok((detected_fonts, bookmarks_lower))
}

/// Run cross-platform font-metric determinism, cross-reference, accessibility alt-text,
/// and review-readiness preflight checks.
pub fn preflight_package(pkg: &OpcPackage) -> OoxmlResult<PreflightReport> {
    let mut issues = Vec::new();
    let doc_xml_opt = pkg.get_utf8("word/document.xml");
    let extra_story_xmls: Vec<String> = pkg
        .parts
        .keys()
        .filter(|p| is_extra_story_xml_part(p))
        .filter_map(|p| pkg.get_utf8(p))
        .collect();

    let (detected_fonts, bookmarks_lower) =
        collect_preflight_fonts_and_bookmarks(pkg, doc_xml_opt.as_deref(), &extra_story_xmls)?;

    let mut font_substitutions = 0usize;
    for (prop_font, open_sub) in FONT_SUBSTITUTIONS {
        if detected_fonts
            .iter()
            .any(|f| f.eq_ignore_ascii_case(prop_font))
        {
            font_substitutions += 1;
            issues.push(PreflightIssue {
                severity: "warning".to_string(),
                category: "font_determinism".to_string(),
                message: format!(
                    "Proprietary Windows font '{prop_font}' detected; Linux/macOS renders may reflow."
                ),
                recommendation: format!(
                    "Map or embed metric-compatible open font '{open_sub}'."
                ),
            });
        }
    }

    let mut broken_refs = 0usize;
    let mut missing_alt_text = 0usize;
    if let Some(ref doc_xml) = doc_xml_opt {
        let parsed = XmlDoc::parse(doc_xml).map_err(|e| OoxmlError::XmlParse(e.to_string()))?;
        audit_references_and_drawings(
            &parsed,
            &bookmarks_lower,
            &mut broken_refs,
            &mut missing_alt_text,
            &mut issues,
        );
    }
    for xml in &extra_story_xmls {
        if let Ok(parsed) = XmlDoc::parse(xml) {
            audit_references_and_drawings(
                &parsed,
                &bookmarks_lower,
                &mut broken_refs,
                &mut missing_alt_text,
                &mut issues,
            );
        }
    }

    let redlines = extract_redlines(pkg)?;
    let unresolved_redlines = redlines
        .iter()
        .filter(|e| {
            matches!(
                e.kind,
                RedlineKind::Insertion
                    | RedlineKind::Deletion
                    | RedlineKind::RunFormatChange
                    | RedlineKind::ParagraphFormatChange
            )
        })
        .count();
    let unresolved_comments = redlines
        .iter()
        .filter(|e| matches!(e.kind, RedlineKind::Comment) && e.resolved != Some(true))
        .count();

    if unresolved_redlines > 0 {
        issues.push(PreflightIssue {
            severity: "warning".to_string(),
            category: "track_changes".to_string(),
            message: format!("{unresolved_redlines} unaccepted Track Changes remain in document."),
            recommendation: "Review via rword_pull_redlines() or finalize via rword_sanitize()."
                .to_string(),
        });
    }
    if unresolved_comments > 0 {
        issues.push(PreflightIssue {
            severity: "info".to_string(),
            category: "comments".to_string(),
            message: format!(
                "{unresolved_comments} unresolved margin comments remain in word/comments.xml."
            ),
            recommendation: "Resolve or strip comments before external distribution.".to_string(),
        });
    }

    Ok(PreflightReport {
        ok: issues.is_empty(),
        font_substitutions,
        unresolved_redlines,
        unresolved_comments,
        broken_refs,
        missing_alt_text,
        issues,
    })
}

/// Compute lowercase hex `SHA-256` digest of any file on disk (used by `rword_install_gui()`).
pub fn file_sha256(path: impl AsRef<std::path::Path>) -> OoxmlResult<String> {
    let bytes = std::fs::read(path)?;
    Ok(sha256_hex(&bytes))
}

/// Embed bidirectional `R`-script source map JSON inside `customXml/rword-sourcemap.xml`.
pub fn write_sourcemap_json(pkg: &mut OpcPackage, sourcemap_json: &str) {
    let escaped = escape_cdata(sourcemap_json);
    pkg.set_utf8(
        SOURCEMAP_PART,
        format!(
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?><rwordSourceMap><![CDATA[{escaped}]]></rwordSourceMap>"
        ),
    );
    let _ = crate::opc::register_custom_xml_rel(pkg, "../customXml/rword-sourcemap.xml");
}

/// Read embedded bidirectional `R`-script source map JSON from `customXml/rword-sourcemap.xml`.
pub fn read_sourcemap_json(pkg: &OpcPackage) -> OoxmlResult<String> {
    let raw = pkg
        .get_utf8(SOURCEMAP_PART)
        .ok_or_else(|| OoxmlError::MissingPart(SOURCEMAP_PART.to_string()))?;
    let parsed = XmlDoc::parse(&raw).map_err(|e| OoxmlError::XmlParse(e.to_string()))?;
    Ok(collect_element_text(parsed.root_element()))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::reader::W_NS;
    use rword_core::Emu;

    fn make_minimal_pkg(doc_body_xml: &str) -> OpcPackage {
        let mut pkg = OpcPackage::new();
        pkg.set_utf8("[Content_Types].xml", crate::writer::CONTENT_TYPES_XML);
        pkg.set_utf8("_rels/.rels", crate::writer::ROOT_RELS_XML);
        pkg.set_utf8(
            "word/document.xml",
            format!(
                "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\
                 <w:document xmlns:w=\"{W_NS}\" \
                 xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\">\
                 <w:body>{doc_body_xml}</w:body></w:document>"
            ),
        );
        pkg
    }

    #[test]
    fn inline_sdt_refresh_preserves_rpr_and_never_nests_paragraph() {
        let body = r#"<w:p><w:r><w:t>The hazard ratio was </w:t></w:r><w:sdt><w:sdtPr><w:tag w:val="rword:binding:hr_inline"/></w:sdtPr><w:sdtContent><w:r><w:rPr><w:b/><w:color w:val="C00000"/></w:rPr><w:t>0.75</w:t></w:r></w:sdtContent></w:sdt><w:r><w:t> in the cohort.</w:t></w:r></w:p>"#;
        let mut pkg = make_minimal_pkg(body);

        let mut updates = BTreeMap::new();
        updates.insert("hr_inline".to_string(), "0.68".to_string());
        let count = refresh_text_bindings(&mut pkg, &updates).expect("inline refresh");
        assert_eq!(count, 1);

        let doc_xml = pkg.get_utf8("word/document.xml").expect("doc xml");
        assert!(doc_xml.contains("<w:b/>"));
        assert!(doc_xml.contains("C00000"));
        assert!(doc_xml.contains("0.68"));
        assert!(!doc_xml.contains("<w:sdtContent><w:p>"));

        let parsed = XmlDoc::parse(&doc_xml).expect("valid xml");
        let p_count = parsed.descendants().filter(|n| is_w(n, "p")).count();
        assert_eq!(p_count, 1);

        let bindings_xml = pkg.get_utf8(BINDINGS_MANIFEST_PART).expect("bindings xml");
        assert!(bindings_xml.contains("urn:rword:bindings:v1"));
        assert!(bindings_xml.contains("id=\"hr_inline\""));
    }

    #[test]
    fn refresh_image_bindings_handles_block_and_inline_sdts() {
        let body = r#"
            <w:sdt><w:sdtPr><w:tag w:val="rword:binding:km_block"/></w:sdtPr><w:sdtContent><w:p><w:r><w:t>placeholder</w:t></w:r></w:p></w:sdtContent></w:sdt>
            <w:p><w:r><w:t>Sparkline: </w:t></w:r><w:sdt><w:sdtPr><w:tag w:val="spark_inline"/></w:sdtPr><w:sdtContent><w:r><w:t>old</w:t></w:r></w:sdtContent></w:sdt></w:p>
        "#;
        let mut pkg = make_minimal_pkg(body);

        let mut updates = BTreeMap::new();
        updates.insert(
            "km_block".to_string(),
            BoundImage {
                binding_id: "km_block".to_string(),
                alias: "KM Plot".to_string(),
                format: MediaFormat::Png,
                bytes: vec![0x89, b'P', b'N', b'G', 0x0D, 0x0A, 0x1A, 0x0A],
                width: Emu::from_inches(5),
                height: Emu::from_inches(3),
                alt_text: "Kaplan-Meier survival curve".to_string(),
            },
        );
        updates.insert(
            "spark_inline".to_string(),
            BoundImage {
                binding_id: "spark_inline".to_string(),
                alias: "Sparkline".to_string(),
                format: MediaFormat::Svg,
                bytes: b"<svg xmlns=\"http://www.w3.org/2000/svg\"/>".to_vec(),
                width: Emu::from_inches(1),
                height: Emu::from_points(12),
                alt_text: "Inline trend".to_string(),
            },
        );

        let matched = refresh_image_bindings(&mut pkg, &updates).expect("image refresh");
        assert_eq!(matched, 2);

        let doc_xml = pkg.get_utf8("word/document.xml").expect("doc");
        assert!(doc_xml.contains("<w:drawing>"));
        assert!(doc_xml.contains("Kaplan-Meier survival curve"));
        assert!(doc_xml.contains("Inline trend"));
        // Inline SDT must not introduce a nested <w:p> inside its outer <w:p>.
        let parsed = XmlDoc::parse(&doc_xml).expect("valid xml");
        assert_eq!(parsed.descendants().filter(|n| is_w(n, "p")).count(), 2);

        let manifest = pkg.get_utf8(BINDINGS_MANIFEST_PART).expect("manifest");
        assert!(manifest.contains("mediaPart=\"word/media/"));
        assert!(manifest.contains("relId=\"rId"));
        assert!(manifest.contains("widthEmu=\"4572000\""));
    }

    #[test]
    fn extract_redlines_and_generate_patch_with_threaded_comments() {
        let body = r#"<w:p><w:pPr><w:pPrChange w:id="10" w:author="Editor" w:date="2026-11-29T01:00:00Z"><w:pPr/></w:pPrChange></w:pPr><w:r><w:t>The hazard ratio was </w:t></w:r><w:del w:id="1" w:author="Dr. Tan" w:date="2026-11-29T00:00:00Z"><w:r><w:delText>0.75</w:delText></w:r></w:del><w:ins w:id="2" w:author="Dr. Tan" w:date="2026-11-29T00:01:00Z"><w:r><w:t>0.68</w:t></w:r></w:ins><w:r><w:rPr><w:b/><w:rPrChange w:id="11" w:author="Editor" w:date="2026-11-29T01:02:00Z"><w:rPr/></w:rPrChange></w:rPr><w:t> in the cohort.</w:t></w:r></w:p>"#;
        let mut pkg = make_minimal_pkg(body);
        pkg.set_utf8(
            "word/comments.xml",
            format!(
                "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\
                 <w:comments xmlns:w=\"{W_NS}\" xmlns:w14=\"{W14_NS}\">\
                   <w:comment w:id=\"1\" w:author=\"Dr. Tan\" w:date=\"2026-11-29T00:05:00Z\">\
                     <w:p w14:paraId=\"AAA11111\"><w:r><w:t>Check CI bounds.</w:t></w:r></w:p>\
                   </w:comment>\
                   <w:comment w:id=\"2\" w:author=\"Stat\" w:date=\"2026-11-29T00:06:00Z\">\
                     <w:p w14:paraId=\"BBB22222\"><w:r><w:t>Verified.</w:t></w:r></w:p>\
                   </w:comment>\
                 </w:comments>"
            ),
        );
        pkg.set_utf8(
            "word/commentsExtended.xml",
            format!(
                "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\
                 <w15:commentsEx xmlns:w15=\"{W15_NS}\">\
                   <w15:commentEx w15:paraId=\"AAA11111\" w15:done=\"0\"/>\
                   <w15:commentEx w15:paraId=\"BBB22222\" w15:paraIdParent=\"AAA11111\" w15:done=\"1\"/>\
                 </w15:commentsEx>"
            ),
        );

        let events = extract_redlines(&pkg).expect("extract redlines");
        assert_eq!(events.len(), 6);
        assert_eq!(events[0].kind, RedlineKind::ParagraphFormatChange);
        assert_eq!(events[1].kind, RedlineKind::Deletion);
        assert_eq!(events[2].kind, RedlineKind::Insertion);
        assert_eq!(events[3].kind, RedlineKind::RunFormatChange);

        let c1 = &events[4];
        assert_eq!(c1.kind, RedlineKind::Comment);
        assert_eq!(c1.para_id.as_deref(), Some("AAA11111"));
        assert_eq!(c1.parent_id, None);
        assert_eq!(c1.resolved, Some(false));

        let c2 = &events[5];
        assert_eq!(c2.para_id.as_deref(), Some("BBB22222"));
        assert_eq!(c2.parent_id.as_deref(), Some("AAA11111"));
        assert_eq!(c2.resolved, Some(true));

        let qmd = "# Results\nThe hazard ratio was 0.75 in the cohort.\nEnd.\n";
        let patch = generate_redline_patch("report.qmd", qmd, &events);
        assert_eq!(patch.hunks_applied, 2);
        assert!(patch.unified_diff.contains("--- a/report.qmd"));
        assert!(patch.unified_diff.contains("+++ b/report.qmd"));
        assert!(
            patch
                .unified_diff
                .contains("-The hazard ratio was 0.75 in the cohort.")
        );
        assert!(
            patch
                .unified_diff
                .contains("+The hazard ratio was 0.68 in the cohort.")
        );
        assert_eq!(patch.unresolved_notes.len(), 4);
    }

    #[test]
    fn seal_detects_non_document_semantic_part_tampering_and_cdata_escape() {
        let mut pkg = make_minimal_pkg("<w:p><w:r><w:t>Protocol</w:t></w:r></w:p>");
        pkg.set_utf8("word/styles.xml", format!("<w:styles xmlns:w=\"{W_NS}\"/>"));
        write_sourcemap_json(&mut pkg, r#"{"note":"contains ]]> marker"}"#);
        let roundtrip_sm = read_sourcemap_json(&pkg).expect("read sourcemap");
        assert_eq!(roundtrip_sm, r#"{"note":"contains ]]> marker"}"#);

        let seal = seal_package_with_env(
            &mut pkg,
            "R 4.5.0",
            "note with ]]> sequence",
            Some("abc123".to_string()),
            Some("def456".to_string()),
        )
        .expect("seal");
        assert_eq!(seal.schema_version, 2);
        assert!(seal.part_digests.contains_key("word/styles.xml"));
        assert!(verify_package_seal(&pkg).expect("verify").0);

        // Tamper styles.xml without touching word/document.xml
        pkg.set_utf8(
            "word/styles.xml",
            format!("<w:styles xmlns:w=\"{W_NS}\"><w:docDefaults/></w:styles>"),
        );
        assert!(!verify_package_seal(&pkg).expect("tamper detected").0);
    }

    #[test]
    fn sanitize_with_options_strips_hidden_format_comments_and_rels() {
        let body = r#"<w:p><w:pPr><w:pPrChange w:id="1" w:author="A" w:date="2026-01-01"><w:pPr/></w:pPrChange></w:pPr><w:del w:id="2" w:author="A" w:date="2026-01-01"><w:r><w:delText>removed</w:delText></w:r></w:del><w:ins w:id="3" w:author="A" w:date="2026-01-01"><w:r><w:rPr><w:rPrChange w:id="4" w:author="A" w:date="2026-01-01"><w:rPr/></w:rPrChange></w:rPr><w:t>kept</w:t></w:r></w:ins><w:r><w:rPr><w:vanish/></w:rPr><w:t>secret_vanish</w:t></w:r><w:r><w:rPr><w:vanish w:val="0"/></w:rPr><w:t>visible</w:t></w:r></w:p>"#;
        let mut pkg = make_minimal_pkg(body);
        pkg.set_utf8(
            "word/comments.xml",
            format!("<w:comments xmlns:w=\"{W_NS}\"/>"),
        );
        pkg.set_utf8("word/commentsExtended.xml", "<w15:commentsEx/>");
        pkg.set_utf8("docProps/core.xml", "<cp:coreProperties/>");
        pkg.set_utf8("docProps/app.xml", "<Properties/>");
        pkg.set_utf8(
            "word/_rels/document.xml.rels",
            r#"<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/comments" Target="comments.xml"/></Relationships>"#,
        );

        let report =
            sanitize_package_with_options(&mut pkg, SanitizeOptions::default()).expect("sanitize");
        assert_eq!(report.deletions_removed, 1);
        assert_eq!(report.insertions_accepted, 1);
        assert_eq!(report.format_changes_stripped, 2);
        assert_eq!(report.hidden_runs_removed, 1);
        assert_eq!(report.parts_removed, 4);

        let doc = pkg.get_utf8("word/document.xml").expect("doc");
        assert!(!doc.contains("removed"));
        assert!(doc.contains("kept"));
        assert!(!doc.contains("secret_vanish"));
        assert!(doc.contains("visible"));
        assert!(!doc.contains("rPrChange"));
        assert!(!doc.contains("pPrChange"));

        assert!(!pkg.parts.contains_key("word/comments.xml"));
        assert!(!pkg.parts.contains_key("word/commentsExtended.xml"));
        assert!(!pkg.parts.contains_key("docProps/core.xml"));
        assert!(!pkg.parts.contains_key("docProps/app.xml"));
        let rels = pkg.get_utf8("word/_rels/document.xml.rels").expect("rels");
        assert!(rels.contains("styles.xml"));
        assert!(!rels.contains("comments.xml"));
    }

    #[test]
    fn preflight_detects_theme_fonts_broken_refs_and_missing_alt_text() {
        let body = r#"
            <w:p>
                <w:bookmarkStart w:id="0" w:name="bm_valid"/>
                <w:fldSimple w:instr=" REF bm_valid \h "/>
                <w:fldSimple w:instr=" REF bm_missing \h "/>
                <w:r><w:fldChar w:fldCharType="begin"/></w:r>
                <w:r><w:instrText> PAGEREF missing_page \h </w:instrText></w:r>
                <w:r><w:fldChar w:fldCharType="separate"/></w:r>
                <w:r><w:t>1</w:t></w:r>
                <w:r><w:fldChar w:fldCharType="end"/></w:r>
                <w:fldSimple w:instr=' HYPERLINK "https://example.org" '/>
                <w:fldSimple w:instr=' HYPERLINK \l "missing_anchor" '/>
                <w:r>
                    <w:drawing>
                        <wp:inline xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing">
                            <wp:docPr id="1" name="Plot1"/>
                        </wp:inline>
                    </w:drawing>
                </w:r>
            </w:p>
        "#;
        let mut pkg = make_minimal_pkg(body);
        pkg.set_utf8(
            "word/theme/theme1.xml",
            r#"<a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"><a:themeElements><a:fontScheme name="Office"><a:majorFont><a:latin typeface="Calibri"/></a:majorFont></a:fontScheme></a:themeElements></a:theme>"#,
        );

        let report = preflight_package(&pkg).expect("preflight");
        assert!(!report.ok);
        assert_eq!(report.font_substitutions, 1);
        assert_eq!(report.broken_refs, 3);
        assert_eq!(report.missing_alt_text, 1);
        assert!(
            report
                .issues
                .iter()
                .any(|i| i.category == "broken_reference")
        );
        assert!(
            report
                .issues
                .iter()
                .any(|i| i.category == "accessibility_alt_text")
        );
    }

    #[test]
    fn sanitize_redacts_body_text_pii_without_clobbering_stats() {
        let body = concat!(
            r"<w:p><w:r><w:t>Subject S1234567A and T9876543Z, email patient@hospital.sg, </w:t></w:r>",
            r"<w:r><w:t>tel +65 9123 4567, SSN 123-45-6789, ID PAT-998811.</w:t></w:r></w:p>",
            r"<w:p><w:r><w:t>HR = 0.68 (95% CI: 0.54-0.84, p = 0.0004) cutoff 2026-12-02.</w:t></w:r></w:p>"
        );
        let mut pkg = make_minimal_pkg(body);
        let opts = SanitizeOptions {
            redact_text_pii: true,
            ..SanitizeOptions::default()
        };
        let report =
            sanitize_package_full(&mut pkg, opts, Some(r"PAT-\d{6}"), "[REDACTED]").expect("redact");
        assert_eq!(report.text_redactions, 6);
        assert!(report.total_removed >= 6);

        let doc = pkg.get_utf8("word/document.xml").expect("doc");
        assert!(!doc.contains("S1234567A"));
        assert!(!doc.contains("T9876543Z"));
        assert!(!doc.contains("patient@hospital.sg"));
        assert!(!doc.contains("9123 4567"));
        assert!(!doc.contains("123-45-6789"));
        assert!(!doc.contains("PAT-998811"));
        assert!(doc.contains("[REDACTED]"));
        assert!(doc.contains("HR = 0.68 (95% CI: 0.54-0.84, p = 0.0004) cutoff 2026-12-02."));

        // Invalid custom regex must error cleanly
        let err = sanitize_package_full(&mut pkg, opts, Some("[unclosed"), "[REDACTED]")
            .expect_err("invalid regex should error");
        assert!(err.to_string().contains("Invalid PII regex"));
    }
}
