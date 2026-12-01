#![no_main]

use std::collections::BTreeMap;

use libfuzzer_sys::fuzz_target;
use rword_core::SanitizeOptions;
use rword_ooxml::{
    OpcPackage, extract_redlines, preflight_package, reader, refresh_text_bindings,
    sanitize_package_with_options,
};

fn exercise_xml(xml: &str, payload: &str) {
    let mut pkg = OpcPackage::new();
    pkg.set_utf8("word/document.xml", xml);

    let _ = reader::parse_document_xml(xml);
    let _ = extract_redlines(&pkg);
    let _ = preflight_package(&pkg);

    let mut updates = BTreeMap::new();
    updates.insert("hr".to_string(), payload.to_string());
    updates.insert("b1".to_string(), "0.75".to_string());
    let _ = refresh_text_bindings(&mut pkg, &updates);

    let _ = sanitize_package_with_options(&mut pkg, SanitizeOptions::default());
}

fuzz_target!(|data: &[u8]| {
    let Ok(s) = std::str::from_utf8(data) else {
        return;
    };

    exercise_xml(s, s);

    let wrapped = format!(
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\
         <w:document xmlns:w=\"{}\"><w:body>{s}</w:body></w:document>",
        reader::W_NS
    );
    exercise_xml(&wrapped, s);
});
