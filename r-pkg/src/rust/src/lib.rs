use extendr_api::prelude::*;
use rword_analytics::CorpusScanOptions;
use rword_core::{
    Alignment, BindingKind, Block, BoundImage, Document, EmbeddedMedia, Emu, InlineContent,
    MediaFormat, Paragraph, ParagraphProperties, Run, RunProperties, SanitizeOptions, SdtBlock,
    Table, TableCell, TableRow, Twips,
};
use rword_ooxml::OpcPackage;
use rword_sync::{ScriptWatcher, SyncEpochGuard, ViewerMutation};
use rword_wordcraft_bridge::{PdfProfile, WordCraftCli, WordCraftSession};
use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use uuid::Uuid;

/// Immutable copy-on-write Word document handle backed by `Arc<Document>`.
/// Obeys R / tidyverse copy-on-modify semantics: branching (`draft_a <- base |> ...`)
/// clones cleanly via `Arc::make_mut()`, while linear pipes avoid redundant clones.
#[extendr]
#[derive(Clone)]
pub struct RwordDoc {
    doc: Arc<Document>,
    base_pkg: Option<Arc<OpcPackage>>,
}

fn build_table(headers: Vec<String>, rows_flat: Vec<String>, n_cols: i32) -> Result<Table> {
    let ncols =
        usize::try_from(n_cols).map_err(|_| Error::Other("n_cols must be positive".to_string()))?;
    if ncols == 0 {
        return Err(Error::Other("n_cols must be >= 1".to_string()));
    }

    let mut table_rows = Vec::new();
    if !headers.is_empty() {
        table_rows.push(TableRow {
            cells: headers.into_iter().map(TableCell::from_text).collect(),
            is_header: true,
            cant_split: true,
        });
    }
    for chunk in rows_flat.chunks(ncols) {
        table_rows.push(TableRow {
            cells: chunk.iter().cloned().map(TableCell::from_text).collect(),
            is_header: false,
            cant_split: false,
        });
    }

    let col_width = Twips(9_360 / i64::try_from(ncols).unwrap_or(1));
    Ok(Table {
        id: Uuid::new_v4(),
        style_id: Some("TableGrid".to_string()),
        column_widths: vec![col_width; ncols],
        rows: table_rows,
    })
}

fn table_from_spec_json(spec_json: &str) -> Result<Table> {
    let v: serde_json::Value = serde_json::from_str(spec_json)
        .map_err(|e| Error::Other(format!("Invalid table spec JSON: {e}")))?;

    let style_id = v
        .get("style_id")
        .and_then(|s| s.as_str())
        .filter(|s| !s.is_empty())
        .map(str::to_string);

    let width_arr = v
        .get("column_widths_twips")
        .and_then(|w| w.as_array())
        .ok_or_else(|| {
            Error::Other("Table spec missing `column_widths_twips` array".to_string())
        })?;
    if width_arr.is_empty() {
        return Err(Error::Other(
            "`column_widths_twips` must contain at least one positive width".to_string(),
        ));
    }
    let mut column_widths = Vec::with_capacity(width_arr.len());
    for item in width_arr {
        let w = item.as_i64().filter(|n| *n > 0).ok_or_else(|| {
            Error::Other("Invalid non-positive column width in twips".to_string())
        })?;
        column_widths.push(Twips(w));
    }

    let row_arr = v
        .get("rows")
        .and_then(|r| r.as_array())
        .ok_or_else(|| Error::Other("Table spec missing `rows` array".to_string()))?;

    let mut rows = Vec::with_capacity(row_arr.len());
    for row_val in row_arr {
        let is_header = row_val
            .get("is_header")
            .and_then(|b| b.as_bool())
            .unwrap_or(false);
        let cant_split = row_val
            .get("cant_split")
            .and_then(|b| b.as_bool())
            .unwrap_or(is_header);
        let cell_arr = row_val
            .get("cells")
            .and_then(|c| c.as_array())
            .ok_or_else(|| Error::Other("Table row missing `cells` array".to_string()))?;

        let mut cells = Vec::with_capacity(cell_arr.len());
        for cell_val in cell_arr {
            let text = cell_val
                .get("text")
                .and_then(|t| t.as_str())
                .unwrap_or("")
                .to_string();
            let span_i64 = cell_val
                .get("grid_span")
                .and_then(|g| g.as_i64())
                .unwrap_or(1)
                .clamp(1, i64::from(u16::MAX));
            let grid_span = u16::try_from(span_i64).unwrap_or(1);
            let shading_hex = cell_val
                .get("shading_hex")
                .and_then(|s| s.as_str())
                .filter(|s| !s.is_empty())
                .map(str::to_string);
            let alignment = match cell_val.get("align").and_then(|a| a.as_str()) {
                Some("center") => Alignment::Center,
                Some("right") => Alignment::Right,
                Some("justify") => Alignment::Justify,
                _ => Alignment::Left,
            };
            let bold = cell_val
                .get("bold")
                .and_then(|b| b.as_bool())
                .unwrap_or(false);
            let italic = cell_val
                .get("italic")
                .and_then(|b| b.as_bool())
                .unwrap_or(false);
            let color_hex = cell_val
                .get("color_hex")
                .and_then(|s| s.as_str())
                .filter(|s| !s.is_empty())
                .map(str::to_string);

            let mut p = Paragraph::from_text("");
            p.props = ParagraphProperties {
                alignment,
                widow_control: true,
                space_after: Twips(0),
                ..ParagraphProperties::default()
            };
            p.runs = vec![Run {
                props: RunProperties {
                    bold,
                    italic,
                    color_hex,
                    ..RunProperties::default()
                },
                content: InlineContent::Text(text),
            }];
            cells.push(TableCell {
                blocks: vec![Block::Paragraph(p)],
                grid_span,
                shading_hex,
            });
        }
        rows.push(TableRow {
            cells,
            is_header,
            cant_split,
        });
    }

    Ok(Table {
        id: Uuid::new_v4(),
        style_id,
        column_widths,
        rows,
    })
}

