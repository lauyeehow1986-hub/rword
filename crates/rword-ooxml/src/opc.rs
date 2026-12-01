use roxmltree::Document as XmlDoc;
use rword_core::MediaFormat;
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, BTreeSet};
use std::io::{Read, Seek, Write};
use zip::write::SimpleFileOptions;
use zip::{CompressionMethod, ZipArchive, ZipWriter};

use crate::writer::CONTENT_TYPES_XML;
use crate::{OoxmlError, OoxmlResult};

const DOCUMENT_RELS_PATH: &str = "word/_rels/document.xml.rels";
const CONTENT_TYPES_PATH: &str = "[Content_Types].xml";
const IMAGE_REL_TYPE: &str =
    "http://schemas.openxmlformats.org/officeDocument/2006/relationships/image";
const CUSTOM_XML_REL_TYPE: &str =
    "http://schemas.openxmlformats.org/officeDocument/2006/relationships/customXml";

/// Maximum uncompressed size allowed for a single OPC ZIP entry (128 MiB).
pub const MAX_PART_BYTES: u64 = 128 * 1024 * 1024;
/// Maximum cumulative uncompressed size allowed across all OPC ZIP entries (256 MiB).
pub const MAX_TOTAL_BYTES: u64 = 256 * 1024 * 1024;
/// Safe upper bound on initial `Vec::with_capacity` preallocation per ZIP entry (4 MiB).
const MAX_PREALLOC_BYTES: u64 = 4 * 1024 * 1024;

/// Validate an OPC ZIP entry name against path traversal (zip-slip) and malformed paths.
pub fn validate_opc_part_name(name: &str) -> OoxmlResult<()> {
    if name.is_empty() {
        return Err(OoxmlError::Io(std::io::Error::new(
            std::io::ErrorKind::InvalidData,
            "OPC entry name must not be empty",
        )));
    }
    if name.contains('\0') {
        return Err(OoxmlError::Io(std::io::Error::new(
            std::io::ErrorKind::InvalidData,
            format!("OPC entry name contains NUL byte: {name:?}"),
        )));
    }
    if name.starts_with('/') || name.starts_with('\\') {
        return Err(OoxmlError::Io(std::io::Error::new(
            std::io::ErrorKind::InvalidData,
            format!("OPC entry name must be relative: {name}"),
        )));
    }
    if name.contains('\\') {
        return Err(OoxmlError::Io(std::io::Error::new(
            std::io::ErrorKind::InvalidData,
            format!("OPC entry name must not contain backslashes: {name}"),
        )));
    }
    let bytes = name.as_bytes();
    if bytes.len() >= 2 && bytes[0].is_ascii_alphabetic() && bytes[1] == b':' {
        return Err(OoxmlError::Io(std::io::Error::new(
            std::io::ErrorKind::InvalidData,
            format!("OPC entry name must not contain Windows drive prefix: {name}"),
        )));
    }
    if name.split(['/', '\\']).any(|seg| seg == "..") {
        return Err(OoxmlError::Io(std::io::Error::new(
            std::io::ErrorKind::InvalidData,
            format!("OPC entry name contains parent directory traversal ('..'): {name}"),
        )));
    }
    Ok(())
}

/// Lossless Open Packaging Conventions (`OPC`) container preserving untouched ZIP parts verbatim.
#[derive(Debug, Default, Clone)]
pub struct OpcPackage {
    pub parts: BTreeMap<String, Vec<u8>>,
}

impl OpcPackage {
    #[must_use]
    pub fn new() -> Self {
        Self::default()
    }

    pub fn read_from<R: Read + Seek>(reader: R) -> OoxmlResult<Self> {
        let mut archive = ZipArchive::new(reader)?;
        let mut parts = BTreeMap::new();
        let mut total_bytes: u64 = 0;
        for i in 0..archive.len() {
            let mut file = archive.by_index(i)?;
            let name = file.name()?.into_owned();
            validate_opc_part_name(&name)?;
            if file.is_dir() {
                continue;
            }

            let declared_size = file.size();
            if declared_size > MAX_PART_BYTES {
                return Err(OoxmlError::Io(std::io::Error::new(
                    std::io::ErrorKind::InvalidData,
                    format!(
                        "OPC part '{name}' declared size ({declared_size} bytes) exceeds limit ({MAX_PART_BYTES} bytes)"
                    ),
                )));
            }

            let remaining_total = MAX_TOTAL_BYTES.saturating_sub(total_bytes);
            let remaining_part_cap = MAX_PART_BYTES.min(remaining_total);
            let prealloc = usize::try_from(declared_size.min(MAX_PREALLOC_BYTES)).unwrap_or(0);
            let mut bytes = Vec::with_capacity(prealloc);
            file.by_ref()
                .take(remaining_part_cap.saturating_add(1))
                .read_to_end(&mut bytes)?;

            let read_len = u64::try_from(bytes.len()).unwrap_or(u64::MAX);
            if read_len > MAX_PART_BYTES {
                return Err(OoxmlError::Io(std::io::Error::new(
                    std::io::ErrorKind::InvalidData,
                    format!(
                        "OPC part '{name}' exceeds maximum part size of {MAX_PART_BYTES} bytes"
                    ),
                )));
            }
            total_bytes = total_bytes.checked_add(read_len).ok_or_else(|| {
                OoxmlError::Io(std::io::Error::new(
                    std::io::ErrorKind::InvalidData,
                    "OPC total uncompressed size overflow",
                ))
            })?;
            if total_bytes > MAX_TOTAL_BYTES {
                return Err(OoxmlError::Io(std::io::Error::new(
                    std::io::ErrorKind::InvalidData,
                    format!(
                        "OPC archive exceeds maximum total uncompressed size of {MAX_TOTAL_BYTES} bytes"
                    ),
                )));
            }

            parts.insert(name, bytes);
        }
        Ok(Self { parts })
    }

