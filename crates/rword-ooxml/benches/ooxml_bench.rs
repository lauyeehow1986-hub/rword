#![deny(unsafe_code)]

use std::collections::BTreeMap;
use std::hint::black_box;
use std::path::Path;

use criterion::{BatchSize, Criterion, criterion_group, criterion_main};
use rword_core::{BindingKind, Block, Document, Paragraph, SdtBlock, Table, TableCell, TableRow};
use rword_ooxml::{
    OoxmlError, OoxmlResult, OpcPackage, extract_redlines, read_docx, read_package, reader,
    refresh_sdt_bindings, refresh_text_bindings, seal_package, verify_package_seal, write_docx,
};
use tempfile::TempDir;

fn make_table(rows: usize, cols: usize) -> Table {
    let mut table_rows = Vec::with_capacity(rows + 1);
    table_rows.push(TableRow {
        cells: (0..cols)
            .map(|c| TableCell::from_text(format!("Col_{c}")))
            .collect(),
        is_header: true,
        cant_split: true,
    });
    for r in 0..rows {
        table_rows.push(TableRow {
            cells: (0..cols)
                .map(|c| TableCell::from_text(format!("val_{r}_{c}")))
                .collect(),
            is_header: false,
            cant_split: false,
        });
    }
    Table {
        id: uuid::Uuid::new_v4(),
        style_id: None,
        column_widths: Vec::new(),
        rows: table_rows,
    }
}

fn build_fixture_document(paragraphs: usize, tables: usize, sdts: usize) -> Document {
    let mut doc = Document::new();
    for i in 0..paragraphs {
        doc.push_paragraph(Paragraph::from_text(format!(
            "Clinical narrative paragraph {i}: survival endpoints and adverse event monitoring remain within protocol thresholds."
        )));
    }
    for s in 0..sdts {
        doc.push_sdt(SdtBlock {
            binding_id: format!("stat_{s}"),
            alias: format!("Statistic {s}"),
            kind: BindingKind::InlineStat,
            content: vec![Block::Paragraph(Paragraph::from_text(format!(
                "HR = 0.{:02} (p = 0.00{})",
                70 + (s % 25),
                (s % 9) + 1
            )))],
        });
    }
    for t in 0..tables {
        doc.push_sdt(SdtBlock {
            binding_id: format!("tbl_{t}"),
            alias: format!("Table {t}"),
            kind: BindingKind::Table,
            content: vec![Block::Table(make_table(8, 5))],
        });
    }
    doc
}

fn build_redlined_package(path: &Path) -> OoxmlResult<OpcPackage> {
    let mut pkg = read_package(path)?;
    let doc_xml = pkg
        .get_utf8("word/document.xml")
        .ok_or_else(|| OoxmlError::MissingPart("word/document.xml".to_string()))?;

    let mut revision_blocks = String::new();
    for i in 0..25 {
        use std::fmt::Write as _;
        let _ = write!(
            revision_blocks,
            r#"<w:p><w:pPr><w:pPrChange w:id="p{i}" w:author="Editor" w:date="2026-11-29T00:00:00Z"><w:pPr/></w:pPrChange></w:pPr><w:ins w:id="i{i}" w:author="Dr. Tan" w:date="2026-11-29T01:00:00Z"><w:r><w:t>Approved text revision {i}.</w:t></w:r></w:ins><w:del w:id="d{i}" w:author="Dr. Tan" w:date="2026-11-29T02:00:00Z"><w:r><w:delText>Superseded draft phrase {i}.</w:delText></w:r></w:del><w:r><w:rPr><w:b/><w:rPrChange w:id="r{i}" w:author="Dr. Lim" w:date="2026-11-29T03:00:00Z"><w:rPr/></w:rPrChange></w:rPr><w:t>Formatted span {i}</w:t></w:r></w:p>"#
        );
    }
    let injected = doc_xml.replace("</w:body>", &format!("{revision_blocks}</w:body>"));
    pkg.set_utf8("word/document.xml", injected);

    let comments_xml = r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:comments xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"
                    xmlns:w14="http://schemas.microsoft.com/office/word/2010/wordml">
            <w:comment w:id="101" w:author="Biostat" w:date="2026-11-29T04:00:00Z">
                <w:p w14:paraId="AAAA0001"><w:r><w:t>Check censoring window across arms.</w:t></w:r></w:p>
            </w:comment>
            <w:comment w:id="102" w:author="PI" w:date="2026-11-29T05:00:00Z">
                <w:p w14:paraId="AAAA0002"><w:r><w:t>Verified against SAP v2.1.</w:t></w:r></w:p>
            </w:comment>
        </w:comments>"#;
    pkg.set_utf8("word/comments.xml", comments_xml);

    let comments_ext_xml = r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w15:commentsEx xmlns:w15="http://schemas.microsoft.com/office/word/2012/wordml">
            <w15:commentEx w15:paraId="AAAA0001" w15:done="0"/>
            <w15:commentEx w15:paraId="AAAA0002" w15:paraIdParent="AAAA0001" w15:done="1"/>
        </w15:commentsEx>"#;
    pkg.set_utf8("word/commentsExtended.xml", comments_ext_xml);

    Ok(pkg)
}

