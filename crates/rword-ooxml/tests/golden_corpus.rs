use rword_core::{
    Block, BoundImage, Emu, MediaFormat, RedlineKind, Table, TableCell, TableRow, Twips,
};
use rword_ooxml::{
    BINDINGS_MANIFEST_PART, OpcPackage, extract_redlines, generate_redline_patch,
    preflight_package, read_docx, read_package, refresh_plot_bindings, refresh_sdt_bindings,
    refresh_text_bindings, sanitize_package, seal_package, verify_package_seal, write_docx,
};
use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use tempfile::TempDir;
use uuid::Uuid;

const GOLDEN_FIXTURES: &[&str] = &[
    "01_minimal_paragraph.docx",
    "02_headings_and_styles.docx",
    "03_multicolumn_section.docx",
    "04_simple_table.docx",
    "05_nested_and_merged_tables.docx",
    "06_sdt_inline_stat_block.docx",
    "07_sdt_inline_stat_run.docx",
    "08_sdt_bound_table.docx",
    "09_sdt_bound_png_plot.docx",
    "10_sdt_bound_jpeg_plot.docx",
    "11_sdt_bound_svg_plot.docx",
    "12_tracked_insertions_deletions.docx",
    "13_tracked_format_changes.docx",
    "14_threaded_comments.docx",
    "15_mixed_sdt_and_redlines.docx",
    "16_windows_proprietary_fonts.docx",
    "17_open_metric_fonts.docx",
    "18_broken_refs_and_bookmarks.docx",
    "19_missing_alt_text_images.docx",
    "20_hidden_text_and_pii_props.docx",
    "21_mce_alternate_content_and_theme.docx",
    "22_headers_footers_footnotes.docx",
    "23_officer_style_report.docx",
    "24_pandoc_quarto_output.docx",
    "25_libreoffice_writer_output.docx",
];

const UNTOUCHED_OPC_PARTS: &[&str] = &[
    "word/theme/theme1.xml",
    "customXml/item1.xml",
    "word/header1.xml",
    "word/footer1.xml",
    "word/footnotes.xml",
    "word/numbering.xml",
    "word/styles.xml",
    "word/comments.xml",
    "word/commentsExtended.xml",
];

fn fixture_path(name: &str) -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("..")
        .join("fixtures")
        .join("golden")
        .join(name)
}

/// Replace every `<w:sdtContent>...</w:sdtContent>` payload with a fixed marker so
/// tests can assert byte-for-byte identity of all XML outside refreshed controls.
fn mask_sdt_contents(xml: &str) -> String {
    let mut out = String::with_capacity(xml.len());
    let mut rest = xml;
    while let Some(start) = rest.find("<w:sdtContent>") {
        out.push_str(&rest[..start]);
        out.push_str("<w:sdtContent>__MASKED__</w:sdtContent>");
        let after_open = &rest[start + "<w:sdtContent>".len()..];
        let end = after_open
            .find("</w:sdtContent>")
            .expect("matching </w:sdtContent>");
        rest = &after_open[end + "</w:sdtContent>".len()..];
    }
    out.push_str(rest);
    out
}

fn minimal_1x1_png() -> Vec<u8> {
    // 1x1 dark-red RGBA PNG
    vec![
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44,
        0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F,
        0x15, 0xC4, 0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0xD8,
        0x34, 0x35, 0xFC, 0x0F, 0x00, 0x03, 0xB8, 0x01, 0xAF, 0x44, 0x1F, 0x4D, 0xF5, 0x00, 0x00,
        0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
    ]
}

fn minimal_1x1_jpeg() -> Vec<u8> {
    vec![
        0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01, 0x01, 0x00, 0x00,
        0x01, 0x00, 0x01, 0x00, 0x00, 0xFF, 0xDB, 0x00, 0x43, 0x00, 0x01, 0x01, 0x01, 0x01, 0x01,
        0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01,
        0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01,
        0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01,
        0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0xFF,
        0xC0, 0x00, 0x0B, 0x08, 0x00, 0x01, 0x00, 0x01, 0x01, 0x01, 0x11, 0x00, 0xFF, 0xC4, 0x00,
        0x14, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0xFF, 0xC4, 0x00, 0x14, 0x10, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0xDA, 0x00, 0x08,
        0x01, 0x01, 0x00, 0x00, 0x3F, 0x00, 0x00, 0xFF, 0xD9,
    ]
}

