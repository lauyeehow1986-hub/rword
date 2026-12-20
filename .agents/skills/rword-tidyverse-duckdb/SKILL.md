---
name: rword-tidyverse-duckdb
description: Enforce tidyverse design principles (copy-on-modify Arc<Document> semantics, cli/rlang error handling, tidyselect column selection, tibble outputs, fs/withr hygiene) and DuckDB/duckplyr/dbplyr/nanoarrow zero-copy analytics and out-of-core mail merge across r-pkg/. Use whenever refactoring R APIs, adding S3 table methods, or integrating DuckDB/Arrow streams.
---

# rword Tidyverse Compliance & DuckDB Integration Skill

## When to Use
- Modifying `r-pkg/src/rust/src/lib.rs` (`RwordDoc` `Arc::make_mut` copy-on-write handles).
- Updating R user-facing functions (`r-pkg/R/rword.R`, `bindings.R`, `analytics.R`, `duckdb.R`, `sidecar.R`, `sync.R`).
- Adding DuckDB, `duckplyr`, `dbplyr`, or `nanoarrow` zero-copy Arrow C Stream integrations.

## Workflow
1. **Copy-on-Modify Immutability**: Keep `RwordDoc` backed by `Arc<Document>` + `Arc::make_mut()` so branching (`draft_b <- base |> ...`) never mutates `base` in place. Explicitly document `rword_session` and `rword_watcher` as reference-semantic process/event handles.
2. **Tidyverse Error & Selection Standards**: Use `cli::cli_abort(..., call = rlang::caller_env())`, `rlang::arg_match()`, `rlang::check_installed()`, and `tidyselect::eval_select(rlang::enquo(cols), data)`. Never use bare `stop()` or `stopifnot()` in exported functions.
3. **DuckDB & `duckplyr` Memory Guards**: Push `dplyr::select()` and `utils::head(n = max_rows + 1L)` into SQL/DuckDB *before* `dplyr::collect()`, and warn loudly if truncated. Stream mail-merge queries with `DBI::dbFetch(res, n = batch_size)` + `withr::defer(DBI::dbClearResult(res))`.
4. **Zero-Copy Arrow Registration**: Use `nanoarrow::as_nanoarrow_array_stream()` + `duckdb::duckdb_register_arrow()` in `rword_corpus_db()` when `nanoarrow` is installed; never re-register an unconsumed `dbGetQueryArrow()` stream on the same connection.
5. **CRAN Dependency Discipline**: Keep lightweight tidyverse infra (`rlang`, `cli`, `vctrs`, `tibble`, `tidyselect`, `glue`, `fs`, `withr`) in `Imports`; keep heavy engines (`duckdb`, `duckplyr`, `dbplyr`, `DBI`, `nanoarrow`, `dplyr`, `ggplot2`) in `Suggests`.

## Gotchas
- Never add `tokio` back into `rword-wordcraft-bridge` (which enters `r-pkg`); keep `r-pkg` synchronous and lean for CRAN's 5-10 MB tarball budget and MSRV 1.88 compatibility.
