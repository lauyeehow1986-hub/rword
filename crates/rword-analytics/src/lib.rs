//! Parallel multi-document `.docx` corpus analytics powered by `rayon` + `regex` + `rword-ooxml`.
//! Enables scanning hundreds or thousands of Word documents directly from `R` in milliseconds.

#![deny(unsafe_code)]

pub mod model;

pub use model::{
    BindingValueSummary, ColumnSchema, CorpusColumnarTable, CorpusRedlineRow, CorpusRegexMatchRow,
    CorpusScanBundle, CorpusScanOptions, CorpusScanRow, CorpusTableRow, RedlineTally,
    RegexMatchContext, TableExtractSummary,
};

use rayon::prelude::*;
use regex::Regex;
use rword_core::{
    BindingKind, Block, InlineContent, RedlineEvent, RedlineKind, SdtBlock, Table, TableCell,
};
use std::path::{Path, PathBuf};
use thiserror::Error;

const MAX_SDT_PREVIEW_CHARS: usize = 512;

#[derive(Debug, Error)]
pub enum AnalyticsError {
    #[error("invalid regular expression '{pattern}': {source}")]
    InvalidRegex {
        pattern: String,
        #[source]
        source: regex::Error,
    },
}

pub type AnalyticsResult<T> = Result<T, AnalyticsError>;

struct FileScanOutput {
    row: CorpusScanRow,
    tables: Vec<CorpusTableRow>,
    redlines: Vec<CorpusRedlineRow>,
    bindings: Vec<BindingValueSummary>,
    regex_matches: Vec<CorpusRegexMatchRow>,
}

struct BlockExtractState<'a> {
    path: &'a str,
    extract_tables: bool,
    extract_bindings: bool,
    table_counter: usize,
    binding_ids: Vec<String>,
    bindings: Vec<BindingValueSummary>,
    table_summaries: Vec<TableExtractSummary>,
    table_rows: Vec<CorpusTableRow>,
}

/// Scan an arbitrary batch of `.docx` paths in parallel across CPU cores.
/// Per-file read/XML failures are captured cleanly inside `CorpusScanRow::error`
/// rather than aborting the entire batch.
pub fn scan_corpus_parallel(
    paths: &[PathBuf],
    pattern: Option<&str>,
) -> AnalyticsResult<Vec<CorpusScanRow>> {
    let options = CorpusScanOptions {
        pattern: pattern.map(ToString::to_string),
        extract_tables: false,
        extract_redlines: false,
        extract_bindings: false,
        ..CorpusScanOptions::default()
    };
    let compiled = compile_pattern(options.pattern.as_deref())?;
    Ok(paths
        .par_iter()
        .map(|path| scan_single_docx(path, compiled.as_ref(), &options).row)
        .collect())
}

/// Scan a batch of `.docx` files in parallel and return both row-oriented summaries,
/// an `Arrow`-ready columnar `CorpusColumnarTable`, and relational child tables for
/// extracted tables, redlines/comments, bound `<w:sdt>` controls, and regex contexts.
pub fn scan_corpus_columnar(
    paths: &[PathBuf],
    options: &CorpusScanOptions,
) -> AnalyticsResult<CorpusScanBundle> {
    let compiled = compile_pattern(options.pattern.as_deref())?;
    let per_file: Vec<FileScanOutput> = paths
        .par_iter()
        .map(|path| scan_single_docx(path, compiled.as_ref(), options))
        .collect();

    let mut rows = Vec::with_capacity(per_file.len());
    let mut tables = Vec::new();
    let mut redlines = Vec::new();
    let mut bindings = Vec::new();
    let mut regex_matches = Vec::new();

    for item in per_file {
        rows.push(item.row);
        tables.extend(item.tables);
        redlines.extend(item.redlines);
        bindings.extend(item.bindings);
        regex_matches.extend(item.regex_matches);
    }

    let summary_table = CorpusColumnarTable::from_rows(&rows);
    Ok(CorpusScanBundle {
        rows,
        summary_table,
        tables,
        redlines,
        bindings,
        regex_matches,
    })
}