fn flip_one_byte(pkg: &mut OpcPackage, part: &str) {
    let bytes = pkg
        .parts
        .get_mut(part)
        .unwrap_or_else(|| panic!("expected OPC part {part} to exist"));
    let idx = bytes.len() / 2;
    bytes[idx] ^= 0x01;
}

#[test]
fn all_25_golden_fixtures_roundtrip_rword_and_ooxmlsdk() {
    assert_eq!(GOLDEN_FIXTURES.len(), 25);
    let tmp = TempDir::new().expect("create temp dir");

    for name in GOLDEN_FIXTURES {
        let input = fixture_path(name);
        assert!(
            input.exists(),
            "missing golden fixture: {}",
            input.display()
        );

        let (doc1, pkg1) = read_docx(&input).unwrap_or_else(|e| panic!("read_docx {name}: {e}"));
        let rword_out = tmp.path().join(format!("rword_{name}"));
        write_docx(&doc1, Some(&pkg1), &rword_out)
            .unwrap_or_else(|e| panic!("write_docx {name}: {e}"));

        let (doc2, pkg2) = read_docx(&rword_out).unwrap_or_else(|e| panic!("re-read {name}: {e}"));
        assert_eq!(
            doc1.blocks.len(),
            doc2.blocks.len(),
            "{name}: block count mismatch after rword roundtrip"
        );
        assert_eq!(
            doc1.paragraph_count(),
            doc2.paragraph_count(),
            "{name}: paragraph count mismatch"
        );
        assert_eq!(
            doc1.table_count(),
            doc2.table_count(),
            "{name}: table count mismatch"
        );
        assert_eq!(
            doc1.binding_count(),
            doc2.binding_count(),
            "{name}: binding count mismatch"
        );

        for part in UNTOUCHED_OPC_PARTS {
            if let Some(orig) = pkg1.parts.get(*part) {
                assert_eq!(
                    pkg2.parts.get(*part),
                    Some(orig),
                    "{name}: OPC part {part} mutated during rword roundtrip"
                );
            }
        }

        #[cfg(feature = "ooxmlsdk-engine")]
        {
            let sdk_out = tmp.path().join(format!("sdk_{name}"));
            rword_ooxml::sdk_adapter::roundtrip_via_ooxmlsdk(&input, &sdk_out)
                .unwrap_or_else(|e| panic!("roundtrip_via_ooxmlsdk {name}: {e}"));
            let (doc_sdk, pkg_sdk) = read_docx(&sdk_out)
                .unwrap_or_else(|e| panic!("read_docx after ooxmlsdk {name}: {e}"));
            assert_eq!(
                doc1.blocks.len(),
                doc_sdk.blocks.len(),
                "{name}: block count mismatch after ooxmlsdk roundtrip"
            );

            for part in UNTOUCHED_OPC_PARTS {
                if pkg1.parts.contains_key(*part) {
                    assert!(
                        pkg_sdk.parts.contains_key(*part),
                        "{name}: ooxmlsdk roundtrip dropped OPC part {part}"
                    );
                }
            }
        }
    }
}

