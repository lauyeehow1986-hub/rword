# `rword` v5 Architecture — Tidyverse & DuckDB-Native Bidirectional Live Code <-> Word Engine

## 1. Dual-Surface Engine + Reproducible Data Layer

```
+------------------------------------------------------------------------------+
|                   R Session (RStudio / Positron / Quarto / CI)               |
|  Headless: rword_new() | rword_refresh() | rword_pull_redlines()             |
|            rword_scan_corpus() | rword_corpus_db() | rword_seal()            |
|  Self-Contained GUI: rword_preview() | rword_gui() (Shiny + HTML5 Studio)    |
|  Optional GPU GUI:   rword_open() | rword_cmd() | rword_send_plot()          |
+-----------------------+--------------------------------------+---------------+
                        | In-process extendr-api FFI           | Persistent pooled NDJSON TCP
                        | (librword_r.a, CRAN offline)         | + optional control_key auth
                        v                                      v
+----------------------------------------------+   +--------------------------------------+
|  Rust Core Workspace (rword-core / ooxml /   |   |  Native WordCraft Sidecar Process    |
|  rword-analytics / rword-wordcraft-bridge)   |   |  `wordcraft --control 127.0.0.1:7981`|
|  - Exact Twips / Emu / HalfPoints            |   |  - Pure-Rust GPU Ribbon (egui+wgpu)  |
|  - <w:sdt> surgical content-control refresh  |   |  - 422 commands, PDF/A, Proofing     |
|  - <w:ins>/<w:del>/comments redline parser   |   |  - Bidirectional selection/table API |
|  - Rayon + Regex parallel corpus scanner     |   +-------------------+------------------+
|  - SHA-256 GxP seal & body-text PII redactor |                       ^
|  - HTML5/Snapshot renderer + font preflight  |                       | wordcraft-cli mcp
+----------------------------------------------+                       v
                                                   +--------------------------------------+
                                                   |  Google Antigravity IDE (Neon High)  |
                                                   |  1. rword-dev-mcp (11 QA/MCP tools)  |
                                                   |  2. wordcraft-live (Live UI control) |
                                                   +--------------------------------------+
```

## 2. Surgical Live-Linked Statistical Objects (`w:sdt` + `customXml/rword-bindings.xml`)

Standard R reporting pipelines (`Quarto`, `rmarkdown`, `officer`) regenerate the entire `.docx` file from scratch on every run, silently destroying reviewer prose edits, margin comments, and Track Changes.

`rword` v3 solves this using **ISO/IEC 29500 Structured Document Tags (`<w:sdt>`)**:
- Every R-bound inline statistic, table, or figure is wrapped in a `<w:sdt>` element carrying:
  - `<w:sdtPr><w:tag w:val="rword:binding:<ID>"/><w:alias w:val="..."/></w:sdtPr>`
  - `<w:sdtContent>...</w:sdtContent>` (the rendered WordprocessingML cache).
- A companion `customXml/rword-bindings.xml` manifest records binding IDs, types (`inline_stat`, `table`, `plot`), timestamps, and SHA-256 hashes of the source R inputs.
- Calling `rword_refresh(path, bindings)` loads the `.docx` OPC container, locates each tagged `<w:sdt>` by its `rword:binding:<ID>` tag, replaces *only* its `<w:sdtContent>` payload, leaves every surrounding paragraph, `<w:ins>`, `<w:del>`, comment, theme, and media part untouched, and writes back the updated archive.

## 3. Track Changes Reconciliation & Safe Sanitization

- **`rword_pull_redlines(path)`**: Walks `word/document.xml` and `word/comments.xml` extracting `<w:ins w:id w:author w:date>`, `<w:del w:id w:author w:date>` (reading `<w:delText>`), and `<w:comment w:id w:author w:date>` into structured `RedlineEvent` records ready for R `data.frame` analysis or automated diffing back into `.qmd`/`.Rmd` source files.
- **`rword_sanitize(input, output)`**: Strips all `<w:del>` nodes, unwraps `<w:ins>` accepted text, removes `word/comments.xml`, and scrubs author/lastModifiedBy metadata so hidden draft text or PII cannot accidentally leak to external recipients.

## 4. Parallel Multi-Document Corpus Analytics (`crates/rword-analytics`)

Instead of parsing `.docx` files serially on R's single thread, `rword-analytics` distributes ZIP decompression, XML scanning, redline/comment tallying, `regex` matching, and SHA-256 hashing across all CPU cores using **`rayon`**. Results cross the FFI boundary once as compact JSON/columnar vectors into R.

## 5. Regulatory Provenance Sealing & Font Determinism

- **`rword_seal()` / `rword_verify_seal()`**: Hashes `word/document.xml` (and optional `customXml/rword-bindings.xml`) with `sha2` (SHA-256), embeds an audit manifest (`customXml/rword-provenance.xml`) capturing UTC timestamp, R version, and optional input-data digest, and detects any post-seal byte modification.
- **`rword_preflight()`**: Audits fonts declared in `word/fontTable.xml` and run properties against a metric-compatible substitution table (`Calibri -> Carlito`, `Cambria -> Caladea`, `Times New Roman -> Liberation Serif`, `Arial -> Liberation Sans`, `Consolas -> Inconsolata`) and flags unaccepted Track Changes or unresolved comments before PDF export or publication.

