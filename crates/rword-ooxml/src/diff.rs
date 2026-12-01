//! Paragraph- and word-level `.docx` diffing with native Word Track Changes
//! (`<w:ins>`, `<w:del>`/`<w:delText>`) and idempotent `<w:sdt>` table auto-tagging.

use chrono::{SecondsFormat, Utc};
use roxmltree::{Document as XmlDoc, Node};
use rword_core::Block;
use serde::{Deserialize, Serialize};
use std::borrow::Cow;
use std::collections::BTreeSet;
use std::fmt::Write as _;
use std::path::Path;

use crate::opc::OpcPackage;
use crate::reader::{self, RWORD_TAG_PREFIX, is_w, w_attr};
use crate::{OoxmlError, OoxmlResult};

const AUTO_TABLE_PREFIX: &str = "tbl_";

/// Summary counts produced by [`diff_packages`] and [`diff_docx`].
#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct DiffSummary {
    pub insertions: usize,
    pub deletions: usize,
    pub unchanged_paragraphs: usize,
    pub modified_paragraphs: usize,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum DiffOp {
    Equal(usize, usize),
    Delete(usize),
    Insert(usize),
}

#[derive(Debug, Clone, PartialEq, Eq)]
enum WordSpan {
    Equal(String),
    Delete(String),
    Insert(String),
}

/// Flatten all paragraphs inside `blocks` (including `<w:sdt>` wrappers and `<w:tbl>` cells)
/// into plain-text strings in document order.
#[must_use]
pub fn flatten_block_paragraphs(blocks: &[Block]) -> Vec<String> {
    let mut out = Vec::new();
    flatten_block_paragraphs_into(blocks, &mut out);
    out
}

fn flatten_block_paragraphs_into(blocks: &[Block], out: &mut Vec<String>) {
    for block in blocks {
        match block {
            Block::Paragraph(p) => out.push(p.plain_text()),
            Block::Table(tbl) => {
                for row in &tbl.rows {
                    for cell in &row.cells {
                        flatten_block_paragraphs_into(&cell.blocks, out);
                    }
                }
            }
            Block::Sdt(sdt) => flatten_block_paragraphs_into(&sdt.content, out),
        }
    }
}