fn load_image_asset(
    image_path: &str,
    width_emu: f64,
    height_emu: f64,
) -> Result<(MediaFormat, Vec<u8>, Emu, Emu)> {
    if !width_emu.is_finite() || !height_emu.is_finite() || width_emu <= 0.0 || height_emu <= 0.0 {
        return Err(Error::Other(format!(
            "Image dimensions must be finite positive numbers in EMU, got ({width_emu}, {height_emu})"
        )));
    }
    let ext = Path::new(image_path)
        .extension()
        .and_then(|s| s.to_str())
        .ok_or_else(|| {
            Error::Other(format!(
                "Image path '{image_path}' is missing a file extension (.png, .jpg, .jpeg, .svg)"
            ))
        })?;
    let format = MediaFormat::from_extension(ext).ok_or_else(|| {
        Error::Other(format!(
            "Unsupported image format '.{ext}' for '{image_path}'; expected .png, .jpg, .jpeg, or .svg"
        ))
    })?;
    let bytes = std::fs::read(image_path)
        .map_err(|e| Error::Other(format!("Failed to read image '{image_path}': {e}")))?;
    let width = Emu(width_emu.round() as i64);
    let height = Emu(height_emu.round() as i64);
    Ok((format, bytes, width, height))
}

#[extendr]
impl RwordDoc {
    fn new() -> Self {
        Self {
            doc: Arc::new(Document::new()),
            base_pkg: None,
        }
    }

    fn read_docx(path: &str) -> Result<Self> {
        let (doc, pkg) = rword_ooxml::read_docx(path)
            .map_err(|e| Error::Other(format!("Failed to read docx '{path}': {e}")))?;
        Ok(Self {
            doc: Arc::new(doc),
            base_pkg: Some(Arc::new(pkg)),
        })
    }

    fn add_heading(&self, text: &str, level: i32) -> Result<Self> {
        if !(1..=9).contains(&level) {
            return Err(Error::Other(format!(
                "Heading level must be between 1 and 9, got {level}"
            )));
        }
        let mut next = self.clone();
        let mut p = Paragraph::from_text(text);
        p.props = ParagraphProperties {
            style_id: Some(format!("Heading{level}")),
            keep_next: true,
            widow_control: true,
            ..ParagraphProperties::default()
        };
        Arc::make_mut(&mut next.doc).push_paragraph(p);
        Ok(next)
    }

    fn add_paragraph(&self, text: &str, bold: bool, italic: bool) -> Self {
        let mut next = self.clone();
        let mut run = Run::text(text);
        run.props.bold = bold;
        run.props.italic = italic;
        let mut p = Paragraph::from_text("");
        p.runs = vec![run];
        Arc::make_mut(&mut next.doc).push_paragraph(p);
        next
    }

    fn add_table_matrix(
        &self,
        headers: Vec<String>,
        rows_flat: Vec<String>,
        n_cols: i32,
    ) -> Result<Self> {
        let table = build_table(headers, rows_flat, n_cols)?;
        let mut next = self.clone();
        Arc::make_mut(&mut next.doc).push_table(table);
        Ok(next)
    }

    fn add_bound_stat(&self, binding_id: &str, text: &str, alias: &str) -> Self {
        let mut next = self.clone();
        Arc::make_mut(&mut next.doc).push_sdt(SdtBlock {
            binding_id: binding_id.to_string(),
            alias: alias.to_string(),
            kind: BindingKind::InlineStat,
            content: vec![Block::Paragraph(Paragraph::from_text(text))],
        });
        next
    }

    fn add_bound_table_matrix(
        &self,
        binding_id: &str,
        alias: &str,
        headers: Vec<String>,
        rows_flat: Vec<String>,
        n_cols: i32,
    ) -> Result<Self> {
        let table = build_table(headers, rows_flat, n_cols)?;
        let mut next = self.clone();
        Arc::make_mut(&mut next.doc).push_sdt(SdtBlock {
            binding_id: binding_id.to_string(),
            alias: alias.to_string(),
            kind: BindingKind::Table,
            content: vec![Block::Table(table)],
        });
        Ok(next)
    }

    fn add_table_spec_json(&self, spec_json: &str) -> Result<Self> {
        let table = table_from_spec_json(spec_json)?;
        let mut next = self.clone();
        Arc::make_mut(&mut next.doc).push_table(table);
        Ok(next)
    }

    fn add_bound_table_spec_json(
        &self,
        binding_id: &str,
        alias: &str,
        spec_json: &str,
    ) -> Result<Self> {
        let table = table_from_spec_json(spec_json)?;
        let mut next = self.clone();
        Arc::make_mut(&mut next.doc).push_sdt(SdtBlock {
            binding_id: binding_id.to_string(),
            alias: alias.to_string(),
            kind: BindingKind::Table,
            content: vec![Block::Table(table)],
        });
        Ok(next)
    }

