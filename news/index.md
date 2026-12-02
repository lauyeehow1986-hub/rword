# Changelog

## rword 0.4.0

Initial CRAN release of `rword`, a pure-Rust, Microsoft
Office-independent Office Open XML (`.docx`) engine, surgical
statistical binding framework, and live `WordCraft` bridge.

### Highlights

- **Lossless OOXML Engine & Authoring**: Create, read, inspect, and save
  `.docx` documents natively in Rust via `ooxmlsdk` with
  [`rword_new()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_new.md),
  [`rword_read_docx()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_read_docx.md),
  [`rword_save()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_save.md),
  [`rword_stats()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_stats.md),
  [`rword_add_heading()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_heading.md),
  [`rword_add_paragraph()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_paragraph.md),
  and
  [`rword_mail_merge()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_mail_merge.md).
- **Unified Table Normalization**: Added
  [`as_rword_table()`](https://lauyeehow1986-hub.github.io/rword/reference/as_rword_table.md)
  with S3 methods for `data.frame`, `tbl_df` (`tibble`), `gt_tbl`
  (`gt`), `flextable`, and `knitr_kable`
  ([`knitr::kable()`](https://rdrr.io/pkg/knitr/man/kable.html)),
  preserving headers, spanners, and formatting.
- **Surgical `<w:sdt>` Statistical Bindings**: Added
  [`rword_add_bound_stat()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_bound_stat.md),
  [`rword_add_table()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_table.md),
  [`rword_add_bound_table()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_bound_table.md),
  [`rword_add_plot()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_plot.md),
  [`rword_refresh()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_refresh.md),
  [`rword_refresh_table()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_refresh_table.md),
  and
  [`rword_refresh_plot()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_refresh_plot.md)
  to update tagged Content Controls in place while leaving surrounding
  prose, comments, and Track Changes untouched.
- **Track Changes, Diffing & Parallel Corpus Analytics**: Added
  [`rword_diff()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_diff.md)
  to generate native redlined `.docx` comparisons,
  [`rword_pull_redlines()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_pull_redlines.md)
  to extract `<w:ins>`, `<w:del>`, and review comments into a structured
  `data.frame`, and
  [`rword_scan_corpus()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_scan_corpus.md)
  for parallel multi-document scanning via Rust `rayon`.
- **GxP Provenance Sealing, PII Sanitization & Font Preflight**: Added
  [`rword_seal()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_seal.md)
  and
  [`rword_verify_seal()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_verify_seal.md)
  for tamper-evident SHA-256 provenance manifests
  (`customXml/rword-provenance.xml`),
  [`rword_sanitize()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_sanitize.md)
  for draft and PII stripping, and
  [`rword_preflight()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_preflight.md)
  for proprietary font detection and metric-compatible substitute
  recommendations (`Carlito`, `Caladea`, `Liberation Serif`).
- **Graphics Device, R Markdown & Quarto Integration**: Added
  [`rword_device()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_device.md),
  [`rword_dev_off()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_dev_off.md),
  [`rword_with_device()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_with_device.md),
  [`rword_document()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_document.md),
  and
  [`rword_use_quarto_extension()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_use_quarto_extension.md)
  for print-DPI `ragg` / `svglite` figure rendering and Quarto `<w:sdt>`
  workflows.
- **Self-Contained Visual Preview & Interactive GUI**: Added
  [`rword_preview()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_preview.md)
  for standalone HTML5 document, `<w:sdt>`, plot, redline, and GxP seal
  inspection without WordCraft, plus
  [`rword_gui()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_gui.md)
  (an interactive RStudio Viewer / browser Shiny studio with live
  `<w:sdt>` refresh, authoring, GxP sealing, PII sanitization, AST code
  sync, and optional high-fidelity `WordCraft` sidecar controls).
- **Live WordCraft Sidecar Bridge, Two-Way Sync & IDE Addins**: Added
  [`rword_install_gui()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_install_gui.md),
  [`rword_open()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_open.md),
  [`rword_close()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_close.md),
  [`rword_cmd()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_cmd.md),
  [`rword_batch()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_batch.md),
  [`rword_inspect()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_inspect.md),
  [`rword_list_commands()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_list_commands.md),
  [`rword_export_pdf()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_export_pdf.md),
  [`rword_save_live()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_save_live.md),
  [`rword_send_plot()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_send_plot.md),
  and
  [`rword_pull_table()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_pull_table.md),
  along with
  [`rword_index_script()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_index_script.md),
  [`rword_diff_bindings()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_diff_bindings.md),
  [`rword_apply_reverse_patch()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_apply_reverse_patch.md),
  [`rword_watch()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_watch.md),
  [`rword_stop_watch()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_stop_watch.md),
  and six `rword_addin_*()` bindings (including
  [`rword_addin_open_gui()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_addin_open_gui.md))
  for RStudio and Positron.
- **Offline CRAN-Ready Rust Packaging**: Bundles vendored Rust crate
  sources in `src/rust/vendor.tar.xz` for offline compilation
  (`CARGO_NET_OFFLINE=true`).