    pub fn write_to<W: Write + Seek>(&self, writer: W) -> OoxmlResult<()> {
        let mut zip = ZipWriter::new(writer);
        let options = SimpleFileOptions::default().compression_method(CompressionMethod::Deflated);
        for (name, bytes) in &self.parts {
            zip.start_file(name, options)?;
            zip.write_all(bytes)?;
        }
        zip.finish()?;
        Ok(())
    }

    #[must_use]
    pub fn get_utf8(&self, path: &str) -> Option<String> {
        self.parts
            .get(path)
            .and_then(|b| String::from_utf8(b.clone()).ok())
    }

    pub fn set_utf8(&mut self, path: impl Into<String>, xml: impl Into<String>) {
        self.parts.insert(path.into(), xml.into().into_bytes());
    }

    #[must_use]
    pub fn sha256_part(&self, path: &str) -> Option<String> {
        let bytes = self.parts.get(path)?;
        let digest = Sha256::digest(bytes);
        Some(hex_lower(&digest))
    }
}

/// Embed a binary media asset into `word/media/<name>.<ext>`, register a unique `rIdN` in
/// `word/_rels/document.xml.rels`, and ensure `[Content_Types].xml` maps `<ext>` to its MIME type.
///
/// Returns `(rel_id, media_part)`.
pub fn embed_media_asset(
    pkg: &mut OpcPackage,
    format: MediaFormat,
    bytes: Vec<u8>,
    preferred_name: Option<&str>,
) -> OoxmlResult<(String, String)> {
    let ext = format.extension();
    let mime = format.content_type();
    let stem = sanitize_media_stem(preferred_name);
    let media_part = unique_media_part_path(&pkg.parts, &stem, ext);
    let target = media_part.strip_prefix("word/").unwrap_or(&media_part);

    let rel_id = register_document_image_rel(pkg, target)?;
    ensure_content_type_default(pkg, ext, mime)?;
    pkg.parts.insert(media_part.clone(), bytes);

    Ok((rel_id, media_part))
}

fn sanitize_media_stem(preferred_name: Option<&str>) -> String {
    let raw = preferred_name.unwrap_or_default();
    let sanitized: String = raw
        .chars()
        .filter(|c| c.is_ascii_alphanumeric() || *c == '_' || *c == '-')
        .collect();
    if sanitized.is_empty() {
        "media".to_string()
    } else {
        sanitized
    }
}

fn unique_media_part_path(parts: &BTreeMap<String, Vec<u8>>, stem: &str, ext: &str) -> String {
    let primary = format!("word/media/{stem}.{ext}");
    if !parts.contains_key(&primary) {
        return primary;
    }
    let mut counter = 1usize;
    loop {
        let candidate = format!("word/media/{stem}_{counter}.{ext}");
        if !parts.contains_key(&candidate) {
            return candidate;
        }
        counter += 1;
    }
}

/// Register a `customXml` relationship in `word/_rels/document.xml.rels` and `.xml` content type.
pub fn register_custom_xml_rel(pkg: &mut OpcPackage, target: &str) -> OoxmlResult<String> {
    let rel_id = register_document_rel(pkg, CUSTOM_XML_REL_TYPE, target)?;
    ensure_content_type_default(pkg, "xml", "application/xml")?;
    Ok(rel_id)
}

fn register_document_image_rel(pkg: &mut OpcPackage, target: &str) -> OoxmlResult<String> {
    register_document_rel(pkg, IMAGE_REL_TYPE, target)
}