    fn add_bound_image(
        &self,
        binding_id: &str,
        alias: &str,
        image_path: &str,
        width_emu: f64,
        height_emu: f64,
        alt_text: &str,
    ) -> Result<Self> {
        let (format, bytes, width, height) = load_image_asset(image_path, width_emu, height_emu)?;
        let mut next = self.clone();
        let pkg_arc = next
            .base_pkg
            .get_or_insert_with(|| Arc::new(OpcPackage::default()));
        let pkg = Arc::make_mut(pkg_arc);
        if !pkg.parts.contains_key("[Content_Types].xml") {
            pkg.set_utf8(
                "[Content_Types].xml",
                rword_ooxml::writer::CONTENT_TYPES_XML,
            );
        }
        if !pkg.parts.contains_key("_rels/.rels") {
            pkg.set_utf8("_rels/.rels", rword_ooxml::writer::ROOT_RELS_XML);
        }
        let (rel_id, media_part) =
            rword_ooxml::embed_media_asset(pkg, format, bytes.clone(), Some(binding_id))
                .map_err(|e| Error::Other(format!("Failed to embed image '{image_path}': {e}")))?;
        let doc = Arc::make_mut(&mut next.doc);
        doc.media.push(EmbeddedMedia {
            rel_id: rel_id.clone(),
            media_part,
            format,
            bytes,
        });
        let mut p = Paragraph::from_text("");
        p.runs = vec![Run {
            props: RunProperties::default(),
            content: InlineContent::InlineImage {
                rel_id,
                width,
                height,
                alt_text: alt_text.to_string(),
            },
        }];
        doc.push_sdt(SdtBlock {
            binding_id: binding_id.to_string(),
            alias: alias.to_string(),
            kind: BindingKind::Plot,
            content: vec![Block::Paragraph(p)],
        });
        Ok(next)
    }

    fn save(&self, path: &str) -> Result<()> {
        rword_ooxml::write_docx(&self.doc, self.base_pkg.as_deref(), path)
            .map_err(|e| Error::Other(format!("Failed to write docx '{path}': {e}")))
    }

    fn stats(&self) -> List {
        list!(
            paragraphs = self.doc.paragraph_count() as i32,
            tables = self.doc.table_count() as i32,
            bindings = self.doc.binding_count() as i32,
            words = self.doc.word_count() as i32,
            pages = self.doc.estimated_pages() as i32
        )
    }
}

/// Surgically refresh tagged `<w:sdt>` statistical text bindings in-place without touching prose or redlines.
#[extendr]
fn rword_refresh_text_json(path: &str, output_path: &str, updates_json: &str) -> Result<i32> {
    let updates: BTreeMap<String, String> = serde_json::from_str(updates_json)
        .map_err(|e| Error::Other(format!("Invalid updates JSON: {e}")))?;
    let mut pkg = rword_ooxml::read_package(path)
        .map_err(|e| Error::Other(format!("Failed to read '{path}': {e}")))?;
    let matched = rword_ooxml::refresh_text_bindings(&mut pkg, &updates)
        .map_err(|e| Error::Other(format!("Surgical refresh failed: {e}")))?;
    rword_ooxml::write_package(&pkg, output_path)
        .map_err(|e| Error::Other(format!("Failed to write '{output_path}': {e}")))?;
    Ok(matched as i32)
}

/// Extract all Track Changes (<w:ins>, <w:del>) and comments as JSON.
#[extendr]
fn rword_pull_redlines_json(path: &str) -> Result<String> {
    let pkg = rword_ooxml::read_package(path)
        .map_err(|e| Error::Other(format!("Failed to read '{path}': {e}")))?;
    let events = rword_ooxml::extract_redlines(&pkg)
        .map_err(|e| Error::Other(format!("Redline extraction failed: {e}")))?;
    serde_json::to_string(&events).map_err(|e| Error::Other(e.to_string()))
}

/// Scan multiple .docx files in parallel using rayon + regex and return JSON array.
#[extendr]
fn rword_scan_corpus_json(paths: Vec<String>, pattern: &str) -> Result<String> {
    let path_bufs: Vec<PathBuf> = paths.into_iter().map(PathBuf::from).collect();
    let pat = if pattern.is_empty() {
        None
    } else {
        Some(pattern)
    };
    let rows = rword_analytics::scan_corpus_parallel(&path_bufs, pat)
        .map_err(|e| Error::Other(e.to_string()))?;
    serde_json::to_string(&rows).map_err(|e| Error::Other(e.to_string()))
}

/// Embed a tamper-evident SHA-256 provenance seal into customXml/rword-provenance.xml.
#[extendr]
fn rword_seal_docx(
    path: &str,
    output_path: &str,
    r_version: &str,
    source_note: &str,
) -> Result<String> {
    let mut pkg = rword_ooxml::read_package(path)
        .map_err(|e| Error::Other(format!("Failed to read '{path}': {e}")))?;
    let seal = rword_ooxml::seal_package(&mut pkg, r_version, source_note)
        .map_err(|e| Error::Other(e.to_string()))?;
    rword_ooxml::write_package(&pkg, output_path)
        .map_err(|e| Error::Other(format!("Failed to write '{output_path}': {e}")))?;
    serde_json::to_string(&seal).map_err(|e| Error::Other(e.to_string()))
}

