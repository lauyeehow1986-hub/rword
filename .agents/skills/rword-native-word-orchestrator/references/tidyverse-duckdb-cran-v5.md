# Tidyverse, DuckDB & CRAN MSRV 1.88 Architecture (v5)

## 1. Copy-on-Modify Immutability (`Arc<Document>` + `Arc::make_mut`)

Tidyverse design principles require value semantics (copy-on-modify) for data/document objects so branching (`arm_a <- base |> ...; arm_b <- base |> ...`) never mutates `base` in place.

- Store `doc: Arc<Document>` and `base_pkg: Option<Arc<OpcPackage>>` inside `RwordDoc` in `r-pkg/src/rust/src/lib.rs`.
- Every builder method (`add_heading`, `add_paragraph`, `add_table_matrix`, `add_bound_stat`, `add_bound_table_matrix`) takes `&self`, clones the `Arc` wrapper, and mutates via `Arc::make_mut(&mut next.doc)`.
- Linear pipes keep `Arc::strong_count == 1` (zero extra clones); branched drafts copy cleanly on write.
- Keep `rword_session` (live `processx` WordCraft process) and `rword_watcher` (`later` loop) explicitly documented as reference-semantic handles.

## 2. Tidyverse API & Dependency Hygiene

- **Imports (lightweight core):** `cli`, `fs`, `glue`, `jsonlite`, `processx`, `rlang`, `tibble`, `tidyselect`, `tools`, `vctrs`, `withr`.
- **Suggests (heavy optional backends):** `DBI`, `dbplyr`, `dplyr`, `duckdb`, `duckplyr`, `ggplot2`, `later`, `nanoarrow`, `pillar`, `ragg`, `rstudioapi`, `svglite`, `testthat (>= 3.0.0)`.
- Use `cli::cli_abort(..., call = rlang::caller_env())`, `rlang::check_installed()`, and `tidyselect::eval_select(rlang::enquo(cols), data)` across all exported R functions.
- Return `tibble::as_tibble()` from `rword_stats()`, `rword_scan_corpus()`, `rword_pull_redlines()`, `rword_pull_table()`, `rword_mail_merge()`, and `rword_index_script()$entries`.

## 3. DuckDB, `duckplyr` & Zero-Copy `nanoarrow` Integration

- **Lazy Table S3 Methods (`r-pkg/R/duckdb.R`):** Implement `rword_add_table.tbl_lazy`, `rword_add_table.duckplyr_df`, `rword_add_bound_table.tbl_lazy`, and `rword_add_bound_table.duckplyr_df`. Push `dplyr::select(!!cols_quo)` and `utils::head(n = max_rows + 1L)` into SQL/DuckDB before `dplyr::collect()`, warning if truncated.
- **Zero-Copy Corpus Analytics (`rword_corpus_db()`):** Register parallel Rust `rayon` corpus scans into DuckDB via `nanoarrow::as_nanoarrow_array_stream()` + `duckdb::duckdb_register_arrow()` (or persist via `DBI::dbWriteTable()` when `dbdir != ":memory:"`). Never re-register an unconsumed `dbGetQueryArrow()` stream back onto the same connection.
- **Out-of-Core Streaming Mail Merge (`rword_mail_merge()`):** For `tbl_lazy`, stream batches with `DBI::dbSendQuery()` + `DBI::dbFetch(res, n = batch_size)` and always clean up via `withr::defer(DBI::dbClearResult(res))`.

## 4. CRAN MSRV 1.88 & Lean Tarball Rules

- CRAN's active MSRV floor across all check flavors is `1.91.1` (`r-oldrel-macos-arm64`), with Windows at `1.92.0` and Debian at `1.95.0`. Keep `r-pkg` pinned to `rust-version = "1.88"` and test a dedicated `1.88.0` CI lane.
- Never compile `WordCraft` (`rust-version = "1.95"`) inside `r-pkg`; keep it out-of-process via `rword_install_gui()` into `tools::R_user_dir("rword", "cache")` with Rust `sha2` verification.
- Keep `rword-wordcraft-bridge` strictly synchronous (no `tokio` dependency) so `r-pkg/src/rust/vendor.tar.xz` stays lean for CRAN's 5-10 MB guideline.
- Check both `PATH` and `~/.cargo/bin` in `configure`/`configure.win`, print exact `rustc --version` and `cargo --version` in the install log, enforce `eol=lf` via `.gitattributes`, and cap builds at `CARGO_BUILD_JOBS=2`.