## 6. Persistent Authenticated WordCraft Bridge

`crates/rword-wordcraft-bridge` replaces one-shot TCP dials with a stateful **`WordCraftSession`** holding a persistent NDJSON `TcpStream` + `BufReader`, automatic reconnect backoff, optional `control_key` authentication header, and bidirectional `pull_selection()` / `pull_table()` helpers.

## 7. Automatic Bidirectional Code <-> Word Sync (`crates/rword-sync` + `r-pkg/R/sync.R`)

- **Source Maps (`customXml/rword-sourcemap.xml`)**: `rword_sync::index_r_script()` parses `.R` scripts with `tree-sitter-r`, indexing every `rword_add_*` call node with its `binding_id`, 1-based `(line, col)` and byte spans, `expr_sha256`, and `LensMutability`.
- **Forward Loop (Code -> Viewer)**: `notify-debouncer-mini` / `later::later()` detects edits, `diff_dirty_bindings()` isolates changed AST expressions, re-evaluates dirty bindings, and pushes surgical updates over `WordCraftSession` while keeping cursor/scroll intact.
- **Reverse Loop (Viewer -> Code)**: Viewer mutations (`ResizePlot`, `UpdatePlotLabel`, `EditLiteralText`, `UpdateTableStyle`) pass through `apply_viewer_mutation()` to generate minimal `TextEdit` slices applied via `rstudioapi::modifyRange()` (RStudio & Positron) or LSP `workspace/applyEdit`.
- **Scientific-Integrity Lens Lock**: `ComputedLocked` expressions (`rword_add_bound_stat`) refuse silent hardcoding and emit `PatchOutcome::LockedReviewNote`.
- **Echo-Guard (`SyncEpochGuard`)**: Records `(path, file_sha256, sync_epoch)` on every reverse write so the forward watcher suppresses its own bounce-back once without missing subsequent user edits.

## 8. Self-Contained Pure-R Studio GUI (`crates/rword-ooxml/src/html.rs` + `r-pkg/R/gui.R`)

- **Zero-External-Binary Preview & Editing**: `rword_preview()` renders lossless HTML5 with inline base64 DrawingML media, `<w:sdt>` badges, Track Changes, preflight, and GxP seal telemetry directly in the RStudio Viewer pane or browser.
- **Interactive `rword Studio` (`rword_gui()`)**: Provides live `<w:sdt>` binding refresh, Chart Image Manager (upload/replace/remove `.png`/`.jpg`/`.svg`), editable/deletable paragraphs, body-text PII redaction (SG NRIC/FIN, email, phone, SSN, custom regex), GxP SHA-256 sealing, `tree-sitter-r` reverse AST patching + `Run Script & Refresh Preview`, and optional handoff to the native WordCraft GPU sidecar when installed.

## 9. Tidyverse Copy-on-Modify & DuckDB Zero-Copy Layer (v5)

- **Copy-on-Write ExternalPtr (`Arc<Document>`)**: `RwordDoc` wraps `Arc<Document>` and `Option<Arc<OpcPackage>>`, calling `Arc::make_mut()` on every builder method and returning a new handle. Linear `|>` chains stay in-place (`strong_count == 1`), while branched drafts copy cleanly—eliminating ExternalPtr reference-mutation surprises.
- **DuckDB / `duckplyr` Pushdown & Out-of-Core Streaming**: `rword_add_table.tbl_lazy()`, `rword_add_table.duckplyr_df()`, and `rword_mail_merge()` push column projection (`tidyselect`) and `LIMIT` (`max_rows`) into DuckDB or stream batches via `DBI::dbFetch(res, n = batch_size)` + `withr::defer(DBI::dbClearResult(res))`.
- **Zero-Copy Arrow Registration**: `rword_corpus_db()` wraps parallel Rust `rayon` corpus results into a `nanoarrow_array_stream` and transfers it cleanly into DuckDB via `DBI::dbWriteTableArrow()` (falling back to `DBI::dbWriteTable()` / `duckdb::duckdb_register()`), supporting both zero-copy in-memory analytics and persistent `.duckdb` audit databases when `dbdir != ":memory:"`.
- **CRAN MSRV (`1.88.0`) & Lean Tarball Budget**: Keeping `rword-wordcraft-bridge` strictly synchronous (zero `tokio`) keeps `r-pkg/src/rust` lean and well below CRAN's `1.91.1` MSRV floor while `WordCraft` (`1.95`) stays out-of-process. Native Rust `arrow::ffi` crates (`arrow-array`, `arrow-schema`) were evaluated and deliberately omitted from `crates/rword-analytics/Cargo.toml` because they would add ~4–8 MB to `vendor.tar.xz` (exceeding CRAN's 10 MB tarball guideline alongside existing `8.94` MB assets); zero-copy Arrow C Stream bridging is handled cleanly on the R side via `nanoarrow::as_nanoarrow_array_stream()` + `DBI::dbWriteTableArrow()`.