/// Verify an embedded SHA-256 provenance seal and return JSON status.
#[extendr]
fn rword_verify_seal_docx(path: &str) -> Result<String> {
    let pkg = rword_ooxml::read_package(path)
        .map_err(|e| Error::Other(format!("Failed to read '{path}': {e}")))?;
    let (intact, seal) =
        rword_ooxml::verify_package_seal(&pkg).map_err(|e| Error::Other(e.to_string()))?;
    let out = serde_json::json!({ "intact": intact, "seal": seal });
    serde_json::to_string(&out).map_err(|e| Error::Other(e.to_string()))
}

/// Sanitize a .docx file by stripping deletions, comments, and core author PII.
#[extendr]
fn rword_sanitize_docx(path: &str, output_path: &str) -> Result<i32> {
    let mut pkg = rword_ooxml::read_package(path)
        .map_err(|e| Error::Other(format!("Failed to read '{path}': {e}")))?;
    let removed =
        rword_ooxml::sanitize_package(&mut pkg).map_err(|e| Error::Other(e.to_string()))?;
    rword_ooxml::write_package(&pkg, output_path)
        .map_err(|e| Error::Other(format!("Failed to write '{output_path}': {e}")))?;
    Ok(removed as i32)
}

/// Run font-determinism & review-readiness preflight checks and return JSON report.
#[extendr]
fn rword_preflight_json(path: &str) -> Result<String> {
    let pkg = rword_ooxml::read_package(path)
        .map_err(|e| Error::Other(format!("Failed to read '{path}': {e}")))?;
    let report = rword_ooxml::preflight_package(&pkg).map_err(|e| Error::Other(e.to_string()))?;
    serde_json::to_string(&report).map_err(|e| Error::Other(e.to_string()))
}

/// Surgically refresh a tagged `<w:sdt>` table control in-place without disturbing prose or redlines.
#[extendr]
fn rword_refresh_table_matrix(
    path: &str,
    output_path: &str,
    binding_id: &str,
    headers: Vec<String>,
    rows_flat: Vec<String>,
    n_cols: i32,
) -> Result<i32> {
    let table = build_table(headers, rows_flat, n_cols)?;
    let mut updates = BTreeMap::new();
    updates.insert(binding_id.to_string(), vec![Block::Table(table)]);
    let mut pkg = rword_ooxml::read_package(path)
        .map_err(|e| Error::Other(format!("Failed to read '{path}': {e}")))?;
    let matched = rword_ooxml::refresh_sdt_bindings(&mut pkg, &updates)
        .map_err(|e| Error::Other(format!("Table surgical refresh failed: {e}")))?;
    rword_ooxml::write_package(&pkg, output_path)
        .map_err(|e| Error::Other(format!("Failed to write '{output_path}': {e}")))?;
    Ok(matched as i32)
}

/// Compute lowercase hex SHA-256 digest of a file on disk using Rust `sha2`.
#[extendr]
fn rword_file_sha256(path: &str) -> Result<String> {
    rword_ooxml::file_sha256(path)
        .map_err(|e| Error::Other(format!("Failed to hash '{path}': {e}")))
}

/// Send a JSON control-channel command to a live WordCraft sidecar with optional control_key auth.
#[extendr]
fn wordcraft_control_send(
    port: i32,
    method: &str,
    params_json: &str,
    control_key: &str,
) -> Result<String> {
    let port_u16 =
        u16::try_from(port).map_err(|_| Error::Other(format!("Invalid TCP port: {port}")))?;
    let key = if control_key.is_empty() {
        None
    } else {
        Some(control_key.to_string())
    };
    let mut session = WordCraftSession::localhost(port_u16, key);
    session
        .send_raw_json(method, params_json)
        .map_err(|e| Error::Other(format!("WordCraft control error on port {port_u16}: {e}")))
}

/// Index an R script via `tree-sitter-r` and return its bidirectional SourceMap JSON.
#[extendr]
fn rword_index_script_json(script_path: &str) -> Result<String> {
    let source = std::fs::read_to_string(script_path)
        .map_err(|e| Error::Other(format!("Failed to read script '{script_path}': {e}")))?;
    let sm = rword_sync::index_r_script(script_path, &source, 0)
        .map_err(|e| Error::Other(format!("tree-sitter-r index failed: {e}")))?;
    serde_json::to_string(&sm).map_err(|e| Error::Other(e.to_string()))
}

/// Diff two versions of an R script and return JSON array of dirty `binding_id`s.
#[extendr]
fn rword_diff_script_bindings_json(file: &str, old_src: &str, new_src: &str) -> Result<String> {
    let dirty = rword_sync::diff_dirty_bindings(file, old_src, new_src)
        .map_err(|e| Error::Other(format!("AST diff failed: {e}")))?;
    serde_json::to_string(&dirty).map_err(|e| Error::Other(e.to_string()))
}