fn setup_fixtures(dir: &Path) -> OoxmlResult<(std::path::PathBuf, OpcPackage, String, OpcPackage)> {
    let docx_path = dir.join("clinical_report.docx");
    let doc = build_fixture_document(80, 6, 12);
    write_docx(&doc, None, &docx_path)?;

    let pkg = read_package(&docx_path)?;
    let doc_xml = pkg
        .get_utf8("word/document.xml")
        .ok_or_else(|| OoxmlError::MissingPart("word/document.xml".to_string()))?;
    let redlined_pkg = build_redlined_package(&docx_path)?;
    Ok((docx_path, pkg, doc_xml, redlined_pkg))
}

fn bench_ooxml(c: &mut Criterion) {
    let tmp = TempDir::new().expect("create benchmark tempdir");
    let (docx_path, base_pkg, doc_xml, redlined_pkg) =
        setup_fixtures(tmp.path()).expect("initialize OOXML benchmark fixtures");

    let mut text_updates = BTreeMap::new();
    for s in 0..12 {
        text_updates.insert(
            format!("stat_{s}"),
            format!("HR = 0.{:02} (95% CI 0.54-0.82, p = 0.0004)", 62 + s),
        );
    }

    let mut block_updates = BTreeMap::new();
    block_updates.insert("tbl_0".to_string(), vec![Block::Table(make_table(8, 5))]);

    let mut sealed_pkg = base_pkg.clone();
    seal_package(&mut sealed_pkg, "R 4.5.2", "ooxml_bench.rs").expect("seal benchmark package");

    let mut parse_group = c.benchmark_group("ooxml_parse");
    parse_group.bench_function("read_docx_disk", |b| {
        b.iter(|| read_docx(black_box(&docx_path)));
    });
    parse_group.bench_function("parse_document_xml", |b| {
        b.iter(|| reader::parse_document_xml(black_box(&doc_xml)));
    });
    parse_group.finish();

    let mut sdt_group = c.benchmark_group("ooxml_surgical_sdt");
    sdt_group.bench_function("refresh_text_bindings_12", |b| {
        b.iter_batched(
            || redlined_pkg.clone(),
            |mut pkg| refresh_text_bindings(&mut pkg, black_box(&text_updates)),
            BatchSize::SmallInput,
        );
    });
    sdt_group.bench_function("refresh_sdt_table_binding", |b| {
        b.iter_batched(
            || base_pkg.clone(),
            |mut pkg| refresh_sdt_bindings(&mut pkg, black_box(&block_updates)),
            BatchSize::SmallInput,
        );
    });
    sdt_group.finish();

    let mut audit_group = c.benchmark_group("ooxml_audit_provenance");
    audit_group.bench_function("extract_redlines_with_comments", |b| {
        b.iter(|| extract_redlines(black_box(&redlined_pkg)));
    });
    audit_group.bench_function("seal_package", |b| {
        b.iter_batched(
            || base_pkg.clone(),
            |mut pkg| seal_package(&mut pkg, "R 4.5.2", "ooxml_bench.rs"),
            BatchSize::SmallInput,
        );
    });
    audit_group.bench_function("verify_package_seal", |b| {
        b.iter(|| verify_package_seal(black_box(&sealed_pkg)));
    });
    audit_group.finish();
}

criterion_group!(benches, bench_ooxml);
criterion_main!(benches);
