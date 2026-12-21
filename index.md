# rword

`rword` (`v0.5.0`) provides a pure-Rust, Microsoft Office-independent
lossless `'OOXML'` (`.docx`) engine backed by `'ooxmlsdk'`, tidyverse
copy-on-modify `Arc<Document>` handles, DuckDB/`dbplyr`/`duckplyr` SQL
pushdown, zero-copy `nanoarrow` corpus ingestion, out-of-core streaming
mail merge, and a persistent live JSON control-channel bridge to the
native GPU-rendered `'WordCraft'` desktop word processor.

## Key Capabilities

1.  **Copy-on-Modify `Arc<Document>` & Tidyverse Verbs (`rword_add_*()`,
    `tidyselect`)**: Immutable `Arc<Document>` handles
    (`Arc::make_mut()`) support safe pipeline branching, `tidyselect`
    column selection, `cli`/`rlang` diagnostics, and `tibble` outputs.
2.  **Surgical Live-Linked `<w:sdt>` Bindings
    ([`rword_refresh()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_refresh.md),
    [`rword_refresh_table()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_refresh_table.md),
    [`rword_refresh_plot()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_refresh_plot.md))**:
    Updates statistical values, tables (`gt`, `flextable`,
    [`knitr::kable`](https://rdrr.io/pkg/knitr/man/kable.html),
    `tibble`, `data.frame`, `tbl_lazy`, `duckplyr_df` with `max_rows`
    pushdown guards), and high-DPI plots (`ragg`, `svglite`) inside
    tagged Word Content Controls without touching surrounding reviewer
    prose or Track Changes.
3.  **Track Changes & Word Diffing
    ([`rword_diff()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_diff.md),
    [`rword_pull_redlines()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_pull_redlines.md))**:
    Generates Word-compatible `<w:ins>` / `<w:del>` comparison documents
    and pulls reviewer redlines and threaded comments back into tidy R
    tibbles or `.qmd`/`.Rmd` source patches.
4.  **Parallel Corpus Analytics & Zero-Copy DuckDB
    ([`rword_scan_corpus()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_scan_corpus.md),
    [`rword_corpus_db()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_corpus_db.md))**:
    Scans hundreds or thousands of `.docx` files concurrently via Rust
    `'rayon'` and loads results zero-copy into DuckDB via
    [`nanoarrow::as_nanoarrow_array_stream()`](https://arrow.apache.org/nanoarrow/latest/r/reference/as_nanoarrow_array_stream.html) +
    [`DBI::dbWriteTableArrow()`](https://dbi.r-dbi.org/reference/dbWriteTableArrow.html).
5.  **Out-of-Core Streaming Mail Merge
    ([`rword_mail_merge()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_mail_merge.md))**:
    Streams `tbl_lazy` and `DBIResult` datasets in bounded `batch_size`
    chunks via
    [`DBI::dbFetch()`](https://dbi.r-dbi.org/reference/dbFetch.html) to
    generate thousands of tailored `.docx`/`.pdf` deliverables with low
    R heap overhead.
6.  **Tamper-Evident GxP Provenance & Preflight
    ([`rword_seal()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_seal.md),
    [`rword_verify_seal()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_verify_seal.md),
    [`rword_sanitize()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_sanitize.md),
    [`rword_preflight()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_preflight.md))**:
    Seals document XML, bound payloads, media assets, and R session
    hashes inside `customXml/rword-provenance.xml`, strips hidden
    PII/comments before external sharing, and flags non-portable
    proprietary fonts with open metric-compatible substitutes.
7.  **Bidirectional Code \<-\> Word Sync
    ([`rword_open()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_open.md),
    [`rword_watch()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_watch.md),
    [`rword_apply_reverse_patch()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_apply_reverse_patch.md))**:
    Connects to the live `'WordCraft'` sidecar via loopback TCP and
    patches
    [`ggplot2::labs()`](https://ggplot2.tidyverse.org/reference/labs.html)
    titles/axis labels and figure sizing back into your R script using
    `'tree-sitter-r'` AST edits while blocking overwrites of
    `computed_locked` statistics.
8.  **100% Self-Contained Visual Preview & `rword Studio` 2.0 GUI
    ([`rword_preview()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_preview.md),
    [`rword_gui()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_gui.md))**:
    Renders crisp standalone HTML5 document previews
    ([`rstudioapi::viewer()`](https://rstudio.github.io/rstudioapi/reference/viewer.html)
    / browser) and an interactive Shiny **rword Studio** GUI (`<w:sdt>`
    live editing, Global Environment `ggplot` picker, Corpus DuckDB
    Explorer, authoring, redlines, GxP sealing, PII stripping, AST sync)
    with zero WordCraft or Microsoft Word required—while unlocking
    optional WordCraft GPU editing and PDF export whenever installed.

## Installation

`# From CRAN (once published):`` `[`install.packages`](https://rdrr.io/r/utils/install.packages.html)`(``"rword"``)`` `` ``# From R-universe:`` `[`install.packages`](https://rdrr.io/r/utils/install.packages.html)`(``"rword"``, repos ``=`` `[`c`](https://rdrr.io/r/base/c.html)`(``"https://lauyeehow1986-hub.r-universe.dev"``, ``"https://cloud.r-project.org"``)``)`` `` ``# Development version from GitHub:`` ``# install.packages("pak")`` ``pak``::`[`pak`](https://pak.r-lib.org/reference/pak.html)`(``"lauyeehow1986-hub/rword"``, subdir ``=`` ``"r-pkg"``)`

## Verified Functionality Showcase

### 1. Lossless Clinical Report Generation (`wordcraft-cli` PDF Output)

[`rword_new()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_new.md),
[`rword_add_bound_stat()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_bound_stat.md),
[`rword_add_bound_table()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_bound_table.md),
and
[`rword_add_plot()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_plot.md)
generate standards-compliant `.docx` deliverables with exact integer EMU
plot sizing and zero Word/LibreOffice dependency:

![Clinical efficacy DOCX rendered via
wordcraft-cli](reference/figures/01-clinical-report-docx.png)

Clinical efficacy DOCX rendered via wordcraft-cli

### 2. Surgical `<w:sdt>` Refresh, Track Changes & GxP SHA-256 Sealing

[`rword_refresh()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_refresh.md)
updates bound statistics in place,
[`rword_diff()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_diff.md) +
[`rword_pull_redlines()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_pull_redlines.md)
capture `<w:ins>`/`<w:del>` edits, and
[`rword_seal()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_seal.md)
/
[`rword_verify_seal()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_verify_seal.md)
verify every semantic OOXML part:

![Surgical SDT refresh, Track Changes redlines, and GxP SHA-256 seal
telemetry](reference/figures/02-redlines-and-surgical-refresh.png)

Surgical SDT refresh, Track Changes redlines, and GxP SHA-256 seal
telemetry

### 3. Performance Benchmarks vs. `officer` & `docxtractr`

Measured with
[`bench::mark()`](https://bench.r-lib.org/reference/mark.html) across a
synthetic ~500-page `.docx` (6,051 paragraphs, 50 tables, 50 `<w:sdt>`
bindings) and a 1,000-file `.docx` corpus:

![Benchmarks comparing rword against officer and
docxtractr](reference/figures/03-benchmarks-vs-officer.png)

Benchmarks comparing rword against officer and docxtractr

### 4. Bidirectional `tree-sitter-r` AST Sync & Live WordCraft Bridge

[`rword_index_script()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_index_script.md)
classifies syncable expressions (`literal_editable`,
`presentation_only`, `computed_locked`) so presentation edits
reverse-patch cleanly while computed p-values and hazard ratios remain
locked against silent hardcoding:

![Bidirectional tree-sitter-r AST sync and updated DOCX
render](reference/figures/04-live-wordcraft-gui.png)

Bidirectional tree-sitter-r AST sync and updated DOCX render

### 5. Pure-R `rword Studio` GUI (`rword_gui()`) vs. Optional WordCraft Sidecar (`rword_open()`)

`rword` runs **100% dependency-free** (no Rust, no WordCraft, no
Microsoft Word) with its built-in Shiny **rword Studio** GUI
([`rword_gui()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_gui.md))
and standalone HTML5 preview
([`rword_preview()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_preview.md)),
while seamlessly unlocking GPU desktop editing and PDF export when
optional `WordCraft` is installed
([`rword_install_gui()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_install_gui.md)):

| Feature | Pure-R `rword Studio` ([`rword_gui()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_gui.md)) | Optional WordCraft Sidecar ([`rword_open()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_open.md)) |
|----|----|----|
| External Binary Needed | **None** (100% self-contained R + embedded Rust engine) | Optional `wordcraft` + `wordcraft-cli` desktop binary |
| Surface | RStudio Viewer pane, modal dialog, or web browser (`rword Studio` 2.0) | Native GPU-accelerated (`wgpu`) desktop window |
| Live `<w:sdt>` Editing | Interactive stat inputs, Chart Image Manager + Global Env `ggplot` picker, `Refresh Bindings` | Direct WYSIWYG canvas + loopback JSON control channel |
| Authoring & Redaction | Append/Edit/Delete paragraphs, headings, bound stats, charts, body-text PII redaction, Corpus DuckDB Explorer | Full WYSIWYG word processor + Track Changes authoring |
| Code Sync & GxP Seal | `tree-sitter-r` AST patch + `Run Script & Refresh Preview`, SHA-256 Seal, Preflight | Automatic two-way [`rword_watch()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_watch.md) + `SyncEpochGuard` |
| PDF Export | HTML5 print-to-PDF via browser | Native typographic PDF via [`rword_export_pdf()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_export_pdf.md) |

**Pure-R `rword Studio` GUI
([`rword_gui()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_gui.md),
zero external binaries):**

![Pure-R rword Studio GUI showing live HTML5 preview, SDT bindings, GxP
seal, and Chart Image
Manager](reference/figures/05-pure-r-studio-gui.png)

Pure-R rword Studio GUI showing live HTML5 preview, SDT bindings, GxP
seal, and Chart Image Manager

**Optional WordCraft GPU Sidecar + `wordcraft-cli` Render
([`rword_open()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_open.md)):**

![Optional WordCraft GPU sidecar and wordcraft-cli PDF
render](reference/figures/04-live-wordcraft-gui.png)

Optional WordCraft GPU sidecar and wordcraft-cli PDF render

## v0.5.0 DuckDB, Zero-Copy `nanoarrow` & Streaming Mail Merge Benchmarks

Reproducible benchmark script:
[`r-pkg/benchmarks/bench-duckdb-v5.R`](https://github.com/lauyeehow1986-hub/rword/blob/main/r-pkg/benchmarks/bench-duckdb-v5.R)
(measured on Windows 11 x64, R 4.5.2).

### Suite A — `rword_corpus_db()` Zero-Copy `nanoarrow` + DuckDB (1,000 `.docx` files, 3 iterations)

| Benchmark | Median (ms) | Ops/sec | Memory Alloc (KB) | Speedup vs `dbWriteTable` |
|----|---:|---:|---:|---:|
| `rword_corpus_db_arrow_mem` | `1411.50` | `0.70` | `2213.5` | `0.91x` |
| `rword_corpus_db_arrow_persist` | `1604.82` | `0.63` | `2287.8` | `0.80x` |
| `baseline_scan_dbWriteTable` | `1288.89` | `0.77` | `2103.3` | `1.00x (baseline)` |

### Suite B — Out-of-Core Streaming `rword_mail_merge()` (10,000 Rows, `batch_size = 500`, 1 iteration)

| Benchmark            | Median (ms) | Rows/sec | R Heap Alloc (MB) |
|----------------------|------------:|---------:|------------------:|
| `streaming_tbl_lazy` |  `88790.59` |  `112.6` |            `3.90` |
| `eager_data_frame`   |  `86228.50` |  `116.0` |            `1.53` |

## Quick Start

[`library`](https://rdrr.io/r/base/library.html)`(`[`rword`](https://lauyeehow1986-hub.github.io/rword/)`)`` `` ``doc`` ``<-`` `[`rword_new`](https://lauyeehow1986-hub.github.io/rword/reference/rword_new.md)`(``)`` ``|>`` `` `[`rword_add_heading`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_heading.md)`(``"Quarterly Clinical Summary"``, level ``=`` ``1L``)`` ``|>`` `` `[`rword_add_bound_stat`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_bound_stat.md)`(``"primary_hr"``, ``"HR = 0.68 (95% CI: 0.55-0.84)"``)`` ``|>`` `` `[`rword_add_bound_table`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_bound_table.md)`(``"cohort_tbl"``, `[`head`](https://rdrr.io/r/utils/head.html)`(``mtcars``[``, ``1``:``4``]``, ``4``)``)`` `` `[`rword_save`](https://lauyeehow1986-hub.github.io/rword/reference/rword_save.md)`(``doc``, ``"report.docx"``)`` `[`rword_refresh`](https://lauyeehow1986-hub.github.io/rword/reference/rword_refresh.md)`(``"report.docx"``, `[`list`](https://rdrr.io/r/base/list.html)`(``primary_hr ``=`` ``"HR = 0.65 (95% CI: 0.52-0.81)"``)``)`` `[`rword_seal`](https://lauyeehow1986-hub.github.io/rword/reference/rword_seal.md)`(``"report.docx"``)`` ``|>`` `[`rword_verify_seal`](https://lauyeehow1986-hub.github.io/rword/reference/rword_verify_seal.md)`(``)`