/// Compute (and optionally apply to disk) a lens-checked reverse AST patch from a WordCraft viewer mutation.
#[extendr]
fn rword_apply_viewer_mutation_json(
    script_path: &str,
    mutation_json: &str,
    expected_expr_hash: &str,
    write_disk: bool,
) -> Result<String> {
    let source = std::fs::read_to_string(script_path)
        .map_err(|e| Error::Other(format!("Failed to read script '{script_path}': {e}")))?;
    let mutation: ViewerMutation = serde_json::from_str(mutation_json)
        .map_err(|e| Error::Other(format!("Invalid ViewerMutation JSON: {e}")))?;
    let mut guard = SyncEpochGuard::new();
    let expected = if expected_expr_hash.is_empty() {
        None
    } else {
        Some(expected_expr_hash)
    };
    let outcome =
        rword_sync::apply_viewer_mutation(script_path, &source, &mutation, expected, &mut guard)
            .map_err(|e| Error::Other(format!("Reverse AST patch failed: {e}")))?;

    if write_disk && let rword_sync::PatchOutcome::Applied { ref new_source, .. } = outcome {
        std::fs::write(script_path, new_source)
            .map_err(|e| Error::Other(format!("Failed to write patched script: {e}")))?;
    }
    serde_json::to_string(&outcome).map_err(|e| Error::Other(e.to_string()))
}

/// Embed a bidirectional SourceMap JSON inside `customXml/rword-sourcemap.xml` of a `.docx`.
#[extendr]
fn rword_embed_sourcemap_docx(
    docx_path: &str,
    output_path: &str,
    sourcemap_json: &str,
) -> Result<bool> {
    let mut pkg = rword_ooxml::read_package(docx_path)
        .map_err(|e| Error::Other(format!("Failed to read '{docx_path}': {e}")))?;
    rword_ooxml::write_sourcemap_json(&mut pkg, sourcemap_json);
    rword_ooxml::write_package(&pkg, output_path)
        .map_err(|e| Error::Other(format!("Failed to write '{output_path}': {e}")))?;
    Ok(true)
}

/// Read embedded `customXml/rword-sourcemap.xml` JSON from a `.docx`.
#[extendr]
fn rword_read_sourcemap_docx(docx_path: &str) -> Result<String> {
    let pkg = rword_ooxml::read_package(docx_path)
        .map_err(|e| Error::Other(format!("Failed to read '{docx_path}': {e}")))?;
    rword_ooxml::read_sourcemap_json(&pkg)
        .map_err(|e| Error::Other(format!("Failed to read sourcemap: {e}")))
}

/// Surgically refresh a bound `<w:sdt>` plot control with a new DrawingML image file.
#[allow(clippy::too_many_arguments)]
#[extendr]
fn rword_refresh_plot_file(
    path: &str,
    output_path: &str,
    binding_id: &str,
    alias: &str,
    image_path: &str,
    width_emu: f64,
    height_emu: f64,
    alt_text: &str,
) -> Result<i32> {
    let (format, bytes, width, height) = load_image_asset(image_path, width_emu, height_emu)?;
    let bound = BoundImage {
        binding_id: binding_id.to_string(),
        alias: alias.to_string(),
        format,
        bytes,
        width,
        height,
        alt_text: alt_text.to_string(),
    };
    let mut updates = BTreeMap::new();
    updates.insert(binding_id.to_string(), bound);

    let mut pkg = rword_ooxml::read_package(path)
        .map_err(|e| Error::Other(format!("Failed to read '{path}': {e}")))?;
    let matched = rword_ooxml::refresh_image_bindings(&mut pkg, &updates)
        .map_err(|e| Error::Other(format!("Plot surgical refresh failed: {e}")))?;
    rword_ooxml::write_package(&pkg, output_path)
        .map_err(|e| Error::Other(format!("Failed to write '{output_path}': {e}")))?;
    Ok(i32::try_from(matched).unwrap_or(i32::MAX))
}

/// Generate a unified diff patch targeting an R/Quarto/Rmd source file from `.docx` redlines.
#[extendr]
fn rword_pull_redlines_patch_json(docx_path: &str, source_path: &str) -> Result<String> {
    let pkg = rword_ooxml::read_package(docx_path)
        .map_err(|e| Error::Other(format!("Failed to read '{docx_path}': {e}")))?;
    let events = rword_ooxml::extract_redlines(&pkg)
        .map_err(|e| Error::Other(format!("Redline extraction failed: {e}")))?;
    let source_text = std::fs::read_to_string(source_path)
        .map_err(|e| Error::Other(format!("Failed to read source '{source_path}': {e}")))?;
    let patch = rword_ooxml::generate_redline_patch(source_path, &source_text, &events);
    serde_json::to_string(&patch).map_err(|e| Error::Other(e.to_string()))
}

/// Scan a batch of `.docx` files in parallel and return full columnar + relational `CorpusScanBundle` JSON.
#[extendr]
fn rword_scan_corpus_columnar_json(
    paths: Vec<String>,
    pattern: &str,
    include_tables: bool,
    include_redlines: bool,
    include_bindings: bool,
) -> Result<String> {
    let path_bufs: Vec<PathBuf> = paths.into_iter().map(PathBuf::from).collect();
    let options = CorpusScanOptions {
        pattern: (!pattern.is_empty()).then(|| pattern.to_string()),
        extract_tables: include_tables,
        extract_redlines: include_redlines,
        extract_bindings: include_bindings,
        ..CorpusScanOptions::default()
    };
    let bundle = rword_analytics::scan_corpus_columnar(&path_bufs, &options)
        .map_err(|e| Error::Other(e.to_string()))?;
    serde_json::to_string(&bundle).map_err(|e| Error::Other(e.to_string()))
}

