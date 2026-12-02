# rword <a href="https://lauyeehow1986-hub.github.io/rword/"><img src="man/figures/logo.png" align="right" height="139" alt="rword logo" /></a>

<!-- badges: start -->
[![R-CMD-check](https://github.com/lauyeehow1986-hub/rword/actions/workflows/ci.yml/badge.svg)](https://github.com/lauyeehow1986-hub/rword/actions/workflows/ci.yml)
[![pkgdown site](https://img.shields.io/badge/docs-pkgdown-blue.svg)](https://lauyeehow1986-hub.github.io/rword/)
[![Release](https://img.shields.io/github/v/release/lauyeehow1986-hub/rword)](https://github.com/lauyeehow1986-hub/rword/releases)
<!-- badges: end -->

`rword` provides a pure-Rust, Microsoft Office-independent lossless `'OOXML'` (`.docx`) engine backed by `'ooxmlsdk'` and a persistent live JSON control-channel bridge to the native GPU-rendered `'WordCraft'` desktop word processor.

## Key Capabilities

1. **Surgical Live-Linked `<w:sdt>` Bindings (`rword_refresh()`, `rword_refresh_table()`, `rword_refresh_plot()`)**: Updates statistical values, tables (`gt`, `flextable`, `knitr::kable`, `tibble`, `data.frame`), and high-DPI plots (`ragg`, `svglite`) inside tagged Word Content Controls without touching surrounding reviewer prose or Track Changes.
2. **Track Changes & Word Diffing (`rword_diff()`, `rword_pull_redlines()`)**: Generates Word-compatible `<w:ins>` / `<w:del>` comparison documents and pulls reviewer redlines and threaded comments back into tidy R data frames or `.qmd`/`.Rmd` source patches.
3. **Parallel Corpus Analytics (`rword_scan_corpus()`)**: Scans hundreds or thousands of `.docx` files concurrently via Rust `'rayon'`, returning columnar R `data.frame` / `tibble` summaries of redlines, tables, bindings, regex matches, and `'SHA-256'` file hashes.
4. **Tamper-Evident GxP Provenance & Preflight (`rword_seal()`, `rword_verify_seal()`, `rword_sanitize()`, `rword_preflight()`)**: Seals document XML, bound payloads, media assets, and R session hashes inside `customXml/rword-provenance.xml`, strips hidden PII/comments before external sharing, and flags non-portable proprietary fonts with open metric-compatible substitutes.
5. **Bidirectional Code <-> Word Sync (`rword_open()`, `rword_watch()`, `rword_apply_reverse_patch()`)**: Connects to the live `'WordCraft'` sidecar via loopback TCP and patches `ggplot2::labs()` titles/axis labels and figure sizing back into your R script using `'tree-sitter-r'` AST edits while blocking overwrites of `computed_locked` statistics.
6. **100% Self-Contained Visual Preview & Studio GUI (`rword_preview()`, `rword_gui()`)**: Renders crisp standalone HTML5 document previews (`rstudioapi::viewer()` / browser) and an interactive Shiny **rword Studio** GUI (`<w:sdt>` live editing, authoring, redlines, GxP sealing, PII stripping, AST sync) with zero WordCraft or Microsoft Word required—while unlocking optional WordCraft GPU editing and PDF export whenever installed.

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
| Surface | RStudio Viewer pane, modal dialog, or web browser | Native GPU-accelerated (`wgpu`) desktop window |
| Live `<w:sdt>` Editing | Interactive stat inputs, Chart Image Manager (upload/replace/remove), `Refresh Bindings` | Direct WYSIWYG canvas + loopback JSON control channel |
| Authoring & Redaction | Append/Edit/Delete paragraphs, headings, bound stats, charts, body-text PII redaction | Full WYSIWYG word processor + Track Changes authoring |
| Code Sync & GxP Seal | `tree-sitter-r` AST patch + `Run Script & Refresh Preview`, SHA-256 Seal, Preflight | Automatic two-way `rword_watch()` + `SyncEpochGuard` |
| PDF Export | HTML5 print-to-PDF via browser | Native typographic PDF via `rword_export_pdf()` |

**Pure-R `rword Studio` GUI (`rword_gui()`, zero external binaries):**

![Pure-R rword Studio GUI showing live HTML5 preview, SDT bindings, GxP seal, and Chart Image Manager](man/figures/05-pure-r-studio-gui.png)

**Optional WordCraft GPU Sidecar + `wordcraft-cli` Render (`rword_open()`):**

![Optional WordCraft GPU sidecar and wordcraft-cli PDF render](man/figures/04-live-wordcraft-gui.png)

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
