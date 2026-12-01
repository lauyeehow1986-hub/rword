# `rword` v4 Master Engineering Task Plan (Bidirectional Code <-> Word Sync Edition)

> **Orchestration Model: Google Antigravity Orchestrator (Neon) High + Hydrogen Parallel Workers**
> - `[NEON-PLAN]`: Architectural contract, schema/trait spec, or CRAN/risk review by Neon (High).
> - `[HYDROGEN-EXEC]`: Focused implementation task dispatched to a Hydrogen coding worker.
> - `[SWARM]`: Independent parallel subtasks safe for concurrent Hydrogen fan-out across crates.
> - `[GATE]`: Mandatory automated verification via `rword-dev-mcp` before closing any phase.

---

## Phase 0 — Workspace Bootstrap, Dual-MCP Wiring & Toolchain Audit
- [x] `[NEON-PLAN]` Audit `Cargo.toml`, `deny.toml`, `rust-toolchain.toml`, and `.agents/mcp_config.json` against local Rust (>= 1.88 core, >= 1.95 for WordCraft source builds) and R (>= 4.4).
- [x] `[HYDROGEN-EXEC]` Compile `cargo build --release -p rword-dev-mcp` and confirm Antigravity connects to all 11 tools (`parse_task_progress`, `inspect_docx_xml`, `verify_ooxml_roundtrip`, `probe_wordcraft_sidecar`, `extract_redlines_report`, `scan_corpus_benchmark`, `inspect_sourcemap`, `verify_bidirectional_sync`, `run_cargo_gate`, `run_r_cmd_check`, `diff_docx_layout`).
- [x] `[HYDROGEN-EXEC]` Install or build `wordcraft` + `wordcraft-cli` via `scripts/install-wordcraft.sh` (or `.ps1`) and verify `probe_wordcraft_sidecar`.
- [x] `[HYDROGEN-EXEC]` Verify `cargo test --workspace` passes all baseline + v3 surgical/redline/seal/analytics/bridge tests and `devtools::test("r-pkg")` passes.
- [x] `[GATE]` Invoke `run_cargo_gate(checks=["fmt", "clippy", "test"])` and `probe_wordcraft_sidecar()`.

---

## Phase 1 — Default `ooxmlsdk` Backend, Live `w:sdt` Bindings & Redline/Provenance Core (`rword-core`, `rword-ooxml`)
- [x] `[NEON-PLAN]` Promote `KaiserY/ooxmlsdk` (`parts`, `docx`, `office2007`, `mce`, `validators`) from optional feature to the default lossless OOXML backend while auditing compressed `vendor.tar.xz` size against CRAN's 5 MB guideline.
- [x] `[SWARM]` Expand `rword-ooxml::surgical` `<w:sdt>` refresh engine to support inline text controls, full multi-row bound tables (`rword_add_bound_table`), and bound DrawingML figures (`word/media/*`) with zero disturbance to surrounding prose, comments, or Track Changes.
- [x] `[SWARM]` Expand `rword-ooxml::surgical` redline & comment extractor (`<w:ins>`, `<w:del>`, `<w:rPrChange>`, `<w:pPrChange>`, `word/comments.xml`, comment threads/resolved status) and add `.qmd`/`.Rmd` patch generator (`rword_pull_redlines(format = "patch")` Rust core; R wrapper in Phase 3).
- [x] `[SWARM]` Harden `rword_seal()` / `rword_verify_seal()` (SHA-256 across all semantic parts + R `renv.lock`/`sessionInfo()` digest) and `rword_sanitize()` (strip `w:del`, comments, `docProps/core.xml` PII, hidden text; optional ECMA-376 AES-256 password encryption deferred to Phase 5 hardening).
- [x] `[SWARM]` Expand `rword_preflight()` font-metric auditor (Calibri->Carlito, Cambria->Caladea, Times New Roman->Liberation Serif, Arial->Liberation Sans, Consolas->Inconsolata), broken bookmark/REF detector, and accessibility alt-text checker.
- [x] `[HYDROGEN-EXEC]` Build 25-file golden `.docx` round-trip & surgical-refresh fixture suite covering corporate Word, LibreOffice, Pandoc, and `officer` files.
- [x] `[GATE]` Invoke `verify_ooxml_roundtrip` + `extract_redlines_report` + `run_cargo_gate(checks=["fmt", "clippy", "test"])`.

