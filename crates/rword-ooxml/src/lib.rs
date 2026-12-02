pub mod diff;
pub mod html;
pub mod opc;
pub mod reader;
pub mod sdk_adapter;
pub mod surgical;
pub mod writer;

use std::collections::BTreeMap;
use std::fs::File;
use std::path::Path;

use rword_core::{BoundImage, Document};
use thiserror::Error;

pub use diff::{DiffSummary, auto_tag_sdt_tables, diff_docx, diff_packages};
pub use html::{docx_gui_snapshot_json, render_docx_to_html};
pub use opc::{OpcPackage, embed_media_asset};
pub use surgical::{
    BINDINGS_MANIFEST_PART, PROVENANCE_PART, SOURCEMAP_PART, extract_redlines, file_sha256,
    generate_redline_patch, preflight_package, read_sourcemap_json, refresh_image_bindings,
    refresh_sdt_bindings, refresh_text_bindings, sanitize_package, sanitize_package_full,
    sanitize_package_with_options, seal_package, seal_package_with_env, verify_package_seal,
    write_sourcemap_json,
};

#[derive(Debug, Error)]
pub enum OoxmlError {
    #[error("I/O error: {0}")]
    Io(#[from] std::io::Error),

    #[error("ZIP archive error: {0}")]
    Zip(#[from] zip::result::ZipError),

    #[error("missing required OOXML part: {0}")]
    MissingPart(String),

    #[error("XML parse error: {0}")]
    XmlParse(String),

    #[error("XML write error: {0}")]
    XmlWrite(String),

    #[error("ooxmlsdk engine error: {0}")]
    Sdk(String),
}

pub type OoxmlResult<T> = Result<T, OoxmlError>;

pub fn read_package(path: impl AsRef<Path>) -> OoxmlResult<OpcPackage> {
    let file = File::open(path)?;
    OpcPackage::read_from(file)
}

pub fn write_package(pkg: &OpcPackage, path: impl AsRef<Path>) -> OoxmlResult<()> {
    let file = File::create(path)?;
    pkg.write_to(file)
}

pub fn read_docx(path: impl AsRef<Path>) -> OoxmlResult<(Document, OpcPackage)> {
    let path_ref = path.as_ref();
    #[cfg(feature = "ooxmlsdk-engine")]
    {
        let _sdk_doc =
            ooxmlsdk::parts::wordprocessing_document::WordprocessingDocument::new_from_file(
                path_ref,
            )
            .map_err(|e| OoxmlError::Sdk(e.to_string()))?;
    }
    let pkg = read_package(path_ref)?;
    let xml = pkg
        .get_utf8("word/document.xml")
        .ok_or_else(|| OoxmlError::MissingPart("word/document.xml".to_string()))?;
    let doc = reader::parse_document_xml(&xml)?;
    Ok((doc, pkg))
}

pub fn write_docx(
    doc: &Document,
    base_pkg: Option<&OpcPackage>,
    path: impl AsRef<Path>,
) -> OoxmlResult<()> {
    let mut pkg = base_pkg.cloned().unwrap_or_default();
    if !pkg.parts.contains_key("[Content_Types].xml") {
        pkg.set_utf8("[Content_Types].xml", writer::CONTENT_TYPES_XML);
    }
    if !pkg.parts.contains_key("_rels/.rels") {
        pkg.set_utf8("_rels/.rels", writer::ROOT_RELS_XML);
    }
    for asset in &doc.media {
        if !pkg.parts.contains_key(&asset.media_part) {
            let stem = asset
                .media_part
                .rsplit('/')
                .next()
                .and_then(|s| s.split('.').next());
            let _ = embed_media_asset(&mut pkg, asset.format, asset.bytes.clone(), stem)?;
        }
    }
    let xml = writer::serialize_document_xml(doc)?;
    pkg.set_utf8("word/document.xml", xml);

    let path_ref = path.as_ref();
    write_package(&pkg, path_ref)?;
    #[cfg(feature = "ooxmlsdk-engine")]
    {
        let _sdk_doc =
            ooxmlsdk::parts::wordprocessing_document::WordprocessingDocument::new_from_file(
                path_ref,
            )
            .map_err(|e| OoxmlError::Sdk(e.to_string()))?;
    }
    Ok(())
}

/// Convenience slice wrapper around `refresh_image_bindings()` for refreshing bound plots.
pub fn refresh_plot_bindings(pkg: &mut OpcPackage, plots: &[BoundImage]) -> OoxmlResult<usize> {
    let map: BTreeMap<String, BoundImage> = plots
        .iter()
        .map(|p| (p.binding_id.clone(), p.clone()))
        .collect();
    refresh_image_bindings(pkg, &map)
}

#[cfg(test)]
mod tests {
    use super::*;
    use rword_core::{BindingKind, Block, Paragraph, RedlineKind, Run, SdtBlock};
    use std::collections::BTreeMap;
    use tempfile::NamedTempFile;

    #[test]
    fn surgical_sdt_refresh_preserves_reviewer_prose_and_redlines() {
        let mut doc = Document::new();
        doc.push_paragraph(Paragraph::from_text(
            "Medical writer prose stays untouched.",
        ));
        doc.push_sdt(SdtBlock {
            binding_id: "primary_hr".to_string(),
            alias: "Primary Hazard Ratio".to_string(),
            kind: BindingKind::InlineStat,
            content: vec![Block::Paragraph(Paragraph::from_text("HR = 0.72"))],
        });

        let tmp = NamedTempFile::new().expect("temp file");
        write_docx(&doc, None, tmp.path()).expect("write docx");

        let mut pkg = read_package(tmp.path()).expect("read pkg");
        // Inject a reviewer Track Change into the XML to prove surgical refresh preserves it
        let xml = pkg.get_utf8("word/document.xml").expect("doc xml");
        let injected = xml.replace(
            "</w:body>",
            r#"<w:p><w:ins w:id="1" w:author="Dr. Tan" w:date="2026-11-29T00:00:00Z"><w:r><w:t>Approved addendum</w:t></w:r></w:ins><w:del w:id="2" w:author="Dr. Tan" w:date="2026-11-29T00:01:00Z"><w:r><w:delText>Draft secret</w:delText></w:r></w:del></w:p></w:body>"#,
        );
        pkg.set_utf8("word/document.xml", injected);

        let mut updates = BTreeMap::new();
        updates.insert(
            "primary_hr".to_string(),
            "HR = 0.68 (p < 0.001)".to_string(),
        );
        let matched = refresh_text_bindings(&mut pkg, &updates).expect("surgical refresh");
        assert_eq!(matched, 1);

        let refreshed_xml = pkg.get_utf8("word/document.xml").expect("refreshed xml");
        assert!(
            refreshed_xml.contains("HR = 0.68 (p &lt; 0.001)")
                || refreshed_xml.contains("HR = 0.68")
        );
        assert!(refreshed_xml.contains("Medical writer prose stays untouched."));
        assert!(refreshed_xml.contains("Approved addendum"));

        let redlines = extract_redlines(&pkg).expect("extract redlines");
        assert_eq!(redlines.len(), 2);
        assert_eq!(redlines[0].kind, RedlineKind::Insertion);
        assert_eq!(redlines[1].kind, RedlineKind::Deletion);
        assert_eq!(redlines[1].text, "Draft secret");

        // Seal and verify tamper detection
        let _seal = seal_package(&mut pkg, "R 4.5.0", "interim_analysis.R").expect("seal");
        let (ok, _) = verify_package_seal(&pkg).expect("verify ok");
        assert!(ok);

        // Sanitize strips deletions and mutates document.xml (causing seal mismatch as expected)
        let stripped = sanitize_package(&mut pkg).expect("sanitize");
        assert!(stripped >= 2);
        let sanitized_xml = pkg.get_utf8("word/document.xml").expect("sanitized");
        assert!(!sanitized_xml.contains("Draft secret"));
        assert!(sanitized_xml.contains("Approved addendum"));
        let (still_ok, _) = verify_package_seal(&pkg).expect("verify tampered");
        assert!(!still_ok);
    }

    #[test]
    fn preflight_detects_proprietary_windows_fonts() {
        let mut doc = Document::new();
        let mut run = Run::text("Windows Calibri body text");
        run.props.font_family = Some("Calibri".to_string());
        let mut p = Paragraph::from_text("");
        p.runs = vec![run];
        doc.push_paragraph(p);

        let tmp = NamedTempFile::new().expect("temp file");
        write_docx(&doc, None, tmp.path()).expect("write");
        let pkg = read_package(tmp.path()).expect("read");
        let report = preflight_package(&pkg).expect("preflight");
        assert!(!report.ok);
        assert_eq!(report.font_substitutions, 1);
        assert!(report.issues[0].recommendation.contains("Carlito"));
    }
}
