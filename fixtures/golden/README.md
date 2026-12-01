# `rword` Golden OOXML Corpus (`fixtures/golden/`)

100% synthetic, deterministic ECMA-376 / ISO 29500 `.docx` test fixtures covering round-trip fidelity, surgical `<w:sdt>` live-binding refresh, Track Changes & threaded comments, GxP provenance sealing, sanitization, preflight auditing, and multi-producer OOXML dialects (`officer`, Pandoc/Quarto, LibreOffice Writer).

## Catalog

| # | Filename | Purpose & Exercised OOXML Features |
|---|---|---|
| 01 | `01_minimal_paragraph.docx` | Single clean `<w:p>` / `<w:r>` / `<w:t>` baseline paragraph. |
| 02 | `02_headings_and_styles.docx` | `Heading1`–`Heading3` + styled runs (`b`, `i`, `u`, `color`) + `word/styles.xml`. |
| 03 | `03_multicolumn_section.docx` | Two-column `<w:cols w:num="2" w:space="720"/>` section layout with column break. |
| 04 | `04_simple_table.docx` | 3x4 `<w:tbl>` with `<w:tblHeader/>` and `<w:cantSplit/>` + `TableGrid` style. |
| 05 | `05_nested_and_merged_tables.docx` | `<w:gridSpan>`, `<w:shd>` cell shading (`shading_hex`), and nested `<w:tbl>` inside `<w:tc>`. |
| 06 | `06_sdt_inline_stat_block.docx` | Block-level `<w:sdt>` tagged `rword:binding:primary_hr` with invariant surrounding prose. |
| 07 | `07_sdt_inline_stat_run.docx` | Run-level `<w:sdt>` (`rword:binding:inline_hr`) embedded mid-sentence inside `<w:p>`. |
| 08 | `08_sdt_bound_table.docx` | Block-level `<w:sdt>` wrapping a multi-row bound `<w:tbl>` (`rword:binding:cohort_tbl`). |
| 09 | `09_sdt_bound_png_plot.docx` | `<w:sdt>` (`rword:binding:fig_km`) wrapping DrawingML `<w:drawing>` with 1x1 PNG (`word/media/chart1.png`). |
| 10 | `10_sdt_bound_jpeg_plot.docx` | `<w:sdt>` (`rword:binding:fig_jpeg`) wrapping DrawingML `<w:drawing>` with minimal baseline JPEG (`word/media/photo1.jpg`). |
| 11 | `11_sdt_bound_svg_plot.docx` | `<w:sdt>` (`rword:binding:fig_svg`) wrapping DrawingML `<w:drawing>` with PNG fallback + `asvg:svgBlip` (`word/media/plot1.svg`). |
| 12 | `12_tracked_insertions_deletions.docx` | `<w:ins>` and `<w:del>`/`<w:delText>` with `w:id`, `w:author`, `w:date` alongside `<w:sdt>`. |
| 13 | `13_tracked_format_changes.docx` | `<w:rPrChange>` and `<w:pPrChange>` revision history elements. |
| 14 | `14_threaded_comments.docx` | `word/comments.xml` + `word/commentsExtended.xml` with parent/reply thread, 1 resolved (`w15:done="1"`), and 1 open (`w15:done="0"`). |
| 15 | `15_mixed_sdt_and_redlines.docx` | Multiple `<w:sdt>` bindings (block, inline run, table) interleaved with `<w:ins>`, `<w:del>`, `word/comments.xml`, and `customXml/item1.xml`. |
| 16 | `16_windows_proprietary_fonts.docx` | Proprietary Windows fonts (`Calibri`, `Cambria`, `Times New Roman`, `Arial`, `Consolas`) in `word/document.xml` & `word/fontTable.xml`. |
| 17 | `17_open_metric_fonts.docx` | Metric-compatible open fonts (`Carlito`, `Caladea`, `Liberation Serif`, `Liberation Sans`, `Inconsolata`) passing preflight cleanly. |
| 18 | `18_broken_refs_and_bookmarks.docx` | Valid `<w:bookmarkStart>`/`<w:bookmarkEnd>` (`sec_methods`) + broken `REF missing_tbl` + broken `HYPERLINK \l missing_sec` & `<w:hyperlink w:anchor="missing_sec">`. |
| 19 | `19_missing_alt_text_images.docx` | DrawingML image whose `<wp:docPr>` omits `descr`, triggering accessibility preflight warning. |
| 20 | `20_hidden_text_and_pii_props.docx` | `<w:vanish/>` hidden run + `docProps/core.xml` + `docProps/app.xml` synthetic PII properties. |
| 21 | `21_mce_alternate_content_and_theme.docx` | `<mc:AlternateContent>` (`<mc:Choice>` + `<mc:Fallback>`), `word/theme/theme1.xml`, and `customXml/item1.xml`. |
| 22 | `22_headers_footers_footnotes.docx` | `word/header1.xml`, `word/footer1.xml`, `word/footnotes.xml`, and `word/numbering.xml` parts. |
| 23 | `23_officer_style_report.docx` | Authentic `officer`-style OOXML (`styles.xml`, `TableGrid`, `sectPr`, `docProps/core.xml`, `docProps/app.xml`). |
| 24 | `24_pandoc_quarto_output.docx` | Authentic Pandoc/Quarto OOXML structure (`Title`, `FirstParagraph`, `SourceCode` styles, `docProps`). |
| 25 | `25_libreoffice_writer_output.docx` | Authentic LibreOffice Writer OOXML structure (`TextBody`, `word/settings.xml`, `word/fontTable.xml`, `office:meta` in `customXml/item1.xml`, `<w:sdt>`). |

## Verification

All fixtures are deterministic ZIP archives containing valid `[Content_Types].xml`, `_rels/.rels`, `word/document.xml`, and well-formed XML/SVG parts, exercised by `crates/rword-ooxml/tests/golden_corpus.rs`.
