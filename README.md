# `rword` — Bidirectional Rust Word Processor & Surgical OOXML Engine for R <a href="https://lauyeehow1986-hub.github.io/rword/"><img src="r-pkg/man/figures/logo.png" align="right" height="139" alt="rword logo" /></a>

[![R-CMD-check](https://github.com/lauyeehow1986-hub/rword/actions/workflows/ci.yml/badge.svg)](https://github.com/lauyeehow1986-hub/rword/actions/workflows/ci.yml)
[![Documentation](https://img.shields.io/badge/docs-GitHub%20Pages-blue.svg)](https://lauyeehow1986-hub.github.io/rword/)
[![Release](https://img.shields.io/github/v/release/lauyeehow1986-hub/rword)](https://github.com/lauyeehow1986-hub/rword/releases)

`rword` unites **`KaiserY/ooxmlsdk`** (headless ECMA-376 `.docx` engine) and **`storytold/wordcraft`** (native GPU desktop word processor sidecar) with **seven first-of-their-kind R capabilities** (see the live documentation site at <https://lauyeehow1986-hub.github.io/rword/>):

1. **Automatic Bidirectional Code <-> Word Sync (`crates/rword-sync`, `rword_watch()`, `rword_apply_reverse_patch()`)**:
   - **Forward Loop (Code -> Viewer)**: `notify-debouncer-mini` + `tree-sitter-r` AST diffing + R `later` event loop re-evaluates only dirty bindings when you edit your `.R` script and refreshes the native WordCraft viewer automatically.
   - **Reverse Loop (Viewer -> Code)**: Resizing a `ggplot2` figure or editing a literal heading inside the native WordCraft viewer patches your open R script automatically via `tree-sitter-r` AST edits + `rstudioapi::modifyRange()` (RStudio & Positron), protected by a `SyncEpochGuard` (monotonic `sync_epoch` + SHA-256 echo-guard).
   - **Scientific Integrity Guardrail**: Computed statistical expressions (`rword_add_bound_stat`) are tagged `computed_locked` — GUI edits never silently hardcode numbers into your R script and are routed to review notes / Track Changes instead.
2. **Surgical Live-Linked `<w:sdt>` Statistical Objects (`rword_refresh()`, `rword_refresh_table()`)**: Updates only tagged statistical Content Controls while preserving 100% of surrounding reviewer prose, Track Changes, and comments.
3. **Track Changes & Comment Pull-Back (`rword_pull_redlines()`)**: Extracts `<w:ins>`, `<w:del>`/`<w:delText>`, and `word/comments.xml` into a tidy R `data.frame`.
4. **Parallel Multi-Document Corpus Analytics (`rword_scan_corpus()`)**: Scans hundreds/thousands of `.docx` files in parallel via Rust `rayon` + `regex` + `sha2`.
5. **Tamper-Evident GxP Provenance Seal & PII Sanitization (`rword_seal()`, `rword_verify_seal()`, `rword_sanitize()`)**: Cryptographic SHA-256 audit manifests (`customXml/rword-provenance.xml`) + safe draft/PII stripping.
6. **Cross-Platform Font & Review Preflight (`rword_preflight()`)**: Detects proprietary Windows fonts and recommends exact metric-compatible open substitutes (Calibri->Carlito, Cambria->Caladea, Times New Roman->Liberation Serif).
7. **Persistent Authenticated WordCraft Bridge (`rword_open()`, `rword_cmd()`, `rword_pull_table()`, `rword_install_gui()`)**: Pooled loopback TCP control session with Rust `sha2`-verified binary management.
8. **100% Self-Contained R GUI & HTML Preview (`rword_preview()`, `rword_gui()`)**: Visual `.docx`, `<w:sdt>`, plot, Track Changes, GxP seal, and AST sync studio in RStudio Viewer or web browsers without external binaries—seamlessly unlocking optional high-fidelity WordCraft GPU/PDF controls when installed.

## Quick Start (Google Antigravity IDE — Orchestrator Neon High)

1. Unzip `rword-workspace-v4.zip` and open `rword/` in **Google Antigravity IDE**.
2. Run `./scripts/bootstrap.sh` (macOS/Linux) or `.\scripts\bootstrap.ps1` (Windows PowerShell) to run all Rust unit tests across all 6 crates (including `rword-sync`'s `tree-sitter-r` bidirectional lens + echo-guard tests) and build `target/release/rword-dev-mcp`.
3. Install `wordcraft` + `wordcraft-cli` via `./scripts/install-wordcraft.sh` (or `.ps1`), or place prebuilt release binaries on `PATH`.
4. Reload MCP servers in Antigravity (mounting both `rword-dev-mcp` [11 tools] and `wordcraft-live`), select **Orchestrator (Neon) High**, and prompt:
   > "Read `task.md` and `.agents/rules/antigravity-neon-high.md`. Run `parse_task_progress`, `run_cargo_gate`, and `probe_wordcraft_sidecar` via `rword-dev-mcp` to complete Phase 0, then dispatch Phase 1 `[SWARM]` tasks to parallel Hydrogen workers."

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
| Surface | RStudio Viewer pane, modal dialog, or web browser | Native GPU-accelerated (`wgpu`) desktop window |
| Live `<w:sdt>` Editing | Interactive stat inputs, Chart Image Manager (upload/replace/remove), `Refresh Bindings` | Direct WYSIWYG canvas + loopback JSON control channel |
| Authoring & Redaction | Append/Edit/Delete paragraphs, headings, bound stats, charts, body-text PII redaction | Full WYSIWYG word processor + Track Changes authoring |
| Code Sync & GxP Seal | `tree-sitter-r` AST patch + `Run Script & Refresh Preview`, SHA-256 Seal, Preflight | Automatic two-way `rword_watch()` + `SyncEpochGuard` |
| PDF Export | HTML5 print-to-PDF via browser | Native typographic PDF via `rword_export_pdf()` |

**Pure-R `rword Studio` GUI (`rword_gui()`, zero external binaries):**

![Pure-R rword Studio GUI showing live HTML5 preview, SDT bindings, GxP seal, and Chart Image Manager](r-pkg/man/figures/05-pure-r-studio-gui.png)

**Optional WordCraft GPU Sidecar + `wordcraft-cli` Render (`rword_open()`):**

![Optional WordCraft GPU sidecar and wordcraft-cli PDF render](r-pkg/man/figures/04-live-wordcraft-gui.png)
