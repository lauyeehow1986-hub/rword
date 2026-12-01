#![deny(unsafe_code)]

use std::hint::black_box;
use std::path::{Path, PathBuf};

use criterion::{Criterion, criterion_group, criterion_main};
use rword_analytics::{CorpusScanOptions, scan_corpus_columnar, scan_corpus_parallel};
use rword_core::{BindingKind, Block, Document, Paragraph, SdtBlock, Table, TableCell, TableRow};
use rword_ooxml::{OoxmlResult, write_docx};
use tempfile::TempDir;

#[allow(clippy::default_trait_access)]
fn make_summary_table(idx: usize) -> Table {
    Table {
        id: Default::default(),
        style_id: None,
        column_widths: Vec::new(),
        rows: vec![
            TableRow {
                cells: vec![
                    TableCell::from_text("Endpoint"),
                    TableCell::from_text("Hazard Ratio"),
                    TableCell::from_text("P-Value"),
                ],
                is_header: true,
                cant_split: true,
            },
            TableRow {
                cells: vec![
                    TableCell::from_text("OS"),
                    TableCell::from_text(format!("0.{:02}", 65 + (idx % 20))),
                    TableCell::from_text(format!("0.00{}", (idx % 9) + 1)),
                ],
                is_header: false,
                cant_split: false,
            },
        ],
    }
}

fn generate_corpus(dir: &Path, count: usize) -> OoxmlResult<Vec<PathBuf>> {
    let mut paths = Vec::with_capacity(count);
    for i in 0..count {
        let path = dir.join(format!("study_{i:04}.docx"));
        let mut doc = Document::new();
        doc.push_paragraph(Paragraph::from_text(format!(
            "Cohort {i} interim efficacy narrative: primary endpoint achieved HR = 0.{:02} with consistent safety.",
            65 + (i % 25)
        )));
        doc.push_sdt(SdtBlock {
            binding_id: "primary_hr".to_string(),
            alias: "Primary HR".to_string(),
            kind: BindingKind::InlineStat,
            content: vec![Block::Paragraph(Paragraph::from_text(format!(
                "HR = 0.{:02}",
                65 + (i % 25)
            )))],
        });
        doc.push_sdt(SdtBlock {
            binding_id: "efficacy_tbl".to_string(),
            alias: "Efficacy Table".to_string(),
            kind: BindingKind::Table,
            content: vec![Block::Table(make_summary_table(i))],
        });
        write_docx(&doc, None, &path)?;
        paths.push(path);
    }
    Ok(paths)
}

fn bench_analytics(c: &mut Criterion) {
    let tmp_100 = TempDir::new().expect("create 100-file corpus tempdir");
    let paths_100 = generate_corpus(tmp_100.path(), 100).expect("generate 100-file corpus");

    let tmp_1000 = TempDir::new().expect("create 1000-file corpus tempdir");
    let paths_1000 = generate_corpus(tmp_1000.path(), 1000).expect("generate 1000-file corpus");

    let columnar_opts = CorpusScanOptions {
        pattern: Some(r"HR = 0\.\d+".to_string()),
        ..CorpusScanOptions::default()
    };

    let mut group_100 = c.benchmark_group("analytics_corpus_100");
    group_100.bench_function("scan_corpus_parallel_100", |b| {
        b.iter(|| scan_corpus_parallel(black_box(&paths_100), Some(r"HR = 0\.\d+")));
    });
    group_100.bench_function("scan_corpus_columnar_100", |b| {
        b.iter(|| scan_corpus_columnar(black_box(&paths_100), black_box(&columnar_opts)));
    });
    group_100.finish();

    let mut group_1000 = c.benchmark_group("analytics_corpus_1000");
    group_1000.sample_size(10);
    group_1000.bench_function("scan_corpus_parallel_1000", |b| {
        b.iter(|| scan_corpus_parallel(black_box(&paths_1000), Some(r"HR = 0\.\d+")));
    });
    group_1000.bench_function("scan_corpus_columnar_1000", |b| {
        b.iter(|| scan_corpus_columnar(black_box(&paths_1000), black_box(&columnar_opts)));
    });
    group_1000.finish();
}

criterion_group!(benches, bench_analytics);
criterion_main!(benches);
