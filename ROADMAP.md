# `rword` v5 (`0.5.0`) Roadmap — Tidyverse, DuckDB & Zero-Copy Arrow Edition

> **Baseline Shipped (`v0.4.0`, CRAN Submitted)**
> `rword 0.4.0` already delivers the complete lossless Rust OOXML engine (`KaiserY/ooxmlsdk`), surgical `<w:sdt>` live bindings (`rword_refresh()`, `rword_refresh_table()`, `rword_refresh_plot()` with direct `ggplot`/closure support), Track Changes diffing & redline pull-back (`rword_diff()`, `rword_pull_redlines()`), parallel `rayon` corpus scanning (`rword_scan_corpus()`), GxP SHA-256 sealing & body-text PII redaction (`rword_seal()`, `rword_sanitize()`), font-metric preflight (`rword_preflight()`), bidirectional `tree-sitter-r` AST sync (`rword_watch()`, `rword_apply_reverse_patch()`), optional native `WordCraft` GPU sidecar bridge (`rword_open()`, `rword_install_gui()`), and the 100% self-contained **rword Studio** GUI (`rword_preview()`, `rword_gui()` with Chart Image Manager, editable/deletable paragraphs, and `Run Script & Refresh Preview`).

---

## Why `v0.5.0` (v5)?

`v0.5.0` elevates `rword` from a standalone Rust-backed `.docx` engine into a **first-class Tidyverse and DuckDB-native reporting platform** without breaking CRAN's strict MSRV (`1.88.0`) or tarball size discipline:

| Pillar | `v0.4.0` (Current) | `v0.5.0` (Target) |
|---|---|---|
| **Document Mutability** | Mutable `RwordDoc` `ExternalPtr` (mutates in place) | Copy-on-modify `Arc<Document>` + `Arc::make_mut()` (zero-copy linear pipes, safe branching) |
| **R API Ergonomics** | Base `stop()` / `data.frame` returns | `cli::cli_abort(..., call = rlang::caller_env())`, `rlang::arg_match()`, `rlang::check_installed()`, `tidyselect::eval_select()`, `tibble` outputs, `fs`, `withr` |
| **Table Sources** | `data.frame`, `tibble`, `gt`, `flextable`, `knitr::kable` | + `tbl_lazy` (DuckDB/`dbplyr`) & `duckplyr_df` with SQL `select()` + `LIMIT` pushdown (`max_rows`) |
| **Corpus Analytics** | In-memory `data.frame` / `tibble` via JSON FFI | + `rword_corpus_db()` zero-copy `nanoarrow` -> `duckdb::duckdb_register_arrow()` + persistent `.duckdb` audit store |
| **Mail Merge** | In-memory `data.frame` row loop | + Out-of-core streaming `rword_mail_merge()` over `tbl_lazy` (`DBI::dbFetch(n = batch_size)` + `withr::defer()`) + `tidyselect` columns |
| **CRAN MSRV & Hygiene** | Tested on current stable Rust | Dedicated Rust `1.88.0` CI lane, `rword-wordcraft-bridge` verified `tokio`-free, offline `vendor.tar.xz` < 10 MB |
| **rword Studio GUI** | Shiny Studio v1 (live bindings, PII redaction, Chart Manager, AST Run Script) | Studio v2 (copy-on-modify safe authoring, optional DuckDB corpus browser, Global Environment `ggplot` picker) |

---

## Execution Phases (Orchestrated via Neon High + Dual MCP)

### Phase 0 — v5 Bootstrap, Skills, Dual-MCP Wiring & Toolchain Audit
- Install `rword-native-word-orchestrator` (with v5 reference specs) and `rword-tidyverse-duckdb` skills plus v5 governance rules.
- Build release `rword-dev-mcp` (11 tools) and register both `rword-dev-mcp` and `wordcraft-live` (`wordcraft-cli mcp`) in Antigravity's global `mcp_config.json`.
- Audit `Cargo.toml`, `r-pkg/src/rust/Cargo.toml`, and `rword-wordcraft-bridge` (`tokio`-free, MSRV `1.88`).

