# Package index

## Document Core & Authoring

Create, read, inspect, mail-merge, and write lossless OOXML (.docx)
documents.

- [`rword_new()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_new.md)
  : Create a new empty Word document (copy-on-modify Rust engine)

- [`rword_read_docx()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_read_docx.md)
  :

  Read an existing `.docx` file losslessly

- [`rword_save()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_save.md)
  :

  Save an `rword_doc` to `.docx`

- [`rword_stats()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_stats.md)
  : Inspect document statistics, bound controls, and estimated page
  count

- [`rword_add_heading()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_heading.md)
  : Append a heading paragraph (copy-on-modify)

- [`rword_add_paragraph()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_paragraph.md)
  : Append a styled paragraph (copy-on-modify)

- [`rword_mail_merge()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_mail_merge.md)
  :

  Perform a surgical `<w:sdt>` mail merge (including out-of-core DuckDB
  streaming)

- [`print(`*`<rword_doc>`*`)`](https://lauyeehow1986-hub.github.io/rword/reference/print.rword_doc.md)
  [`print(`*`<RwordDoc>`*`)`](https://lauyeehow1986-hub.github.io/rword/reference/print.rword_doc.md)
  :

  Print a concise summary of an `rword_doc` object

## Surgical Bindings, Tables & Plots

Normalize R tables and author or surgically refresh tagged Content
Controls.

- [`as_rword_table()`](https://lauyeehow1986-hub.github.io/rword/reference/as_rword_table.md)
  :

  Convert a tabular R object to a canonical `rword_table_spec`

- [`rword_add_bound_stat()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_bound_stat.md)
  :

  Append a live-linked statistical text region (`<w:sdt>` Content
  Control)

- [`rword_add_table()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_table.md)
  : Append a tabular R object as a native Word table (copy-on-modify S3
  generic)

- [`rword_add_bound_table()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_bound_table.md)
  :

  Append a live-linked tabular R object wrapped in `<w:sdt>`
  (copy-on-modify S3 generic)

- [`rword_add_plot()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_plot.md)
  :

  Append a live-bound plot or image wrapped in a `<w:sdt>` Content
  Control

- [`rword_refresh()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_refresh.md)
  :

  Surgically refresh bound `<w:sdt>` statistical regions in an existing
  `.docx`

- [`rword_refresh_table()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_refresh_table.md)
  :

  Surgically refresh a bound `<w:sdt>` table control from an updated
  tabular object

- [`rword_refresh_plot()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_refresh_plot.md)
  :

  Surgically refresh a bound `<w:sdt>` plot control with an updated
  image or plot object