fn compile_pattern(pattern: Option<&str>) -> AnalyticsResult<Option<Regex>> {
    match pattern {
        Some(p) if !p.is_empty() => {
            Regex::new(p)
                .map(Some)
                .map_err(|source| AnalyticsError::InvalidRegex {
                    pattern: p.to_string(),
                    source,
                })
        }
        _ => Ok(None),
    }
}

fn scan_single_docx(
    path: &Path,
    re: Option<&Regex>,
    options: &CorpusScanOptions,
) -> FileScanOutput {
    let path_str = path.to_string_lossy().to_string();
    let (doc, pkg) = match rword_ooxml::read_docx(path) {
        Ok(loaded) => loaded,
        Err(e) => return error_file_output(path_str, e.to_string()),
    };

    let redline_events = rword_ooxml::extract_redlines(&pkg).unwrap_or_default();
    let (redline_summary, redlines) =
        summarize_redlines(&path_str, &redline_events, options.extract_redlines);

    let mut block_state = BlockExtractState {
        path: &path_str,
        extract_tables: options.extract_tables,
        extract_bindings: options.extract_bindings,
        table_counter: 0,
        binding_ids: Vec::new(),
        bindings: Vec::new(),
        table_summaries: Vec::new(),
        table_rows: Vec::new(),
    };
    extract_blocks_recursive(&doc.blocks, None, &mut block_state);

    let (regex_hits, regex_contexts, regex_matches) =
        extract_regex_hits(&path_str, &doc.blocks, re, options);

    let BlockExtractState {
        binding_ids,
        bindings,
        table_summaries,
        table_rows,
        ..
    } = block_state;

    let row = CorpusScanRow {
        path: path_str,
        ok: true,
        error: None,
        paragraphs: doc.paragraph_count(),
        tables: doc.table_count(),
        bindings: doc.binding_count(),
        words: doc.word_count(),
        insertions: redline_summary.insertions,
        deletions: redline_summary.deletions,
        comments: redline_summary.comments,
        regex_hits,
        document_sha256: pkg.sha256_part("word/document.xml"),
        format_changes: redline_summary.format_changes,
        unresolved_comments: redline_summary.unresolved_comments,
        binding_ids,
        regex_contexts,
        table_summaries,
        redline_summary,
    };

    FileScanOutput {
        row,
        tables: table_rows,
        redlines,
        bindings,
        regex_matches,
    }
}

fn error_file_output(path: String, error: String) -> FileScanOutput {
    FileScanOutput {
        row: CorpusScanRow {
            path,
            ok: false,
            error: Some(error),
            paragraphs: 0,
            tables: 0,
            bindings: 0,
            words: 0,
            insertions: 0,
            deletions: 0,
            comments: 0,
            regex_hits: 0,
            document_sha256: None,
            format_changes: 0,
            unresolved_comments: 0,
            binding_ids: Vec::new(),
            regex_contexts: Vec::new(),
            table_summaries: Vec::new(),
            redline_summary: RedlineTally::default(),
        },
        tables: Vec::new(),
        redlines: Vec::new(),
        bindings: Vec::new(),
        regex_matches: Vec::new(),
    }
}

fn summarize_redlines(
    path: &str,
    events: &[RedlineEvent],
    collect_rows: bool,
) -> (RedlineTally, Vec<CorpusRedlineRow>) {
    let mut tally = RedlineTally::default();
    let mut rows = if collect_rows {
        Vec::with_capacity(events.len())
    } else {
        Vec::new()
    };

    for event in events {
        match event.kind {
            RedlineKind::Insertion => tally.insertions += 1,
            RedlineKind::Deletion => tally.deletions += 1,
            RedlineKind::RunFormatChange | RedlineKind::ParagraphFormatChange => {
                tally.format_changes += 1;
            }
            RedlineKind::Comment => {
                tally.comments += 1;
                if event.resolved != Some(true) {
                    tally.unresolved_comments += 1;
                }
            }
        }
        if collect_rows {
            rows.push(CorpusRedlineRow {
                path: path.to_string(),
                kind: event.kind,
                id: event.id.clone(),
                author: event.author.clone(),
                date: event.date.clone(),
                text: event.text.clone(),
                para_id: event.para_id.clone(),
                parent_id: event.parent_id.clone(),
                resolved: event.resolved,
                context_before: event.context_before.clone(),
                context_after: event.context_after.clone(),
            });
        }
    }

    (tally, rows)
}

