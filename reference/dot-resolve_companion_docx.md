# Resolve a `.docx` path directly or from a companion `.R`/`.Rmd`/`.qmd` file

Resolve a `.docx` path directly or from a companion `.R`/`.Rmd`/`.qmd`
file

## Usage

``` r
.resolve_companion_docx(path = NULL)
```

## Arguments

- path:

  Optional file path; defaults to
  [`.addin_active_path()`](https://lauyeehow1986-hub.github.io/rword/reference/dot-addin_active_path.md).

## Value

Resolved `.docx` path, or `""` when no matching `.docx` exists.
