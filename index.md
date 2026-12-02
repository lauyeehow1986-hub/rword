# rword

`rword` provides a pure-Rust, Microsoft Office-independent lossless
`'OOXML'` (`.docx`) engine backed by `'ooxmlsdk'` and a persistent live
JSON control-channel bridge to the native GPU-rendered `'WordCraft'`
desktop word processor.

## Key Capabilities

1.  **Surgical Live-Linked `<w:sdt>` Bindings
    ([`rword_refresh()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_refresh.md),
    [`rword_refresh_table()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_refresh_table.md),
    [`rword_refresh_plot()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_refresh_plot.md))**:
    Updates statistical values, tables (`gt`, `flextable`,
    [`knitr::kable`](https://rdrr.io/pkg/knitr/man/kable.html),
    `tibble`, `data.frame`), and high-DPI plots (`ragg`, `svglite`)
    inside tagged Word Content Controls without touching surrounding
    reviewer prose or Track Changes.
2.  **Track Changes & Word Diffing
    ([`rword_diff()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_diff.md),
    [`rword_pull_redlines()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_pull_redlines.md))**:
    Generates Word-compatible `<w:ins>` / `<w:del>` comparison documents
    and pulls reviewer redlines and threaded comments back into tidy R
    data frames or `.qmd`/`.Rmd` source patches.
3.  **Parallel Corpus Analytics
    ([`rword_scan_corpus()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_scan_corpus.md))**:
    Scans hundreds or thousands of `.docx` files concurrently via Rust
    `'rayon'`, returning columnar R `data.frame` / `tibble` summaries of
    redlines, tables, bindings, regex matches, and `'SHA-256'` file
    hashes.
4.  **Tamper-Evident GxP Provenance & Preflight
    ([`rword_seal()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_seal.md),
    [`rword_verify_seal()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_verify_seal.md),
    [`rword_sanitize()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_sanitize.md),
    [`rword_preflight()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_preflight.md))**:
    Seals document XML, bound payloads, media assets, and R session
    hashes inside `customXml/rword-provenance.xml`, strips hidden
    PII/comments before external sharing, and flags non-portable
    proprietary fonts with open metric-compatible substitutes.
5.  **Bidirectional Code \<-\> Word Sync
    ([`rword_open()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_open.md),
    [`rword_watch()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_watch.md),
    [`rword_apply_reverse_patch()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_apply_reverse_patch.md))**:
    Connects to the live `'WordCraft'` sidecar via loopback TCP and
    patches
    [`ggplot2::labs()`](https://ggplot2.tidyverse.org/reference/labs.html)
    titles/axis labels and figure sizing back into your R script using
    `'tree-sitter-r'` AST edits while blocking overwrites of
    `computed_locked` statistics.
6.  **100% Self-Contained Visual Preview & Studio GUI
    ([`rword_preview()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_preview.md),
    [`rword_gui()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_gui.md))**:
    Renders crisp standalone HTML5 document previews
    ([`rstudioapi::viewer()`](https://rstudio.github.io/rstudioapi/reference/viewer.html)
    / browser) and an interactive Shiny **rword Studio** GUI (`<w:sdt>`
    live editing, authoring, redlines, GxP sealing, PII stripping, AST
    sync) with zero WordCraft or Microsoft Word required—while unlocking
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
| Surface | RStudio Viewer pane, modal dialog, or web browser | Native GPU-accelerated (`wgpu`) desktop window |
| Live `<w:sdt>` Editing | Interactive stat inputs, Chart Image Manager (upload/replace/remove), `Refresh Bindings` | Direct WYSIWYG canvas + loopback JSON control channel |
| Authoring & Redaction | Append/Edit/Delete paragraphs, headings, bound stats, charts, body-text PII redaction | Full WYSIWYG word processor + Track Changes authoring |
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

## Quick Start

[`library`](https://rdrr.io/r/base/library.html)`(`[`rword`](https://lauyeehow1986-hub.github.io/rword/)`)`` `` ``doc`` ``<-`` `[`rword_new`](https://lauyeehow1986-hub.github.io/rword/reference/rword_new.md)`(``)`` ``|>`` `` `[`rword_add_heading`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_heading.md)`(``"Quarterly Clinical Summary"``, level ``=`` ``1L``)`` ``|>`` `` `[`rword_add_bound_stat`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_bound_stat.md)`(``"primary_hr"``, ``"HR = 0.68 (95% CI: 0.55-0.84)"``)`` ``|>`` `` `[`rword_add_bound_table`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_bound_table.md)`(``"cohort_tbl"``, `[`head`](https://rdrr.io/r/utils/head.html)`(``mtcars``[``, ``1``:``4``]``, ``4``)``)`` `` `[`rword_save`](https://lauyeehow1986-hub.github.io/rword/reference/rword_save.md)`(``doc``, ``"report.docx"``)`` `[`rword_refresh`](https://lauyeehow1986-hub.github.io/rword/reference/rword_refresh.md)`(``"report.docx"``, `[`list`](https://rdrr.io/r/base/list.html)`(``primary_hr ``=`` ``"HR = 0.65 (95% CI: 0.52-0.81)"``)``)`` `[`rword_seal`](https://lauyeehow1986-hub.github.io/rword/reference/rword_seal.md)`(``"report.docx"``)`` ``|>`` `[`rword_verify_seal`](https://lauyeehow1986-hub.github.io/rword/reference/rword_verify_seal.md)`(``)`
