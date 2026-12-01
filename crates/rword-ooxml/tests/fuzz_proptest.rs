use std::collections::BTreeMap;
use std::io::{Cursor, Write};

use proptest::prelude::*;
use rword_core::SanitizeOptions;
use rword_ooxml::opc::{MAX_PART_BYTES, MAX_TOTAL_BYTES, validate_opc_part_name};
use rword_ooxml::{
    OpcPackage, extract_redlines, preflight_package, reader, refresh_text_bindings,
    sanitize_package_with_options, verify_package_seal, writer,
};
use zip::write::SimpleFileOptions;
use zip::{CompressionMethod, ZipWriter};

fn crc32_ieee(data: &[u8]) -> u32 {
    let mut crc = 0xffff_ffffu32;
    for &b in data {
        crc ^= u32::from(b);
        for _ in 0..8 {
            let mask = (crc & 1).wrapping_neg();
            crc = (crc >> 1) ^ (0xedb8_8320 & mask);
        }
    }
    !crc
}

/// Construct a minimal stored (uncompressed) ZIP archive with exact raw entry name bytes
/// and an arbitrary declared uncompressed size so zip-slip and spoofed headers can be tested
/// without `ZipWriter` normalizing paths or rejecting invalid names.
fn build_raw_single_entry_zip(
    entry_name: &[u8],
    payload: &[u8],
    declared_uncompressed_size: u32,
) -> Vec<u8> {
    let crc = crc32_ieee(payload);
    let comp_len = u32::try_from(payload.len()).expect("payload fits u32");
    let name_len = u16::try_from(entry_name.len()).expect("name fits u16");

    let mut out = Vec::new();
    // Local file header
    out.extend_from_slice(&0x0403_4b50u32.to_le_bytes());
    out.extend_from_slice(&20u16.to_le_bytes());
    out.extend_from_slice(&0u16.to_le_bytes());
    out.extend_from_slice(&0u16.to_le_bytes());
    out.extend_from_slice(&0u16.to_le_bytes());
    out.extend_from_slice(&0u16.to_le_bytes());
    out.extend_from_slice(&crc.to_le_bytes());
    out.extend_from_slice(&comp_len.to_le_bytes());
    out.extend_from_slice(&declared_uncompressed_size.to_le_bytes());
    out.extend_from_slice(&name_len.to_le_bytes());
    out.extend_from_slice(&0u16.to_le_bytes());
    out.extend_from_slice(entry_name);
    out.extend_from_slice(payload);

    let cd_offset = u32::try_from(out.len()).expect("cd_offset fits u32");
    // Central directory header
    out.extend_from_slice(&0x0201_4b50u32.to_le_bytes());
    out.extend_from_slice(&20u16.to_le_bytes());
    out.extend_from_slice(&20u16.to_le_bytes());
    out.extend_from_slice(&0u16.to_le_bytes());
    out.extend_from_slice(&0u16.to_le_bytes());
    out.extend_from_slice(&0u16.to_le_bytes());
    out.extend_from_slice(&0u16.to_le_bytes());
    out.extend_from_slice(&crc.to_le_bytes());
    out.extend_from_slice(&comp_len.to_le_bytes());
    out.extend_from_slice(&declared_uncompressed_size.to_le_bytes());
    out.extend_from_slice(&name_len.to_le_bytes());
    out.extend_from_slice(&0u16.to_le_bytes());
    out.extend_from_slice(&0u16.to_le_bytes());
    out.extend_from_slice(&0u16.to_le_bytes());
    out.extend_from_slice(&0u16.to_le_bytes());
    out.extend_from_slice(&0u32.to_le_bytes());
    out.extend_from_slice(&0u32.to_le_bytes());
    out.extend_from_slice(entry_name);

    let cd_size = u32::try_from(out.len()).expect("cd_size fits u32") - cd_offset;
    // End of central directory
    out.extend_from_slice(&0x0605_4b50u32.to_le_bytes());
    out.extend_from_slice(&0u16.to_le_bytes());
    out.extend_from_slice(&0u16.to_le_bytes());
    out.extend_from_slice(&1u16.to_le_bytes());
    out.extend_from_slice(&1u16.to_le_bytes());
    out.extend_from_slice(&cd_size.to_le_bytes());
    out.extend_from_slice(&cd_offset.to_le_bytes());
    out.extend_from_slice(&0u16.to_le_bytes());
    out
}

