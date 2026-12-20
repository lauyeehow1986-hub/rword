# `rword` v5 Master Engineering Task Plan (Tidyverse + DuckDB + Zero-Copy Arrow + Studio 2.0)

> **Orchestration Model: Google Antigravity Orchestrator (Neon) High + Hydrogen Parallel Workers**
> - `[NEON-PLAN]`: Architectural contract, schema/trait spec, or CRAN/risk review by Neon (High).
> - `[HYDROGEN-EXEC]`: Focused implementation task dispatched to a Hydrogen coding worker.
> - `[SWARM]`: Independent parallel subtasks safe for concurrent Hydrogen fan-out across crates.
> - `[GATE]`: Mandatory automated verification via `rword-dev-mcp` before closing any phase.
>
> **Completed Baseline (`v0.4.0`)**: All v4 Phases 0–6 (default `ooxmlsdk`, `<w:sdt>` surgical refresh, Track Changes diff/pull-back, `rayon` corpus analytics, GxP SHA-256 sealing & body-text PII redaction, font preflight, bidirectional `tree-sitter-r` sync, WordCraft bridge, self-contained `rword Studio` GUI, Chart Image Manager, editable/deletable paragraphs, offline CRAN vendoring, and `0.4.0` CRAN submission) are complete. See `ROADMAP.md` for full v4 -> v5 delta.

---

## Phase 0 — v5 Bootstrap, Skills, Dual-MCP Wiring & Toolchain Audit
- [x] `[NEON-PLAN]` Audit `rword-workspace-v5-complete.zip` delta against shipped `v0.4.0` workspace (`Cargo.toml`, `rword-wordcraft-bridge` confirmed `tokio`-free, `rust-version = "1.88"`, `r-pkg/DESCRIPTION`, `rword-dev-mcp` 11 tools) and author `ROADMAP.md` + updated `ARCHITECTURE.md`.
- [x] `[HYDROGEN-EXEC]` Install v5 skills (`rword-native-word-orchestrator` + 3 reference docs, `rword-tidyverse-duckdb`) into `.agents/skills/` and global `~/.gemini/config/skills/`, and update `.agents/rules/antigravity-neon-high.md`.
- [x] `[HYDROGEN-EXEC]` Register both `rword-dev-mcp` (11 tools) and `wordcraft-live` (`wordcraft-cli 0.19.1`) in Antigravity's global `~/.gemini/config/mcp_config.json` and rebuild release `target/release/rword-dev-mcp.exe`.
- [x] `[GATE]` Smoke-test `rword-dev-mcp` (`parse_task_progress`, `run_cargo_gate(checks=["fmt", "clippy", "test"])`, `probe_wordcraft_sidecar`) and confirm clean baseline before Phase 1.

---

## Phase 1 — Tidyverse Copy-on-Modify (`Arc<Document>`) & API Standardization (`r-pkg`)
- [x] `[NEON-PLAN]` Lock `RwordDoc` `Arc<Document>` + `Option<Arc<OpcPackage>>` copy-on-write FFI contract and S3 generic dispatch signatures (`rword_add_table`, `rword_add_bound_table`) preserving 100% compatibility with existing `v0.4.0` adapters (`gt`, `flextable`, `knitr_kable`) and `rword Studio`.
- [x] `[SWARM]` Refactor `RwordDoc` in `r-pkg/src/rust/src/lib.rs` to use `Arc<Document>` + `Option<Arc<OpcPackage>>` with `Arc::make_mut()` across all builder methods (`add_heading`, `add_paragraph`, `add_table_matrix`, `add_table_spec_json`, `add_bound_stat`, `add_bound_table_matrix`, `add_bound_table_spec_json`, `add_bound_image`), preserving all `v0.4.0` HTML/snapshot/PII/paragraph/binding FFI exports.
- [x] `[SWARM]` Update `r-pkg/DESCRIPTION` to add lightweight tidyverse `Imports` (`cli`, `fs`, `glue`, `rlang`, `tibble`, `tidyselect`, `vctrs`, `withr`) and DuckDB/Arrow `Suggests` (`DBI`, `dbplyr`, `dplyr`, `duckdb`, `duckplyr`, `nanoarrow`, `pillar`) while preserving maintainer metadata, URLs, and CRAN spelling compliance.
- [x] `[SWARM]` Migrate exported R functions (`rword.R`, `bindings.R`, `analytics.R`, `diff.R`, `plots.R`, `sidecar.R`, `sync.R`, `tables-s3.R`) to `cli::cli_abort(..., call = rlang::caller_env())`, `rlang::arg_match()`, `rlang::check_installed()`, `tidyselect::eval_select()`, `fs`, `withr`, and `tibble::as_tibble()` outputs, returning new handles from copy-on-modify builders.
- [x] `[HYDROGEN-EXEC]` Update `rword_gui()` authoring callbacks (`add_heading_btn`, `add_para_btn`, `add_stat_btn`, `add_plot_btn`) to capture immutable `RwordDoc` return values (`doc <- rword_add_*(doc, ...)`) and add copy-on-modify branching + `tidyselect` `testthat` tests.
- [x] `[GATE]` Run `roxygen2::roxygenise("r-pkg")`, `run_cargo_gate(checks=["fmt", "clippy", "test"])`, `testthat::test_local("r-pkg")`, and `spelling::spell_check_package("r-pkg")`.

