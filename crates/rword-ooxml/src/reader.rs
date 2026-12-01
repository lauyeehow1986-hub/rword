use roxmltree::{Document as XmlDoc, Node};
use rword_core::{
    Alignment, BindingKind, Block, Document, Emu, InlineContent, Paragraph, ParagraphProperties,
    Run, RunProperties, SdtBlock, Table, TableCell, TableRow, Twips,
};
use uuid::Uuid;

use crate::{OoxmlError, OoxmlResult};

pub const W_NS: &str = "http://schemas.openxmlformats.org/wordprocessingml/2006/main";
pub const RWORD_TAG_PREFIX: &str = "rword:binding:";

const R_NS: &str = "http://schemas.openxmlformats.org/officeDocument/2006/relationships";
const WP_NS: &str = "http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing";
const A_NS: &str = "http://schemas.openxmlformats.org/drawingml/2006/main";
const MC_NS: &str = "http://schemas.openxmlformats.org/markup-compatibility/2006";
const ASVG_NS: &str = "http://schemas.microsoft.com/office/drawing/2016/SVG/main";

pub fn parse_document_xml(xml: &str) -> OoxmlResult<Document> {
    let parsed = XmlDoc::parse(xml).map_err(|e| OoxmlError::XmlParse(e.to_string()))?;
    let mut doc = Document::new();

    let body = parsed
        .descendants()
        .find(|n| is_w(n, "body"))
        .ok_or_else(|| OoxmlError::MissingPart("w:body".to_string()))?;

    for child in body.children().filter(Node::is_element) {
        parse_blocks_into(child, &mut doc.blocks);
    }

    Ok(doc)
}

fn parse_blocks_into(node: Node<'_, '_>, out: &mut Vec<Block>) {
    if is_w(&node, "p") {
        out.push(Block::Paragraph(parse_paragraph(node)));
    } else if is_w(&node, "tbl") {
        out.push(Block::Table(parse_table(node)));
    } else if is_w(&node, "sdt") {
        out.push(Block::Sdt(parse_sdt(node)));
    } else if is_mc(&node, "AlternateContent") {
        for chosen in select_mce_children(node) {
            parse_blocks_into(chosen, out);
        }
    }
}

pub(crate) fn is_w(node: &Node<'_, '_>, local_name: &str) -> bool {
    is_ns(node, W_NS, local_name)
}

fn is_mc(node: &Node<'_, '_>, local_name: &str) -> bool {
    is_ns(node, MC_NS, local_name)
}

fn is_ns(node: &Node<'_, '_>, ns: &str, local_name: &str) -> bool {
    node.is_element()
        && node.tag_name().name() == local_name
        && node.tag_name().namespace() == Some(ns)
}

pub(crate) fn w_attr<'a>(node: Node<'a, 'a>, attr: &str) -> Option<&'a str> {
    node.attribute((W_NS, attr))
        .or_else(|| node.attribute(attr))
}

fn r_attr<'a>(node: Node<'a, 'a>, attr: &str) -> Option<&'a str> {
    node.attribute((R_NS, attr))
        .or_else(|| node.attribute(attr))
}

fn select_mce_children<'a, 'input>(alt_content: Node<'a, 'input>) -> Vec<Node<'a, 'input>> {
    let branch = alt_content
        .children()
        .find(|n| is_mc(n, "Choice"))
        .or_else(|| alt_content.children().find(|n| is_mc(n, "Fallback")));
    match branch {
        Some(node) => node.children().filter(Node::is_element).collect(),
        None => Vec::new(),
    }
}

fn parse_sdt(sdt_node: Node<'_, '_>) -> SdtBlock {
    let mut tag = String::new();
    let mut alias = String::new();
    let mut content = Vec::new();
    let mut bare_runs = Vec::new();

    for child in sdt_node.children().filter(Node::is_element) {
        if is_w(&child, "sdtPr") {
            for pr in child.children().filter(Node::is_element) {
                if is_w(&pr, "tag") {
                    if let Some(v) = w_attr(pr, "val") {
                        tag = v.to_string();
                    }
                } else if is_w(&pr, "alias")
                    && let Some(v) = w_attr(pr, "val")
                {
                    alias = v.to_string();
                }
            }
        } else if is_w(&child, "sdtContent") {
            for item in child.children().filter(Node::is_element) {
                let prev_len = content.len();
                parse_blocks_into(item, &mut content);
                if content.len() == prev_len {
                    collect_inline_runs(item, &mut bare_runs);
                } else if !bare_runs.is_empty() {
                    let insert_pos = prev_len;
                    content.insert(
                        insert_pos,
                        Block::Paragraph(Paragraph {
                            id: Uuid::new_v4(),
                            props: ParagraphProperties::default(),
                            runs: std::mem::take(&mut bare_runs),
                        }),
                    );
                }
            }
        }
    }

    if !bare_runs.is_empty() {
        content.push(Block::Paragraph(Paragraph {
            id: Uuid::new_v4(),
            props: ParagraphProperties::default(),
            runs: bare_runs,
        }));
    }

    let binding_id = tag
        .strip_prefix(RWORD_TAG_PREFIX)
        .unwrap_or(&tag)
        .to_string();
    let kind = if contains_inline_image(&content) {
        BindingKind::Plot
    } else if content.iter().any(|b| matches!(b, Block::Table(_))) {
        BindingKind::Table
    } else {
        BindingKind::InlineStat
    };

    SdtBlock {
        binding_id,
        alias,
        kind,
        content,
    }
}

