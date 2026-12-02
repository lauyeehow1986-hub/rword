# Surgically refresh bound `<w:sdt>` R statistics in the target `.docx`

RStudio and Positron Addin binding (`Refresh Bound R Stats in .docx`),
also usable programmatically with explicit `path` and `bindings`.

## Usage

``` r
rword_addin_refresh_stats(
  path = NULL,
  bindings = getOption("rword.addin_bindings", list())
)
```

## Arguments

- path:

  Optional path to a `.docx` (or companion `.R`/`.Rmd`/`.qmd`) file.
  Defaults to the active RStudio/Positron editor document.

- bindings:

  Named list mapping `binding_id` strings to updated formatted values
  (defaults to `getOption("rword.addin_bindings", list())`).

## Value

Invisibly returns the integer count of matched `<w:sdt>` Content
Controls refreshed (`0L` if prerequisites are absent).
