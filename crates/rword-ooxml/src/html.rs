//! Self-contained HTML5 document renderer and GUI snapshot builder for `OOXML` (`.docx`)
//! packages, supporting inline base64 `DrawingML` media, `<w:sdt>` live-binding badges,
//! Track Changes/comment summaries, `SHA-256` provenance verification, and preflight audits.

use std::collections::BTreeMap;
use std::fmt::Write as _;
use std::path::Path;

use roxmltree::{Document as XmlDoc, Node};
use rword_core::{
    Alignment, BindingKind, Block, Document, Emu, InlineContent, MediaFormat, Paragraph,
    PreflightReport, ProvenanceSeal, RedlineEvent, RedlineKind, Run, SdtBlock, Table, TableRow,
};
use serde::Serialize;

use crate::opc::OpcPackage;
use crate::surgical::{extract_redlines, preflight_package, verify_package_seal};
use crate::{OoxmlError, OoxmlResult, read_docx};

const DOCUMENT_RELS_PATH: &str = "word/_rels/document.xml.rels";
const BASE64_ALPHABET: &[u8; 64] =
    b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

#[derive(Debug, Clone, Serialize)]
struct BindingSummary {
    binding_id: String,
    alias: String,
    kind: BindingKind,
    text: String,
}

#[derive(Debug, Clone, Serialize)]
struct ParagraphSummary {
    block_index: usize,
    text: String,
    heading_level: Option<u8>,
    bold: bool,
    italic: bool,
}

#[derive(Debug, Clone)]
enum SealState {
    Unsealed,
    Verified { intact: bool, seal: ProvenanceSeal },
    Invalid(String),
}

#[derive(Debug, Serialize)]
struct GuiStats {
    paragraphs: usize,
    tables: usize,
    bindings: usize,
    media: usize,
}

#[derive(Debug, Serialize)]
struct RedlinesSummary<'a> {
    total: usize,
    insertions: usize,
    deletions: usize,
    comments: usize,
    format_changes: usize,
    events: &'a [RedlineEvent],
}

#[derive(Debug, Serialize)]
struct SealPayload<'a> {
    present: bool,
    intact: bool,
    seal: Option<&'a ProvenanceSeal>,
    #[serde(skip_serializing_if = "Option::is_none")]
    error: Option<&'a str>,
}

#[derive(Debug, Serialize)]
struct GuiSnapshot<'a> {
    html: &'a str,
    document_html: &'a str,
    stats: GuiStats,
    bindings: &'a [BindingSummary],
    paragraphs: &'a [ParagraphSummary],
    redlines: RedlinesSummary<'a>,
    preflight: &'a PreflightReport,
    seal: SealPayload<'a>,
}

/// Encode raw bytes using standard RFC-4648 Base64 with `=` padding.
#[must_use]
pub fn encode_base64(input: &[u8]) -> String {
    if input.is_empty() {
        return String::new();
    }
    let out_len = input.len().div_ceil(3) * 4;
    let mut out = String::with_capacity(out_len);
    for chunk in input.chunks(3) {
        let b0 = usize::from(chunk[0]);
        let b1 = chunk.get(1).copied().map(usize::from);
        let b2 = chunk.get(2).copied().map(usize::from);

        let i0 = b0 >> 2;
        let i1 = ((b0 & 0b0000_0011) << 4) | (b1.unwrap_or(0) >> 4);
        out.push(char::from(BASE64_ALPHABET[i0]));
        out.push(char::from(BASE64_ALPHABET[i1]));

        if let Some(v1) = b1 {
            let i2 = ((v1 & 0b0000_1111) << 2) | (b2.unwrap_or(0) >> 6);
            out.push(char::from(BASE64_ALPHABET[i2]));
        } else {
            out.push('=');
        }

        if let Some(v2) = b2 {
            let i3 = v2 & 0b0011_1111;
            out.push(char::from(BASE64_ALPHABET[i3]));
        } else {
            out.push('=');
        }
    }
    out
}

/// Escape special HTML characters (`&`, `<`, `>`, `"`, `'`) to prevent XSS injection.
#[must_use]
pub fn escape_html(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    for ch in input.chars() {
        match ch {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            '\'' => out.push_str("&#39;"),
            _ => out.push(ch),
        }
    }
    out
}

fn sanitize_hex_color(raw: &str) -> Option<String> {
    let trimmed = raw.trim().trim_start_matches('#');
    if trimmed.eq_ignore_ascii_case("auto") || (trimmed.len() != 6 && trimmed.len() != 3) {
        return None;
    }
    if trimmed.chars().all(|c| c.is_ascii_hexdigit()) {
        Some(trimmed.to_ascii_uppercase())
    } else {
        None
    }
}

fn sanitize_font_family(raw: &str) -> Option<String> {
    let cleaned: String = raw
        .chars()
        .filter(|c| c.is_ascii_alphanumeric() || matches!(c, ' ' | '-' | '_' | ','))
        .collect();
    let trimmed = cleaned.trim();
    if trimmed.is_empty() {
        None
    } else {
        Some(trimmed.to_string())
    }
}

fn normalize_word_rel_target(target: &str) -> String {
    let slashed = target.replace('\\', "/");
    let mut stack: Vec<&str> = if slashed.starts_with('/') {
        Vec::new()
    } else {
        vec!["word"]
    };
    for seg in slashed.split('/') {
        match seg {
            "" | "." => {}
            ".." => {
                let _ = stack.pop();
            }
            part => stack.push(part),
        }
    }
    stack.join("/")
}

fn resolve_document_rels(pkg: &OpcPackage) -> BTreeMap<String, String> {
    let mut map = BTreeMap::new();
    let Some(rels_xml) = pkg.get_utf8(DOCUMENT_RELS_PATH) else {
        return map;
    };
    let Ok(parsed) = XmlDoc::parse(&rels_xml) else {
        return map;
    };

    for node in parsed.descendants().filter(Node::is_element) {
        if node.tag_name().name() != "Relationship" {
            continue;
        }
        if node
            .attribute("TargetMode")
            .is_some_and(|m| m.eq_ignore_ascii_case("External"))
        {
            continue;
        }
        if let (Some(id), Some(target)) = (node.attribute("Id"), node.attribute("Target"))
            && !id.is_empty()
            && !target.is_empty()
        {
            map.insert(id.to_string(), normalize_word_rel_target(target));
        }
    }
    map
}

