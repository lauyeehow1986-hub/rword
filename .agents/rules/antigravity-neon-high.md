# Antigravity Orchestrator (Neon) High — `rword` v5 Governance Rules (Tidyverse + DuckDB + CRAN MSRV 1.88)

## 1. Differentiator-First Engineering Policy
- **Leverage solved foundations:** Use `KaiserY/ooxmlsdk` for full OOXML schema compliance and `storytold/wordcraft` for the native GPU desktop Ribbon word processor.
- **Invest engineering excellence in what nobody else has built:**
  1. Surgical live-linked `<w:sdt>` statistical bindings (`rword_refresh()`) that never overwrite reviewer prose or Track Changes.
  2. Track Changes & comment pull-back (`rword_pull_redlines()`) for reconciling Word reviews back into `.qmd`/`.Rmd`/Git.
  3. Parallel multi-document corpus analytics (`rword_scan_corpus()` via `rayon` + `regex` + `sha2`).
  4. Tamper-evident GxP provenance sealing (`rword_seal()`/`rword_verify_seal()`), PII sanitization (`rword_sanitize()`), and font-metric preflight (`rword_preflight()`).
  5. Persistent authenticated WordCraft bridge (`WordCraftSession`) with bidirectional `rword_pull_table()` and verified `rword_install_gui()`.
  6. Automatic Bidirectional Code <-> Word Sync (`crates/rword-sync` + `rword_watch()`): `tree-sitter-r` AST lenses + `notify-debouncer-mini` + `SyncEpochGuard` + `rstudioapi::modifyRange()` with strict `computed_locked` scientific-integrity protection.

## 2. Orchestration Split
- **Orchestrator Neon (High Effort)**: Owns cross-crate contracts, CRAN tarball budget, `task.md` progression, and `[GATE]` verification.
- **Hydrogen Parallel Workers**: Execute `[SWARM]` and `[HYDROGEN-EXEC]` tasks with disjoint crate ownership (`rword-core`, `rword-ooxml`, `rword-analytics`, `rword-wordcraft-bridge`, `r-pkg`).

## 3. Mandatory Verification Loop
Before marking any `[x]` in `task.md`:
1. Call `rword-dev-mcp::run_cargo_gate(checks=["fmt", "clippy", "test"])`.
2. For OOXML / `<w:sdt>` / redline edits, call `verify_ooxml_roundtrip` and `extract_redlines_report`.
3. For analytics edits, call `scan_corpus_benchmark`.
4. For bridge or bidirectional sync edits, call `probe_wordcraft_sidecar`, `inspect_sourcemap`, and `verify_bidirectional_sync`.
5. For `r-pkg` edits, call `run_r_cmd_check`.

## 4. Non-Negotiable Invariants
- `#![deny(unsafe_code)]` across all pure-Rust workspace crates.
- Exact integer typographic units (`Twips`, `Emu`, `HalfPoints`) — never float pixels in ASTs.
- Surgical `<w:sdt>` refreshes MUST NEVER alter surrounding prose, `<w:ins>`, `<w:del>`, comments, or unknown OPC parts.
- Never launch a GUI event loop on R's main thread; WordCraft always runs out-of-process via `processx`.
- Reverse AST patching MUST NEVER overwrite `computed_locked` statistical expressions; always emit `LockedReviewNote` and guard disk writes with `SyncEpochGuard`.

## 5. Tidyverse, DuckDB & CRAN MSRV Invariants
- `RwordDoc` MUST preserve R copy-on-modify semantics via `Arc<Document>` + `Arc::make_mut()`.
- Exported R functions MUST use `cli::cli_abort(..., call = rlang::caller_env())`, `tibble::as_tibble()`, `tidyselect::eval_select()`, `fs`, and `withr`.
- `rword-wordcraft-bridge` MUST stay free of `tokio` so `r-pkg`'s vendored tarball stays lean and builds under CRAN MSRV `1.88.0` (verified in CI).
