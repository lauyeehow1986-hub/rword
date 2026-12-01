---
name: rword-ooxmlsdk-engine
description: Build, extend, and validate lossless ECMA-376 / ISO 29500 (.docx) reading, editing, writing, and schema validation in crates/rword-ooxml on top of KaiserY/ooxmlsdk. Use whenever modifying OOXML document structures, styles, tables, DrawingML images, tracked changes, or round-trip preservation.
---

# rword `ooxmlsdk` Engine Skill

## When to Use
- Promoting `ooxmlsdk` to the default headless `.docx` engine in `crates/rword-ooxml`.
- Mapping R tables, paragraphs, comments, and `ggplot2` media onto strongly typed WordprocessingML parts.
- Preserving untouched OPC parts (`customXml/*`, `word/theme/*`, `word/charts/*`, `mc:AlternateContent`).

## Workflow
1. Inspect target `.docx` ZIP internals via `rword-dev-mcp::inspect_docx_xml`.
2. Preserve untouched ZIP entries byte-for-byte via `ooxmlsdk::parts::wordprocessing_document::WordprocessingDocument` or `OpcPackage`.
3. Enable only required `ooxmlsdk` features (`parts`, `docx`, `office2007`, `mce`) to stay within CRAN's ~5 MB tarball guideline.
4. Use exact `rword_core::units::{Twips, Emu, HalfPoints}` for every dimension.
5. Verify via `rword-dev-mcp::verify_ooxml_roundtrip` and `insta` XML snapshots.

## Gotchas
- Always preserve `xml:space="preserve"` on `<w:t>` elements containing leading/trailing spaces.
- Prefer `ooxmlsdk`'s `.to_xml()` over `.to_string()` (`Display`) for serialization speed.