---

## Phase 2 — Parallel Corpus Analytics, Persistent Bridge & Bidirectional AST Sync (`rword-analytics`, `rword-wordcraft-bridge`, `rword-sync`)
- [x] `[NEON-PLAN]` Finalize columnar Arrow/tibble schema for `rword_scan_corpus()` and persistent NDJSON session protocol (heartbeat, `control_key` auth, push events) for `rword-wordcraft-bridge`.
- [x] `[SWARM]` Extend `crates/rword-analytics` (`rayon` + `regex` + `sha2`) to extract tables, redline summaries, comment threads, bound `<w:sdt>` values, and regex context windows across 1,000+ `.docx` files in parallel.
- [x] `[SWARM]` Upgrade `WordCraftSession` in `crates/rword-wordcraft-bridge` with exponential reconnect backoff, `wordcraft-control-key` auth, atomic `batch` transactions, and bidirectional `pull_selection()` / `pull_table()` parsing back into structured rows.
- [x] `[SWARM]` Wrap `wordcraft-cli` headless batch execution for Office-free PDF/A & PDF/UA export, field/TOC recalculation, and multi-format conversion (`.odt`, `.rtf`, `.html`, `.md`, `.tex`, legacy `.doc` -> `.docx`).
- [x] `[HYDROGEN-EXEC]` Upgrade `rword-dev-mcp::diff_docx_layout` to render PDFs via `wordcraft-cli` and `soffice --headless --convert-to pdf` and compute real perceptual DSSIM/SSIM scores (implemented via `MIT OR Apache-2.0` pure-Rust windowed SSIM/DSSIM + `png` instead of `AGPL-3.0` `dssim-core`).
- [x] `[SWARM]` Expand `crates/rword-sync` `tree-sitter-r` reverse lenses to patch `ggplot2::labs(title, subtitle, caption, x, y)` inside piped plot expressions and reorder/delete `|>` steps (`LensMutability::Structural`) with conflict hash checking.
- [x] `[SWARM]` Wire `ScriptWatcher` (`notify-debouncer-mini`) background thread directly into `r-pkg` via `later` non-blocking polling + `targets` optional upstream caching so heavy models never re-run on cosmetic plot resizes.
- [x] `[GATE]` Run `scan_corpus_benchmark` + `verify_bidirectional_sync` + `probe_wordcraft_sidecar(live_ping=true)` + `run_cargo_gate(checks=["clippy", "test"])` (`probe_wordcraft_sidecar` ran live and explicitly reported `wordcraft` / `wordcraft-cli` not found on `PATH`).

---

## Phase 3 — Idiomatic R API, Graphics Device & Verified Sidecar Installer (`r-pkg`)
- [x] `[NEON-PLAN]` Evaluate `extendr-api` vs `savvy` FFI overhead for large `data.frame` and parallel corpus transfers; lock final S3 classes (`rword_doc`, `rword_session`, `rword_preflight`).
- [x] `[SWARM]` Expose full v3 R API cleanly via `extendr`: `rword_add_bound_stat()`, `rword_add_bound_table()`, `rword_refresh()`, `rword_pull_redlines()`, `rword_scan_corpus()`, `rword_seal()`, `rword_verify_seal()`, `rword_sanitize()`, `rword_preflight()`, `rword_mail_merge()`.
- [x] `[SWARM]` Implement `rword_install_gui()` downloading platform-matched WordCraft releases (macOS arm64/x64, Windows x64, Linux x64) into `tools::R_user_dir("rword", "cache")` with mandatory SHA-256 verification and offline mirror override.
- [x] `[SWARM]` Implement `rword_add_plot()` and `rword_send_plot()` with high-DPI `ragg` PNG and vector `svglite`/`resvg` embedding in exact `Emu` dimensions, plus prototype native vector `rword_device()` graphics device.
- [x] `[HYDROGEN-EXEC]` Implement live bidirectional `rword_pull_table(session)` and end-to-end `rword_watch()` integration tests verifying RStudio/Positron `rstudioapi::modifyRange()` buffer patching and zero echo-loop ping-pong.
- [x] `[GATE]` Run `devtools::document("r-pkg")`, `devtools::test("r-pkg")`, and `run_r_cmd_check(as_cran=false)`.