#[allow(clippy::too_many_lines)]
#[test]
fn surgical_sdt_refresh_preserves_surrounding_xml_and_redlines() {
    // 06: Block-level inline stat SDT
    let mut pkg06 = read_package(fixture_path("06_sdt_inline_stat_block.docx")).expect("read 06");
    let before06 = pkg06.get_utf8("word/document.xml").expect("xml 06");
    let mut upd06 = BTreeMap::new();
    upd06.insert(
        "primary_hr".to_string(),
        "HR = 0.65 (95% CI 0.51-0.83)".to_string(),
    );
    assert_eq!(
        refresh_text_bindings(&mut pkg06, &upd06).expect("refresh 06"),
        1
    );
    let after06 = pkg06.get_utf8("word/document.xml").expect("after 06");
    assert_eq!(mask_sdt_contents(&before06), mask_sdt_contents(&after06));
    assert!(after06.contains("HR = 0.65 (95% CI 0.51-0.83)"));
    assert!(after06.contains("Medical writer intro prose remains invariant."));

    // 07: Run-level inline stat SDT inside <w:p>
    let mut pkg07 = read_package(fixture_path("07_sdt_inline_stat_run.docx")).expect("read 07");
    let before07 = pkg07.get_utf8("word/document.xml").expect("xml 07");
    let mut upd07 = BTreeMap::new();
    upd07.insert("inline_hr".to_string(), "0.69".to_string());
    assert_eq!(
        refresh_text_bindings(&mut pkg07, &upd07).expect("refresh 07"),
        1
    );
    let after07 = pkg07.get_utf8("word/document.xml").expect("after 07");
    assert_eq!(mask_sdt_contents(&before07), mask_sdt_contents(&after07));
    assert!(after07.contains("0.69"));
    assert!(after07.contains("The HR was "));
    assert!(after07.contains(" overall."));

    // 08: Multi-row bound table SDT
    let mut pkg08 = read_package(fixture_path("08_sdt_bound_table.docx")).expect("read 08");
    let before08 = pkg08.get_utf8("word/document.xml").expect("xml 08");
    let updated_table = Table {
        id: Uuid::nil(),
        style_id: Some("TableGrid".to_string()),
        column_widths: vec![Twips(3000), Twips(3000), Twips(3000)],
        rows: vec![
            TableRow {
                cells: vec![
                    TableCell::from_text("Subgroup"),
                    TableCell::from_text("N"),
                    TableCell::from_text("Response Rate"),
                ],
                is_header: true,
                cant_split: true,
            },
            TableRow {
                cells: vec![
                    TableCell::from_text("Adult"),
                    TableCell::from_text("192"),
                    TableCell::from_text("64.6%"),
                ],
                is_header: false,
                cant_split: true,
            },
            TableRow {
                cells: vec![
                    TableCell::from_text("Senior"),
                    TableCell::from_text("64"),
                    TableCell::from_text("57.8%"),
                ],
                is_header: false,
                cant_split: true,
            },
        ],
    };
    let mut upd08 = BTreeMap::new();
    upd08.insert("cohort_tbl".to_string(), vec![Block::Table(updated_table)]);
    assert_eq!(
        refresh_sdt_bindings(&mut pkg08, &upd08).expect("refresh 08"),
        1
    );
    let after08 = pkg08.get_utf8("word/document.xml").expect("after 08");
    assert_eq!(mask_sdt_contents(&before08), mask_sdt_contents(&after08));
    assert!(after08.contains("64.6%"));
    assert!(after08.contains("57.8%"));
    assert!(after08.contains("Table interpretation prose remains untouched."));

    // 15: Mixed SDTs interleaved with <w:ins>, <w:del>, comments, and customXml/item1.xml
    let mut pkg15 = read_package(fixture_path("15_mixed_sdt_and_redlines.docx")).expect("read 15");
    let before15 = pkg15.get_utf8("word/document.xml").expect("xml 15");
    let orig_comments15 = pkg15
        .parts
        .get("word/comments.xml")
        .cloned()
        .expect("comments 15");
    let orig_custom15 = pkg15
        .parts
        .get("customXml/item1.xml")
        .cloned()
        .expect("custom 15");

    let mut text_upd15 = BTreeMap::new();
    text_upd15.insert("primary_hr".to_string(), "HR = 0.64".to_string());
    text_upd15.insert("sample_n".to_string(), "256".to_string());
    assert_eq!(
        refresh_text_bindings(&mut pkg15, &text_upd15).expect("refresh text 15"),
        2
    );

    let tbl15 = Table {
        id: Uuid::nil(),
        style_id: None,
        column_widths: vec![Twips(4000), Twips(4000)],
        rows: vec![
            TableRow {
                cells: vec![
                    TableCell::from_text("Metric"),
                    TableCell::from_text("Value"),
                ],
                is_header: true,
                cant_split: false,
            },
            TableRow {
                cells: vec![TableCell::from_text("ORR"), TableCell::from_text("52.1%")],
                is_header: false,
                cant_split: false,
            },
        ],
    };
    let mut tbl_upd15 = BTreeMap::new();
    tbl_upd15.insert("summary_tbl".to_string(), vec![Block::Table(tbl15)]);
    assert_eq!(
        refresh_sdt_bindings(&mut pkg15, &tbl_upd15).expect("refresh tbl 15"),
        1
    );

    let after15 = pkg15.get_utf8("word/document.xml").expect("after 15");
    assert_eq!(mask_sdt_contents(&before15), mask_sdt_contents(&after15));
    assert!(after15.contains("updated wording"));
    assert!(after15.contains("obsolete phrasing"));
    assert_eq!(pkg15.parts.get("word/comments.xml"), Some(&orig_comments15));
    assert_eq!(pkg15.parts.get("customXml/item1.xml"), Some(&orig_custom15));
}

