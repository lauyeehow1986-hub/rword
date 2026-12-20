# Bidirectional Live Code <-> Word Document Sync Architecture

## 1. Two-Loop Reactive Synchronization Model

To synchronize R code (`.R`, `.qmd`, `.Rmd`) automatically with an open native `wordcraft` viewer window without corrupting code or causing infinite update loops, `rword` uses a **source-mapped bidirectional lens architecture** (`crates/rword-sync` + `r-pkg/R/sync.R`):

1. **Forward Loop (R Code -> Native Viewer)**
   - A debounced Rust file watcher (`notify-debouncer-mini` v0.7.0) or non-blocking R `later::later()` top-level event loop detects edits in the active R script.
   - An incremental AST diff via `tree-sitter-r` (v1.3.0) identifies which tagged expressions (`rword_add_plot`, `rword_add_table`, `rword_add_heading`, `rword_add_paragraph`, `rword_add_bound_stat`) changed (`diff_dirty_bindings`).
   - Only dirty bindings re-evaluate in R (optionally delegating heavy pipelines to `targets` caching).
   - Updated outputs push over the persistent `WordCraftSession` loopback NDJSON socket (`wordcraft --control <PORT>`) using `engine.execute` targeting exact `<w:sdt>` binding IDs while preserving cursor and scroll position.

2. **Reverse Loop (Native Viewer -> R Script AST Patch)**
   - Every R-emitted block/object embeds a `SourceMapEntry` inside `customXml/rword-sourcemap.xml` and `<w:sdtPr><w:tag w:val="rword:binding:<ID>"/></w:sdtPr>`:
     - `binding_id`: stable key (e.g., `fig_survival_km`)
     - `file`: path to R/Quarto script
     - `ast_anchor`: `tree-sitter-r` call signature + byte span + 1-based `(line, col)` + `expr_sha256`
     - `mutability`: `literal_editable` | `presentation_only` | `structural` | `computed_locked`
   - When the user edits in the native WordCraft viewer, mutations flow over `poll_mutations` (`binding_id`, `mutation_kind`, `new_value`, `sync_epoch`).
   - Rust `rword-sync::apply_viewer_mutation()` computes minimal descending-offset `TextEdit` slices via `tree-sitter-r` (preserving comments, indentation, and formatting) and applies them live to open RStudio or Positron editor buffers via `rstudioapi::modifyRange()` (or LSP `workspace/applyEdit`), falling back to atomic disk write.

## 2. Lens Classification (Scientific Integrity Guardrail)

| Document Edit in Viewer | Lens Class | Action Sent Back to R Script |
|---|---|---|
| Resize or crop a `ggplot2` figure | `presentation_only` | Patches `width_in = ...`, `height_in = ...` in `rword_add_plot()` |
| Edit plot title, subtitle, caption, or axis labels | `presentation_only` | Patches `alias` / `labs(title = "...", caption = "...")` literal string args |
| Edit literal heading or paragraph text / bold / italic | `literal_editable` | Patches string literal and `bold`/`italic`/`level` arguments in `rword_add_heading()` / `rword_add_paragraph()` |
| Reorder or delete a document block | `structural` | Reorders or removes the matching `|>` pipe step in the R script |
| Change table style, alignment, or `na_string` | `presentation_only` | Patches `style` or `na_string` args in `rword_add_table()` / `rword_add_bound_table()` |
| Edit a computed statistic or model table cell (e.g. `p = 0.002`) | `computed_locked` | **Refuses silent hardcoding**; emits `PatchOutcome::LockedReviewNote` and surfaces a review comment |

## 3. Echo-Guard & Conflict Prevention

- `SyncEpochGuard` maintains a monotonic `sync_epoch` counter and SHA-256 content digest per watched file.
- When Reverse Sync writes an AST patch to `analysis.R`, it records `(path, file_sha256, sync_epoch)` so the Forward Loop watcher consumes and ignores its own bounce-back once without missing subsequent user edits.
- If the user modifies the same expression concurrently in R and WordCraft, the `expected_expr_hash` mismatch returns `PatchOutcome::Conflict` cleanly.