---

## Phase 2 — DuckDB, `duckplyr`, `dbplyr` & Zero-Copy `nanoarrow` Layer (`r-pkg`, `rword-analytics`)
- [x] `[NEON-PLAN]` Finalize `.materialize_for_word()` SQL pushdown contract (`dplyr::select` + `head(max_rows + 1L)` + truncation warning), `rword_corpus_db()` Arrow/persistent lifecycle, and streaming `rword_mail_merge()` API merging v4 (`format = c("docx", "pdf")`, `prefix`) and v5 (`tbl_lazy`, `duckplyr_df`, `cols`, `batch_size`).
- [x] `[SWARM]` Implement `r-pkg/R/duckdb.R` with `.materialize_for_word()` and S3 methods `rword_add_table.tbl_lazy`, `rword_add_table.duckplyr_df`, `rword_add_bound_table.tbl_lazy`, and `rword_add_bound_table.duckplyr_df`.
- [x] `[SWARM]` Implement `rword_corpus_db()` transferring parallel `rayon` corpus scans zero-copy into DuckDB via `nanoarrow::as_nanoarrow_array_stream()` + `DBI::dbWriteTableArrow()` (used empirically because `duckdb 1.4.3`'s `duckdb_register_arrow()` requires `arrow::Scanner$create()` and fails on `nanoarrow_array_stream`), with `DBI::dbWriteTable()` / `duckdb::duckdb_register()` fallbacks.
- [x] `[SWARM]` Upgrade `rword_mail_merge()` for out-of-core streaming over `tbl_lazy` (`DBI::dbSendQuery()` + `DBI::dbFetch(res, n = batch_size)` + `withr::defer(DBI::dbClearResult(res))`), `DBIResult`, `duckplyr_df`, and `tidyselect` column selection.
- [x] `[SWARM]` Evaluate optional native Rust `arrow::ffi` / `nanoarrow` columnar buffer export in `crates/rword-analytics` — deliberately omitted to keep `vendor.tar.xz` within CRAN's 10 MB tarball budget (~4–8 MB saved; zero-copy Arrow C Stream transfer handled on the R side via `nanoarrow` + `DBI::dbWriteTableArrow()`).
- [x] `[HYDROGEN-EXEC]` Write `r-pkg/tests/testthat/test-duckdb-tidyverse.R` covering `tbl_lazy` pushdown + `max_rows` truncation warning, `duckplyr_df`, `rword_corpus_db()` (in-memory Arrow + persistent `.duckdb`), and streaming `rword_mail_merge()` (with CRAN-safe `skip_if_not_installed()`).
- [x] `[GATE]` Run `scan_corpus_benchmark`, `testthat::test_local("r-pkg")`, and `run_r_cmd_check(as_cran=false)`.

---

## Phase 3 — `rword Studio` 2.0 & Ecosystem Interop Polish (`r-pkg`)
- [x] `[SWARM]` Add a **Global Environment `ggplot` Picker** inside `rword Studio`'s **Chart Image Manager** so users can swap charts directly from live R session `ggplot` objects in one click without leaving the GUI.
- [x] `[SWARM]` Add an optional **Corpus DuckDB Explorer** panel in `rword Studio` (enabled automatically when `duckdb` is installed) for ad-hoc SQL/dplyr inspection of multi-document corpora.
- [x] `[SWARM]` Verify all 6 RStudio/Positron Addins (`inst/rstudio/addins.dcf`), `rword_document()` Quarto/R Markdown output format, and `rword_watch()` live bidirectional sync under `Arc<Document>` copy-on-modify semantics.
- [x] `[HYDROGEN-EXEC]` Add a new vignette `vignettes/tidyverse-duckdb-workflows.Rmd` showcasing copy-on-modify branching, `duckplyr` table pushdown, `rword_corpus_db()`, and streaming mail merge.
- [x] `[GATE]` Run `testthat::test_local("r-pkg")`, `diff_docx_layout` (`skipped_missing_oracle`: `soffice`/`pdftoppm` not installed; `verify_ooxml_roundtrip` and `scan_corpus_benchmark` passed), and `verify_bidirectional_sync` (`all_ok: true`).

---

## Phase 4 — CRAN `0.5.0` MSRV `1.88.0` Hardening, Benchmarks & Multi-OS Release
- [x] `[SWARM]` Add dedicated Rust MSRV `1.88.0` verification lane (`rust-msrv`) to `.github/workflows/ci.yml` running `cargo test --workspace` and offline `r-pkg` `R CMD check --as-cran`.
- [x] `[SWARM]` Confirm `cargo test --workspace` + `r-pkg` build cleanly on local `rustc 1.88.0` (`rustc 1.88.0 (6b00bc388 2025-06-23)`, `72/72` tests PASS) alongside `stable` (`1.100.1`).
- [x] `[SWARM]` Add reproducible benchmark script `r-pkg/benchmarks/bench-duckdb-v5.R` (`rword_corpus_db()` zero-copy `nanoarrow` + DuckDB & 10,000-row streaming `rword_mail_merge()`, excluded via `r-pkg/.Rbuildignore`) and update `README.md` / `r-pkg/README.md` with structured `[PENDING]` benchmark tables.
- [x] `[SWARM]` Execute `Rscript r-pkg/benchmarks/bench-duckdb-v5.R` outside the sandbox and populate verified numbers in `README.md` and `r-pkg/README.md`.
- [x] `[HYDROGEN-EXEC]` Bump version to `0.5.0` across workspace `Cargo.toml`, `r-pkg/src/rust/Cargo.toml`, `r-pkg/DESCRIPTION`, `r-pkg/inst/AUTHORS` (internal crates only), and `r-pkg/inst/quarto/_extensions/rword/_extension.yml`.
- [x] `[HYDROGEN-EXEC]` Regenerate `r-pkg/src/rust/vendor.tar.xz` (`8,462,012` bytes, patched `serde 1.0.230` & `serde_json 1.0.157`) via `bash scripts/vendor-for-cran.sh`, verify offline install (`CARGO_NET_OFFLINE=true`), and pass full online `cargo deny check` (`advisories ok, bans ok, licenses ok, sources ok` on both root and `r-pkg/src/rust`).
- [x] `[HYDROGEN-EXEC]` Update `r-pkg/NEWS.md`, `r-pkg/cran-comments.md`, `r-pkg/inst/WORDLIST`, and `r-pkg/_pkgdown.yml` (`rword_corpus_db` and `tidyverse-duckdb-workflows`).
- [x] `[HYDROGEN-EXEC]` Run `pkgdown::check_pkgdown("r-pkg")` (`✔ No problems found.`) and `pkgdown::build_site("r-pkg", preview = FALSE, new_process = FALSE, install = FALSE)` (exit `0`; run `pkgdown::deploy_to_branch("r-pkg")` outside the IDE TLS proxy to update `gh-pages`).
- [x] `[GATE]` Pass isolated `R CMD check --as-cran --no-manual` (`0 errors | 0 warnings | 2 expected NOTEs`), build prebuilt Windows `rword_0.5.0.zip` (`10,438,105` bytes), and generate `SHA256SUMS.txt` (`git push`, GitHub Release `v0.5.0` upload, and CRAN upload remain for user PowerShell outside the IDE TLS proxy).