fn detect_mime_type(part_path: &str, bytes: &[u8]) -> Option<&'static str> {
    if let Some(ext) = Path::new(part_path).extension().and_then(|s| s.to_str())
        && let Some(fmt) = MediaFormat::from_extension(ext)
    {
        return Some(fmt.content_type());
    }
    if bytes.starts_with(&[0x89, b'P', b'N', b'G', 0x0D, 0x0A, 0x1A, 0x0A]) {
        return Some("image/png");
    }
    if bytes.starts_with(&[0xFF, 0xD8, 0xFF]) {
        return Some("image/jpeg");
    }
    let head = std::str::from_utf8(&bytes[..bytes.len().min(256)]).unwrap_or_default();
    if head.contains("<svg") {
        return Some("image/svg+xml");
    }
    None
}

fn resolve_media_data_uri(
    pkg: &OpcPackage,
    rels: &BTreeMap<String, String>,
    rel_id: &str,
) -> Option<(String, &'static str)> {
    let target_part = rels.get(rel_id)?;
    let bytes = pkg.parts.get(target_part).or_else(|| {
        target_part
            .strip_prefix("word/word/")
            .and_then(|rest| pkg.parts.get(&format!("word/{rest}")))
    })?;
    let mime = detect_mime_type(target_part, bytes)?;
    let b64 = encode_base64(bytes);
    Some((format!("data:{mime};base64,{b64}"), mime))
}

fn heading_tag_for_style(style_id: Option<&str>) -> &'static str {
    let Some(style) = style_id else {
        return "p";
    };
    let compact: String = style
        .chars()
        .filter(|c| !c.is_whitespace() && *c != '_' && *c != '-')
        .collect::<String>()
        .to_ascii_lowercase();
    match compact.as_str() {
        "heading1" => "h1",
        "heading2" => "h2",
        "heading3" => "h3",
        "heading4" => "h4",
        "heading5" => "h5",
        "heading6" => "h6",
        _ => "p",
    }
}

fn binding_kind_slug(kind: BindingKind) -> &'static str {
    match kind {
        BindingKind::InlineStat => "inline_stat",
        BindingKind::Table => "table",
        BindingKind::Plot => "plot",
    }
}

fn binding_kind_label(kind: BindingKind) -> &'static str {
    match kind {
        BindingKind::InlineStat => "Inline Stat",
        BindingKind::Table => "Table",
        BindingKind::Plot => "Plot",
    }
}

fn collect_blocks_plain_text(blocks: &[Block], out: &mut String) {
    for block in blocks {
        match block {
            Block::Paragraph(p) => {
                let text = p.plain_text();
                if !text.is_empty() {
                    if !out.is_empty() {
                        out.push('\n');
                    }
                    out.push_str(&text);
                }
            }
            Block::Table(t) => {
                for row in &t.rows {
                    let mut row_text = String::new();
                    for (idx, cell) in row.cells.iter().enumerate() {
                        if idx > 0 {
                            row_text.push('\t');
                        }
                        let mut cell_text = String::new();
                        collect_blocks_plain_text(&cell.blocks, &mut cell_text);
                        row_text.push_str(&cell_text.replace('\n', " "));
                    }
                    if !row_text.trim().is_empty() {
                        if !out.is_empty() {
                            out.push('\n');
                        }
                        out.push_str(&row_text);
                    }
                }
            }
            Block::Sdt(s) => collect_blocks_plain_text(&s.content, out),
        }
    }
}

fn heading_level_for_style(style_id: Option<&str>) -> Option<u8> {
    let style = style_id?;
    let compact: String = style
        .chars()
        .filter(|c| !c.is_whitespace() && *c != '_' && *c != '-')
        .collect::<String>()
        .to_ascii_lowercase();
    compact
        .strip_prefix("heading")
        .and_then(|rest| rest.parse::<u8>().ok())
        .filter(|lvl| (1..=9).contains(lvl))
}

fn collect_paragraph_summaries(blocks: &[Block]) -> Vec<ParagraphSummary> {
    let mut out = Vec::new();
    for (block_index, block) in blocks.iter().enumerate() {
        if let Block::Paragraph(p) = block {
            let bold = !p.runs.is_empty() && p.runs.iter().all(|r| r.props.bold);
            let italic = !p.runs.is_empty() && p.runs.iter().all(|r| r.props.italic);
            out.push(ParagraphSummary {
                block_index,
                text: p.plain_text(),
                heading_level: heading_level_for_style(p.props.style_id.as_deref()),
                bold,
                italic,
            });
        }
    }
    out
}

fn collect_binding_summaries(blocks: &[Block], out: &mut Vec<BindingSummary>) {
    for block in blocks {
        match block {
            Block::Paragraph(_) => {}
            Block::Table(t) => {
                for row in &t.rows {
                    for cell in &row.cells {
                        collect_binding_summaries(&cell.blocks, out);
                    }
                }
            }
            Block::Sdt(sdt) => {
                let mut text = String::new();
                collect_blocks_plain_text(&sdt.content, &mut text);
                if text.is_empty() && sdt.kind == BindingKind::Plot {
                    text.push_str("[DrawingML Plot]");
                }
                out.push(BindingSummary {
                    binding_id: sdt.binding_id.clone(),
                    alias: sdt.alias.clone(),
                    kind: sdt.kind,
                    text,
                });
                collect_binding_summaries(&sdt.content, out);
            }
        }
    }
}

fn inspect_seal_state(pkg: &OpcPackage) -> SealState {
    match verify_package_seal(pkg) {
        Ok((intact, seal)) => SealState::Verified { intact, seal },
        Err(OoxmlError::MissingPart(part)) if part == crate::surgical::PROVENANCE_PART => {
            SealState::Unsealed
        }
        Err(err) => SealState::Invalid(err.to_string()),
    }
}