fn escape_xml(input: &str) -> String {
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

fn tokenize_words_and_spaces(text: &str) -> Vec<&str> {
    if text.is_empty() {
        return Vec::new();
    }
    text.split_inclusive(char::is_whitespace).collect()
}

fn compute_lcs_ops<T: PartialEq>(old: &[T], new: &[T]) -> Vec<DiffOp> {
    let m = old.len();
    let n = new.len();

    let mut prefix = 0usize;
    while prefix < m && prefix < n && old[prefix] == new[prefix] {
        prefix += 1;
    }

    let mut suffix = 0usize;
    while suffix < (m - prefix)
        && suffix < (n - prefix)
        && old[m - 1 - suffix] == new[n - 1 - suffix]
    {
        suffix += 1;
    }

    let mut ops = Vec::with_capacity(m + n);
    for i in 0..prefix {
        ops.push(DiffOp::Equal(i, i));
    }

    let mid_old = &old[prefix..m - suffix];
    let mid_new = &new[prefix..n - suffix];
    let mo = mid_old.len();
    let mn = mid_new.len();

    let stride = mn + 1;
    let mut dp = vec![0usize; (mo + 1) * stride];
    for i in (0..mo).rev() {
        for j in (0..mn).rev() {
            dp[i * stride + j] = if mid_old[i] == mid_new[j] {
                dp[(i + 1) * stride + (j + 1)] + 1
            } else {
                dp[(i + 1) * stride + j].max(dp[i * stride + (j + 1)])
            };
        }
    }

    let mut i = 0usize;
    let mut j = 0usize;
    while i < mo || j < mn {
        if i < mo && j < mn && mid_old[i] == mid_new[j] {
            ops.push(DiffOp::Equal(prefix + i, prefix + j));
            i += 1;
            j += 1;
        } else if i < mo && (j == mn || dp[(i + 1) * stride + j] >= dp[i * stride + (j + 1)]) {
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

fn coalesce_word_spans(old_text: &str, new_text: &str) -> Vec<WordSpan> {
    let old_tokens = tokenize_words_and_spaces(old_text);
    let new_tokens = tokenize_words_and_spaces(new_text);
    let ops = compute_lcs_ops(&old_tokens, &new_tokens);

    let mut spans: Vec<WordSpan> = Vec::new();
    for op in ops {
        match op {
            DiffOp::Equal(oi, _) => {
                let tok = old_tokens[oi];
                if let Some(WordSpan::Equal(buf)) = spans.last_mut() {
                    buf.push_str(tok);
                } else {
                    spans.push(WordSpan::Equal(tok.to_string()));
                }
            }
            DiffOp::Delete(oi) => {
                let tok = old_tokens[oi];
                if let Some(WordSpan::Delete(buf)) = spans.last_mut() {
                    buf.push_str(tok);
                } else {
                    spans.push(WordSpan::Delete(tok.to_string()));
                }
            }
            DiffOp::Insert(ni) => {
                let tok = new_tokens[ni];
                if let Some(WordSpan::Insert(buf)) = spans.last_mut() {
                    buf.push_str(tok);
                } else {
                    spans.push(WordSpan::Insert(tok.to_string()));
                }
            }
        }
    }
    spans
}

fn find_tag_close(tag_slice: &str) -> Option<usize> {
    let mut quote: Option<u8> = None;
    for (idx, b) in tag_slice.bytes().enumerate() {
        match quote {
            Some(q) if b == q => quote = None,
            None if b == b'"' || b == b'\'' => quote = Some(b),
            None if b == b'>' => return Some(idx),
            Some(_) | None => {}
        }
    }
    None
}

fn extract_document_envelope(new_xml: &str) -> OoxmlResult<(Cow<'_, str>, Cow<'_, str>)> {
    let parsed = XmlDoc::parse(new_xml).map_err(|e| OoxmlError::XmlParse(e.to_string()))?;
    let body_node = parsed
        .descendants()
        .find(|n| is_w(n, "body"))
        .ok_or_else(|| OoxmlError::MissingPart("w:body".to_string()))?;

    let body_range = body_node.range();
    let open_rel_end = find_tag_close(&new_xml[body_range.start..])
        .ok_or_else(|| OoxmlError::XmlParse("unclosed <w:body> start tag".to_string()))?;
    let open_end_abs = body_range.start + open_rel_end;
    let open_tag = &new_xml[body_range.start..=open_end_abs];

    if open_tag.ends_with("/>") {
        let prefix = format!("{}>", &new_xml[..open_end_abs - 1]);
        let suffix = format!("</w:body>{}", &new_xml[body_range.end..]);
        return Ok((Cow::Owned(prefix), Cow::Owned(suffix)));
    }

    let prefix = Cow::Borrowed(&new_xml[..=open_end_abs]);
    let sect_pr = body_node
        .children()
        .rfind(|n| is_w(n, "sectPr"))
        .map_or("", |n| &new_xml[n.range()]);

    let body_slice = &new_xml[body_range.clone()];
    let close_rel = body_slice
        .rfind("</")
        .ok_or_else(|| OoxmlError::XmlParse("missing closing </w:body> tag".to_string()))?;
    let close_abs = body_range.start + close_rel;

    let suffix = if sect_pr.is_empty() {
        Cow::Borrowed(&new_xml[close_abs..])
    } else {
        Cow::Owned(format!("{sect_pr}{}", &new_xml[close_abs..]))
    };

    Ok((prefix, suffix))
}

fn write_del_run(out: &mut String, rev_id: usize, author_escaped: &str, date: &str, text: &str) {
    let _ = write!(
        out,
        "<w:del w:id=\"{rev_id}\" w:author=\"{author_escaped}\" w:date=\"{date}\"><w:r><w:delText xml:space=\"preserve\">{}</w:delText></w:r></w:del>",
        escape_xml(text)
    );
}

fn write_ins_run(out: &mut String, rev_id: usize, author_escaped: &str, date: &str, text: &str) {
    let _ = write!(
        out,
        "<w:ins w:id=\"{rev_id}\" w:author=\"{author_escaped}\" w:date=\"{date}\"><w:r><w:t xml:space=\"preserve\">{}</w:t></w:r></w:ins>",
        escape_xml(text)
    );
}

struct DiffWriteCtx<'a> {
    author_escaped: &'a str,
    date: &'a str,
    next_rev_id: usize,
    summary: DiffSummary,
}

fn write_modified_paragraph(
    out: &mut String,
    old_text: &str,
    new_text: &str,
    ctx: &mut DiffWriteCtx<'_>,
) {
    ctx.summary.modified_paragraphs += 1;
    out.push_str("<w:p>");
    for span in coalesce_word_spans(old_text, new_text) {
        match span {
            WordSpan::Equal(text) => {
                let _ = write!(
                    out,
                    "<w:r><w:t xml:space=\"preserve\">{}</w:t></w:r>",
                    escape_xml(&text)
                );
            }
            WordSpan::Delete(text) => {
                write_del_run(out, ctx.next_rev_id, ctx.author_escaped, ctx.date, &text);
                ctx.next_rev_id += 1;
                ctx.summary.deletions += 1;
            }
            WordSpan::Insert(text) => {
                write_ins_run(out, ctx.next_rev_id, ctx.author_escaped, ctx.date, &text);
                ctx.next_rev_id += 1;
                ctx.summary.insertions += 1;
            }
        }
    }
    out.push_str("</w:p>");
}

/// Compare `old_pkg` and `new_pkg` at paragraph and word granularity and return a new
/// [`OpcPackage`] (cloned from `new_pkg`) whose `word/document.xml` embeds native Word
/// Track Changes (`<w:ins>`, `<w:del>`/`<w:delText>`) alongside [`DiffSummary`].
pub fn diff_packages(
    old_pkg: &OpcPackage,
    new_pkg: &OpcPackage,
    author: &str,
) -> OoxmlResult<(OpcPackage, DiffSummary)> {
    let old_xml = old_pkg
        .get_utf8("word/document.xml")
        .ok_or_else(|| OoxmlError::MissingPart("word/document.xml".to_string()))?;
    let new_xml = new_pkg
        .get_utf8("word/document.xml")
        .ok_or_else(|| OoxmlError::MissingPart("word/document.xml".to_string()))?;

    let old_doc = reader::parse_document_xml(&old_xml)?;
    let new_doc = reader::parse_document_xml(&new_xml)?;

    let old_paras = flatten_block_paragraphs(&old_doc.blocks);
    let new_paras = flatten_block_paragraphs(&new_doc.blocks);

    let (doc_prefix, doc_suffix) = extract_document_envelope(&new_xml)?;
    let para_ops = compute_lcs_ops(&old_paras, &new_paras);

    let date_str = Utc::now().to_rfc3339_opts(SecondsFormat::Secs, true);
    let author_escaped = escape_xml(author);

    let mut body_paragraphs = String::new();
    let mut ctx = DiffWriteCtx {
        author_escaped: &author_escaped,
        date: &date_str,
        next_rev_id: 1,
        summary: DiffSummary::default(),
    };

    let mut idx = 0usize;
    while idx < para_ops.len() {
        match para_ops[idx] {
            DiffOp::Equal(oi, _) => {
                let _ = write!(
                    body_paragraphs,
                    "<w:p><w:r><w:t xml:space=\"preserve\">{}</w:t></w:r></w:p>",
                    escape_xml(&old_paras[oi])
                );
                ctx.summary.unchanged_paragraphs += 1;
                idx += 1;
            }
            DiffOp::Delete(_) | DiffOp::Insert(_) => {
                let mut del_indices = Vec::new();
                let mut ins_indices = Vec::new();
                while idx < para_ops.len() {
                    match para_ops[idx] {
                        DiffOp::Delete(oi) => {
                            del_indices.push(oi);
                            idx += 1;
                        }
                        DiffOp::Insert(ni) => {
                            ins_indices.push(ni);
                            idx += 1;
                        }
                        DiffOp::Equal(_, _) => break,
                    }
                }

                let paired = del_indices.len().min(ins_indices.len());
                for k in 0..paired {
                    write_modified_paragraph(
                        &mut body_paragraphs,
                        &old_paras[del_indices[k]],
                        &new_paras[ins_indices[k]],
                        &mut ctx,
                    );
                }

                for &oi in &del_indices[paired..] {
                    body_paragraphs.push_str("<w:p>");
                    write_del_run(
                        &mut body_paragraphs,
                        ctx.next_rev_id,
                        ctx.author_escaped,
                        ctx.date,
                        &old_paras[oi],
                    );
                    body_paragraphs.push_str("</w:p>");
                    ctx.next_rev_id += 1;
                    ctx.summary.deletions += 1;
                }

                for &ni in &ins_indices[paired..] {
                    body_paragraphs.push_str("<w:p>");
                    write_ins_run(
                        &mut body_paragraphs,
                        ctx.next_rev_id,
                        ctx.author_escaped,
                        ctx.date,
                        &new_paras[ni],
                    );
                    body_paragraphs.push_str("</w:p>");
                    ctx.next_rev_id += 1;
                    ctx.summary.insertions += 1;
                }
            }
        }
    }

    let mut out_xml =
        String::with_capacity(doc_prefix.len() + body_paragraphs.len() + doc_suffix.len());
    out_xml.push_str(&doc_prefix);
    out_xml.push_str(&body_paragraphs);
    out_xml.push_str(&doc_suffix);

    let mut out_pkg = new_pkg.clone();
    out_pkg.set_utf8("word/document.xml", out_xml);

    Ok((out_pkg, ctx.summary))
}

/// Diff two `.docx` files on disk and write a redlined `.docx` with native Track Changes.
pub fn diff_docx(
    old_path: impl AsRef<Path>,
    new_path: impl AsRef<Path>,
    output_path: impl AsRef<Path>,
    author: &str,
) -> OoxmlResult<DiffSummary> {
    let old_pkg = crate::read_package(old_path.as_ref())?;
    let new_pkg = crate::read_package(new_path.as_ref())?;
    let (out_pkg, summary) = diff_packages(&old_pkg, &new_pkg, author)?;

    let out_ref = output_path.as_ref();
    crate::write_package(&out_pkg, out_ref)?;

    #[cfg(feature = "ooxmlsdk-engine")]
    {
        let _sdk_doc =
            ooxmlsdk::parts::wordprocessing_document::WordprocessingDocument::new_from_file(
                out_ref,
            )
            .map_err(|e| OoxmlError::Sdk(e.to_string()))?;
    }

    Ok(summary)
}

fn collect_existing_table_indices(parsed: &XmlDoc<'_>) -> BTreeSet<usize> {
    let mut used = BTreeSet::new();
    for node in parsed.descendants().filter(|n| is_w(n, "tag")) {
        if let Some(val) = w_attr(node, "val")
            && let Some(binding) = val.strip_prefix(RWORD_TAG_PREFIX)
            && let Some(num_str) = binding.strip_prefix(AUTO_TABLE_PREFIX)
            && let Ok(idx) = num_str.parse::<usize>()
        {
            used.insert(idx);
        }
    }
    used
}

fn has_sdt_or_tbl_ancestor(node: Node<'_, '_>, body: Node<'_, '_>) -> bool {
    for anc in node.ancestors().skip(1) {
        if anc.id() == body.id() {
            break;
        }
        if is_w(&anc, "sdt") || is_w(&anc, "tbl") {
            return true;
        }
    }
    false
}

/// Idempotently wrap any untagged top-level `<w:tbl>` inside `<w:body>` in a `<w:sdt>`
/// Content Control tagged `rword:binding:tbl_<N>`.
///
/// Returns the newly assigned binding IDs (e.g. `["tbl_1", "tbl_2"]`), or an empty vector
/// if all top-level tables are already wrapped in `<w:sdt>`.
pub fn auto_tag_sdt_tables(pkg: &mut OpcPackage) -> OoxmlResult<Vec<String>> {
    let doc_xml = pkg
        .get_utf8("word/document.xml")
        .ok_or_else(|| OoxmlError::MissingPart("word/document.xml".to_string()))?;

    let parsed = XmlDoc::parse(&doc_xml).map_err(|e| OoxmlError::XmlParse(e.to_string()))?;
    let body = parsed
        .descendants()
        .find(|n| is_w(n, "body"))
        .ok_or_else(|| OoxmlError::MissingPart("w:body".to_string()))?;

    let mut used_indices = collect_existing_table_indices(&parsed);
    let mut edits: Vec<(std::ops::Range<usize>, String)> = Vec::new();
    let mut tagged_ids = Vec::new();
    let mut next_idx = 1usize;

    for node in body.descendants().filter(|n| is_w(n, "tbl")) {
        if has_sdt_or_tbl_ancestor(node, body) {
            continue;
        }
        let range = node.range();
        let tbl_slice = &doc_xml[range.clone()];
        if tbl_slice.trim_end().ends_with("/>") {
            continue;
        }

        while used_indices.contains(&next_idx) {
            next_idx += 1;
        }
        let idx = next_idx;
        used_indices.insert(idx);
        next_idx += 1;

        let binding_id = format!("{AUTO_TABLE_PREFIX}{idx}");
        let wrapped = format!(
            "<w:sdt><w:sdtPr><w:alias w:val=\"Table {idx}\"/><w:tag w:val=\"{RWORD_TAG_PREFIX}{binding_id}\"/></w:sdtPr><w:sdtContent>{tbl_slice}</w:sdtContent></w:sdt>"
        );
        tagged_ids.push(binding_id);
        edits.push((range, wrapped));
    }

    if edits.is_empty() {
        return Ok(Vec::new());
    }

    let mut updated = doc_xml;
    for (range, replacement) in edits.into_iter().rev() {
        updated.replace_range(range, &replacement);
    }
    pkg.set_utf8("word/document.xml", updated);

    Ok(tagged_ids)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{extract_redlines, read_package, write_docx};
    use rword_core::{
        BindingKind, Block, Document, Paragraph, RedlineKind, SdtBlock, Table, TableCell, TableRow,
    };
    use tempfile::NamedTempFile;

    fn sample_table(val: &str) -> Table {
        Table {
            id: uuid::Uuid::new_v4(),
            style_id: None,
            column_widths: vec![],
            rows: vec![TableRow {
                cells: vec![TableCell::from_text(val)],
                is_header: false,
                cant_split: false,
            }],
        }
    }

    #[test]
    fn diff_packages_generates_word_and_paragraph_track_changes_and_roundtrips_extract_redlines() {
        let mut old_doc = Document::new();
        old_doc.push_paragraph(Paragraph::from_text("Study Protocol Summary"));
        old_doc.push_paragraph(Paragraph::from_text(
            "The primary endpoint HR was 0.72 in Cohort A.",
        ));
        old_doc.push_paragraph(Paragraph::from_text("Legacy draft sentence to remove."));

        let mut new_doc = Document::new();
        new_doc.push_paragraph(Paragraph::from_text("Study Protocol Summary"));
        new_doc.push_paragraph(Paragraph::from_text(
            "The primary endpoint HR was 0.68 in Cohort A.",
        ));
        new_doc.push_paragraph(Paragraph::from_text("Final DSMB addendum approved."));

        let old_tmp = NamedTempFile::new().expect("old tmp");
        let new_tmp = NamedTempFile::new().expect("new tmp");
        let diff_tmp = NamedTempFile::new().expect("diff tmp");

        write_docx(&old_doc, None, old_tmp.path()).expect("write old");
        write_docx(&new_doc, None, new_tmp.path()).expect("write new");

        let old_pkg = read_package(old_tmp.path()).expect("read old");
        let new_pkg = read_package(new_tmp.path()).expect("read new");

        let (diff_pkg, summary) =
            diff_packages(&old_pkg, &new_pkg, "Biostatistician").expect("diff packages");
        assert_eq!(summary.unchanged_paragraphs, 1);
        assert_eq!(summary.modified_paragraphs, 2);
        assert_eq!(summary.insertions, 2);
        assert_eq!(summary.deletions, 2);

        let redlines = extract_redlines(&diff_pkg).expect("extract redlines");
        let insertions: Vec<_> = redlines
            .iter()
            .filter(|e| e.kind == RedlineKind::Insertion)
            .collect();
        let deletions: Vec<_> = redlines
            .iter()
            .filter(|e| e.kind == RedlineKind::Deletion)
            .collect();

        assert_eq!(insertions.len(), 2);
        assert_eq!(deletions.len(), 2);
        assert!(redlines.iter().all(|e| e.author == "Biostatistician"));
        assert!(deletions.iter().any(|e| e.text.trim() == "0.72"));
        assert!(insertions.iter().any(|e| e.text.trim() == "0.68"));

        let file_summary = diff_docx(
            old_tmp.path(),
            new_tmp.path(),
            diff_tmp.path(),
            "Biostatistician",
        )
        .expect("diff_docx");
        assert_eq!(file_summary, summary);
    }

    #[test]
    fn diff_packages_handles_unmatched_whole_paragraphs_and_escapes_xml() {
        let mut old_doc = Document::new();
        old_doc.push_paragraph(Paragraph::from_text("Header & Title"));
        old_doc.push_paragraph(Paragraph::from_text("Removed <draft> paragraph"));

        let mut new_doc = Document::new();
        new_doc.push_paragraph(Paragraph::from_text("Header & Title"));
        new_doc.push_paragraph(Paragraph::from_text("Added paragraph 1"));
        new_doc.push_paragraph(Paragraph::from_text("Added paragraph 2"));

        let old_tmp = NamedTempFile::new().expect("old tmp");
        let new_tmp = NamedTempFile::new().expect("new tmp");
        write_docx(&old_doc, None, old_tmp.path()).expect("write old");
        write_docx(&new_doc, None, new_tmp.path()).expect("write new");

        let old_pkg = read_package(old_tmp.path()).expect("read old");
        let new_pkg = read_package(new_tmp.path()).expect("read new");

        let (diff_pkg, summary) = diff_packages(&old_pkg, &new_pkg, "QA & Reviewer").expect("diff");
        assert_eq!(summary.unchanged_paragraphs, 1);
        assert_eq!(summary.modified_paragraphs, 1);
        assert_eq!(summary.deletions, 1);
        assert_eq!(summary.insertions, 2);

        let redlines = extract_redlines(&diff_pkg).expect("extract");
        assert!(redlines.iter().all(|e| e.author == "QA & Reviewer"));
        assert!(
            redlines
                .iter()
                .any(|e| e.kind == RedlineKind::Insertion && e.text == "Added paragraph 2")
        );
    }

    #[test]
    fn auto_tag_sdt_tables_is_idempotent_and_skips_existing_sdt_and_collisions() {
        let mut doc = Document::new();
        doc.push_paragraph(Paragraph::from_text("Intro"));
        doc.blocks.push(Block::Table(sample_table("Untagged A")));
        doc.push_sdt(SdtBlock {
            binding_id: "tbl_1".to_string(),
            alias: "Existing Table 1".to_string(),
            kind: BindingKind::Table,
            content: vec![Block::Table(sample_table("Already Wrapped"))],
        });
        doc.blocks.push(Block::Table(sample_table("Untagged B")));

        let tmp = NamedTempFile::new().expect("tmp");
        write_docx(&doc, None, tmp.path()).expect("write docx");
        let mut pkg = read_package(tmp.path()).expect("read pkg");

        let first = auto_tag_sdt_tables(&mut pkg).expect("first auto tag");
        assert_eq!(first, vec!["tbl_2".to_string(), "tbl_3".to_string()]);

        let second = auto_tag_sdt_tables(&mut pkg).expect("second auto tag");
        assert_eq!(second, Vec::<String>::new());

        let parsed =
            reader::parse_document_xml(&pkg.get_utf8("word/document.xml").expect("doc xml"))
                .expect("parse updated xml");

        let sdt_ids: Vec<String> = parsed
            .blocks
            .iter()
            .filter_map(|b| match b {
                Block::Sdt(s) => Some(s.binding_id.clone()),
                _ => None,
            })
            .collect();
        assert_eq!(sdt_ids, vec!["tbl_2", "tbl_1", "tbl_3"]);
    }

    #[test]
    fn auto_tag_sdt_tables_ignores_self_closing_tbl_and_nested_tables() {
        let mut pkg = OpcPackage::new();
        pkg.set_utf8(
            "word/document.xml",
            r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:tbl/>
    <w:tbl><w:tr><w:tc><w:tbl><w:tr><w:tc><w:p><w:r><w:t>Nested</w:t></w:r></w:p></w:tc></w:tr></w:tbl></w:tc></w:tr></w:tbl>
    <w:sectPr/>
  </w:body>
</w:document>"#,
        );

        let tagged = auto_tag_sdt_tables(&mut pkg).expect("auto tag");
        assert_eq!(tagged, vec!["tbl_1".to_string()]);
        let again = auto_tag_sdt_tables(&mut pkg).expect("idempotent");
        assert_eq!(again, Vec::<String>::new());
    }

    #[cfg(feature = "ooxmlsdk-engine")]
    #[test]
    fn auto_tag_and_sourcemap_survive_ooxmlsdk_roundtrip() {
        let mut doc = Document::new();
        doc.push_table(Table {
            id: uuid::Uuid::new_v4(),
            style_id: Some("TableGrid".to_string()),
            column_widths: vec![rword_core::Twips(4_680), rword_core::Twips(4_680)],
            rows: vec![TableRow {
                cells: vec![TableCell::from_text("Arm"), TableCell::from_text("N")],
                is_header: true,
                cant_split: true,
            }],
        });

        let dir = tempfile::TempDir::new().expect("tempdir");
        let in_path = dir.path().join("tagged.docx");
        let sdk_path = dir.path().join("sdk_out.docx");

        crate::write_docx(&doc, None, &in_path).expect("write base docx");
        let mut pkg = crate::read_package(&in_path).expect("read pkg");
        let tagged = auto_tag_sdt_tables(&mut pkg).expect("auto tag");
        assert_eq!(tagged, vec!["tbl_1".to_string()]);
        crate::write_sourcemap_json(&mut pkg, r#"{"source_path":"sample.Rmd"}"#);
        crate::write_package(&pkg, &in_path).expect("write tagged pkg");

        crate::sdk_adapter::roundtrip_via_ooxmlsdk(&in_path, &sdk_path)
            .expect("ooxmlsdk roundtrip");
        let pkg_sdk = crate::read_package(&sdk_path).expect("read sdk pkg");
        assert_eq!(pkg.parts.len(), pkg_sdk.parts.len());
        let sm = crate::read_sourcemap_json(&pkg_sdk).expect("sourcemap preserved");
        assert!(sm.contains("sample.Rmd"));
    }
}
