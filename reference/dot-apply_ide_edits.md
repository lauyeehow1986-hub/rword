# Apply pre-sorted AST text edits to an active RStudio/Positron editor buffer

Apply pre-sorted AST text edits to an active RStudio/Positron editor
buffer

## Usage

``` r
.apply_ide_edits(norm_path, outcome)
```

## Arguments

- norm_path:

  Normalized path to the target `.R` script.

- outcome:

  Parsed `PatchOutcome` list returned by Rust `rword_sync`.

## Value

Invisibly returns `TRUE` if edits were applied to the active IDE buffer,
or `FALSE` if written to disk fallback.