#[test]
fn surgical_sdt_refresh_bound_plots_png_jpeg_svg() {
    let cases = [
        (
            "09_sdt_bound_png_plot.docx",
            "fig_km",
            "KM Figure",
            MediaFormat::Png,
            minimal_1x1_png(),
            "Updated KM survival plot",
        ),
        (
            "10_sdt_bound_jpeg_plot.docx",
            "fig_jpeg",
            "JPEG Figure",
            MediaFormat::Jpeg,
            minimal_1x1_jpeg(),
            "Updated JPEG microscopy plot",
        ),
        (
            "11_sdt_bound_svg_plot.docx",
            "fig_svg",
            "SVG Figure",
            MediaFormat::Svg,
            b"<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"100\" height=\"100\"><circle cx=\"50\" cy=\"50\" r=\"40\"/></svg>".to_vec(),
            "Updated vector SVG plot",
        ),
    ];

    for (file, binding_id, alias, format, bytes, alt_text) in cases {
        let mut pkg = read_package(fixture_path(file)).expect(file);
        let before = pkg.get_utf8("word/document.xml").expect("doc xml");
        let bound = BoundImage {
            binding_id: binding_id.to_string(),
            alias: alias.to_string(),
            format,
            bytes: bytes.clone(),
            width: Emu::from_inches(5),
            height: Emu::from_inches(3),
            alt_text: alt_text.to_string(),
        };
        let matched = refresh_plot_bindings(&mut pkg, &[bound]).expect("refresh plot");
        assert_eq!(matched, 1, "{file}: expected 1 plot SDT matched");

        let after = pkg.get_utf8("word/document.xml").expect("after xml");
        assert_eq!(mask_sdt_contents(&before), mask_sdt_contents(&after));
        assert!(after.contains(alt_text), "{file}: updated alt text missing");
        assert!(
            pkg.parts.values().any(|v| v == &bytes),
            "{file}: updated media payload not written to word/media/*"
        );
    }
}