#[test]
fn rejects_zip_slip_and_malformed_entry_names() {
    let malicious_names: &[&[u8]] = &[
        b"../evil.xml",
        b"foo/../../bar",
        b"\\..\\..\\bar",
        b"C:\\evil",
        b"C:evil.xml",
        b"d:/evil.xml",
        b"/etc/passwd",
        b"\\windows\\system32\\cmd.exe",
        b"word/document.xml\0.txt",
        b"\0",
        b"",
    ];

    for &raw_name in malicious_names {
        if let Ok(as_str) = std::str::from_utf8(raw_name) {
            assert!(
                validate_opc_part_name(as_str).is_err(),
                "expected validate_opc_part_name to reject {as_str:?}"
            );
        }
        let zip_bytes = build_raw_single_entry_zip(raw_name, b"<w:document/>", 13);
        let res = OpcPackage::read_from(Cursor::new(zip_bytes));
        assert!(
            res.is_err(),
            "expected OpcPackage::read_from to reject entry {:?}",
            String::from_utf8_lossy(raw_name)
        );
    }

    assert!(validate_opc_part_name("word/document.xml").is_ok());
    assert!(validate_opc_part_name("[Content_Types].xml").is_ok());
    assert!(validate_opc_part_name("_rels/.rels").is_ok());
}

#[test]
fn rejects_spoofed_oversized_entry_header_without_oom() {
    // Declared uncompressed size = 4 GiB (u32::MAX) for a 12-byte payload -> rejected without OOM
    let spoofed_4gib = build_raw_single_entry_zip(b"word/document.xml", b"hello-world!", u32::MAX);
    assert!(OpcPackage::read_from(Cursor::new(spoofed_4gib)).is_err());

    // Declared size = MAX_PART_BYTES + 1 -> rejected cleanly
    let over_limit = u32::try_from(MAX_PART_BYTES + 1).expect("fits u32");
    let spoofed_over_limit =
        build_raw_single_entry_zip(b"word/document.xml", b"hello-world!", over_limit);
    assert!(OpcPackage::read_from(Cursor::new(spoofed_over_limit)).is_err());

    // Declared size < MAX_PART_BYTES (100 MiB) for a 12-byte payload:
    // preallocation is capped at 4 MiB and only the 12 actual bytes are retained.
    let spoofed_100mib =
        build_raw_single_entry_zip(b"word/document.xml", b"hello-world!", 100 * 1024 * 1024);
    if let Ok(pkg) = OpcPackage::read_from(Cursor::new(spoofed_100mib)) {
        assert_eq!(
            pkg.parts.get("word/document.xml").map(Vec::as_slice),
            Some(b"hello-world!".as_slice())
        );
    }
}

#[test]
fn rejects_single_part_zip_bomb_exceeding_max_part_bytes() {
    let mut buf = Cursor::new(Vec::new());
    {
        let mut zw = ZipWriter::new(&mut buf);
        let opts = SimpleFileOptions::default().compression_method(CompressionMethod::Deflated);
        zw.start_file("word/document.xml", opts)
            .expect("start_file");
        let chunk = vec![0u8; 1024 * 1024];
        // Write 129 MiB (> MAX_PART_BYTES = 128 MiB)
        for _ in 0..129 {
            zw.write_all(&chunk).expect("write chunk");
        }
        zw.finish().expect("finish");
    }

    let err = OpcPackage::read_from(Cursor::new(buf.into_inner()))
        .expect_err("129 MiB part must exceed MAX_PART_BYTES");
    let msg = err.to_string();
    assert!(
        msg.contains(&MAX_PART_BYTES.to_string()),
        "unexpected error message: {msg}"
    );
}

#[test]
fn rejects_cumulative_zip_bomb_exceeding_max_total_bytes() {
    let mut buf = Cursor::new(Vec::new());
    {
        let mut zw = ZipWriter::new(&mut buf);
        let opts = SimpleFileOptions::default().compression_method(CompressionMethod::Deflated);
        let chunk = vec![0u8; 1024 * 1024];
        // 3 parts x 90 MiB = 270 MiB (> MAX_TOTAL_BYTES = 256 MiB), each < 128 MiB
        for idx in 0..3 {
            zw.start_file(format!("customXml/item{idx}.bin"), opts)
                .expect("start_file");
            for _ in 0..90 {
                zw.write_all(&chunk).expect("write chunk");
            }
        }
        zw.finish().expect("finish");
    }

    let err = OpcPackage::read_from(Cursor::new(buf.into_inner()))
        .expect_err("270 MiB archive must exceed MAX_TOTAL_BYTES");
    let msg = err.to_string();
    assert!(
        msg.contains(&MAX_TOTAL_BYTES.to_string()),
        "unexpected error message: {msg}"
    );
}

