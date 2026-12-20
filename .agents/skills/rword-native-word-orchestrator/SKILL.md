---
name: rword-native-word-orchestrator
description: Architect, build, extend, and audit the rword v5 Rust-powered native Word processor R package (ooxmlsdk headless engine, WordCraft GPU desktop sidecar, tidyverse copy-on-modify Arc<Document> semantics, DuckDB/duckplyr/nanoarrow zero-copy analytics and streaming mail merge, live bidirectional tree-sitter-r R-script-to-DOCX sync, surgical w:sdt bindings, Track Changes pull-back, rayon corpus analytics, and CRAN MSRV 1.88 offline packaging) using Google Antigravity Orchestrator (Neon) High and dual MCP servers. Use whenever working on rword, Rust-R word processing, OOXML round-tripping, WordCraft control bridges, tidyverse/DuckDB R package architecture, live R code-to-document sync, or CRAN Rust vendoring.
---

# rword-native-word-orchestrator

Build and orchestrate the `rword` v5 monorepo as a Microsoft Office-independent, tidyverse-compliant, DuckDB-native desktop word processor R package combining `KaiserY/ooxmlsdk`, `storytold/wordcraft`, `extendr`/`savvy`, and bidirectional `tree-sitter-r` synchronization under Google Antigravity Orchestrator (Neon) High.

## When to Use

- Bootstrapping, extending, or auditing the `rword` Cargo workspace or `r-pkg/` R package.
- Implementing headless OOXML `.docx` reading, writing, `<w:sdt>` surgical bindings, Track Changes extraction, provenance sealing, or font preflight checks.
- Enforcing tidyverse design principles (`Arc<Document>` copy-on-modify, `cli`, `rlang`, `tidyselect`, `tibble`, `fs`, `withr`) and DuckDB/`duckplyr`/`nanoarrow` integrations (`rword_corpus_db`, `rword_mail_merge`, `tbl_lazy` S3 methods).
- Wiring `storytold/wordcraft` (`--control <PORT>` with `engine.commands`, `engine.execute`, `document.inspect`) or `wordcraft-cli` into R via `processx` and lean synchronous `rword-wordcraft-bridge`.
- Building automatic bidirectional sync between R scripts (`.R`, `.qmd`, `.Rmd`) and the live native WordCraft viewer using `tree-sitter-r` AST lenses and source maps.
- Running `[GATE]` verifications via `rword-dev-mcp` (11 tools) or preparing CRAN MSRV `1.88.0` offline `vendor.tar.xz` releases.

## Core Architecture Rules

1. **Leverage solved Rust foundations instead of rebuilding from scratch.**
   - Use `KaiserY/ooxmlsdk` (`MIT OR Apache-2.0`, MSRV `1.88`) inside `crates/rword-ooxml` for ECMA-376 / ISO 29500 `.docx` schema compliance, lazy part loading, and untouched-part preservation.
   - Use `storytold/wordcraft` (`MIT OR Apache-2.0`, MSRV `1.95`) strictly out-of-process as the native GPU desktop word processor sidecar driven over its loopback NDJSON control protocol (`engine.commands`, `engine.execute`, `document.inspect`).

2. **Never run a native GUI event loop on R's shared library thread.**
   - macOS AppKit and `winit` require thread 0, which belongs to R, RStudio, or Positron.
   - Always launch `wordcraft --control <PORT>` out-of-process via `processx::process$new` (forwarding optional `WGPU_BACKEND` via `env = c("current", WGPU_BACKEND = ...)`).

3. **Enforce tidyverse copy-on-modify semantics and DuckDB memory safety.**
   - Load `references/tidyverse-duckdb-cran-v5.md` before editing R APIs or `r-pkg/src/rust/src/lib.rs`.
   - Back `RwordDoc` with `Arc<Document>` + `Arc::make_mut()` so branched drafts copy on write while linear `|>` chains stay zero-copy.
   - Use `cli::cli_abort(..., call = rlang::caller_env())`, `rlang::check_installed()`, `tidyselect::eval_select()`, `tibble`, `fs`, and `withr::defer()`.
   - Push `dplyr::select()` and `max_rows` limits into DuckDB/`duckplyr` before collecting; stream out-of-core mail merge via `DBI::dbFetch()`; register parallel Rust corpus scans zero-copy via `nanoarrow` + `duckdb::duckdb_register_arrow()`.