/// Embed a schema v2 SHA-256 GxP provenance seal including optional renv.lock and sessionInfo digests.
#[extendr]
fn rword_seal_docx_with_env(
    path: &str,
    output_path: &str,
    r_version: &str,
    source_note: &str,
    renv_lock_sha256: &str,
    session_info_sha256: &str,
) -> Result<String> {
    let mut pkg = rword_ooxml::read_package(path)
        .map_err(|e| Error::Other(format!("Failed to read '{path}': {e}")))?;
    let renv_opt = (!renv_lock_sha256.is_empty()).then(|| renv_lock_sha256.to_string());
    let sess_opt = (!session_info_sha256.is_empty()).then(|| session_info_sha256.to_string());
    let seal =
        rword_ooxml::seal_package_with_env(&mut pkg, r_version, source_note, renv_opt, sess_opt)
            .map_err(|e| Error::Other(e.to_string()))?;
    rword_ooxml::write_package(&pkg, output_path)
        .map_err(|e| Error::Other(format!("Failed to write '{output_path}': {e}")))?;
    serde_json::to_string(&seal).map_err(|e| Error::Other(e.to_string()))
}

/// Sanitize a `.docx` file with configurable `SanitizeOptions` and return JSON `SanitizeReport`.
#[allow(clippy::too_many_arguments)]
#[extendr]
fn rword_sanitize_docx_options(
    path: &str,
    output_path: &str,
    strip_deletions: bool,
    accept_insertions: bool,
    strip_format_changes: bool,
    strip_comments: bool,
    strip_core_props: bool,
    strip_hidden_text: bool,
) -> Result<String> {
    let opts = SanitizeOptions {
        strip_deletions,
        accept_insertions,
        strip_format_changes,
        strip_comments,
        strip_core_props,
        strip_hidden_text,
        redact_text_pii: false,
    };
    let mut pkg = rword_ooxml::read_package(path)
        .map_err(|e| Error::Other(format!("Failed to read '{path}': {e}")))?;
    let report = rword_ooxml::sanitize_package_with_options(&mut pkg, opts)
        .map_err(|e| Error::Other(e.to_string()))?;
    rword_ooxml::write_package(&pkg, output_path)
        .map_err(|e| Error::Other(format!("Failed to write '{output_path}': {e}")))?;
    serde_json::to_string(&report).map_err(|e| Error::Other(e.to_string()))
}

/// Sanitize a `.docx` file including optional body-text PII redaction and custom regex.
#[allow(clippy::too_many_arguments)]
#[extendr]
fn rword_sanitize_docx_full(
    path: &str,
    output_path: &str,
    strip_deletions: bool,
    accept_insertions: bool,
    strip_format_changes: bool,
    strip_comments: bool,
    strip_core_props: bool,
    strip_hidden_text: bool,
    redact_text_pii: bool,
    pii_pattern: &str,
    pii_replacement: &str,
) -> Result<String> {
    let opts = SanitizeOptions {
        strip_deletions,
        accept_insertions,
        strip_format_changes,
        strip_comments,
        strip_core_props,
        strip_hidden_text,
        redact_text_pii,
    };
    let custom_pattern = if pii_pattern.trim().is_empty() {
        None
    } else {
        Some(pii_pattern)
    };
    let mut pkg = rword_ooxml::read_package(path)
        .map_err(|e| Error::Other(format!("Failed to read '{path}': {e}")))?;
    let report =
        rword_ooxml::sanitize_package_full(&mut pkg, opts, custom_pattern, pii_replacement)
            .map_err(|e| Error::Other(e.to_string()))?;
    rword_ooxml::write_package(&pkg, output_path)
        .map_err(|e| Error::Other(format!("Failed to write '{output_path}': {e}")))?;
    serde_json::to_string(&report).map_err(|e| Error::Other(e.to_string()))
}

/// Update an existing top-level paragraph block's text and basic run styling in-place.
#[extendr]
fn rword_update_paragraph_docx(
    path: &str,
    block_index: i32,
    new_text: &str,
    bold: bool,
    italic: bool,
) -> Result<bool> {
    let idx = usize::try_from(block_index).map_err(|_| {
        Error::Other(format!(
            "block_index must be non-negative, got {block_index}"
        ))
    })?;
    let (mut doc, pkg) = rword_ooxml::read_docx(Path::new(path))
        .map_err(|e| Error::Other(format!("Failed to read '{path}': {e}")))?;
    let Some(Block::Paragraph(p)) = doc.blocks.get_mut(idx) else {
        return Err(Error::Other(format!(
            "Block index {idx} is not an editable paragraph."
        )));
    };
    p.runs = vec![Run {
        props: RunProperties {
            bold,
            italic,
            ..RunProperties::default()
        },
        content: InlineContent::Text(new_text.to_string()),
    }];
    rword_ooxml::write_docx(&doc, Some(&pkg), Path::new(path))
        .map_err(|e| Error::Other(format!("Failed to write '{path}': {e}")))?;
    Ok(true)
}

/// Remove a top-level paragraph block at `block_index` from an existing `.docx` file.
#[extendr]
fn rword_delete_paragraph_docx(path: &str, block_index: i32) -> Result<bool> {
    let idx = usize::try_from(block_index).map_err(|_| {
        Error::Other(format!(
            "block_index must be non-negative, got {block_index}"
        ))
    })?;
    let (mut doc, pkg) = rword_ooxml::read_docx(Path::new(path))
        .map_err(|e| Error::Other(format!("Failed to read '{path}': {e}")))?;
    if !matches!(doc.blocks.get(idx), Some(Block::Paragraph(_))) {
        return Err(Error::Other(format!(
            "Block index {idx} is not a deletable paragraph."
        )));
    }
    doc.blocks.remove(idx);
    rword_ooxml::write_docx(&doc, Some(&pkg), Path::new(path))
        .map_err(|e| Error::Other(format!("Failed to write '{path}': {e}")))?;
    Ok(true)
}