#[test]
fn surgical_refresh_and_sanitize_handle_nested_and_overlapping_revisions() {
    let doc_xml = format!(
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\
         <w:document xmlns:w=\"{}\">\
           <w:body>\
             <w:sdt>\
               <w:sdtPr><w:tag w:val=\"rword:binding:stat_1\"/><w:tag w:val=\"stat_1\"/></w:sdtPr>\
               <w:sdtContent>\
                 <w:p>\
                   <w:ins w:id=\"1\" w:author=\"a&gt;b\">\
                     <w:ins w:id=\"2\" w:author=\"nested\">\
                       <w:r><w:t>Inner</w:t></w:r>\
                       <w:del w:id=\"3\"><w:r><w:delText>Gone</w:delText></w:r></w:del>\
                     </w:ins>\
                   </w:ins>\
                   <w:del w:id=\"4\"><w:ins w:id=\"5\"><w:r><w:t>DeletedIns</w:t></w:r></w:ins></w:del>\
                   <w:ins w:id=\"6\"/>\
                   <w:sdt>\
                     <w:sdtPr><w:tag w:val=\"rword:binding:nested_sdt\"/></w:sdtPr>\
                     <w:sdtContent><w:p><w:r><w:t>OldNested</w:t></w:r></w:p></w:sdtContent>\
                   </w:sdt>\
                 </w:p>\
               </w:sdtContent>\
             </w:sdt>\
           </w:body>\
         </w:document>",
        reader::W_NS
    );

    let mut pkg = OpcPackage::new();
    pkg.set_utf8("[Content_Types].xml", writer::CONTENT_TYPES_XML);
    pkg.set_utf8("_rels/.rels", writer::ROOT_RELS_XML);
    pkg.set_utf8("word/document.xml", &doc_xml);

    let redlines = extract_redlines(&pkg).expect("extract_redlines");
    assert!(redlines.len() >= 5);

    let report =
        sanitize_package_with_options(&mut pkg, SanitizeOptions::default()).expect("sanitize");
    assert!(report.deletions_removed >= 2);
    assert!(report.insertions_accepted >= 3);

    let sanitized = pkg.get_utf8("word/document.xml").expect("doc");
    assert!(sanitized.contains("Inner"));
    assert!(!sanitized.contains("Gone"));
    assert!(!sanitized.contains("DeletedIns"));
    assert!(!sanitized.contains("<w:ins"));
    assert!(!sanitized.contains("<w:del"));

    // Updating both an outer and an inner nested SDT in one batch must not overlap or panic
    let mut updates = BTreeMap::new();
    updates.insert("stat_1".to_string(), "OuterRefreshed".to_string());
    updates.insert("nested_sdt".to_string(), "InnerRefreshed".to_string());
    let matched = refresh_text_bindings(&mut pkg, &updates).expect("refresh");
    assert_eq!(matched, 1);
    let refreshed = pkg.get_utf8("word/document.xml").expect("refreshed");
    assert!(refreshed.contains("OuterRefreshed"));
}

proptest! {
    #![proptest_config(ProptestConfig::with_cases(128))]

    #[test]
    fn opc_reader_never_panics_on_arbitrary_bytes(data in prop::collection::vec(any::<u8>(), 0..4096)) {
        if let Ok(pkg) = OpcPackage::read_from(Cursor::new(&data)) {
            if let Some(xml) = pkg.get_utf8("word/document.xml") {
                let _ = reader::parse_document_xml(&xml);
            }
            let _ = extract_redlines(&pkg);
            let _ = preflight_package(&pkg);
            let _ = verify_package_seal(&pkg);
        }
    }

    #[test]
    fn surgical_refresh_and_sanitize_never_panic_on_arbitrary_xml(
        body_snippet in ".*",
        binding_val in ".*"
    ) {
        let wrapped = format!(
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\
             <w:document xmlns:w=\"{}\"><w:body>{body_snippet}</w:body></w:document>",
            reader::W_NS
        );
        let mut pkg = OpcPackage::new();
        pkg.set_utf8("word/document.xml", &wrapped);

        let _ = reader::parse_document_xml(&wrapped);
        let _ = extract_redlines(&pkg);
        let _ = preflight_package(&pkg);

        let mut updates = BTreeMap::new();
        updates.insert("hr".to_string(), binding_val);
        let _ = refresh_text_bindings(&mut pkg, &updates);
        let _ = sanitize_package_with_options(&mut pkg, SanitizeOptions::default());
    }
}