4. **Preserve scientific integrity in bidirectional Code <-> Document sync.**
   - Load `references/bidirectional-sync-architecture.md` before modifying `crates/rword-sync` or `r-pkg/R/sync.R`.
   - Auto-patch `presentation_only` and `literal_editable` parameters back to R via `tree-sitter-r` + `rstudioapi::modifyRange()` guarded by `SyncEpochGuard`.
   - Never silently hardcode `computed_locked` statistical expressions (`rword_add_bound_stat`); emit `PatchOutcome::LockedReviewNote`.

5. **Enforce exact integer typographic units, memory safety, and CRAN MSRV 1.88.**
   - Keep `#![deny(unsafe_code)]` across pure-Rust workspace crates and exact integer units (`Twips`, `Emu`, `HalfPoints`, `EighthPoints`).
   - Keep `tokio` out of `rword-wordcraft-bridge` so `r-pkg` stays lean and compiles under CRAN's `1.91.1` MSRV floor (tested with `1.88.0` in CI).

## Orchestration Workflow (Antigravity Neon High + Hydrogen Swarm)

1. **Read project state and supplementary specs.**
   - Read `task.md`, `ARCHITECTURE.md`, `references/mcp-and-phase-gates.md`, and `references/tidyverse-duckdb-cran-v5.md`.
   - Call `rword-dev-mcp::parse_task_progress` to identify the active phase and remaining `[SWARM]` / `[HYDROGEN-EXEC]` tasks.

2. **Plan with Neon (High) before dispatching Hydrogen workers.**
   - Lock cross-crate trait contracts, S3/DuckDB interfaces, and IPC schemas before editing code.
   - Assign parallel `[SWARM]` subtasks to disjoint crates (`rword-core`, `rword-ooxml`, `rword-analytics`, `rword-wordcraft-bridge`, `rword-sync`, `r-pkg`) to prevent conflicts.

3. **Execute with strict verification gates.**
   - Run `rword-dev-mcp::run_cargo_gate(checks=["fmt", "clippy", "test", "deny"])` after Rust edits.
   - Run `verify_ooxml_roundtrip` and `extract_redlines_report` after OOXML or `<w:sdt>` edits.
   - Run `scan_corpus_benchmark` after `rword-analytics` edits.
   - Run `inspect_sourcemap` and `verify_bidirectional_sync` after `rword-sync` edits.
   - Run `probe_wordcraft_sidecar` after control-bridge edits.
   - Run `run_r_cmd_check` after `r-pkg/` edits before checking off any `[GATE]` in `task.md`.

4. **Keep CRAN offline packaging green continuously.**
   - Keep `r-pkg/src/rust/Cargo.toml` isolated with `[workspace]`, `CARGO_BUILD_JOBS=2`, and `--offline` support for `vendor.tar.xz`.
   - Check `~/.cargo/bin` and log exact `rustc` and `cargo` versions in `configure` / `configure.win`, with `eol=lf` enforced in `.gitattributes`.
   - Install external `wordcraft` binaries on demand into `tools::R_user_dir("rword", "cache")` verified with Rust `sha2`.

## Gotchas

- Never compile `WordCraft` (MSRV `1.95`) inside `r-pkg`; CRAN's `r-oldrel-macos-arm64` (`1.91.1`) and Windows (`1.92.0`) builders will reject it.
- Always verify `rword_refresh()` splices only `<w:sdtContent>` and leaves surrounding prose, `<w:ins>`, `<w:del>`, comments, and unknown OPC parts untouched.
- Never re-register an unconsumed DuckDB `dbGetQueryArrow()` stream back onto the same connection.
- Never panic across the R FFI boundary; map every Rust error to `extendr_api::Error::Other(...)`.
- Never mark a visual or live-sidecar gate passed when `wordcraft` or `soffice` is not installed; report it explicitly as skipped.