fn extract_blocks_recursive(
    blocks: &[Block],
    enclosing_binding_id: Option<&str>,
    state: &mut BlockExtractState<'_>,
) {
    for block in blocks {
        match block {
            Block::Paragraph(_) => {}
            Block::Sdt(sdt) => {
                let next_binding = if sdt.binding_id.is_empty() {
                    enclosing_binding_id
                } else {
                    state.binding_ids.push(sdt.binding_id.clone());
                    if state.extract_bindings {
                        state.bindings.push(BindingValueSummary {
                            path: state.path.to_string(),
                            binding_id: sdt.binding_id.clone(),
                            alias: sdt.alias.clone(),
                            kind: sdt.kind,
                            preview_text: sdt_preview_text(sdt),
                        });
                    }
                    Some(sdt.binding_id.as_str())
                };
                extract_blocks_recursive(&sdt.content, next_binding, state);
            }
            Block::Table(table) => {
                extract_table(table, enclosing_binding_id, state);
                for row in &table.rows {
                    for cell in &row.cells {
                        extract_blocks_recursive(&cell.blocks, enclosing_binding_id, state);
                    }
                }
            }
        }
    }
}

fn extract_table(
    table: &Table,
    enclosing_binding_id: Option<&str>,
    state: &mut BlockExtractState<'_>,
) {
    let table_index = state.table_counter;
    state.table_counter += 1;
    let binding_id = enclosing_binding_id.map(ToString::to_string);

    let cols = table
        .rows
        .iter()
        .map(|row| row.cells.len())
        .max()
        .unwrap_or(0);

    let mut headers = Vec::new();
    for (row_index, row) in table.rows.iter().enumerate() {
        let need_cells = state.extract_tables || (row.is_header && headers.is_empty());
        if !need_cells {
            continue;
        }
        let cells: Vec<String> = row.cells.iter().map(extract_cell_text).collect();
        if row.is_header && headers.is_empty() {
            headers.clone_from(&cells);
        }
        if state.extract_tables {
            state.table_rows.push(CorpusTableRow {
                path: state.path.to_string(),
                table_index,
                binding_id: binding_id.clone(),
                row_index,
                is_header: row.is_header,
                cells,
            });
        }
    }

    state.table_summaries.push(TableExtractSummary {
        table_index,
        binding_id,
        rows: table.rows.len(),
        cols,
        headers,
    });
}

fn extract_cell_text(cell: &TableCell) -> String {
    let mut text = String::new();
    collect_doc_text(&cell.blocks, &mut text);
    text.trim().to_string()
}

fn sdt_preview_text(sdt: &SdtBlock) -> String {
    let mut text = String::new();
    collect_doc_text(&sdt.content, &mut text);
    let trimmed = text.trim();
    if trimmed.is_empty()
        && sdt.kind == BindingKind::Plot
        && let Some(alt) = find_first_image_alt(&sdt.content)
    {
        return truncate_chars(&alt, MAX_SDT_PREVIEW_CHARS);
    }
    truncate_chars(trimmed, MAX_SDT_PREVIEW_CHARS)
}

fn find_first_image_alt(blocks: &[Block]) -> Option<String> {
    for block in blocks {
        match block {
            Block::Paragraph(p) => {
                for run in &p.runs {
                    if let InlineContent::InlineImage { alt_text, .. } = &run.content
                        && !alt_text.is_empty()
                    {
                        return Some(alt_text.clone());
                    }
                }
            }
            Block::Sdt(s) => {
                if let Some(found) = find_first_image_alt(&s.content) {
                    return Some(found);
                }
            }
            Block::Table(t) => {
                for row in &t.rows {
                    for cell in &row.cells {
                        if let Some(found) = find_first_image_alt(&cell.blocks) {
                            return Some(found);
                        }
                    }
                }
            }
        }
    }
    None
}

fn truncate_chars(s: &str, max_chars: usize) -> String {
    match s.char_indices().nth(max_chars) {
        Some((idx, _)) => format!("{}...", &s[..idx]),
        None => s.to_string(),
    }
}