#[test]
fn redline_extraction_and_qmd_patch_export() {
    let pkg12 =
        read_package(fixture_path("12_tracked_insertions_deletions.docx")).expect("read 12");
    let events12 = extract_redlines(&pkg12).expect("redlines 12");
    assert!(
        events12
            .iter()
            .any(|e| e.kind == RedlineKind::Insertion && e.text == "statistical significance")
    );
    assert!(
        events12
            .iter()
            .any(|e| e.kind == RedlineKind::Deletion && e.text == "nominal trend")
    );

    let qmd_source = "---\ntitle: \"Interim Analysis\"\n---\n\nPrimary endpoint achieved nominal trend at interim lock.\n";
    let patch = generate_redline_patch("report.qmd", qmd_source, &events12);
    assert_eq!(patch.source_path, "report.qmd");
    assert!(patch.hunks_applied >= 1);
    assert!(patch.unified_diff.contains("statistical significance"));

    let pkg13 = read_package(fixture_path("13_tracked_format_changes.docx")).expect("read 13");
    let events13 = extract_redlines(&pkg13).expect("redlines 13");
    assert!(
        events13
            .iter()
            .any(|e| e.kind == RedlineKind::ParagraphFormatChange)
    );
    assert!(
        events13
            .iter()
            .any(|e| e.kind == RedlineKind::RunFormatChange)
    );

    let pkg14 = read_package(fixture_path("14_threaded_comments.docx")).expect("read 14");
    let events14 = extract_redlines(&pkg14).expect("redlines 14");
    let comments: Vec<_> = events14
        .iter()
        .filter(|e| e.kind == RedlineKind::Comment)
        .collect();
    assert_eq!(comments.len(), 3);
    assert!(comments.iter().any(|c| c.resolved == Some(true)));
    assert!(comments.iter().any(|c| c.resolved == Some(false)));
    assert!(comments.iter().any(|c| c.parent_id.is_some()));
}

#[test]
fn gxp_seal_and_one_byte_tamper_detection_across_parts() {
    // Document + media tampering (09)
    let mut pkg_media = read_package(fixture_path("09_sdt_bound_png_plot.docx")).expect("read 09");
    let _seal1 = seal_package(&mut pkg_media, "R 4.5.0", "km_analysis.R").expect("seal 09");
    let (ok, _) = verify_package_seal(&pkg_media).expect("verify 09");
    assert!(ok);

    let mut tampered_doc = pkg_media.clone();
    flip_one_byte(&mut tampered_doc, "word/document.xml");
    assert!(
        !verify_package_seal(&tampered_doc)
            .expect("verify doc tamper")
            .0
    );

    let mut tampered_png = pkg_media.clone();
    flip_one_byte(&mut tampered_png, "word/media/chart1.png");
    assert!(
        !verify_package_seal(&tampered_png)
            .expect("verify media tamper")
            .0
    );

    // Styles tampering (02)
    let mut pkg_styles =
        read_package(fixture_path("02_headings_and_styles.docx")).expect("read 02");
    let _seal2 = seal_package(&mut pkg_styles, "R 4.5.0", "styles_check.R").expect("seal 02");
    assert!(verify_package_seal(&pkg_styles).expect("verify 02").0);

    let mut tampered_styles = pkg_styles.clone();
    flip_one_byte(&mut tampered_styles, "word/styles.xml");
    assert!(
        !verify_package_seal(&tampered_styles)
            .expect("verify styles tamper")
            .0
    );
}

#[test]
fn sanitization_strips_deletions_hidden_text_comments_and_pii() {
    let mut pkg20 =
        read_package(fixture_path("20_hidden_text_and_pii_props.docx")).expect("read 20");
    let removed20 = sanitize_package(&mut pkg20).expect("sanitize 20");
    assert!(removed20 >= 1);
    let doc20 = pkg20.get_utf8("word/document.xml").expect("doc 20");
    assert!(!doc20.contains("HIDDEN_PII_DO_NOT_LEAK_SSN_000_00_0000"));
    assert!(doc20.contains("Public efficacy statement."));
    assert!(!pkg20.parts.contains_key("docProps/core.xml"));
    assert!(!pkg20.parts.contains_key("docProps/app.xml"));

    let mut pkg12 =
        read_package(fixture_path("12_tracked_insertions_deletions.docx")).expect("read 12");
    sanitize_package(&mut pkg12).expect("sanitize 12");
    let doc12 = pkg12.get_utf8("word/document.xml").expect("doc 12");
    assert!(!doc12.contains("nominal trend"));
    assert!(doc12.contains("statistical significance"));

    let mut pkg14 = read_package(fixture_path("14_threaded_comments.docx")).expect("read 14");
    sanitize_package(&mut pkg14).expect("sanitize 14");
    assert!(!pkg14.parts.contains_key("word/comments.xml"));
    assert!(!pkg14.parts.contains_key("word/commentsExtended.xml"));
}