fn render_inline_image(
    pkg: &OpcPackage,
    rels: &BTreeMap<String, String>,
    rel_id: &str,
    width: Emu,
    height: Emu,
    alt_text: &str,
    out: &mut String,
) {
    let escaped_alt = escape_html(alt_text);
    if let Some((data_uri, _mime)) = resolve_media_data_uri(pkg, rels, rel_id) {
        let w_in = width.to_inches_f64();
        let h_in = height.to_inches_f64();
        let mut style = String::from("max-width:100%;height:auto;");
        if w_in > 0.0 && h_in > 0.0 {
            let _ = write!(style, "width:{w_in:.3}in;aspect-ratio:{w_in:.4}/{h_in:.4};");
        } else if w_in > 0.0 {
            let _ = write!(style, "width:{w_in:.3}in;");
        }
        let _ = write!(
            out,
            "<img class=\"rword-image\" src=\"{data_uri}\" alt=\"{escaped_alt}\" title=\"{escaped_alt}\" style=\"{style}\"/>"
        );
    } else {
        let _ = write!(
            out,
            "<span class=\"rword-missing-media\">[Image not found: {}]</span>",
            escape_html(rel_id)
        );
    }
}

fn render_run(run: &Run, pkg: &OpcPackage, rels: &BTreeMap<String, String>, out: &mut String) {
    match &run.content {
        InlineContent::Text(text) => {
            let mut style = String::new();
            if let Some(hex) = run.props.color_hex.as_deref().and_then(sanitize_hex_color) {
                let _ = write!(style, "color:#{hex};");
            }
            if let Some(size) = run.props.font_size
                && size.0 > 0
            {
                let pts = size.to_points_f64();
                let _ = write!(style, "font-size:{pts:.1}pt;");
            }
            if let Some(font) = run
                .props
                .font_family
                .as_deref()
                .and_then(sanitize_font_family)
            {
                let _ = write!(style, "font-family:'{font}',sans-serif;");
            }

            if !style.is_empty() {
                let _ = write!(out, "<span style=\"{style}\">");
            }
            if run.props.bold {
                out.push_str("<strong>");
            }
            if run.props.italic {
                out.push_str("<em>");
            }
            if run.props.underline {
                out.push_str("<u>");
            }
            if run.props.strikethrough {
                out.push_str("<s>");
            }

            out.push_str(&escape_html(text));

            if run.props.strikethrough {
                out.push_str("</s>");
            }
            if run.props.underline {
                out.push_str("</u>");
            }
            if run.props.italic {
                out.push_str("</em>");
            }
            if run.props.bold {
                out.push_str("</strong>");
            }
            if !style.is_empty() {
                out.push_str("</span>");
            }
        }
        InlineContent::Tab => out.push_str("<span class=\"rword-tab\">&emsp;</span>"),
        InlineContent::LineBreak => out.push_str("<br/>"),
        InlineContent::PageBreak => out.push_str("<hr class=\"rword-page-break\"/>"),
        InlineContent::InlineImage {
            rel_id,
            width,
            height,
            alt_text,
        } => render_inline_image(pkg, rels, rel_id, *width, *height, alt_text, out),
    }
}

fn render_paragraph(
    para: &Paragraph,
    pkg: &OpcPackage,
    rels: &BTreeMap<String, String>,
    out: &mut String,
) {
    let tag = heading_tag_for_style(para.props.style_id.as_deref());
    let mut style = String::new();
    match para.props.alignment {
        Alignment::Left => {}
        Alignment::Center => style.push_str("text-align:center;"),
        Alignment::Right => style.push_str("text-align:right;"),
        Alignment::Justify => style.push_str("text-align:justify;"),
    }
    if para.props.space_before.0 > 0 {
        let pts = para.props.space_before.to_points_f64();
        let _ = write!(style, "margin-top:{pts:.1}pt;");
    }
    if para.props.space_after.0 > 0 {
        let pts = para.props.space_after.to_points_f64();
        let _ = write!(style, "margin-bottom:{pts:.1}pt;");
    }

    if style.is_empty() {
        let _ = write!(out, "<{tag}>");
    } else {
        let _ = write!(out, "<{tag} style=\"{style}\">");
    }

    if para.runs.is_empty() {
        out.push_str("&nbsp;");
    } else {
        for run in &para.runs {
            render_run(run, pkg, rels, out);
        }
    }
    let _ = write!(out, "</{tag}>");
}

fn render_table_row(
    row: &TableRow,
    pkg: &OpcPackage,
    rels: &BTreeMap<String, String>,
    out: &mut String,
) {
    let cell_tag = if row.is_header { "th" } else { "td" };
    out.push_str("<tr>");
    for cell in &row.cells {
        let _ = write!(out, "<{cell_tag}");
        if cell.grid_span > 1 {
            let _ = write!(out, " colspan=\"{}\"", cell.grid_span);
        }
        if let Some(hex) = cell.shading_hex.as_deref().and_then(sanitize_hex_color) {
            let _ = write!(out, " style=\"background-color:#{hex};\"");
        }
        out.push('>');
        render_blocks(&cell.blocks, pkg, rels, out);
        let _ = write!(out, "</{cell_tag}>");
    }
    out.push_str("</tr>");
}

fn render_table(
    table: &Table,
    pkg: &OpcPackage,
    rels: &BTreeMap<String, String>,
    out: &mut String,
) {
    out.push_str("<div class=\"rword-table-wrap\"><table class=\"rword-table\">");
    let header_end = table
        .rows
        .iter()
        .position(|r| !r.is_header)
        .unwrap_or(table.rows.len());

    if header_end > 0 {
        out.push_str("<thead>");
        for row in &table.rows[..header_end] {
            render_table_row(row, pkg, rels, out);
        }
        out.push_str("</thead>");
    }
    if header_end < table.rows.len() {
        out.push_str("<tbody>");
        for row in &table.rows[header_end..] {
            render_table_row(row, pkg, rels, out);
        }
        out.push_str("</tbody>");
    }
    out.push_str("</table></div>");
}

