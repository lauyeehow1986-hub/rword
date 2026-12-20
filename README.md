# `rword` — Bidirectional Rust Word Processor & Surgical OOXML Engine for R <a href="https://lauyeehow1986-hub.github.io/rword/"><img src="r-pkg/man/figures/logo.png" align="right" height="139" alt="rword logo" /></a>

[![R-CMD-check](https://github.com/lauyeehow1986-hub/rword/actions/workflows/ci.yml/badge.svg)](https://github.com/lauyeehow1986-hub/rword/actions/workflows/ci.yml)
[![Documentation](https://img.shields.io/badge/docs-GitHub%20Pages-blue.svg)](https://lauyeehow1986-hub.github.io/rword/)
[![Release](https://img.shields.io/github/v/release/lauyeehow1986-hub/rword)](https://github.com/lauyeehow1986-hub/rword/releases)

`rword` (`v0.5.0`) unites **`KaiserY/ooxmlsdk`** (headless ECMA-376 `.docx` engine) and **`storytold/wordcraft`** (native GPU desktop word processor sidecar) with **tidy-native copy-on-modify `Arc<Document>` semantics**, **DuckDB / `dbplyr` / `duckplyr` SQL pushdown**, **zero-copy `nanoarrow` corpus ingestion**, **out-of-core streaming mail merge**, and **seven first-of-their-kind R capabilities** (see the live documentation site at <https://lauyeehow1986-hub.github.io/rword/>):

1. **Automatic Bidirectional Code <-> Word Sync (`crates/rword-sync`, `rword_watch()`, `rword_apply_reverse_patch()`)**:
   - **Forward Loop (Code -> Viewer)**: `notify-debouncer-mini` + `tree-sitter-r` AST diffing + R `later` event loop re-evaluates only dirty bindings when you edit your `.R` script and refreshes the native WordCraft viewer automatically.
   - **Reverse Loop (Viewer -> Code)**: Resizing a `ggplot2` figure or editing a literal heading inside the native WordCraft viewer patches your open R script automatically via `tree-sitter-r` AST edits + `rstudioapi::modifyRange()` (RStudio & Positron), protected by a `SyncEpochGuard` (monotonic `sync_epoch` + SHA-256 echo-guard).
   - **Scientific Integrity Guardrail**: Computed statistical expressions (`rword_add_bound_stat`) are tagged `computed_locked` — GUI edits never silently hardcode numbers into your R script and are routed to review notes / Track Changes instead.
2. **Surgical Live-Linked `<w:sdt>` Statistical Objects (`rword_refresh()`, `rword_refresh_table()`)**: Updates only tagged statistical Content Controls while preserving 100% of surrounding reviewer prose, Track Changes, and comments.
3. **Track Changes & Comment Pull-Back (`rword_pull_redlines()`)**: Extracts `<w:ins>`, `<w:del>`/`<w:delText>`, and `word/comments.xml` into a tidy R `data.frame`.
4. **Parallel Multi-Document Corpus Analytics & Zero-Copy DuckDB (`rword_scan_corpus()`, `rword_corpus_db()`)**: Scans hundreds/thousands of `.docx` files in parallel via Rust `rayon` + `regex` + `sha2` and loads results zero-copy into DuckDB via `nanoarrow::as_nanoarrow_array_stream()` + `DBI::dbWriteTableArrow()`.
5. **Copy-on-Modify `Arc<Document>`, Tidyverse Pushdown & Streaming Mail Merge (`rword_add_table()`, `rword_mail_merge()`)**: Immutable `Arc<Document>` handles (`Arc::make_mut()`) allow safe pipeline branching, `tbl_lazy` / `duckplyr_df` SQL `LIMIT` pushdown with `max_rows` guards, and out-of-core `DBI::dbFetch()` streaming mail merge over 10,000+ rows.
6. **Tamper-Evident GxP Provenance Seal & PII Sanitization (`rword_seal()`, `rword_verify_seal()`, `rword_sanitize()`)**: Cryptographic SHA-256 audit manifests (`customXml/rword-provenance.xml`) + safe draft/PII stripping.
7. **Cross-Platform Font & Review Preflight (`rword_preflight()`)**: Detects proprietary Windows fonts and recommends exact metric-compatible open substitutes (Calibri->Carlito, Cambria->Caladea, Times New Roman->Liberation Serif).
8. **Persistent Authenticated WordCraft Bridge (`rword_open()`, `rword_cmd()`, `rword_pull_table()`, `rword_install_gui()`)**: Pooled loopback TCP control session with Rust `sha2`-verified binary management.
9. **100% Self-Contained `rword Studio` 2.0 GUI & HTML Preview (`rword_preview()`, `rword_gui()`)**: Visual `.docx`, `<w:sdt>`, plot (with Global Environment `ggplot` picker), Track Changes, GxP seal, AST sync, and optional Corpus DuckDB Explorer in RStudio Viewer or web browsers without external binaries—seamlessly unlocking optional high-fidelity WordCraft GPU/PDF controls when installed.

## Quick Start (Google Antigravity IDE — Orchestrator Neon High)

1. Open `rword/` (`v0.5.0`) in **Google Antigravity IDE**.
2. Run `./scripts/bootstrap.sh` (macOS/Linux) or `.\scripts\bootstrap.ps1` (Windows PowerShell) to run all Rust unit tests across all 6 crates (including `rword-sync`'s `tree-sitter-r` bidirectional lens + echo-guard tests) and build `target/release/rword-dev-mcp`.
3. Install `wordcraft` + `wordcraft-cli` via `./scripts/install-wordcraft.sh` (or `.ps1`), or place prebuilt release binaries on `PATH`.
4. Reload MCP servers in Antigravity (mounting both `rword-dev-mcp` [11 tools] and `wordcraft-live`), select **Orchestrator (Neon) High**, and prompt:
   > "Read `task.md` and `.agents/rules/antigravity-neon-high.md`. Run `parse_task_progress`, `run_cargo_gate`, and `probe_wordcraft_sidecar` via `rword-dev-mcp` to complete Phase 0, then dispatch Phase 1 `[SWARM]` tasks to parallel Hydrogen workers."

## Quick Start (`v0.5.0` Copy-on-Modify & DuckDB Corpus)

```r
library(rword)

# Immutable Arc<Document> branching + tidyselect column projection
base_doc <- rword_new() |>
  rword_add_heading("Phase III Efficacy Summary", level = 1L) |>
  rword_add_bound_stat("primary_hr", "HR = 0.68 (95% CI: 0.55-0.84)")

draft_tbl <- base_doc |>
  rword_add_bound_table("cohort_tbl", mtcars[1:4, ], cols = c(MPG = mpg, Cyl = cyl, HP = hp))

rword_save(draft_tbl, "report.docx")

# Zero-copy nanoarrow + DuckDB corpus analytics
corpus_tbl <- rword_corpus_db("reports_dir", pattern = "HR =")
dplyr::summarise(corpus_tbl, n_docs = dplyr::n(), hits = sum(regex_hits, na.rm = TRUE)) |>
  dplyr::collect()
```

## Quick Start (Live Two-Way Sync in R)

```r
devtools::load_all("r-pkg")

# Open native WordCraft window and attach automatic two-way sync to your live R script:
session <- rword_open("report.docx", port = 7981L)
watcher <- rword_watch("analysis.R", "report.docx", session = session)

# Edit ggplot2 code in analysis.R -> viewer updates automatically.
# Resize figure or tweak literal heading in WordCraft -> analysis.R AST patches automatically!
# Try editing a computed p-value -> safely blocked as a review note, never hardcoded.

rword_stop_watch(watcher)
rword_close(session)
```

## Functionality Screenshots

### Clinical Report Authoring (`wordcraft-cli` PDF Output)
![Clinical efficacy DOCX rendered via wordcraft-cli](r-pkg/man/figures/01-clinical-report-docx.png)

### Surgical `<w:sdt>` Refresh, Track Changes & GxP SHA-256 Sealing
![Surgical SDT refresh, Track Changes redlines, and GxP SHA-256 seal telemetry](r-pkg/man/figures/02-redlines-and-surgical-refresh.png)

### Performance vs. `officer` & `docxtractr`
![Benchmarks comparing rword against officer and docxtractr](r-pkg/man/figures/03-benchmarks-vs-officer.png)

### Bidirectional `tree-sitter-r` AST Sync & Live WordCraft Bridge
![Bidirectional tree-sitter-r AST sync and updated DOCX render](r-pkg/man/figures/04-live-wordcraft-gui.png)

### 5. Pure-R `rword Studio` GUI (`rword_gui()`) vs. Optional WordCraft Sidecar (`rword_open()`)

`rword` runs **100% dependency-free** (no Rust, no WordCraft, no Microsoft Word) with its built-in Shiny **rword Studio** GUI (`rword_gui()`) and standalone HTML5 preview (`rword_preview()`), while seamlessly unlocking GPU desktop editing and PDF export when optional `WordCraft` is installed (`rword_install_gui()`):

| Feature | Pure-R `rword Studio` (`rword_gui()`) | Optional WordCraft Sidecar (`rword_open()`) |
|---|---|---|
| External Binary Needed | **None** (100% self-contained R + embedded Rust engine) | Optional `wordcraft` + `wordcraft-cli` desktop binary |
| Surface | RStudio Viewer pane, modal dialog, or web browser (`rword Studio` 2.0) | Native GPU-accelerated (`wgpu`) desktop window |
| Live `<w:sdt>` Editing | Interactive stat inputs, Chart Image Manager + Global Env `ggplot` picker, `Refresh Bindings` | Direct WYSIWYG canvas + loopback JSON control channel |
| Authoring & Redaction | Append/Edit/Delete paragraphs, headings, bound stats, charts, body-text PII redaction, Corpus DuckDB Explorer | Full WYSIWYG word processor + Track Changes authoring |
| Code Sync & GxP Seal | `tree-sitter-r` AST patch + `Run Script & Refresh Preview`, SHA-256 Seal, Preflight | Automatic two-way `rword_watch()` + `SyncEpochGuard` |
| PDF Export | HTML5 print-to-PDF via browser | Native typographic PDF via `rword_export_pdf()` |

**Pure-R `rword Studio` GUI (`rword_gui()`, zero external binaries):**

![Pure-R rword Studio GUI showing live HTML5 preview, SDT bindings, GxP seal, and Chart Image Manager](r-pkg/man/figures/05-pure-r-studio-gui.png)

**Optional WordCraft GPU Sidecar + `wordcraft-cli` Render (`rword_open()`):**

![Optional WordCraft GPU sidecar and wordcraft-cli PDF render](r-pkg/man/figures/04-live-wordcraft-gui.png)

## v0.5.0 DuckDB, Zero-Copy `nanoarrow` & Streaming Mail Merge Benchmarks

Reproducible benchmark script: [`r-pkg/benchmarks/bench-duckdb-v5.R`](r-pkg/benchmarks/bench-duckdb-v5.R) (measured on Windows 11 x64, R 4.5.2).

### Suite A — `rword_corpus_db()` Zero-Copy `nanoarrow` + DuckDB (1,000 `.docx` files, 3 iterations)

| Benchmark | Median (ms) | Ops/sec | Memory Alloc (KB) | Speedup vs `dbWriteTable` |
|---|---:|---:|---:|---:|
| `rword_corpus_db_arrow_mem` | `1411.50` | `0.70` | `2213.5` | `0.91x` |
| `rword_corpus_db_arrow_persist` | `1604.82` | `0.63` | `2287.8` | `0.80x` |
| `baseline_scan_dbWriteTable` | `1288.89` | `0.77` | `2103.3` | `1.00x (baseline)` |

### Suite B — Out-of-Core Streaming `rword_mail_merge()` (10,000 Rows, `batch_size = 500`, 1 iteration)

| Benchmark | Median (ms) | Rows/sec | R Heap Alloc (MB) |
|---|---:|---:|---:|
| `streaming_tbl_lazy` | `88790.59` | `112.6` | `3.90` |
| `eager_data_frame` | `86228.50` | `116.0` | `1.53` |
