#![no_main]

use std::io::Cursor;

use libfuzzer_sys::fuzz_target;
use rword_ooxml::{OpcPackage, extract_redlines, preflight_package, reader, verify_package_seal};

fuzz_target!(|data: &[u8]| {
    if let Ok(pkg) = OpcPackage::read_from(Cursor::new(data)) {
        if let Some(xml) = pkg.get_utf8("word/document.xml") {
            let _ = reader::parse_document_xml(&xml);
        }
        let _ = extract_redlines(&pkg);
        let _ = preflight_package(&pkg);
        let _ = verify_package_seal(&pkg);
        if pkg.parts.len() <= 64 {
            let mut out = Cursor::new(Vec::new());
            let _ = pkg.write_to(&mut out);
        }
    }
});