fn render_sdt(sdt: &SdtBlock, pkg: &OpcPackage, rels: &BTreeMap<String, String>, out: &mut String) {
    let kind_slug = binding_kind_slug(sdt.kind);
    let kind_label = binding_kind_label(sdt.kind);
    let escaped_id = escape_html(&sdt.binding_id);
    let escaped_alias = escape_html(&sdt.alias);

    let _ = write!(
        out,
        "<div class=\"rword-sdt rword-sdt-{kind_slug}\" data-binding-id=\"{escaped_id}\" data-binding-kind=\"{kind_slug}\" data-alias=\"{escaped_alias}\">\
         <div class=\"rword-sdt-badge\">\
         <span class=\"rword-sdt-kind\">{kind_label}</span>\
         <code class=\"rword-sdt-id\">{escaped_id}</code>"
    );
    if !sdt.alias.is_empty() && sdt.alias != sdt.binding_id {
        let _ = write!(
            out,
            "<span class=\"rword-sdt-alias\">{escaped_alias}</span>"
        );
    }
    out.push_str("</div><div class=\"rword-sdt-body\">");
    render_blocks(&sdt.content, pkg, rels, out);
    out.push_str("</div></div>");
}

fn render_blocks(
    blocks: &[Block],
    pkg: &OpcPackage,
    rels: &BTreeMap<String, String>,
    out: &mut String,
) {
    for block in blocks {
        match block {
            Block::Paragraph(p) => render_paragraph(p, pkg, rels, out),
            Block::Table(t) => render_table(t, pkg, rels, out),
            Block::Sdt(s) => render_sdt(s, pkg, rels, out),
        }
    }
}

fn render_page_fragment(
    doc: &Document,
    pkg: &OpcPackage,
    rels: &BTreeMap<String, String>,
) -> String {
    let mut out = String::from("<div class=\"rword-page\">");
    if doc.blocks.is_empty() {
        out.push_str("<p class=\"rword-empty\">(Empty document)</p>");
    } else {
        render_blocks(&doc.blocks, pkg, rels, &mut out);
    }
    out.push_str("</div>");
    out
}

fn count_redlines(events: &[RedlineEvent]) -> (usize, usize, usize, usize) {
    let mut insertions = 0usize;
    let mut deletions = 0usize;
    let mut comments = 0usize;
    let mut format_changes = 0usize;
    for ev in events {
        match ev.kind {
            RedlineKind::Insertion => insertions += 1,
            RedlineKind::Deletion => deletions += 1,
            RedlineKind::Comment => comments += 1,
            RedlineKind::RunFormatChange | RedlineKind::ParagraphFormatChange => {
                format_changes += 1;
            }
        }
    }
    (insertions, deletions, comments, format_changes)
}

fn redline_kind_slug(kind: RedlineKind) -> &'static str {
    match kind {
        RedlineKind::Insertion => "insertion",
        RedlineKind::Deletion => "deletion",
        RedlineKind::Comment => "comment",
        RedlineKind::RunFormatChange => "run_format",
        RedlineKind::ParagraphFormatChange => "para_format",
    }
}

fn render_bindings_panel(bindings: &[BindingSummary], out: &mut String) {
    let _ = write!(
        out,
        "<section class=\"rword-panel\" id=\"rword-panel-bindings\">\
         <h3>Live Content Controls (&lt;w:sdt&gt;) ({})</h3>",
        bindings.len()
    );
    if bindings.is_empty() {
        out.push_str("<p class=\"rword-muted\">No live-linked Content Controls detected.</p>");
    } else {
        out.push_str("<ul class=\"rword-list\">");
        for b in bindings {
            let kind_slug = binding_kind_slug(b.kind);
            let kind_label = binding_kind_label(b.kind);
            let _ = write!(
                out,
                "<li><span class=\"rword-pill rword-pill-{kind_slug}\">{kind_label}</span> \
                 <code>{}</code>",
                escape_html(&b.binding_id)
            );
            if !b.alias.is_empty() && b.alias != b.binding_id {
                let _ = write!(
                    out,
                    " <span class=\"rword-muted\">({})</span>",
                    escape_html(&b.alias)
                );
            }
            if !b.text.is_empty() {
                let _ = write!(
                    out,
                    "<div class=\"rword-preview\">{}</div>",
                    escape_html(&b.text)
                );
            }
            out.push_str("</li>");
        }
        out.push_str("</ul>");
    }
    out.push_str("</section>");
}

fn render_redlines_panel(redlines: &[RedlineEvent], out: &mut String) {
    let (ins, del, com, fmt) = count_redlines(redlines);
    let _ = write!(
        out,
        "<section class=\"rword-panel\" id=\"rword-panel-redlines\">\
         <h3>Track Changes &amp; Comments ({})</h3>\
         <div class=\"rword-metrics\">\
         <span><strong>{ins}</strong> insertions</span>\
         <span><strong>{del}</strong> deletions</span>\
         <span><strong>{com}</strong> comments</span>\
         <span><strong>{fmt}</strong> format</span>\
         </div>",
        redlines.len()
    );
    if redlines.is_empty() {
        out.push_str("<p class=\"rword-muted\">No Track Changes or comments found.</p>");
    } else {
        out.push_str("<ul class=\"rword-list\">");
        for ev in redlines {
            let slug = redline_kind_slug(ev.kind);
            let _ = write!(
                out,
                "<li><span class=\"rword-pill rword-pill-{slug}\">{slug}</span> \
                 <strong>{}</strong>",
                escape_html(&ev.author)
            );
            if !ev.date.is_empty() {
                let _ = write!(
                    out,
                    " <span class=\"rword-muted\">{}</span>",
                    escape_html(&ev.date)
                );
            }
            if let Some(resolved) = ev.resolved {
                let label = if resolved { "resolved" } else { "open" };
                let _ = write!(out, " <span class=\"rword-pill\">{label}</span>");
            }
            if !ev.text.is_empty() {
                let _ = write!(
                    out,
                    "<div class=\"rword-preview\">{}</div>",
                    escape_html(&ev.text)
                );
            }
            out.push_str("</li>");
        }
        out.push_str("</ul>");
    }
    out.push_str("</section>");
}

