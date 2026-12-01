use quick_xml::Writer;
use quick_xml::events::{BytesDecl, BytesEnd, BytesStart, BytesText, Event};
use rword_core::{Alignment, Block, Document, Emu, InlineContent, Paragraph, Run, SdtBlock, Table};
use std::io::Cursor;

use crate::reader::{RWORD_TAG_PREFIX, W_NS};
use crate::{OoxmlError, OoxmlResult};

const R_NS: &str = "http://schemas.openxmlformats.org/officeDocument/2006/relationships";
const WP_NS: &str = "http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing";
const A_NS: &str = "http://schemas.openxmlformats.org/drawingml/2006/main";
const PIC_NS: &str = "http://schemas.openxmlformats.org/drawingml/2006/picture";
const ASVG_NS: &str = "http://schemas.microsoft.com/office/drawing/2016/SVG/main";
const SVG_EXT_URI: &str = "{96DAC541-7B7A-43D3-8B79-37D633B846F1}";

pub const CONTENT_TYPES_XML: &str = r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
</Types>"#;

pub const ROOT_RELS_XML: &str = r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>"#;

/// Ensure `xmlns:wp`, `xmlns:a`, `xmlns:pic`, and `xmlns:r` are declared on `<w:document ...>`.
///
/// Leaves all content outside the opening `<w:document>` tag untouched byte-for-byte.
#[must_use]
pub fn ensure_drawing_namespaces(doc_xml: &str) -> String {
    let Some(start_idx) = find_document_start_tag(doc_xml) else {
        return doc_xml.to_string();
    };
    let Some(tag_end_rel) = find_tag_close(&doc_xml[start_idx..]) else {
        return doc_xml.to_string();
    };
    let tag_end_idx = start_idx + tag_end_rel;
    let open_tag = &doc_xml[start_idx..=tag_end_idx];

    let required = [
        ("xmlns:wp", WP_NS),
        ("xmlns:a", A_NS),
        ("xmlns:pic", PIC_NS),
        ("xmlns:r", R_NS),
    ];

    let mut additions = String::new();
    for (attr, uri) in required {
        let eq_prefix = format!("{attr}=");
        if !open_tag.contains(&eq_prefix) {
            use std::fmt::Write as _;
            let _ = write!(&mut additions, " {attr}=\"{uri}\"");
        }
    }

    if additions.is_empty() {
        return doc_xml.to_string();
    }

    let insert_at = if doc_xml[..=tag_end_idx].ends_with("/>") {
        tag_end_idx - 1
    } else {
        tag_end_idx
    };

    let mut out = String::with_capacity(doc_xml.len() + additions.len());
    out.push_str(&doc_xml[..insert_at]);
    out.push_str(&additions);
    out.push_str(&doc_xml[insert_at..]);
    out
}

