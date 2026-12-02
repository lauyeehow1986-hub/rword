# rword 0.4.0

Initial CRAN release of `rword`, a pure-Rust, Microsoft Office-independent
Office Open XML (`.docx`) engine, surgical statistical binding framework, and
live `WordCraft` bridge.

## Highlights

* **Lossless OOXML Engine & Authoring**: Create, read, inspect, and save `.docx`
  documents natively in Rust via `ooxmlsdk` with `rword_new()`,
  `rword_read_docx()`, `rword_save()`, `rword_stats()`, `rword_add_heading()`,
  `rword_add_paragraph()`, and `rword_mail_merge()`.
* **Unified Table Normalization**: Added `as_rword_table()` with S3 methods for
  `data.frame`, `tbl_df` (`tibble`), `gt_tbl` (`gt`), `flextable`, and
  `knitr_kable` (`knitr::kable()`), preserving headers, spanners, and
  formatting.
* **Surgical `<w:sdt>` Statistical Bindings**: Added `rword_add_bound_stat()`,
  `rword_add_table()`, `rword_add_bound_table()`, `rword_add_plot()`,
  `rword_refresh()`, `rword_refresh_table()`, and `rword_refresh_plot()` to
  update tagged Content Controls in place while leaving surrounding prose,
  comments, and Track Changes untouched.
* **Track Changes, Diffing & Parallel Corpus Analytics**: Added `rword_diff()`
  to generate native redlined `.docx` comparisons, `rword_pull_redlines()` to
  extract `<w:ins>`, `<w:del>`, and review comments into a structured
  `data.frame`, and `rword_scan_corpus()` for parallel multi-document scanning
  via Rust `rayon`.
* **GxP Provenance Sealing, PII Sanitization & Font Preflight**: Added
  `rword_seal()` and `rword_verify_seal()` for tamper-evident SHA-256
  provenance manifests (`customXml/rword-provenance.xml`), `rword_sanitize()`
  for draft and PII stripping, and `rword_preflight()` for proprietary font
  detection and metric-compatible substitute recommendations (`Carlito`,
  `Caladea`, `Liberation Serif`).
* **Graphics Device, R Markdown & Quarto Integration**: Added `rword_device()`,
  `rword_dev_off()`, `rword_with_device()`, `rword_document()`, and
  `rword_use_quarto_extension()` for print-DPI `ragg` / `svglite` figure
  rendering and Quarto `<w:sdt>` workflows.
* **Self-Contained Visual Preview & Interactive GUI**: Added `rword_preview()`
  for standalone HTML5 document, `<w:sdt>`, plot, redline, and GxP seal
  inspection without WordCraft, plus `rword_gui()` (an interactive RStudio
  Viewer / browser Shiny studio with live `<w:sdt>` refresh, authoring, GxP
  sealing, PII sanitization, AST code sync, and optional high-fidelity
  `WordCraft` sidecar controls).
* **Live WordCraft Sidecar Bridge, Two-Way Sync & IDE Addins**: Added
  `rword_install_gui()`, `rword_open()`, `rword_close()`, `rword_cmd()`,
  `rword_batch()`, `rword_inspect()`, `rword_list_commands()`,
  `rword_export_pdf()`, `rword_save_live()`, `rword_send_plot()`, and
  `rword_pull_table()`, along with `rword_index_script()`,
  `rword_diff_bindings()`, `rword_apply_reverse_patch()`, `rword_watch()`,
  `rword_stop_watch()`, and six `rword_addin_*()` bindings (including
  `rword_addin_open_gui()`) for RStudio and Positron.
* **Offline CRAN-Ready Rust Packaging**: Bundles vendored Rust crate sources in
  `src/rust/vendor.tar.xz` for offline compilation (`CARGO_NET_OFFLINE=true`).