fn render_seal_panel(seal_state: &SealState, out: &mut String) {
    out.push_str(
        "<section class=\"rword-panel\" id=\"rword-panel-seal\"><h3>GxP Provenance Seal</h3>",
    );
    match seal_state {
        SealState::Unsealed => {
            out.push_str("<p><span class=\"rword-pill rword-pill-muted\">Unsealed</span> No <code>customXml/rword-provenance.xml</code> present.</p>");
        }
        SealState::Verified { intact, seal } => {
            let (cls, label) = if *intact {
                ("rword-pill-ok", "Verified Intact")
            } else {
                ("rword-pill-warn", "Tampered / Mismatch")
            };
            let _ = write!(
                out,
                "<p><span class=\"rword-pill {cls}\">{label}</span></p>\
                 <dl class=\"rword-kv\">\
                 <dt>Sealed UTC</dt><dd>{}</dd>\
                 <dt>R Version</dt><dd>{}</dd>\
                 <dt>Source Note</dt><dd>{}</dd>\
                 <dt>Document SHA-256</dt><dd><code>{}</code></dd>\
                 </dl>",
                escape_html(&seal.sealed_at_utc),
                escape_html(&seal.r_version),
                escape_html(&seal.source_note),
                escape_html(&seal.document_xml_sha256)
            );
        }
        SealState::Invalid(msg) => {
            let _ = write!(
                out,
                "<p><span class=\"rword-pill rword-pill-warn\">Invalid Seal</span> {}</p>",
                escape_html(msg)
            );
        }
    }
    out.push_str("</section>");
}

fn render_preflight_panel(preflight: &PreflightReport, out: &mut String) {
    let (pf_cls, pf_label) = if preflight.ok {
        ("rword-pill-ok", "Pass")
    } else {
        ("rword-pill-warn", "Warnings")
    };
    let _ = write!(
        out,
        "<section class=\"rword-panel\" id=\"rword-panel-preflight\">\
         <h3>Preflight Audit <span class=\"rword-pill {pf_cls}\">{pf_label}</span></h3>\
         <div class=\"rword-metrics\">\
         <span><strong>{}</strong> font subs</span>\
         <span><strong>{}</strong> redlines</span>\
         <span><strong>{}</strong> comments</span>\
         <span><strong>{}</strong> broken refs</span>\
         <span><strong>{}</strong> missing alt</span>\
         </div>",
        preflight.font_substitutions,
        preflight.unresolved_redlines,
        preflight.unresolved_comments,
        preflight.broken_refs,
        preflight.missing_alt_text
    );
    if preflight.issues.is_empty() {
        out.push_str("<p class=\"rword-muted\">No preflight issues detected.</p>");
    } else {
        out.push_str("<ul class=\"rword-list\">");
        for issue in &preflight.issues {
            let _ = write!(
                out,
                "<li><span class=\"rword-pill rword-pill-warn\">{}</span> \
                 <code>{}</code>: {}<div class=\"rword-muted\">{}</div></li>",
                escape_html(&issue.severity),
                escape_html(&issue.category),
                escape_html(&issue.message),
                escape_html(&issue.recommendation)
            );
        }
        out.push_str("</ul>");
    }
    out.push_str("</section>");
}

fn render_inspector_html(
    doc: &Document,
    media_count: usize,
    bindings: &[BindingSummary],
    redlines: &[RedlineEvent],
    preflight: &PreflightReport,
    seal_state: &SealState,
) -> String {
    let mut out = String::from("<aside class=\"rword-inspector\">");

    let _ = write!(
        out,
        "<div class=\"rword-panel\">\
         <h3>Document Metrics</h3>\
         <div class=\"rword-metrics\">\
         <span><strong>{}</strong> paragraphs</span>\
         <span><strong>{}</strong> tables</span>\
         <span><strong>{}</strong> bindings</span>\
         <span><strong>{media_count}</strong> media</span>\
         <span><strong>{}</strong> words</span>\
         </div></div>",
        doc.paragraph_count(),
        doc.table_count(),
        bindings.len(),
        doc.word_count()
    );

    render_bindings_panel(bindings, &mut out);
    render_redlines_panel(redlines, &mut out);
    render_seal_panel(seal_state, &mut out);
    render_preflight_panel(preflight, &mut out);

    out.push_str("</aside>");
    out
}