fn find_document_start_tag(xml: &str) -> Option<usize> {
    let needle = "<w:document";
    let mut offset = 0usize;
    while let Some(pos) = xml[offset..].find(needle) {
        let abs = offset + pos;
        let next_byte = xml.as_bytes().get(abs + needle.len()).copied();
        if matches!(next_byte, Some(b'>' | b'/' | b' ' | b'\t' | b'\r' | b'\n')) {
            return Some(abs);
        }
        offset = abs + needle.len();
    }
    None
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

pub fn serialize_document_xml(doc: &Document) -> OoxmlResult<String> {
    let mut writer = Writer::new(Cursor::new(Vec::new()));
    writer
        .write_event(Event::Decl(BytesDecl::new(
            "1.0",
            Some("UTF-8"),
            Some("yes"),
        )))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;

    let mut root = BytesStart::new("w:document");
    root.push_attribute(("xmlns:w", W_NS));
    root.push_attribute(("xmlns:r", R_NS));
    root.push_attribute(("xmlns:wp", WP_NS));
    root.push_attribute(("xmlns:a", A_NS));
    root.push_attribute(("xmlns:pic", PIC_NS));
    writer
        .write_event(Event::Start(root))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;

    writer
        .write_event(Event::Start(BytesStart::new("w:body")))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;

    for block in &doc.blocks {
        write_block(&mut writer, block)?;
    }

    writer
        .write_event(Event::Start(BytesStart::new("w:sectPr")))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    let mut pg_sz = BytesStart::new("w:pgSz");
    pg_sz.push_attribute(("w:w", "12240"));
    pg_sz.push_attribute(("w:h", "15840"));
    writer
        .write_event(Event::Empty(pg_sz))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    writer
        .write_event(Event::End(BytesEnd::new("w:sectPr")))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;

    writer
        .write_event(Event::End(BytesEnd::new("w:body")))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    writer
        .write_event(Event::End(BytesEnd::new("w:document")))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;

    let bytes = writer.into_inner().into_inner();
    String::from_utf8(bytes).map_err(|e| OoxmlError::XmlWrite(e.to_string()))
}

pub fn serialize_blocks_fragment(blocks: &[Block]) -> OoxmlResult<String> {
    let mut writer = Writer::new(Cursor::new(Vec::new()));
    for block in blocks {
        write_block(&mut writer, block)?;
    }
    let bytes = writer.into_inner().into_inner();
    String::from_utf8(bytes).map_err(|e| OoxmlError::XmlWrite(e.to_string()))
}

/// Serialize a single `Run` as a `<w:r>...</w:r>` XML fragment for inline `<w:sdt>` refresh.
pub fn serialize_run_fragment(run: &Run) -> OoxmlResult<String> {
    let mut writer = Writer::new(Cursor::new(Vec::new()));
    write_run(&mut writer, run)?;
    let bytes = writer.into_inner().into_inner();
    String::from_utf8(bytes).map_err(|e| OoxmlError::XmlWrite(e.to_string()))
}

/// Serialize an ECMA-376 inline `DrawingML` `<w:drawing>` payload for `rel_id` (and optional
/// `asvg:svgBlip` extension when `is_svg` is `true`).
pub fn serialize_inline_drawing_xml(
    rel_id: &str,
    width: Emu,
    height: Emu,
    alt_text: &str,
    doc_pr_id: u32,
    is_svg: bool,
) -> OoxmlResult<String> {
    let mut writer = Writer::new(Cursor::new(Vec::new()));
    write_inline_drawing(
        &mut writer,
        rel_id,
        width,
        height,
        alt_text,
        doc_pr_id,
        is_svg,
    )?;
    let bytes = writer.into_inner().into_inner();
    String::from_utf8(bytes).map_err(|e| OoxmlError::XmlWrite(e.to_string()))
}

#[allow(clippy::too_many_lines)]
fn write_inline_drawing(
    writer: &mut Writer<Cursor<Vec<u8>>>,
    rel_id: &str,
    width: Emu,
    height: Emu,
    alt_text: &str,
    doc_pr_id: u32,
    is_svg: bool,
) -> OoxmlResult<()> {
    let cx = width.0.max(0).to_string();
    let cy = height.0.max(0).to_string();
    let id_str = doc_pr_id.to_string();
    let name_str = format!("Picture {doc_pr_id}");

    write_start(writer, "w:drawing")?;

    let mut inline = BytesStart::new("wp:inline");
    inline.push_attribute(("distT", "0"));
    inline.push_attribute(("distB", "0"));
    inline.push_attribute(("distL", "0"));
    inline.push_attribute(("distR", "0"));
    writer
        .write_event(Event::Start(inline))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;

    let mut extent = BytesStart::new("wp:extent");
    extent.push_attribute(("cx", cx.as_str()));
    extent.push_attribute(("cy", cy.as_str()));
    writer
        .write_event(Event::Empty(extent))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;

    let mut effect_extent = BytesStart::new("wp:effectExtent");
    effect_extent.push_attribute(("l", "0"));
    effect_extent.push_attribute(("t", "0"));
    effect_extent.push_attribute(("r", "0"));
    effect_extent.push_attribute(("b", "0"));
    writer
        .write_event(Event::Empty(effect_extent))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;

    let mut doc_pr = BytesStart::new("wp:docPr");
    doc_pr.push_attribute(("id", id_str.as_str()));
    doc_pr.push_attribute(("name", name_str.as_str()));
    doc_pr.push_attribute(("descr", alt_text));
    writer
        .write_event(Event::Empty(doc_pr))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;

    write_start(writer, "wp:cNvGraphicFramePr")?;
    let mut frame_locks = BytesStart::new("a:graphicFrameLocks");
    frame_locks.push_attribute(("xmlns:a", A_NS));
    frame_locks.push_attribute(("noChangeAspect", "1"));
    writer
        .write_event(Event::Empty(frame_locks))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    write_end(writer, "wp:cNvGraphicFramePr")?;

    let mut graphic = BytesStart::new("a:graphic");
    graphic.push_attribute(("xmlns:a", A_NS));
    writer
        .write_event(Event::Start(graphic))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;

    let mut graphic_data = BytesStart::new("a:graphicData");
    graphic_data.push_attribute(("uri", PIC_NS));
    writer
        .write_event(Event::Start(graphic_data))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;

    let mut pic = BytesStart::new("pic:pic");
    pic.push_attribute(("xmlns:pic", PIC_NS));
    writer
        .write_event(Event::Start(pic))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;

    write_start(writer, "pic:nvPicPr")?;
    let mut cnv_pr = BytesStart::new("pic:cNvPr");
    cnv_pr.push_attribute(("id", id_str.as_str()));
    cnv_pr.push_attribute(("name", name_str.as_str()));
    cnv_pr.push_attribute(("descr", alt_text));
    writer
        .write_event(Event::Empty(cnv_pr))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    writer
        .write_event(Event::Empty(BytesStart::new("pic:cNvPicPr")))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    write_end(writer, "pic:nvPicPr")?;

    write_start(writer, "pic:blipFill")?;
    let mut blip = BytesStart::new("a:blip");
    blip.push_attribute(("r:embed", rel_id));
    if is_svg {
        writer
            .write_event(Event::Start(blip))
            .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
        write_start(writer, "a:extLst")?;
        let mut ext = BytesStart::new("a:ext");
        ext.push_attribute(("uri", SVG_EXT_URI));
        writer
            .write_event(Event::Start(ext))
            .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
        let mut svg_blip = BytesStart::new("asvg:svgBlip");
        svg_blip.push_attribute(("xmlns:asvg", ASVG_NS));
        svg_blip.push_attribute(("r:embed", rel_id));
        writer
            .write_event(Event::Empty(svg_blip))
            .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
        write_end(writer, "a:ext")?;
        write_end(writer, "a:extLst")?;
        write_end(writer, "a:blip")?;
    } else {
        writer
            .write_event(Event::Empty(blip))
            .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    }
    write_start(writer, "a:stretch")?;
    writer
        .write_event(Event::Empty(BytesStart::new("a:fillRect")))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    write_end(writer, "a:stretch")?;
    write_end(writer, "pic:blipFill")?;

    write_start(writer, "pic:spPr")?;
    write_start(writer, "a:xfrm")?;
    let mut off = BytesStart::new("a:off");
    off.push_attribute(("x", "0"));
    off.push_attribute(("y", "0"));
    writer
        .write_event(Event::Empty(off))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    let mut sp_ext = BytesStart::new("a:ext");
    sp_ext.push_attribute(("cx", cx.as_str()));
    sp_ext.push_attribute(("cy", cy.as_str()));
    writer
        .write_event(Event::Empty(sp_ext))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    write_end(writer, "a:xfrm")?;

    let mut prst_geom = BytesStart::new("a:prstGeom");
    prst_geom.push_attribute(("prst", "rect"));
    writer
        .write_event(Event::Start(prst_geom))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    writer
        .write_event(Event::Empty(BytesStart::new("a:avLst")))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    write_end(writer, "a:prstGeom")?;
    write_end(writer, "pic:spPr")?;

    write_end(writer, "pic:pic")?;
    write_end(writer, "a:graphicData")?;
    write_end(writer, "a:graphic")?;
    write_end(writer, "wp:inline")?;
    write_end(writer, "w:drawing")?;
    Ok(())
}

fn write_start(writer: &mut Writer<Cursor<Vec<u8>>>, tag: &str) -> OoxmlResult<()> {
    writer
        .write_event(Event::Start(BytesStart::new(tag)))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))
}