---

## Phase 4 — Deep R Ecosystem Interop (`ggplot2`, `flextable`, `gt`, Quarto, RStudio/Positron)
- [x] `[SWARM]` Add S3 table adapters for `rword_add_table()` and `rword_add_bound_table()` supporting `data.frame`, `tibble`, `gt_tbl`, `flextable`, and `knitr_kable` (preserving multi-row headers, alignment, borders, and numeric formats).
- [x] `[SWARM]` Add `rword_document()` R Markdown / Quarto output hook that tags generated tables/stats with `<w:sdt>` bindings automatically and supports round-trip reviewer redline pull-back (`rword_pull_redlines(docx, qmd)`).
- [x] `[SWARM]` Register RStudio & Positron Addins (`inst/rstudio/addins.dcf`): "Open Active .docx in rword", "Refresh Bound R Stats in .docx", "Pull Reviewer Redlines to Console", "Push Last ggplot2 Figure to rword".
- [x] `[HYDROGEN-EXEC]` Add `rword_diff(old_docx, new_docx, output_docx)` producing Word-compatible tracked-change comparison files directly from R.
- [x] `[GATE]` End-to-end Quarto + surgical refresh + redline pull-back integration vignette + `diff_docx_layout` gate.

---

## Phase 5 — Performance Benchmarks, Fuzzing & Security Hardening
- [x] `[SWARM]` Benchmark `rword_scan_corpus()` and `rword_read_docx()` via `bench::mark()` against `officer` + `docxtractr` across 500-page and 1,000-file corpora (target >= 15x–50x speedup).
- [x] `[SWARM]` Fuzz `rword-ooxml` (ZIP/XML/`<w:sdt>`/redline parsers) and `rword-wordcraft-bridge` JSON framing with `cargo-fuzz` + `proptest`; enforce `#![deny(unsafe_code)]`.
- [x] `[HYDROGEN-EXEC]` Run `cargo deny check` across all workspace & R-package crates and verify `ATTRIBUTION.md` / `NOTICE` / `inst/AUTHORS` accuracy.
- [x] `[GATE]` Zero Clippy warnings, zero `cargo deny` failures, zero ASan/Valgrind leaks across R FFI boundary.

---

## Phase 6 — CRAN Offline Vendoring, R-Universe & Multi-OS Release
- [x] `[HYDROGEN-EXEC]` Run `./scripts/vendor-for-cran.sh` to build `r-pkg/src/rust/vendor.tar.xz` + `r-pkg/inst/AUTHORS` and test fully offline installation (`CARGO_NET_OFFLINE=true`).
- [x] `[HYDROGEN-EXEC]` Draft `cran-comments.md` documenting vendored tarball size, `SystemRequirements: Cargo (Rust's package manager), rustc (>= 1.88.0), xz`, and multi-OS test environments.
- [x] `[HYDROGEN-EXEC]` Pass 3-OS GitHub Actions matrix (Ubuntu, macOS arm64, Windows Rtools x64 GNU) with `R CMD check --as-cran` returning **0 errors, 0 warnings, 0 notes**.
- [x] `[HYDROGEN-EXEC]` Publish R-universe binary registry (`packages.json`) for zero-compilation installation by R users.
- [x] `[GATE]` Final `run_r_cmd_check(as_cran=true)` returns **0 errors, 0 warnings, 0 notes**.