#[test]
fn preflight_audits_fonts_broken_refs_and_missing_alt_text() {
    let pkg16 = read_package(fixture_path("16_windows_proprietary_fonts.docx")).expect("read 16");
    let rep16 = preflight_package(&pkg16).expect("preflight 16");
    assert!(!rep16.ok);
    assert_eq!(rep16.font_substitutions, 5);

    let pkg17 = read_package(fixture_path("17_open_metric_fonts.docx")).expect("read 17");
    let rep17 = preflight_package(&pkg17).expect("preflight 17");
    assert!(rep17.ok);
    assert_eq!(rep17.font_substitutions, 0);
    assert_eq!(rep17.issues, Vec::<rword_core::PreflightIssue>::new());

    let pkg18 = read_package(fixture_path("18_broken_refs_and_bookmarks.docx")).expect("read 18");
    let rep18 = preflight_package(&pkg18).expect("preflight 18");
    assert!(!rep18.ok);
    assert!(rep18.broken_refs >= 2);

    let pkg19 = read_package(fixture_path("19_missing_alt_text_images.docx")).expect("read 19");
    let rep19 = preflight_package(&pkg19).expect("preflight 19");
    assert!(!rep19.ok);
    assert!(rep19.missing_alt_text >= 1);
}

#[test]
fn snapshots_redlines_preflight_and_refreshed_fragments() {
    let mut redline_bundle = BTreeMap::new();
    for file in [
        "12_tracked_insertions_deletions.docx",
        "13_tracked_format_changes.docx",
        "14_threaded_comments.docx",
    ] {
        let pkg = read_package(fixture_path(file)).expect(file);
        redline_bundle.insert(file, extract_redlines(&pkg).expect(file));
    }
    insta::assert_json_snapshot!("golden_redlines_12_13_14", redline_bundle);

    let mut preflight_bundle = BTreeMap::new();
    for file in [
        "16_windows_proprietary_fonts.docx",
        "17_open_metric_fonts.docx",
        "18_broken_refs_and_bookmarks.docx",
        "19_missing_alt_text_images.docx",
    ] {
        let pkg = read_package(fixture_path(file)).expect(file);
        preflight_bundle.insert(file, preflight_package(&pkg).expect(file));
    }
    insta::assert_json_snapshot!("golden_preflight_16_17_18_19", preflight_bundle);

    let mut pkg06 = read_package(fixture_path("06_sdt_inline_stat_block.docx")).expect("read 06");
    let mut upd06 = BTreeMap::new();
    upd06.insert("primary_hr".to_string(), "HR = 0.65".to_string());
    refresh_text_bindings(&mut pkg06, &upd06).expect("refresh 06");

    let refreshed_doc06 = pkg06.get_utf8("word/document.xml").expect("doc06");
    insta::assert_snapshot!("golden_refreshed_doc_06", refreshed_doc06);

    let manifest_raw = pkg06
        .get_utf8(BINDINGS_MANIFEST_PART)
        .expect("bindings manifest");
    let manifest_json_str = manifest_raw
        .split("<![CDATA[")
        .nth(1)
        .and_then(|s| s.split("]]>").next())
        .expect("cdata json");
    let mut manifest_val: serde_json::Value =
        serde_json::from_str(manifest_json_str).expect("parse manifest json");
    if let Some(obj) = manifest_val.as_object_mut() {
        obj.insert(
            "updated_at_utc".to_string(),
            serde_json::Value::String("<NORMALIZED_UTC>".to_string()),
        );
        if let Some(bindings) = obj.get_mut("bindings").and_then(|v| v.as_object_mut()) {
            for entry in bindings.values_mut() {
                if let Some(entry_obj) = entry.as_object_mut() {
                    entry_obj.insert(
                        "updatedAtUtc".to_string(),
                        serde_json::Value::String("<NORMALIZED_UTC>".to_string()),
                    );
                }
            }
        }
    }
    insta::assert_json_snapshot!("golden_bindings_manifest_06", manifest_val);
}