fn extract_regex_hits(
    path: &str,
    blocks: &[Block],
    re: Option<&Regex>,
    options: &CorpusScanOptions,
) -> (usize, Vec<RegexMatchContext>, Vec<CorpusRegexMatchRow>) {
    let Some(rx) = re else {
        return (0, Vec::new(), Vec::new());
    };

    let mut text = String::new();
    collect_doc_text(blocks, &mut text);

    let mut hits = 0usize;
    let mut contexts = Vec::new();
    let mut rows = Vec::new();

    for m in rx.find_iter(&text) {
        if contexts.len() < options.max_contexts_per_doc {
            let matched_text = m.as_str().to_string();
            let context = extract_utf8_context(&text, m.start(), m.end(), options.context_chars);
            contexts.push(RegexMatchContext {
                matched_text: matched_text.clone(),
                context: context.clone(),
            });
            rows.push(CorpusRegexMatchRow {
                path: path.to_string(),
                match_index: hits,
                matched_text,
                context,
            });
        }
        hits += 1;
    }

    (hits, contexts, rows)
}

fn extract_utf8_context(
    text: &str,
    match_start: usize,
    match_end: usize,
    context_chars: usize,
) -> String {
    let ctx_start = if context_chars == 0 {
        match_start
    } else {
        text[..match_start]
            .char_indices()
            .rev()
            .nth(context_chars - 1)
            .map_or(0, |(idx, _)| idx)
    };

    let ctx_end = if context_chars == 0 {
        match_end
    } else {
        text[match_end..]
            .char_indices()
            .nth(context_chars)
            .map_or(text.len(), |(idx, _)| match_end + idx)
    };

    text[ctx_start..ctx_end].to_string()
}