fn write_end(writer: &mut Writer<Cursor<Vec<u8>>>, tag: &str) -> OoxmlResult<()> {
    writer
        .write_event(Event::End(BytesEnd::new(tag)))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))
}

fn is_svg_rel_hint(rel_id: &str) -> bool {
    rel_id.to_ascii_lowercase().contains("svg")
}

fn write_block(writer: &mut Writer<Cursor<Vec<u8>>>, block: &Block) -> OoxmlResult<()> {
    match block {
        Block::Paragraph(p) => write_paragraph(writer, p),
        Block::Table(t) => write_table(writer, t),
        Block::Sdt(s) => write_sdt(writer, s),
    }
}

fn write_sdt(writer: &mut Writer<Cursor<Vec<u8>>>, sdt: &SdtBlock) -> OoxmlResult<()> {
    writer
        .write_event(Event::Start(BytesStart::new("w:sdt")))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;

    writer
        .write_event(Event::Start(BytesStart::new("w:sdtPr")))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    if !sdt.alias.is_empty() {
        let mut alias = BytesStart::new("w:alias");
        alias.push_attribute(("w:val", sdt.alias.as_str()));
        writer
            .write_event(Event::Empty(alias))
            .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    }
    let tag_val = format!("{RWORD_TAG_PREFIX}{}", sdt.binding_id);
    let mut tag = BytesStart::new("w:tag");
    tag.push_attribute(("w:val", tag_val.as_str()));
    writer
        .write_event(Event::Empty(tag))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    writer
        .write_event(Event::End(BytesEnd::new("w:sdtPr")))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;

    writer
        .write_event(Event::Start(BytesStart::new("w:sdtContent")))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    for block in &sdt.content {
        write_block(writer, block)?;
    }
    writer
        .write_event(Event::End(BytesEnd::new("w:sdtContent")))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;

    writer
        .write_event(Event::End(BytesEnd::new("w:sdt")))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    Ok(())
}