fn remove_sdt_blocks_by_id(blocks: &mut Vec<Block>, target_id: &str) -> usize {
    let mut removed = 0usize;
    let mut idx = 0usize;
    while idx < blocks.len() {
        let is_match = matches!(&blocks[idx], Block::Sdt(sdt) if sdt.binding_id == target_id);
        if is_match {
            blocks.remove(idx);
            removed += 1;
            continue;
        }
        match &mut blocks[idx] {
            Block::Sdt(sdt) => {
                removed += remove_sdt_blocks_by_id(&mut sdt.content, target_id);
            }
            Block::Table(tbl) => {
                for row in &mut tbl.rows {
                    for cell in &mut row.cells {
                        removed += remove_sdt_blocks_by_id(&mut cell.blocks, target_id);
                    }
                }
            }
            Block::Paragraph(_) => {}
        }
        idx += 1;
    }
    removed
}

/// Remove bound `<w:sdt>` Content Controls matching `binding_id` from an existing `.docx` file.
#[extendr]
fn rword_remove_binding_docx(path: &str, binding_id: &str) -> Result<bool> {
    let bid = binding_id.trim();
    if bid.is_empty() {
        return Err(Error::Other(
            "`binding_id` must be a non-empty scalar string.".to_string(),
        ));
    }
    let (mut doc, pkg) = rword_ooxml::read_docx(Path::new(path))
        .map_err(|e| Error::Other(format!("Failed to read '{path}': {e}")))?;
    let removed = remove_sdt_blocks_by_id(&mut doc.blocks, bid);
    if removed == 0 {
        return Ok(false);
    }
    rword_ooxml::write_docx(&doc, Some(&pkg), Path::new(path))
        .map_err(|e| Error::Other(format!("Failed to write '{path}': {e}")))?;
    Ok(true)
}

/// Export a `.docx` document to PDF via headless `wordcraft-cli`.
#[extendr]
fn wordcraft_cli_export_pdf(input_path: &str, output_path: &str, profile: &str) -> Result<bool> {
    let pdf_profile = match profile.trim().to_ascii_lowercase().as_str() {
        "standard" => PdfProfile::Standard,
        "pdf-a" => PdfProfile::PdfA,
        "pdf-ua" => PdfProfile::PdfUa,
        other => {
            return Err(Error::Other(format!(
                "Invalid PDF profile '{other}'; expected 'standard', 'pdf-a', or 'pdf-ua'"
            )));
        }
    };
    WordCraftCli::new()
        .export_pdf(Path::new(input_path), Path::new(output_path), pdf_profile)
        .map_err(|e| Error::Other(format!("wordcraft-cli PDF export failed: {e}")))?;
    Ok(true)
}

/// Pull the selected table from a live WordCraft session as structured JSON (`PulledTable`).
#[extendr]
fn wordcraft_pull_table_json(port: i32, control_key: &str) -> Result<String> {
    let port_u16 =
        u16::try_from(port).map_err(|_| Error::Other(format!("Invalid TCP port: {port}")))?;
    let key = (!control_key.is_empty()).then(|| control_key.to_string());
    let mut session = WordCraftSession::localhost(port_u16, key);
    let pulled = session.pull_table_structured().map_err(|e| {
        Error::Other(format!(
            "WordCraft pull_table error on port {port_u16}: {e}"
        ))
    })?;
    serde_json::to_string(&pulled).map_err(|e| Error::Other(e.to_string()))
}

/// Surgically refresh a bound `<w:sdt>` table control from an `rword_table_spec` JSON payload.
#[extendr]
fn rword_refresh_table_spec_json(
    path: &str,
    output_path: &str,
    binding_id: &str,
    spec_json: &str,
) -> Result<i32> {
    let table = table_from_spec_json(spec_json)?;
    let mut updates = BTreeMap::new();
    updates.insert(binding_id.to_string(), vec![Block::Table(table)]);
    let mut pkg = rword_ooxml::read_package(path)
        .map_err(|e| Error::Other(format!("Failed to read '{path}': {e}")))?;
    let matched = rword_ooxml::refresh_sdt_bindings(&mut pkg, &updates)
        .map_err(|e| Error::Other(format!("Table spec surgical refresh failed: {e}")))?;
    rword_ooxml::write_package(&pkg, output_path)
        .map_err(|e| Error::Other(format!("Failed to write '{output_path}': {e}")))?;
    Ok(i32::try_from(matched).unwrap_or(i32::MAX))
}

/// Generate a Word-compatible Track Changes comparison `.docx` between two `.docx` files.
#[extendr]
fn rword_diff_docx(
    old_path: &str,
    new_path: &str,
    output_path: &str,
    author: &str,
) -> Result<String> {
    let summary = rword_ooxml::diff_docx(old_path, new_path, output_path, author)
        .map_err(|e| Error::Other(format!("rword_diff failed: {e}")))?;
    serde_json::to_string(&summary).map_err(|e| Error::Other(e.to_string()))
}