fn register_document_rel(
    pkg: &mut OpcPackage,
    rel_type: &str,
    target: &str,
) -> OoxmlResult<String> {
    let existing_xml = if pkg.parts.contains_key(DOCUMENT_RELS_PATH) {
        Some(pkg.get_utf8(DOCUMENT_RELS_PATH).ok_or_else(|| {
            OoxmlError::XmlParse(format!("{DOCUMENT_RELS_PATH} is not valid UTF-8"))
        })?)
    } else {
        None
    };

    let Some(rels_xml) = existing_xml else {
        let rel_id = "rId1".to_string();
        let created = format!(
            "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n\
             <Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">\n\
               <Relationship Id=\"{rel_id}\" Type=\"{rel_type}\" Target=\"{target}\"/>\n\
             </Relationships>"
        );
        pkg.set_utf8(DOCUMENT_RELS_PATH, created);
        return Ok(rel_id);
    };

    let parsed = XmlDoc::parse(&rels_xml).map_err(|e| OoxmlError::XmlParse(e.to_string()))?;
    let mut existing_ids = BTreeSet::new();
    let mut max_num = 0u64;
    for node in parsed
        .descendants()
        .filter(|n| n.is_element() && n.tag_name().name() == "Relationship")
    {
        if node.attribute("Type") == Some(rel_type)
            && node.attribute("Target") == Some(target)
            && let Some(id) = node.attribute("Id")
        {
            return Ok(id.to_string());
        }
        if let Some(id) = node.attribute("Id") {
            existing_ids.insert(id.to_string());
            if let Some(num_str) = id.strip_prefix("rId")
                && let Ok(n) = num_str.parse::<u64>()
            {
                max_num = max_num.max(n);
            }
        }
    }

    let mut next_num = max_num.saturating_add(1).max(1);
    let rel_id = loop {
        let candidate = format!("rId{next_num}");
        if !existing_ids.contains(&candidate) {
            break candidate;
        }
        next_num = next_num.saturating_add(1);
    };

    let rel_element =
        format!("<Relationship Id=\"{rel_id}\" Type=\"{rel_type}\" Target=\"{target}\"/>");
    let updated = insert_before_closing_root(&rels_xml, "Relationships", &rel_element)?;
    pkg.set_utf8(DOCUMENT_RELS_PATH, updated);
    Ok(rel_id)
}

fn ensure_content_type_default(pkg: &mut OpcPackage, ext: &str, mime: &str) -> OoxmlResult<()> {
    let ct_xml = if pkg.parts.contains_key(CONTENT_TYPES_PATH) {
        pkg.get_utf8(CONTENT_TYPES_PATH).ok_or_else(|| {
            OoxmlError::XmlParse(format!("{CONTENT_TYPES_PATH} is not valid UTF-8"))
        })?
    } else {
        CONTENT_TYPES_XML.to_string()
    };

    let parsed = XmlDoc::parse(&ct_xml).map_err(|e| OoxmlError::XmlParse(e.to_string()))?;
    let has_default = parsed
        .descendants()
        .filter(|n| n.is_element() && n.tag_name().name() == "Default")
        .any(|n| {
            n.attribute("Extension")
                .is_some_and(|e| e.eq_ignore_ascii_case(ext))
        });
    if has_default {
        if !pkg.parts.contains_key(CONTENT_TYPES_PATH) {
            pkg.set_utf8(CONTENT_TYPES_PATH, ct_xml);
        }
        return Ok(());
    }

    let default_element = format!("<Default Extension=\"{ext}\" ContentType=\"{mime}\"/>");
    let updated = insert_before_closing_root(&ct_xml, "Types", &default_element)?;
    pkg.set_utf8(CONTENT_TYPES_PATH, updated);
    Ok(())
}

fn insert_before_closing_root(xml: &str, root_name: &str, snippet: &str) -> OoxmlResult<String> {
    let closing = format!("</{root_name}>");
    if let Some(idx) = xml.rfind(&closing) {
        let mut out = String::with_capacity(xml.len() + snippet.len());
        out.push_str(&xml[..idx]);
        out.push_str(snippet);
        out.push_str(&xml[idx..]);
        return Ok(out);
    }

    let open_prefix = format!("<{root_name}");
    if let Some(start) = xml.find(&open_prefix)
        && let Some(rel_end) = xml[start..].find("/>")
    {
        let self_close_idx = start + rel_end;
        let mut out = String::with_capacity(xml.len() + snippet.len() + closing.len());
        out.push_str(&xml[..self_close_idx]);
        out.push('>');
        out.push_str(snippet);
        out.push_str(&closing);
        out.push_str(&xml[self_close_idx + 2..]);
        return Ok(out);
    }

    Err(OoxmlError::XmlParse(format!(
        "missing closing </{root_name}> element"
    )))
}

#[must_use]
pub fn hex_lower(bytes: &[u8]) -> String {
    let mut out = String::with_capacity(bytes.len() * 2);
    for b in bytes {
        use std::fmt::Write as _;
        let _ = write!(&mut out, "{b:02x}");
    }
    out
}