fn collect_doc_text(blocks: &[Block], out: &mut String) {
    for b in blocks {
        match b {
            Block::Paragraph(p) => {
                out.push_str(&p.plain_text());
                out.push('\n');
            }
            Block::Table(t) => {
                for row in &t.rows {
                    for cell in &row.cells {
                        collect_doc_text(&cell.blocks, out);
                    }
                }
            }
            Block::Sdt(s) => collect_doc_text(&s.content, out),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use rword_core::{Document, Paragraph, TableCell, TableRow};
    use tempfile::tempdir;

    #[allow(clippy::default_trait_access)]
    fn make_table(headers: &[&str], data_rows: &[&[&str]]) -> Table {
        let mut rows = Vec::with_capacity(1 + data_rows.len());
        rows.push(TableRow {
            cells: headers.iter().map(|h| TableCell::from_text(*h)).collect(),
            is_header: true,
            cant_split: true,
        });
        for r in data_rows {
            rows.push(TableRow {
                cells: r.iter().map(|c| TableCell::from_text(*c)).collect(),
                is_header: false,
                cant_split: false,
            });
        }
        Table {
            id: Default::default(),
            style_id: None,
            column_widths: Vec::new(),
            rows,
        }
    }

    #[test]
    fn scans_multiple_docx_files_in_parallel() {
        let dir = tempdir().expect("tempdir");
        let mut paths = Vec::new();
        for i in 0..8 {
            let p = dir.path().join(format!("report_{i}.docx"));
            let mut doc = Document::new();
            doc.push_paragraph(Paragraph::from_text(format!(
                "Patient cohort {i}: HR = 0.7{i}, p = 0.00{i}"
            )));
            rword_ooxml::write_docx(&doc, None, &p).expect("write");
            paths.push(p);
        }

        let rows = scan_corpus_parallel(&paths, Some(r"HR = 0\.7\d")).expect("scan");
        assert_eq!(rows.len(), 8);
        assert!(
            rows.iter()
                .all(|r| r.ok && r.regex_hits == 1 && r.document_sha256.is_some())
        );
    }

    #[test]
    fn mixed_valid_and_corrupt_docx_captures_per_row_errors() {
        let dir = tempdir().expect("tempdir");
        let valid_path = dir.path().join("valid.docx");
        let corrupt_path = dir.path().join("corrupt.docx");
        let missing_path = dir.path().join("does_not_exist.docx");

        let mut doc = Document::new();
        doc.push_paragraph(Paragraph::from_text("Valid clinical summary."));
        rword_ooxml::write_docx(&doc, None, &valid_path).expect("write valid");
        std::fs::write(&corrupt_path, b"not a zip archive").expect("write corrupt");

        let paths = vec![valid_path, corrupt_path, missing_path];
        let bundle = scan_corpus_columnar(&paths, &CorpusScanOptions::default()).expect("scan");

        assert_eq!(bundle.rows.len(), 3);
        assert!(bundle.rows[0].ok);
        assert!(bundle.rows[0].error.is_none());
        assert!(!bundle.rows[1].ok);
        assert!(bundle.rows[1].error.is_some());
        assert!(!bundle.rows[2].ok);
        assert!(bundle.rows[2].error.is_some());
        assert_eq!(bundle.summary_table.n_rows, 3);
        assert_eq!(bundle.summary_table.ok, vec![true, false, false]);
    }

    #[test]
    fn extracts_sdt_tables_headers_and_nested_bindings() {
        let dir = tempdir().expect("tempdir");
        let path = dir.path().join("structured.docx");

        let mut doc = Document::new();
        doc.push_sdt(SdtBlock {
            binding_id: "primary_hr".to_string(),
            alias: "Primary HR".to_string(),
            kind: BindingKind::InlineStat,
            content: vec![Block::Paragraph(Paragraph::from_text("HR = 0.68"))],
        });

        let inner_sdt_cell = TableCell {
            blocks: vec![Block::Sdt(SdtBlock {
                binding_id: "cell_ci".to_string(),
                alias: "Cell CI".to_string(),
                kind: BindingKind::InlineStat,
                content: vec![Block::Paragraph(Paragraph::from_text("0.55 - 0.84"))],
            })],
            grid_span: 1,
            shading_hex: None,
        };
        let mut tbl = make_table(&["Endpoint", "Estimate"], &[]);
        tbl.rows.push(TableRow {
            cells: vec![TableCell::from_text("OS"), inner_sdt_cell],
            is_header: false,
            cant_split: false,
        });

        doc.push_sdt(SdtBlock {
            binding_id: "nested_outer".to_string(),
            alias: "Outer Container".to_string(),
            kind: BindingKind::Table,
            content: vec![Block::Sdt(SdtBlock {
                binding_id: "efficacy_tbl".to_string(),
                alias: "Efficacy Table".to_string(),
                kind: BindingKind::Table,
                content: vec![Block::Table(tbl)],
            })],
        });

        rword_ooxml::write_docx(&doc, None, &path).expect("write");

        let bundle = scan_corpus_columnar(&[path], &CorpusScanOptions::default()).expect("scan");
        let row = &bundle.rows[0];
        assert!(row.ok);
        assert_eq!(
            row.binding_ids,
            vec!["primary_hr", "nested_outer", "efficacy_tbl", "cell_ci"]
        );
        assert_eq!(row.table_summaries.len(), 1);
        assert_eq!(
            row.table_summaries[0].binding_id.as_deref(),
            Some("efficacy_tbl")
        );
        assert_eq!(row.table_summaries[0].rows, 2);
        assert_eq!(row.table_summaries[0].cols, 2);
        assert_eq!(row.table_summaries[0].headers, vec!["Endpoint", "Estimate"]);

        assert_eq!(bundle.tables.len(), 2);
        assert!(bundle.tables[0].is_header);
        assert_eq!(bundle.tables[0].cells, vec!["Endpoint", "Estimate"]);
        assert!(!bundle.tables[1].is_header);
        assert_eq!(bundle.tables[1].cells, vec!["OS", "0.55 - 0.84"]);

        assert_eq!(bundle.bindings.len(), 4);
        assert_eq!(bundle.bindings[0].binding_id, "primary_hr");
        assert_eq!(bundle.bindings[0].preview_text, "HR = 0.68");
        assert_eq!(bundle.bindings[3].binding_id, "cell_ci");
        assert_eq!(bundle.bindings[3].preview_text, "0.55 - 0.84");
    }

    #[test]
    fn extracts_threaded_comments_and_redline_tallies() {
        let dir = tempdir().expect("tempdir");
        let path = dir.path().join("redlined.docx");

        let doc = Document::new();
        rword_ooxml::write_docx(&doc, None, &path).expect("write");

        let mut pkg = rword_ooxml::read_package(&path).expect("read pkg");
        let doc_xml = pkg.get_utf8("word/document.xml").expect("doc xml");
        let injected = doc_xml.replace(
            "</w:body>",
            r#"<w:p>
                <w:pPr><w:pPrChange w:id="10" w:author="Editor" w:date="2026-11-29T00:00:00Z"><w:pPr/></w:pPrChange></w:pPr>
                <w:ins w:id="1" w:author="Dr. Tan" w:date="2026-11-29T01:00:00Z"><w:r><w:t>Inserted text</w:t></w:r></w:ins>
                <w:del w:id="2" w:author="Dr. Tan" w:date="2026-11-29T02:00:00Z"><w:r><w:delText>Deleted text</w:delText></w:r></w:del>
                <w:r><w:rPr><w:b/><w:rPrChange w:id="3" w:author="Dr. Lim" w:date="2026-11-29T03:00:00Z"><w:rPr/></w:rPrChange></w:rPr><w:t>Bolded</w:t></w:r>
            </w:p></w:body>"#,
        );
        pkg.set_utf8("word/document.xml", injected);

        let comments_xml = r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <w:comments xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"
                        xmlns:w14="http://schemas.microsoft.com/office/word/2010/wordml">
                <w:comment w:id="101" w:author="Biostat" w:date="2026-11-29T04:00:00Z">
                    <w:p w14:paraId="AAAA0001"><w:r><w:t>Check censoring window.</w:t></w:r></w:p>
                </w:comment>
                <w:comment w:id="102" w:author="PI" w:date="2026-11-29T05:00:00Z">
                    <w:p w14:paraId="AAAA0002"><w:r><w:t>Verified in SAP v2.</w:t></w:r></w:p>
                </w:comment>
            </w:comments>"#;
        pkg.set_utf8("word/comments.xml", comments_xml);

        let comments_ext_xml = r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <w15:commentsEx xmlns:w15="http://schemas.microsoft.com/office/word/2012/wordml">
                <w15:commentEx w15:paraId="AAAA0001" w15:done="0"/>
                <w15:commentEx w15:paraId="AAAA0002" w15:paraIdParent="AAAA0001" w15:done="1"/>
            </w15:commentsEx>"#;
        pkg.set_utf8("word/commentsExtended.xml", comments_ext_xml);
        rword_ooxml::write_package(&pkg, &path).expect("write pkg");

        let bundle = scan_corpus_columnar(&[path], &CorpusScanOptions::default()).expect("scan");
        let row = &bundle.rows[0];
        assert_eq!(row.insertions, 1);
        assert_eq!(row.deletions, 1);
        assert_eq!(row.format_changes, 2);
        assert_eq!(row.comments, 2);
        assert_eq!(row.unresolved_comments, 1);
        assert_eq!(
            row.redline_summary,
            RedlineTally {
                insertions: 1,
                deletions: 1,
                format_changes: 2,
                comments: 2,
                unresolved_comments: 1,
            }
        );

        assert_eq!(bundle.redlines.len(), 6);
        let reply = bundle
            .redlines
            .iter()
            .find(|r| r.id == "102")
            .expect("reply comment");
        assert_eq!(reply.parent_id.as_deref(), Some("AAAA0001"));
        assert_eq!(reply.resolved, Some(true));
    }

    #[test]
    fn regex_context_windows_handle_multibyte_utf8_and_caps() {
        let dir = tempdir().expect("tempdir");
        let path = dir.path().join("utf8.docx");

        let mut doc = Document::new();
        doc.push_paragraph(Paragraph::from_text(
            "患者αβγ: 濃度 12.5 µg/mL (p ≤ 0.01) 🔬; 患者δ: 濃度 9.1 µg/mL; 患者ε: 濃度 4.2 µg/mL",
        ));
        rword_ooxml::write_docx(&doc, None, &path).expect("write");

        let options = CorpusScanOptions {
            pattern: Some(r"濃度 \d+\.\d+ µg/mL".to_string()),
            context_chars: 4,
            max_contexts_per_doc: 2,
            ..CorpusScanOptions::default()
        };
        let bundle = scan_corpus_columnar(&[path], &options).expect("scan");
        let row = &bundle.rows[0];

        assert_eq!(row.regex_hits, 3);
        assert_eq!(row.regex_contexts.len(), 2);
        assert_eq!(row.regex_contexts[0].matched_text, "濃度 12.5 µg/mL");
        assert!(row.regex_contexts[0].context.contains("βγ: "));
        assert!(row.regex_contexts[0].context.contains(" (p "));
        assert_eq!(bundle.regex_matches.len(), 2);
        assert_eq!(bundle.regex_matches[0].match_index, 0);
        assert_eq!(bundle.regex_matches[1].match_index, 1);

        let zero_ctx = extract_utf8_context("αβγMATCHδϵ", 6, 11, 0);
        assert_eq!(zero_ctx, "MATCH");
    }

    #[test]
    fn columnar_table_schema_matches_column_lengths() {
        let rows = vec![
            CorpusScanRow {
                path: "a.docx".to_string(),
                ok: true,
                error: None,
                paragraphs: 4,
                tables: 1,
                bindings: 2,
                words: 120,
                insertions: 1,
                deletions: 0,
                comments: 2,
                regex_hits: 3,
                document_sha256: Some("abc".to_string()),
                format_changes: 1,
                unresolved_comments: 1,
                binding_ids: vec!["hr".to_string(), "tbl".to_string()],
                regex_contexts: Vec::new(),
                table_summaries: Vec::new(),
                redline_summary: RedlineTally::default(),
            },
            error_file_output("b.docx".to_string(), "corrupt".to_string()).row,
        ];

        let table = CorpusColumnarTable::from_rows(&rows);
        assert_eq!(table.n_rows, 2);
        assert_eq!(table.schema.len(), 15);
        assert_eq!(table.path.len(), table.n_rows);
        assert_eq!(table.ok.len(), table.n_rows);
        assert_eq!(table.error.len(), table.n_rows);
        assert_eq!(table.paragraphs.len(), table.n_rows);
        assert_eq!(table.tables.len(), table.n_rows);
        assert_eq!(table.bindings.len(), table.n_rows);
        assert_eq!(table.words.len(), table.n_rows);
        assert_eq!(table.insertions.len(), table.n_rows);
        assert_eq!(table.deletions.len(), table.n_rows);
        assert_eq!(table.format_changes.len(), table.n_rows);
        assert_eq!(table.comments.len(), table.n_rows);
        assert_eq!(table.unresolved_comments.len(), table.n_rows);
        assert_eq!(table.regex_hits.len(), table.n_rows);
        assert_eq!(table.document_sha256.len(), table.n_rows);
        assert_eq!(table.binding_ids.len(), table.n_rows);
    }

    #[test]
    fn hundred_file_parallel_corpus_throughput() {
        let dir = tempdir().expect("tempdir");
        let mut paths = Vec::with_capacity(100);
        for i in 0..100 {
            let p = dir.path().join(format!("study_{i:03}.docx"));
            let mut doc = Document::new();
            doc.push_sdt(SdtBlock {
                binding_id: format!("stat_{i}"),
                alias: "Stat".to_string(),
                kind: BindingKind::InlineStat,
                content: vec![Block::Paragraph(Paragraph::from_text(format!(
                    "Cohort {i}: OR = 1.{i:02}"
                )))],
            });
            rword_ooxml::write_docx(&doc, None, &p).expect("write");
            paths.push(p);
        }

        let options = CorpusScanOptions {
            pattern: Some(r"OR = 1\.\d{2}".to_string()),
            ..CorpusScanOptions::default()
        };
        let bundle = scan_corpus_columnar(&paths, &options).expect("100-file scan");
        assert_eq!(bundle.rows.len(), 100);
        assert_eq!(bundle.summary_table.n_rows, 100);
        assert_eq!(bundle.bindings.len(), 100);
        assert_eq!(bundle.regex_matches.len(), 100);
        assert!(bundle.rows.iter().all(|r| r.ok && r.regex_hits == 1));
    }
}