fn write_paragraph(writer: &mut Writer<Cursor<Vec<u8>>>, p: &Paragraph) -> OoxmlResult<()> {
    writer
        .write_event(Event::Start(BytesStart::new("w:p")))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;

    writer
        .write_event(Event::Start(BytesStart::new("w:pPr")))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    if let Some(style_id) = &p.props.style_id {
        let mut st = BytesStart::new("w:pStyle");
        st.push_attribute(("w:val", style_id.as_str()));
        writer
            .write_event(Event::Empty(st))
            .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    }
    if p.props.keep_next {
        writer
            .write_event(Event::Empty(BytesStart::new("w:keepNext")))
            .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    }
    if p.props.space_before.0 > 0 || p.props.space_after.0 > 0 {
        let mut spacing = BytesStart::new("w:spacing");
        let before_str = p.props.space_before.0.to_string();
        let after_str = p.props.space_after.0.to_string();
        if p.props.space_before.0 > 0 {
            spacing.push_attribute(("w:before", before_str.as_str()));
        }
        if p.props.space_after.0 > 0 {
            spacing.push_attribute(("w:after", after_str.as_str()));
        }
        writer
            .write_event(Event::Empty(spacing))
            .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    }
    let jc_val = match p.props.alignment {
        Alignment::Left => "left",
        Alignment::Center => "center",
        Alignment::Right => "right",
        Alignment::Justify => "both",
    };
    let mut jc = BytesStart::new("w:jc");
    jc.push_attribute(("w:val", jc_val));
    writer
        .write_event(Event::Empty(jc))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    writer
        .write_event(Event::End(BytesEnd::new("w:pPr")))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;

    for run in &p.runs {
        write_run(writer, run)?;
    }

    writer
        .write_event(Event::End(BytesEnd::new("w:p")))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    Ok(())
}

#[allow(clippy::too_many_lines)]
fn write_run(writer: &mut Writer<Cursor<Vec<u8>>>, run: &Run) -> OoxmlResult<()> {
    writer
        .write_event(Event::Start(BytesStart::new("w:r")))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;

    let has_rpr = run.props.bold
        || run.props.italic
        || run.props.underline
        || run.props.strikethrough
        || run.props.font_size.is_some()
        || run.props.color_hex.is_some()
        || run.props.font_family.is_some();

    if has_rpr {
        writer
            .write_event(Event::Start(BytesStart::new("w:rPr")))
            .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
        if let Some(font) = &run.props.font_family {
            let mut rf = BytesStart::new("w:rFonts");
            rf.push_attribute(("w:ascii", font.as_str()));
            rf.push_attribute(("w:hAnsi", font.as_str()));
            writer
                .write_event(Event::Empty(rf))
                .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
        }
        if run.props.bold {
            writer
                .write_event(Event::Empty(BytesStart::new("w:b")))
                .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
        }
        if run.props.italic {
            writer
                .write_event(Event::Empty(BytesStart::new("w:i")))
                .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
        }
        if run.props.underline {
            let mut u = BytesStart::new("w:u");
            u.push_attribute(("w:val", "single"));
            writer
                .write_event(Event::Empty(u))
                .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
        }
        if run.props.strikethrough {
            writer
                .write_event(Event::Empty(BytesStart::new("w:strike")))
                .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
        }
        if let Some(sz) = run.props.font_size {
            let v = sz.0.to_string();
            let mut el = BytesStart::new("w:sz");
            el.push_attribute(("w:val", v.as_str()));
            writer
                .write_event(Event::Empty(el))
                .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
        }
        if let Some(color) = &run.props.color_hex {
            let mut el = BytesStart::new("w:color");
            el.push_attribute(("w:val", color.as_str()));
            writer
                .write_event(Event::Empty(el))
                .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
        }
        writer
            .write_event(Event::End(BytesEnd::new("w:rPr")))
            .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    }

    match &run.content {
        InlineContent::Text(t) => {
            let mut el = BytesStart::new("w:t");
            el.push_attribute(("xml:space", "preserve"));
            writer
                .write_event(Event::Start(el))
                .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
            writer
                .write_event(Event::Text(BytesText::new(t)))
                .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
            writer
                .write_event(Event::End(BytesEnd::new("w:t")))
                .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
        }
        InlineContent::Tab => {
            writer
                .write_event(Event::Empty(BytesStart::new("w:tab")))
                .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
        }
        InlineContent::LineBreak => {
            writer
                .write_event(Event::Empty(BytesStart::new("w:br")))
                .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
        }
        InlineContent::PageBreak => {
            let mut br = BytesStart::new("w:br");
            br.push_attribute(("w:type", "page"));
            writer
                .write_event(Event::Empty(br))
                .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
        }
        InlineContent::InlineImage {
            rel_id,
            width,
            height,
            alt_text,
        } => {
            write_inline_drawing(
                writer,
                rel_id,
                *width,
                *height,
                alt_text,
                1,
                is_svg_rel_hint(rel_id),
            )?;
        }
    }

    writer
        .write_event(Event::End(BytesEnd::new("w:r")))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    Ok(())
}