const STANDALONE_CSS: &str = r#"
:root {
  color-scheme: light;
  --bg: #f1f5f9;
  --paper: #ffffff;
  --ink: #0f172a;
  --muted: #64748b;
  --border: #e2e8f0;
  --accent: #2563eb;
  --ok: #15803d;
  --warn: #b91c1c;
}
* { box-sizing: border-box; }
body {
  margin: 0;
  padding: 24px 16px;
  background: var(--bg);
  color: var(--ink);
  font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif;
  line-height: 1.55;
}
.rword-shell {
  max-width: 1220px;
  margin: 0 auto;
  display: flex;
  flex-wrap: wrap;
  gap: 20px;
  align-items: flex-start;
  justify-content: center;
}
.rword-page {
  flex: 1 1 640px;
  max-width: 820px;
  width: 100%;
  background: var(--paper);
  border: 1px solid var(--border);
  border-radius: 6px;
  box-shadow: 0 4px 18px rgba(15, 23, 42, 0.08);
  padding: 48px 56px;
}
.rword-page h1, .rword-page h2, .rword-page h3, .rword-page h4, .rword-page h5, .rword-page h6 {
  margin: 1.1em 0 0.45em;
  line-height: 1.25;
  color: #0f172a;
}
.rword-page h1 { font-size: 1.75rem; border-bottom: 1px solid var(--border); padding-bottom: 6px; }
.rword-page h2 { font-size: 1.38rem; }
.rword-page h3 { font-size: 1.15rem; }
.rword-page p { margin: 0 0 0.7em; }
.rword-page-break { border: 0; border-top: 2px dashed #cbd5e1; margin: 24px 0; }
.rword-table-wrap { overflow-x: auto; margin: 12px 0; }
.rword-table { width: 100%; border-collapse: collapse; font-size: 0.92rem; }
.rword-table th, .rword-table td {
  border: 1px solid #cbd5e1;
  padding: 6px 10px;
  text-align: left;
  vertical-align: top;
}
.rword-table thead th { background: #f8fafc; font-weight: 600; }
.rword-table th p, .rword-table td p { margin: 0; }
.rword-image { display: inline-block; vertical-align: middle; border-radius: 3px; }
.rword-missing-media {
  display: inline-block;
  padding: 2px 8px;
  border: 1px dashed #dc2626;
  color: #b91c1c;
  font-size: 0.85rem;
  border-radius: 4px;
}
.rword-sdt {
  border: 1px solid #bfdbfe;
  background: #f8fbff;
  border-left: 4px solid var(--accent);
  border-radius: 4px;
  padding: 8px 12px;
  margin: 10px 0;
}
.rword-sdt-table { border-color: #bbf7d0; background: #f7fef9; border-left-color: #16a34a; }
.rword-sdt-plot { border-color: #ddd6fe; background: #faf8ff; border-left-color: #7c3aed; }
.rword-sdt-badge {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 6px;
  margin-bottom: 6px;
  font-size: 0.78rem;
}
.rword-sdt-kind {
  background: #dbeafe;
  color: #1e40af;
  padding: 1px 7px;
  border-radius: 999px;
  font-weight: 600;
}
.rword-sdt-table .rword-sdt-kind { background: #dcfce7; color: #166534; }
.rword-sdt-plot .rword-sdt-kind { background: #ede9fe; color: #5b21b6; }
.rword-sdt-id {
  background: rgba(15, 23, 42, 0.06);
  padding: 1px 6px;
  border-radius: 4px;
  font-size: 0.78rem;
}
.rword-sdt-alias { color: var(--muted); }
.rword-inspector {
  flex: 1 1 320px;
  max-width: 380px;
  width: 100%;
  display: flex;
  flex-direction: column;
  gap: 12px;
}
.rword-panel {
  background: var(--paper);
  border: 1px solid var(--border);
  border-radius: 6px;
  padding: 12px 14px;
  font-size: 0.86rem;
}
.rword-panel h3 {
  margin: 0 0 8px;
  font-size: 0.94rem;
  display: flex;
  align-items: center;
  justify-content: space-between;
}
.rword-metrics { display: flex; flex-wrap: wrap; gap: 8px 12px; color: #334155; }
.rword-list { list-style: none; padding: 0; margin: 8px 0 0; display: flex; flex-direction: column; gap: 8px; }
.rword-list li { border-top: 1px solid var(--border); padding-top: 6px; }
.rword-preview { margin-top: 3px; color: #334155; word-break: break-word; }
.rword-muted { color: var(--muted); }
.rword-empty { color: var(--muted); font-style: italic; }
.rword-pill {
  display: inline-block;
  padding: 1px 7px;
  border-radius: 999px;
  font-size: 0.74rem;
  font-weight: 600;
  background: #e2e8f0;
  color: #334155;
}
.rword-pill-ok { background: #dcfce7; color: var(--ok); }
.rword-pill-warn, .rword-pill-deletion { background: #fee2e2; color: var(--warn); }
.rword-pill-insertion { background: #dcfce7; color: var(--ok); }
.rword-pill-comment { background: #fef3c7; color: #92400e; }
.rword-pill-inline_stat { background: #dbeafe; color: #1e40af; }
.rword-pill-table { background: #dcfce7; color: #166534; }
.rword-pill-plot { background: #ede9fe; color: #5b21b6; }
.rword-kv { display: grid; grid-template-columns: auto 1fr; gap: 4px 10px; margin: 6px 0 0; }
.rword-kv dt { color: var(--muted); font-weight: 600; }
.rword-kv dd { margin: 0; word-break: break-all; }
@media (max-width: 720px) {
  .rword-page { padding: 24px 20px; }
}
"#;

fn wrap_standalone_html(doc_title: &str, page_html: &str, inspector_html: Option<&str>) -> String {
    let title = if doc_title.trim().is_empty() {
        "rword Document Preview"
    } else {
        doc_title.trim()
    };
    let escaped_title = escape_html(title);

    let mut out = String::with_capacity(STANDALONE_CSS.len() + page_html.len() + 512);
    let _ = write!(
        out,
        "<!DOCTYPE html>\n<html lang=\"en\">\n<head>\n<meta charset=\"utf-8\"/>\n\
         <meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"/>\n\
         <title>{escaped_title}</title>\n<style>{STANDALONE_CSS}</style>\n</head>\n<body>\n\
         <div class=\"rword-shell\">\n{page_html}"
    );
    if let Some(insp) = inspector_html {
        out.push_str(insp);
    }
    out.push_str("\n</div>\n</body>\n</html>");
    out
}

/// Render an existing `.docx` file into a standalone HTML5 document with Word-paper layout,
/// inline base64 `DrawingML` images, badged `<w:sdt>` live bindings, and optional inspector panels.
pub fn render_docx_to_html(path: &Path, include_inspector: bool) -> OoxmlResult<String> {
    let (doc, pkg) = read_docx(path)?;
    let rels = resolve_document_rels(&pkg);
    let page_html = render_page_fragment(&doc, &pkg, &rels);

    let inspector_html = if include_inspector {
        let mut bindings = Vec::new();
        collect_binding_summaries(&doc.blocks, &mut bindings);
        let redlines = extract_redlines(&pkg)?;
        let preflight = preflight_package(&pkg)?;
        let seal_state = inspect_seal_state(&pkg);
        let media_count = pkg
            .parts
            .keys()
            .filter(|k| k.starts_with("word/media/"))
            .count()
            .max(doc.media.len());
        Some(render_inspector_html(
            &doc,
            media_count,
            &bindings,
            &redlines,
            &preflight,
            &seal_state,
        ))
    } else {
        None
    };

    Ok(wrap_standalone_html(
        &doc.metadata.title,
        &page_html,
        inspector_html.as_deref(),
    ))
}

/// Produce a structured JSON snapshot of a `.docx` file for the interactive `Shiny` / `RStudio`
/// GUI viewer, containing full standalone HTML, embeddable `.rword-page` fragment, document stats,
/// `<w:sdt>` bindings, redlines, preflight audit, and `SHA-256` provenance seal status.
pub fn docx_gui_snapshot_json(path: &Path) -> OoxmlResult<String> {
    let (doc, pkg) = read_docx(path)?;
    let rels = resolve_document_rels(&pkg);
    let document_html = render_page_fragment(&doc, &pkg, &rels);

    let mut bindings = Vec::new();
    collect_binding_summaries(&doc.blocks, &mut bindings);
    let paragraphs = collect_paragraph_summaries(&doc.blocks);

    let redline_events = extract_redlines(&pkg)?;
    let (insertions, deletions, comments, format_changes) = count_redlines(&redline_events);
    let preflight = preflight_package(&pkg)?;
    let seal_state = inspect_seal_state(&pkg);
    let media_count = pkg
        .parts
        .keys()
        .filter(|k| k.starts_with("word/media/"))
        .count()
        .max(doc.media.len());

    let inspector_html = render_inspector_html(
        &doc,
        media_count,
        &bindings,
        &redline_events,
        &preflight,
        &seal_state,
    );
    let full_html =
        wrap_standalone_html(&doc.metadata.title, &document_html, Some(&inspector_html));

    let seal_payload = match &seal_state {
        SealState::Unsealed => SealPayload {
            present: false,
            intact: false,
            seal: None,
            error: None,
        },
        SealState::Verified { intact, seal } => SealPayload {
            present: true,
            intact: *intact,
            seal: Some(seal),
            error: None,
        },
        SealState::Invalid(msg) => SealPayload {
            present: true,
            intact: false,
            seal: None,
            error: Some(msg.as_str()),
        },
    };

    let snapshot = GuiSnapshot {
        html: &full_html,
        document_html: &document_html,
        stats: GuiStats {
            paragraphs: doc.paragraph_count(),
            tables: doc.table_count(),
            bindings: bindings.len(),
            media: media_count,
        },
        bindings: &bindings,
        paragraphs: &paragraphs,
        redlines: RedlinesSummary {
            total: redline_events.len(),
            insertions,
            deletions,
            comments,
            format_changes,
            events: &redline_events,
        },
        preflight: &preflight,
        seal: seal_payload,
    };

    serde_json::to_string(&snapshot).map_err(|e| OoxmlError::XmlWrite(e.to_string()))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{embed_media_asset, read_package, seal_package, write_docx, write_package};
    use rword_core::{ParagraphProperties, RunProperties, TableCell, Twips};
    use tempfile::NamedTempFile;
    use uuid::Uuid;

    // Minimal valid 1x1 transparent PNG
    const TINY_PNG: &[u8] = &[
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44,
        0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F,
        0x15, 0xC4, 0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00,
        0x01, 0x00, 0x00, 0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
        0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
    ];

    #[test]
    fn xss_escaping_and_base64_encoding() {
        assert_eq!(
            escape_html("<script>alert(\"x\" & 'y')</script>"),
            "&lt;script&gt;alert(&quot;x&quot; &amp; &#39;y&#39;)&lt;/script&gt;"
        );
        assert_eq!(encode_base64(b""), "");
        assert_eq!(encode_base64(b"f"), "Zg==");
        assert_eq!(encode_base64(b"fo"), "Zm8=");
        assert_eq!(encode_base64(b"foo"), "Zm9v");
        assert_eq!(encode_base64(b"Hello, rword!"), "SGVsbG8sIHJ3b3JkIQ==");
    }

    #[test]
    fn renders_headings_tables_sdt_badges_and_base64_png() {
        let mut doc = Document::new();
        let mut h1 = Paragraph::from_text("Study <Results>");
        h1.props = ParagraphProperties {
            style_id: Some("Heading1".to_string()),
            ..ParagraphProperties::default()
        };
        doc.push_paragraph(h1);

        let mut styled_p = Paragraph::from_text("");
        styled_p.runs = vec![Run {
            props: RunProperties {
                bold: true,
                italic: true,
                underline: true,
                strikethrough: true,
                color_hex: Some("1D4ED8".to_string()),
                ..RunProperties::default()
            },
            content: InlineContent::Text("Formatted <run>".to_string()),
        }];
        doc.push_paragraph(styled_p);

        doc.push_sdt(SdtBlock {
            binding_id: "primary_hr".to_string(),
            alias: "Hazard Ratio".to_string(),
            kind: BindingKind::InlineStat,
            content: vec![Block::Paragraph(Paragraph::from_text("HR = 0.72"))],
        });

        doc.push_table(Table {
            id: Uuid::new_v4(),
            style_id: Some("TableGrid".to_string()),
            column_widths: vec![Twips(4500), Twips(4500)],
            rows: vec![
                TableRow {
                    cells: vec![TableCell {
                        blocks: vec![Block::Paragraph(Paragraph::from_text("Merged Header"))],
                        grid_span: 2,
                        shading_hex: Some("E2E8F0".to_string()),
                    }],
                    is_header: true,
                    cant_split: true,
                },
                TableRow {
                    cells: vec![TableCell::from_text("Arm A"), TableCell::from_text("12.4")],
                    is_header: false,
                    cant_split: false,
                },
            ],
        });

        let tmp = NamedTempFile::new().expect("temp docx");
        write_docx(&doc, None, tmp.path()).expect("write base docx");

        let mut pkg = read_package(tmp.path()).expect("read pkg");
        let (rel_id, _media_part) = embed_media_asset(
            &mut pkg,
            MediaFormat::Png,
            TINY_PNG.to_vec(),
            Some("km_plot"),
        )
        .expect("embed png");

        let mut img_doc = doc;
        let mut p_img = Paragraph::from_text("");
        p_img.runs = vec![Run {
            props: RunProperties::default(),
            content: InlineContent::InlineImage {
                rel_id,
                width: Emu(4_572_000),
                height: Emu(2_743_200),
                alt_text: "KM <Curve>".to_string(),
            },
        }];
        img_doc.push_sdt(SdtBlock {
            binding_id: "km_fig".to_string(),
            alias: "Kaplan-Meier Plot".to_string(),
            kind: BindingKind::Plot,
            content: vec![Block::Paragraph(p_img)],
        });
        write_docx(&img_doc, Some(&pkg), tmp.path()).expect("write docx with png");

        let html_with_inspector = render_docx_to_html(tmp.path(), true).expect("render html");
        assert!(html_with_inspector.contains("<!DOCTYPE html>"));
        assert!(html_with_inspector.contains("<h1>Study &lt;Results&gt;</h1>"));
        assert!(
            html_with_inspector
                .contains("<strong><em><u><s>Formatted &lt;run&gt;</s></u></em></strong>")
        );
        assert!(html_with_inspector.contains("data-binding-id=\"primary_hr\""));
        assert!(html_with_inspector.contains("<span class=\"rword-sdt-kind\">Inline Stat</span>"));
        assert!(
            html_with_inspector.contains("<span class=\"rword-sdt-alias\">Hazard Ratio</span>")
        );
        assert!(html_with_inspector.contains("colspan=\"2\""));
        assert!(html_with_inspector.contains("background-color:#E2E8F0;"));

        let expected_b64 = encode_base64(TINY_PNG);
        assert!(html_with_inspector.contains(&format!("data:image/png;base64,{expected_b64}")));
        assert!(html_with_inspector.contains("alt=\"KM &lt;Curve&gt;\""));
        assert!(html_with_inspector.contains("width:5.000in"));
        assert!(html_with_inspector.contains("rword-inspector"));

        let html_no_inspector =
            render_docx_to_html(tmp.path(), false).expect("render no inspector");
        assert!(!html_no_inspector.contains("<aside class=\"rword-inspector\">"));
    }

    #[test]
    fn renders_redlines_seal_and_snapshot_json_schema() {
        let mut doc = Document::new();
        doc.push_paragraph(Paragraph::from_text("Protocol draft."));
        doc.push_sdt(SdtBlock {
            binding_id: "ci_95".to_string(),
            alias: "95% CI".to_string(),
            kind: BindingKind::InlineStat,
            content: vec![Block::Paragraph(Paragraph::from_text("0.55 to 0.89"))],
        });

        let tmp = NamedTempFile::new().expect("temp docx");
        write_docx(&doc, None, tmp.path()).expect("write docx");

        let mut pkg = read_package(tmp.path()).expect("read pkg");
        let xml = pkg.get_utf8("word/document.xml").expect("doc xml");
        let with_redlines = xml.replace(
            "</w:body>",
            r#"<w:p><w:ins w:id="1" w:author="Dr. &lt;Reviewer&gt;" w:date="2026-12-01T10:00:00Z"><w:r><w:t>Verified addition</w:t></w:r></w:ins><w:del w:id="2" w:author="Dr. Lee" w:date="2026-12-01T10:05:00Z"><w:r><w:delText>Removed phrase</w:delText></w:r></w:del></w:p></w:body>"#,
        );
        pkg.set_utf8("word/document.xml", with_redlines);
        write_package(&pkg, tmp.path()).expect("write unsealed");

        // Unsealed snapshot must succeed cleanly without error
        let unsealed_json = docx_gui_snapshot_json(tmp.path()).expect("unsealed snapshot");
        let unsealed_val: serde_json::Value =
            serde_json::from_str(&unsealed_json).expect("valid json");
        assert_eq!(unsealed_val["seal"]["intact"], false);
        assert_eq!(unsealed_val["seal"]["present"], false);
        assert!(unsealed_val["seal"]["seal"].is_null());
        assert_eq!(unsealed_val["redlines"]["insertions"], 1);
        assert_eq!(unsealed_val["redlines"]["deletions"], 1);
        assert_eq!(unsealed_val["stats"]["bindings"], 1);
        assert_eq!(unsealed_val["bindings"][0]["binding_id"], "ci_95");
        assert_eq!(unsealed_val["bindings"][0]["kind"], "inline_stat");
        assert!(
            unsealed_val["document_html"]
                .as_str()
                .is_some_and(|s| s.starts_with("<div class=\"rword-page\">"))
        );
        assert!(
            unsealed_val["html"]
                .as_str()
                .is_some_and(|s| s.contains("Verified addition") && s.contains("Removed phrase"))
        );
        assert!(
            unsealed_val["html"]
                .as_str()
                .is_some_and(|s| s.contains("Dr. &lt;Reviewer&gt;"))
        );

        // Now seal and verify intact status in snapshot JSON
        let _seal = seal_package(&mut pkg, "R 4.5.0", "analysis.R").expect("seal");
        write_package(&pkg, tmp.path()).expect("write sealed");
        let sealed_json = docx_gui_snapshot_json(tmp.path()).expect("sealed snapshot");
        let sealed_val: serde_json::Value = serde_json::from_str(&sealed_json).expect("valid json");
        assert_eq!(sealed_val["seal"]["present"], true);
        assert_eq!(sealed_val["seal"]["intact"], true);
        assert_eq!(sealed_val["seal"]["seal"]["r_version"], "R 4.5.0");
        assert!(sealed_val["preflight"]["ok"].is_boolean());
        assert_eq!(sealed_val["paragraphs"][0]["block_index"], 0);
        assert_eq!(sealed_val["paragraphs"][0]["text"], "Protocol draft.");
    }
}