### Phase 1 — Tidyverse Copy-on-Modify (`Arc<Document>`) & API Standardization
- Refactor `RwordDoc` in `r-pkg/src/rust/src/lib.rs` to hold `doc: Arc<Document>` and `base_pkg: Option<Arc<OpcPackage>>`, cloning via `Arc::make_mut()` on every builder method (`add_heading`, `add_paragraph`, `add_table_matrix`, `add_table_spec_json`, `add_bound_stat`, `add_bound_table_matrix`, `add_bound_table_spec_json`, `add_bound_image`).
- Preserve all `v0.4.0` features intact (Studio HTML/snapshot FFI, body-text PII redaction, paragraph update/delete, binding removal, direct-plot `rword_refresh_plot()`).
- Add lightweight tidyverse infrastructure (`cli`, `fs`, `glue`, `rlang`, `tibble`, `tidyselect`, `vctrs`, `withr`) to `DESCRIPTION` `Imports` (keeping `DBI`, `dbplyr`, `dplyr`, `duckdb`, `duckplyr`, `nanoarrow` in `Suggests`).
- Migrate exported R functions to `cli::cli_abort()`, `rlang::arg_match()`, `rlang::check_installed()`, `tidyselect::eval_select()`, and `tibble::as_tibble()` return types (with backwards-compatible S3 methods).
- Add copy-on-modify branching & tidyselect tests in `testthat`.

### Phase 2 — DuckDB, `duckplyr`, `dbplyr` & Zero-Copy `nanoarrow` Layer
- Implement `r-pkg/R/duckdb.R`:
  - `.materialize_for_word()` with SQL/DuckDB pushdown of `dplyr::select(!!cols_quo)` and `utils::head(n = max_rows + 1L)` plus `cli::cli_warn()` on truncation.
  - S3 methods: `rword_add_table.tbl_lazy`, `rword_add_table.duckplyr_df`, `rword_add_bound_table.tbl_lazy`, `rword_add_bound_table.duckplyr_df`.
  - `rword_corpus_db()` registering parallel `rayon` scans into DuckDB via `nanoarrow::as_nanoarrow_array_stream()` + `duckdb::duckdb_register_arrow()` (or persisting via `DBI::dbWriteTable()` when `dbdir != ":memory:"`).
- Upgrade `rword_mail_merge()` to accept `tbl_lazy`, `duckplyr_df`, and `tidyselect` `cols`, streaming chunks via `DBI::dbSendQuery()` + `DBI::dbFetch(res, n = batch_size)` with `withr::defer(DBI::dbClearResult(res))` while preserving existing `format = c("docx", "pdf")` and `prefix` options.
- Add comprehensive `test-duckdb-tidyverse.R` test suite (guarded cleanly with `skip_if_not_installed()` for CRAN).

### Phase 3 — `rword Studio` 2.0 & Ecosystem Polish
- Update `r-pkg/R/gui.R` authoring flows (`add_heading_btn`, `add_para_btn`, `add_stat_btn`, `add_plot_btn`) for copy-on-modify `RwordDoc` return values (`doc <- rword_add_*(doc, ...)`).
- Add Global Environment `ggplot` object picker inside **Chart Image Manager** so users can swap charts directly from live R session `ggplot` objects in one click.
- Add optional **Corpus DuckDB Explorer** panel when `duckdb` is installed.
- Verify all 6 RStudio/Positron Addins and Quarto/R Markdown `rword_document()` workflows under copy-on-modify semantics.

### Phase 4 — CRAN `0.5.0` MSRV `1.88.0` Hardening, Benchmarks & Release
- Add a dedicated Rust `1.88.0` MSRV job to `.github/workflows/ci.yml`.
- Benchmark `rword_corpus_db()` (zero-copy `nanoarrow` + DuckDB) and streaming `rword_mail_merge()` (10,000+ rows out-of-core).
- Re-vendor offline crates via `scripts/vendor-for-cran.sh`, verify `r-pkg/src/rust/vendor.tar.xz` stays lean, and audit `cargo deny check`.
- Bump version to `0.5.0` across workspace & `r-pkg/DESCRIPTION`, update `NEWS.md`, `cran-comments.md`, and `pkgdown` docs.
- Pass 3-OS `R CMD check --as-cran` (`0 errors | 0 warnings | 0 unexpected notes`) and publish GitHub Release `v0.5.0` (with prebuilt Windows binary) + CRAN submission.

---

## Non-Negotiable Architecture & CRAN Guardrails
1. **No `unsafe` code** across pure-Rust workspace crates (`#![deny(unsafe_code)]`).
2. **Exact integer typographic units** (`Twips`, `Emu`, `HalfPoints`, `EighthPoints`).
3. **Never run a GUI event loop on R's main thread** (`wordcraft` runs strictly out-of-process via `processx`).
4. **Keep `rword-wordcraft-bridge` strictly synchronous (zero `tokio`)** so `r-pkg` stays lean and compiles under Rust `1.88.0`.
5. **Never re-register an unconsumed DuckDB `dbGetQueryArrow()` stream** back onto the same connection.
6. **Preserve `computed_locked` scientific integrity** in all bidirectional AST patches.
