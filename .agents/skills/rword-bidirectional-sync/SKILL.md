---
name: rword-bidirectional-sync
description: Implement, debug, and test automatic two-way synchronization between R/Quarto scripts and the live native WordCraft viewer using tree-sitter-r AST lenses, notify-debouncer-mini, SyncEpochGuard echo suppression, customXml/rword-sourcemap.xml, R later event loops, and rstudioapi::modifyRange / LSP workspace/applyEdit. Use whenever working on crates/rword-sync, r-pkg/R/sync.R, rword_watch, or live Code <-> DOCX round-tripping.
---

# rword Bidirectional Live Code <-> Word Sync Skill

## When to Use
- Modifying `crates/rword-sync` (`sourcemap.rs`, `lens.rs`, `echo_guard.rs`, `watcher.rs`).
- Updating `r-pkg/R/sync.R` (`rword_watch()`, `rword_apply_reverse_patch()`, `rword_add_plot()`).
- Testing or extending lens rules for `ggplot2`, `flextable`, `gt`, headings, or paragraphs.

## Workflow
1. Always inspect script bindings first via `rword-dev-mcp::inspect_sourcemap` and validate dry-run invariants via `rword-dev-mcp::verify_bidirectional_sync`.
2. Enforce strict lens classification:
   - `presentation_only` (`width_in`, `height_in`, `labs()`, table style/alignment) -> safe AST auto-patch.
   - `literal_editable` (literal heading/paragraph string & bold/italic flags) -> safe AST auto-patch.
   - `computed_locked` (`rword_add_bound_stat`, model outputs) -> NEVER hardcode into R code; emit `PatchOutcome::LockedReviewNote`.
3. Sort all `TextEdit` operations descending by byte offset and prefer `rstudioapi::modifyRange()` (supported in both RStudio and Positron) so IDE Ctrl+Z undo history stays intact.
4. Always record reverse-sync writes in `SyncEpochGuard` (`sync_epoch` + SHA-256) so the Forward Loop watcher never bounces into an infinite re-render ping-pong loop.

## Gotchas
- Never execute blocking `notify` loops on R's main thread; schedule periodic polling via `later::later()` so R stays responsive at the top-level prompt.
- Always pass `expected_expr_hash` when available so concurrent edits in R and WordCraft surface `PatchOutcome::Conflict` instead of silently clobbering user work.