- [`print(`*`<rword_table_spec>`*`)`](https://lauyeehow1986-hub.github.io/rword/reference/print.rword_table_spec.md)
  :

  Print a concise summary of an `rword_table_spec` object

## Track Changes, Diffing & Corpus Analytics

Generate native redlined diffs, pull Track Changes/comments, scan .docx
corpora in parallel, and load corpora into DuckDB.

- [`rword_diff()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_diff.md)
  :

  Diff two `.docx` files and write native Word Track Changes

- [`rword_pull_redlines()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_pull_redlines.md)
  :

  Extract Track Changes (`<w:ins>`, `<w:del>`, formatting revisions) and
  comments

- [`rword_scan_corpus()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_scan_corpus.md)
  :

  Scan a batch of `.docx` files in parallel using Rust `rayon` + `regex`

- [`rword_corpus_db()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_corpus_db.md)
  :

  Scan a `.docx` corpus in parallel (Rust `rayon`) and expose it in
  DuckDB

## Provenance Sealing, Sanitization & Preflight

Embed and verify SHA-256 provenance manifests, sanitize PII/drafts, and
audit font metrics.

- [`rword_seal()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_seal.md)
  :

  Embed a tamper-evident SHA-256 provenance seal into a `.docx` file

- [`rword_verify_seal()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_verify_seal.md)
  :

  Verify a `.docx` file's embedded SHA-256 provenance seal

- [`rword_sanitize()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_sanitize.md)
  :

  Sanitize a `.docx` file before external sharing

- [`rword_preflight()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_preflight.md)
  :

  Run font-determinism and review-readiness preflight checks on a
  `.docx`

- [`print(`*`<rword_preflight>`*`)`](https://lauyeehow1986-hub.github.io/rword/reference/print.rword_preflight.md)
  :

  Print a concise summary of an `rword_preflight` audit report

## Graphics Device, R Markdown & Quarto

Capture high-DPI plots into .docx bindings and integrate with R Markdown
and Quarto.

- [`rword_device()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_device.md)
  :

  Open a prototype native vector/raster graphics device backed by
  `RwordDoc`

- [`rword_dev_off()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_dev_off.md)
  :

  Close an `rword_device` and embed its rendered figure into a new
  `rword_doc`

- [`rword_with_device()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_with_device.md)
  :

  Evaluate plotting expressions on a temporary `rword_device` and embed
  into `doc`

- [`rword_document()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_document.md)
  :

  R Markdown output format with surgical `<w:sdt>` auto-tagging and
  WordCraft hooks

- [`rword_use_quarto_extension()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_use_quarto_extension.md)
  :

  Install the bundled Quarto `rword` extension into a project directory

- [`print(`*`<rword_device>`*`)`](https://lauyeehow1986-hub.github.io/rword/reference/print.rword_device.md)
  :

  Print summary of an `rword_device` handle

## Live WordCraft Bridge & Bidirectional Sync

Manage the WordCraft desktop sidecar and run two-way Code \<-\> Word AST
synchronization.

- [`rword_install_gui()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_install_gui.md)
  : Locate or install the verified native WordCraft desktop GUI sidecar

- [`rword_open()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_open.md)
  : Launch native WordCraft desktop word processor attached to R

- [`rword_close()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_close.md)
  : Close the running WordCraft sidecar window

- [`rword_cmd()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_cmd.md)
  : Send any WordCraft JSON control command from R

- [`rword_batch()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_batch.md)
  : Execute a batch of WordCraft commands atomically

- [`rword_inspect()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_inspect.md)
  : Inspect live structured document state without screenshots

- [`rword_list_commands()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_list_commands.md)
  : List all 422 live commands exposed by the running WordCraft session

- [`rword_export_pdf()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_export_pdf.md)
  :

  Export a document to PDF via the headless `wordcraft-cli` binary

- [`rword_save_live()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_save_live.md)
  : Save the currently open document inside the live WordCraft window

- [`rword_send_plot()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_send_plot.md)
  : Render an R plot and push it straight into the active WordCraft
  window

- [`rword_pull_table()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_pull_table.md)
  :

  Pull the currently highlighted table from WordCraft directly into an R
  `data.frame`

- [`rword_index_script()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_index_script.md)
  :

  Index all syncable `rword_*` bindings in an R script using
  `tree-sitter-r`

- [`rword_diff_bindings()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_diff_bindings.md)
  :

  Diff two versions of an R script and return ONLY the dirty
  `binding_id`s

- [`rword_apply_reverse_patch()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_apply_reverse_patch.md)
  : Apply a lens-checked reverse AST edit from the WordCraft viewer back
  to an R script

- [`rword_watch()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_watch.md)
  : Start non-blocking automatic two-way sync between an R script and a
  live WordCraft viewer

- [`rword_stop_watch()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_stop_watch.md)
  :

  Stop a running
  [`rword_watch()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_watch.md)
  bidirectional sync loop

- [`print(`*`<rword_session>`*`)`](https://lauyeehow1986-hub.github.io/rword/reference/print.rword_session.md)
  :

  Print a concise summary of a live `rword_session`

- [`print(`*`<rword_watcher>`*`)`](https://lauyeehow1986-hub.github.io/rword/reference/print.rword_watcher.md)
  :

  Print a concise summary of an `rword_watcher` sync handle

## Visual GUI & Preview

Render standalone HTML5 previews and launch the self-contained rword
Studio GUI without WordCraft.

- [`rword_preview()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_preview.md)
  :

  Render a self-contained HTML5 visual preview of a `.docx` document

- [`rword_gui()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_gui.md)
  : Launch the self-contained rword Studio interactive GUI

## IDE Addins (RStudio & Positron)

Interactive editor addin helpers for opening documents, launching the
Studio GUI, refreshing stats, and toggling live sync.

- [`rword_addin_open_docx()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_addin_open_docx.md)
  :

  Open the active or companion `.docx` document in WordCraft

- [`rword_addin_open_gui()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_addin_open_gui.md)
  :

  Open the self-contained rword Studio GUI on the active `.docx` or `.R`
  context

- [`rword_addin_refresh_stats()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_addin_refresh_stats.md)
  :

  Surgically refresh bound `<w:sdt>` R statistics in the target `.docx`

- [`rword_addin_pull_redlines()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_addin_pull_redlines.md)
  : Pull reviewer Track Changes and margin comments to the R console

- [`rword_addin_push_last_plot()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_addin_push_last_plot.md)
  : Push the most recent ggplot2 figure into the active WordCraft window

- [`rword_addin_toggle_watch()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_addin_toggle_watch.md)
  :

  Toggle non-blocking bidirectional
  [`rword_watch()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_watch.md)
  sync on the active R script