/// Auto-wrap untagged top-level `<w:tbl>` elements in `<w:sdt>` controls and optionally embed a source map.
#[extendr]
fn rword_auto_tag_docx_file(path: &str, output_path: &str, source_path: &str) -> Result<String> {
    let mut pkg = rword_ooxml::read_package(path)
        .map_err(|e| Error::Other(format!("Failed to read '{path}': {e}")))?;
    let tagged = rword_ooxml::auto_tag_sdt_tables(&mut pkg)
        .map_err(|e| Error::Other(format!("Auto-tagging failed: {e}")))?;
    if !source_path.trim().is_empty() {
        let sm_json = if source_path.to_ascii_lowercase().ends_with(".r")
            && let Ok(src) = std::fs::read_to_string(source_path)
            && let Ok(sm) = rword_sync::index_r_script(source_path, &src, 0)
            && let Ok(js) = serde_json::to_string(&sm)
        {
            js
        } else {
            serde_json::json!({
                "source_path": source_path,
                "tagged_bindings": tagged,
            })
            .to_string()
        };
        rword_ooxml::write_sourcemap_json(&mut pkg, &sm_json);
    }
    rword_ooxml::write_package(&pkg, output_path)
        .map_err(|e| Error::Other(format!("Failed to write '{output_path}': {e}")))?;
    Ok(serde_json::json!({ "tagged_bindings": tagged }).to_string())
}

/// Recalculate unlocked fields in a `.docx` via headless `wordcraft-cli`.
#[extendr]
fn wordcraft_cli_recalculate_fields(input_path: &str, output_path: &str) -> Result<bool> {
    WordCraftCli::new()
        .recalculate_fields(Path::new(input_path), Path::new(output_path))
        .map_err(|e| Error::Other(format!("wordcraft-cli field recalculation failed: {e}")))?;
    Ok(true)
}

/// Non-blocking debounced filesystem watcher + SHA-256 echo-guard exposed to R `later` loops.
#[extendr]
pub struct RwordWatcher {
    watcher: ScriptWatcher,
    guard: SyncEpochGuard,
}

#[extendr]
impl RwordWatcher {
    fn start(path: &str, debounce_ms: i32) -> Result<Self> {
        let ms = u64::try_from(debounce_ms).map_err(|_| {
            Error::Other(format!(
                "debounce_ms must be non-negative, got {debounce_ms}"
            ))
        })?;
        let watcher = ScriptWatcher::watch_path(path, ms)
            .map_err(|e| Error::Other(format!("Failed to watch '{path}': {e}")))?;
        Ok(Self {
            watcher,
            guard: SyncEpochGuard::new(),
        })
    }

    fn drain_events_json(&self) -> Result<String> {
        let events = self.watcher.drain_events();
        serde_json::to_string(&events).map_err(|e| Error::Other(e.to_string()))
    }

    fn record_reverse_write(&mut self, path: &str, content: &str) -> List {
        let (epoch, sha256) = self.guard.record_reverse_write(path, content);
        let epoch_i32 = i32::try_from(epoch).unwrap_or(i32::MAX);
        list!(epoch = epoch_i32, sha256 = sha256)
    }

    fn should_ignore_disk_event(&mut self, path: &str, content: &str) -> bool {
        self.guard
            .should_ignore_disk_event(std::path::Path::new(path), content)
    }
}

/// Render a `.docx` document as a self-contained HTML5 page with optional inspector panels.
#[extendr]
fn rword_render_html(path: &str, include_inspector: bool) -> Result<String> {
    rword_ooxml::render_docx_to_html(Path::new(path), include_inspector)
        .map_err(|e| Error::Other(format!("Failed to render '{path}' to HTML: {e}")))
}

/// Build a structured JSON snapshot of a `.docx` file for the interactive Shiny / RStudio GUI.
#[extendr]
fn rword_gui_snapshot_json(path: &str) -> Result<String> {
    rword_ooxml::docx_gui_snapshot_json(Path::new(path))
        .map_err(|e| Error::Other(format!("Failed to build GUI snapshot for '{path}': {e}")))
}

extendr_module! {
    mod rword;
    impl RwordDoc;
    impl RwordWatcher;
    fn rword_refresh_text_json;
    fn rword_refresh_table_matrix;
    fn rword_refresh_table_spec_json;
    fn rword_refresh_plot_file;
    fn rword_file_sha256;
    fn rword_diff_docx;
    fn rword_auto_tag_docx_file;
    fn rword_pull_redlines_json;
    fn rword_pull_redlines_patch_json;
    fn rword_scan_corpus_json;
    fn rword_scan_corpus_columnar_json;
    fn rword_seal_docx;
    fn rword_seal_docx_with_env;
    fn rword_verify_seal_docx;
    fn rword_sanitize_docx;
    fn rword_sanitize_docx_options;
    fn rword_sanitize_docx_full;
    fn rword_update_paragraph_docx;
    fn rword_delete_paragraph_docx;
    fn rword_remove_binding_docx;
    fn rword_preflight_json;
    fn rword_render_html;
    fn rword_gui_snapshot_json;
    fn wordcraft_control_send;
    fn wordcraft_cli_export_pdf;
    fn wordcraft_cli_recalculate_fields;
    fn wordcraft_pull_table_json;
    fn rword_index_script_json;
    fn rword_diff_script_bindings_json;
    fn rword_apply_viewer_mutation_json;
    fn rword_embed_sourcemap_docx;
    fn rword_read_sourcemap_docx;
}