fn write_table(writer: &mut Writer<Cursor<Vec<u8>>>, table: &Table) -> OoxmlResult<()> {
    writer
        .write_event(Event::Start(BytesStart::new("w:tbl")))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;

    if let Some(style_id) = &table.style_id {
        writer
            .write_event(Event::Start(BytesStart::new("w:tblPr")))
            .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
        let mut st = BytesStart::new("w:tblStyle");
        st.push_attribute(("w:val", style_id.as_str()));
        writer
            .write_event(Event::Empty(st))
            .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
        writer
            .write_event(Event::End(BytesEnd::new("w:tblPr")))
            .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    }

    if !table.column_widths.is_empty() {
        writer
            .write_event(Event::Start(BytesStart::new("w:tblGrid")))
            .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
        for w in &table.column_widths {
            let s = w.0.to_string();
            let mut col = BytesStart::new("w:gridCol");
            col.push_attribute(("w:w", s.as_str()));
            writer
                .write_event(Event::Empty(col))
                .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
        }
        writer
            .write_event(Event::End(BytesEnd::new("w:tblGrid")))
            .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    }

    for row in &table.rows {
        writer
            .write_event(Event::Start(BytesStart::new("w:tr")))
            .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
        if row.is_header || row.cant_split {
            writer
                .write_event(Event::Start(BytesStart::new("w:trPr")))
                .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
            if row.is_header {
                writer
                    .write_event(Event::Empty(BytesStart::new("w:tblHeader")))
                    .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
            }
            if row.cant_split {
                writer
                    .write_event(Event::Empty(BytesStart::new("w:cantSplit")))
                    .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
            }
            writer
                .write_event(Event::End(BytesEnd::new("w:trPr")))
                .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
        }
        for cell in &row.cells {
            writer
                .write_event(Event::Start(BytesStart::new("w:tc")))
                .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
            if cell.grid_span > 1 || cell.shading_hex.is_some() {
                writer
                    .write_event(Event::Start(BytesStart::new("w:tcPr")))
                    .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
                if cell.grid_span > 1 {
                    let span_str = cell.grid_span.to_string();
                    let mut gs = BytesStart::new("w:gridSpan");
                    gs.push_attribute(("w:val", span_str.as_str()));
                    writer
                        .write_event(Event::Empty(gs))
                        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
                }
                if let Some(fill) = &cell.shading_hex {
                    let mut shd = BytesStart::new("w:shd");
                    shd.push_attribute(("w:val", "clear"));
                    shd.push_attribute(("w:color", "auto"));
                    shd.push_attribute(("w:fill", fill.as_str()));
                    writer
                        .write_event(Event::Empty(shd))
                        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
                }
                writer
                    .write_event(Event::End(BytesEnd::new("w:tcPr")))
                    .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
            }
            for block in &cell.blocks {
                write_block(writer, block)?;
            }
            writer
                .write_event(Event::End(BytesEnd::new("w:tc")))
                .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
        }
        writer
            .write_event(Event::End(BytesEnd::new("w:tr")))
            .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    }

    writer
        .write_event(Event::End(BytesEnd::new("w:tbl")))
        .map_err(|e| OoxmlError::XmlWrite(e.to_string()))?;
    Ok(())
}
