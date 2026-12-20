# rword <a href="https://lauyeehow1986-hub.github.io/rword/"><img src="man/figures/logo.png" align="right" height="139" alt="rword logo" /></a>

<!-- badges: start -->
[![R-CMD-check](https://github.com/lauyeehow1986-hub/rword/actions/workflows/ci.yml/badge.svg)](https://github.com/lauyeehow1986-hub/rword/actions/workflows/ci.yml)
[![pkgdown site](https://img.shields.io/badge/docs-pkgdown-blue.svg)](https://lauyeehow1986-hub.github.io/rword/)
[![Release](https://img.shields.io/github/v/release/lauyeehow1986-hub/rword)](https://github.com/lauyeehow1986-hub/rword/releases)
<!-- badges: end -->

`rword` (`v0.5.0`) provides a pure-Rust, Microsoft Office-independent lossless `'OOXML'` (`.docx`) engine backed by `'ooxmlsdk'`, tidyverse copy-on-modify `Arc<Document>` handles, DuckDB/`dbplyr`/`duckplyr` SQL pushdown, zero-copy `nanoarrow` corpus ingestion, out-of-core streaming mail merge, and a persistent live JSON control-channel bridge to the native GPU-rendered `'WordCraft'` desktop word processor.

## Key Capabilities

1. **Copy-on-Modify `Arc<Document>` & Tidyverse Verbs (`rword_add_*()`, `tidyselect`)**: Immutable `Arc<Document>` handles (`Arc::make_mut()`) support safe pipeline branching, `tidyselect` column selection, `cli`/`rlang` diagnostics, and `tibble` outputs.
2. **Surgical Live-Linked `<w:sdt>` Bindings (`rword_refresh()`, `rword_refresh_table()`, `rword_refresh_plot()`)**: Updates statistical values, tables (`gt`, `flextable`, `knitr::kable`, `tibble`, `data.frame`, `tbl_lazy`, `duckplyr_df` with `max_rows` pushdown guards), and high-DPI plots (`ragg`, `svglite`) inside tagged Word Content Controls without touching surrounding reviewer prose or Track Changes.
3. **Track Changes & Word Diffing (`rword_diff()`, `rword_pull_redlines()`)**: Generates Word-compatible `<w:ins>` / `<w:del>` comparison documents and pulls reviewer redlines and threaded comments back into tidy R tibbles or `.qmd`/`.Rmd` source patches.
4. **Parallel Corpus Analytics & Zero-Copy DuckDB (`rword_scan_corpus()`, `rword_corpus_db()`)**: Scans hundreds or thousands of `.docx` files concurrently via Rust `'rayon'` and loads results zero-copy into DuckDB via `nanoarrow::as_nanoarrow_array_stream()` + `DBI::dbWriteTableArrow()`.
5. **Out-of-Core Streaming Mail Merge (`rword_mail_merge()`)**: Streams `tbl_lazy` and `DBIResult` datasets in bounded `batch_size` chunks via `DBI::dbFetch()` to generate thousands of tailored `.docx`/`.pdf` deliverables with low R heap overhead.
6. **Tamper-Evident GxP Provenance & Preflight (`rword_seal()`, `rword_verify_seal()`, `rword_sanitize()`, `rword_preflight()`)**: Seals document XML, bound payloads, media assets, and R session hashes inside `customXml/rword-provenance.xml`, strips hidden PII/comments before external sharing, and flags non-portable proprietary fonts with open metric-compatible substitutes.
7. **Bidirectional Code <-> Word Sync (`rword_open()`, `rword_watch()`, `rword_apply_reverse_patch()`)**: Connects to the live `'WordCraft'` sidecar via loopback TCP and patches `ggplot2::labs()` titles/axis labels and figure sizing back into your R script using `'tree-sitter-r'` AST edits while blocking overwrites of `computed_locked` statistics.
8. **100% Self-Contained Visual Preview & `rword Studio` 2.0 GUI (`rword_preview()`, `rword_gui()`)**: Renders crisp standalone HTML5 document previews (`rstudioapi::viewer()` / browser) and an interactive Shiny **rword Studio** GUI (`<w:sdt>` live editing, Global Environment `ggplot` picker, Corpus DuckDB Explorer, authoring, redlines, GxP sealing, PII stripping, AST sync) with zero WordCraft or Microsoft Word required—while unlocking optional WordCraft GPU editing and PDF export whenever installed.

## Installation

```r
# From CRAN (once published):
install.packages("rword")

# From R-universe:
install.packages("rword", repos = c("https://lauyeehow1986-hub.r-universe.dev", "https://cloud.r-project.org"))

# Development version from GitHub:
# install.packages("pak")
pak::pak("lauyeehow1986-hub/rword", subdir = "r-pkg")
```

## Verified Functionality Showcase

### 1. Lossless Clinical Report Generation (`wordcraft-cli` PDF Output)

`rword_new()`, `rword_add_bound_stat()`, `rword_add_bound_table()`, and `rword_add_plot()` generate standards-compliant `.docx` deliverables with exact integer EMU plot sizing and zero Word/LibreOffice dependency:

![Clinical efficacy DOCX rendered via wordcraft-cli](man/figures/01-clinical-report-docx.png)

### 2. Surgical `<w:sdt>` Refresh, Track Changes & GxP SHA-256 Sealing

`rword_refresh()` updates bound statistics in place, `rword_diff()` + `rword_pull_redlines()` capture `<w:ins>`/`<w:del>` edits, and `rword_seal()` / `rword_verify_seal()` verify every semantic OOXML part:

![Surgical SDT refresh, Track Changes redlines, and GxP SHA-256 seal telemetry](man/figures/02-redlines-and-surgical-refresh.png)

### 3. Performance Benchmarks vs. `officer` & `docxtractr`

Measured with `bench::mark()` across a synthetic ~500-page `.docx` (6,051 paragraphs, 50 tables, 50 `<w:sdt>` bindings) and a 1,000-file `.docx` corpus:

![Benchmarks comparing rword against officer and docxtractr](man/figures/03-benchmarks-vs-officer.png)

### 4. Bidirectional `tree-sitter-r` AST Sync & Live WordCraft Bridge

`rword_index_script()` classifies syncable expressions (`literal_editable`, `presentation_only`, `computed_locked`) so presentation edits reverse-patch cleanly while computed p-values and hazard ratios remain locked against silent hardcoding:

![Bidirectional tree-sitter-r AST sync and updated DOCX render](man/figures/04-live-wordcraft-gui.png)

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

![Pure-R rword Studio GUI showing live HTML5 preview, SDT bindings, GxP seal, and Chart Image Manager](man/figures/05-pure-r-studio-gui.png)

**Optional WordCraft GPU Sidecar + `wordcraft-cli` Render (`rword_open()`):**

![Optional WordCraft GPU sidecar and wordcraft-cli PDF render](man/figures/04-live-wordcraft-gui.png)

## v0.5.0 DuckDB, Zero-Copy `nanoarrow` & Streaming Mail Merge Benchmarks

Reproducible benchmark script: [`r-pkg/benchmarks/bench-duckdb-v5.R`](https://github.com/lauyeehow1986-hub/rword/blob/main/r-pkg/benchmarks/bench-duckdb-v5.R) (measured on Windows 11 x64, R 4.5.2).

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

## Quick Start

```r
library(rword)

doc <- rword_new() |>
  rword_add_heading("Quarterly Clinical Summary", level = 1L) |>
  rword_add_bound_stat("primary_hr", "HR = 0.68 (95% CI: 0.55-0.84)") |>
  rword_add_bound_table("cohort_tbl", head(mtcars[, 1:4], 4))

rword_save(doc, "report.docx")
rword_refresh("report.docx", list(primary_hr = "HR = 0.65 (95% CI: 0.52-0.81)"))
rword_seal("report.docx") |> rword_verify_seal()
```