fn contains_inline_image(blocks: &[Block]) -> bool {
    blocks.iter().any(|block| match block {
        Block::Paragraph(p) => p
            .runs
            .iter()
            .any(|r| matches!(r.content, InlineContent::InlineImage { .. })),
        Block::Table(t) => t
            .rows
            .iter()
            .flat_map(|r| &r.cells)
            .any(|c| contains_inline_image(&c.blocks)),
        Block::Sdt(s) => contains_inline_image(&s.content),
    })
}

fn parse_paragraph(p_node: Node<'_, '_>) -> Paragraph {
    let mut props = ParagraphProperties::default();
    let mut runs = Vec::new();

    for child in p_node.children().filter(Node::is_element) {
        if is_w(&child, "pPr") {
            for pr in child.children().filter(Node::is_element) {
                if is_w(&pr, "pStyle") {
                    props.style_id = w_attr(pr, "val").map(ToString::to_string);
                } else if is_w(&pr, "jc") {
                    props.alignment = match w_attr(pr, "val") {
                        Some("center") => Alignment::Center,
                        Some("right" | "end") => Alignment::Right,
                        Some("both" | "distribute") => Alignment::Justify,
                        _ => Alignment::Left,
                    };
                } else if is_w(&pr, "spacing") {
                    if let Some(before) = w_attr(pr, "before").and_then(|s| s.parse::<i64>().ok()) {
                        props.space_before = Twips(before);
                    }
                    if let Some(after) = w_attr(pr, "after").and_then(|s| s.parse::<i64>().ok()) {
                        props.space_after = Twips(after);
                    }
                } else if is_w(&pr, "keepNext") {
                    props.keep_next = true;
                } else if is_w(&pr, "widowControl") {
                    props.widow_control = true;
                }
            }
        } else {
            collect_inline_runs(child, &mut runs);
        }
    }

    Paragraph {
        id: Uuid::new_v4(),
        props,
        runs,
    }
}

fn collect_inline_runs(node: Node<'_, '_>, runs: &mut Vec<Run>) {
    if is_w(&node, "r") {
        runs.extend(parse_run(node));
    } else if is_w(&node, "ins") {
        for ins_child in node.children().filter(Node::is_element) {
            collect_inline_runs(ins_child, runs);
        }
    } else if is_w(&node, "sdt") {
        for child in node.children().filter(Node::is_element) {
            if is_w(&child, "sdtContent") {
                for content_child in child.children().filter(Node::is_element) {
                    collect_inline_runs(content_child, runs);
                }
            }
        }
    } else if is_w(&node, "p") {
        for p_child in node.children().filter(Node::is_element) {
            if !is_w(&p_child, "pPr") {
                collect_inline_runs(p_child, runs);
            }
        }
    } else if is_mc(&node, "AlternateContent") {
        for chosen in select_mce_children(node) {
            collect_inline_runs(chosen, runs);
        }
    }
}

fn parse_run(r_node: Node<'_, '_>) -> Vec<Run> {
    let mut rprops = RunProperties::default();
    let mut out = Vec::new();

    for child in r_node.children().filter(Node::is_element) {
        if is_w(&child, "rPr") {
            for pr in child.children().filter(Node::is_element) {
                if is_w(&pr, "b") {
                    rprops.bold = w_attr(pr, "val") != Some("0");
                } else if is_w(&pr, "i") {
                    rprops.italic = w_attr(pr, "val") != Some("0");
                } else if is_w(&pr, "u") {
                    rprops.underline = w_attr(pr, "val") != Some("none");
                } else if is_w(&pr, "strike") {
                    rprops.strikethrough = w_attr(pr, "val") != Some("0");
                } else if is_w(&pr, "sz") {
                    if let Some(v) = w_attr(pr, "val").and_then(|s| s.parse::<u32>().ok()) {
                        rprops.font_size = Some(rword_core::HalfPoints(v));
                    }
                } else if is_w(&pr, "color") {
                    rprops.color_hex = w_attr(pr, "val").map(ToString::to_string);
                } else if is_w(&pr, "rFonts") {
                    rprops.font_family = w_attr(pr, "ascii")
                        .or_else(|| w_attr(pr, "hAnsi"))
                        .map(ToString::to_string);
                }
            }
        } else {
            parse_run_child(child, &rprops, &mut out);
        }
    }
    out
}

