# Apply a lens-checked reverse AST edit from the WordCraft viewer back to an R script

Uses Rust `tree-sitter-r` to compute minimal `TextEdit` ranges
preserving comments, pipes, and formatting. When running inside RStudio
or Positron with `rstudioapi` available and `use_ide_buffer = TRUE`,
patches the live open editor buffer via
[`rstudioapi::modifyRange()`](https://rstudio.github.io/rstudioapi/reference/rstudio-documents.html)
so Ctrl+Z undo works natively. Refuses to overwrite `computed_locked`
bindings (returning a review note).

## Usage

``` r
rword_apply_reverse_patch(
  script_path,
  mutation,
  expected_expr_hash = "",
  dry_run = FALSE,
  use_ide_buffer = TRUE
)
```

## Arguments

- script_path:

  Path to the target `.R` script.

- mutation:

  Named list describing the viewer mutation (e.g.,
  `list(kind = "resize_plot", binding_id = "fig_km", width_in = 5.5, height_in = 3.75)`).

- expected_expr_hash:

  Optional AST hash guard against concurrent edits.

- dry_run:

  If `TRUE`, computes edits without modifying IDE buffer or disk.

- use_ide_buffer:

  If `TRUE` and
  [`rstudioapi::isAvailable()`](https://rstudio.github.io/rstudioapi/reference/isAvailable.html),
  apply via
  [`rstudioapi::modifyRange()`](https://rstudio.github.io/rstudioapi/reference/rstudio-documents.html).

## Value

Parsed `PatchOutcome` list
(`status = "applied" | "locked_review_note" | "conflict"`).