fn parse_run_child(child: Node<'_, '_>, rprops: &RunProperties, out: &mut Vec<Run>) {
    if is_w(&child, "t") {
        out.push(Run {
            props: rprops.clone(),
            content: InlineContent::Text(child.text().unwrap_or_default().to_string()),
        });
    } else if is_w(&child, "tab") {
        out.push(Run {
            props: rprops.clone(),
            content: InlineContent::Tab,
        });
    } else if is_w(&child, "br") {
        let content = if w_attr(child, "type") == Some("page") {
            InlineContent::PageBreak
        } else {
            InlineContent::LineBreak
        };
        out.push(Run {
            props: rprops.clone(),
            content,
        });
    } else if is_w(&child, "drawing") {
        if let Some(img) = parse_drawing(child) {
            out.push(Run {
                props: rprops.clone(),
                content: img,
            });
        }
    } else if is_mc(&child, "AlternateContent") {
        for chosen in select_mce_children(child) {
            parse_run_child(chosen, rprops, out);
        }
    }
}

#[derive(Default)]
struct DrawingExtract {
    width: Emu,
    height: Emu,
    alt_text: String,
    blip_rel_id: Option<String>,
    svg_rel_id: Option<String>,
}

fn parse_drawing(drawing_node: Node<'_, '_>) -> Option<InlineContent> {
    let mut extract = DrawingExtract::default();
    walk_drawing_node(drawing_node, &mut extract);
    let rel_id = extract.svg_rel_id.or(extract.blip_rel_id)?;
    Some(InlineContent::InlineImage {
        rel_id,
        width: extract.width,
        height: extract.height,
        alt_text: extract.alt_text,
    })
}

fn walk_drawing_node(node: Node<'_, '_>, out: &mut DrawingExtract) {
    if is_mc(&node, "AlternateContent") {
        for chosen in select_mce_children(node) {
            walk_drawing_node(chosen, out);
        }
        return;
    }

    if is_ns(&node, WP_NS, "extent") || node.tag_name().name() == "extent" {
        if let Some(cx) = node.attribute("cx").and_then(|v| v.parse::<i64>().ok()) {
            out.width = Emu(cx);
        }
        if let Some(cy) = node.attribute("cy").and_then(|v| v.parse::<i64>().ok()) {
            out.height = Emu(cy);
        }
    } else if (is_ns(&node, WP_NS, "docPr") || node.tag_name().name() == "docPr")
        && let Some(descr) = node.attribute("descr")
    {
        out.alt_text = descr.to_string();
    } else if (is_ns(&node, ASVG_NS, "svgBlip") || node.tag_name().name() == "svgBlip")
        && let Some(embed) = r_attr(node, "embed")
    {
        out.svg_rel_id = Some(embed.to_string());
    } else if (is_ns(&node, A_NS, "blip") || node.tag_name().name() == "blip")
        && out.blip_rel_id.is_none()
        && let Some(embed) = r_attr(node, "embed")
    {
        out.blip_rel_id = Some(embed.to_string());
    }

    for child in node.children().filter(Node::is_element) {
        walk_drawing_node(child, out);
    }
}

fn parse_table(tbl_node: Node<'_, '_>) -> Table {
    let mut style_id = None;
    let mut rows = Vec::new();
    let mut column_widths = Vec::new();

    for child in tbl_node.children().filter(Node::is_element) {
        if is_w(&child, "tblPr") {
            for pr in child.children().filter(Node::is_element) {
                if is_w(&pr, "tblStyle") {
                    style_id = w_attr(pr, "val").map(ToString::to_string);
                }
            }
        } else if is_w(&child, "tblGrid") {
            for col in child.children().filter(|n| is_w(n, "gridCol")) {
                if let Some(w) = w_attr(col, "w").and_then(|s| s.parse::<i64>().ok()) {
                    column_widths.push(Twips(w));
                }
            }
        } else if is_w(&child, "tr") {
            let mut cells = Vec::new();
            let mut is_header = false;
            let mut cant_split = false;
            for tr_child in child.children().filter(Node::is_element) {
                if is_w(&tr_child, "trPr") {
                    is_header = tr_child.children().any(|n| is_w(&n, "tblHeader"));
                    cant_split = tr_child.children().any(|n| is_w(&n, "cantSplit"));
                } else if is_w(&tr_child, "tc") {
                    let mut blocks = Vec::new();
                    let mut grid_span = 1u16;
                    let mut shading_hex = None;
                    for tc_child in tr_child.children().filter(Node::is_element) {
                        if is_w(&tc_child, "tcPr") {
                            for p in tc_child.children().filter(Node::is_element) {
                                if is_w(&p, "gridSpan")
                                    && let Some(s) =
                                        w_attr(p, "val").and_then(|v| v.parse::<u16>().ok())
                                {
                                    grid_span = s;
                                } else if is_w(&p, "shd")
                                    && let Some(fill) = w_attr(p, "fill")
                                    && !fill.eq_ignore_ascii_case("auto")
                                {
                                    shading_hex = Some(fill.to_string());
                                }
                            }
                        } else {
                            parse_blocks_into(tc_child, &mut blocks);
                        }
                    }
                    cells.push(TableCell {
                        blocks,
                        grid_span,
                        shading_hex,
                    });
                }
            }
            rows.push(TableRow {
                cells,
                is_header,
                cant_split,
            });
        }
    }

    Table {
        id: Uuid::new_v4(),
        style_id,
        column_widths,
        rows,
    }
}
