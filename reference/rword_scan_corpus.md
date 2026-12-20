# Scan a batch of `.docx` files in parallel using Rust `rayon` + `regex`

Scan a batch of `.docx` files in parallel using Rust `rayon` + `regex`

## Usage

``` r
rword_scan_corpus(paths, pattern = "", details = FALSE, as_tibble = TRUE)
```

## Arguments

- paths:

  Character vector of `.docx` file paths.

- pattern:

  Optional regular expression pattern to count across documents.

- details:

  Logical; if `TRUE`, returns the full relational and columnar
  `CorpusScanBundle` list (`rows`, `summary_table`, `tables`,
  `redlines`, `bindings`, `regex_matches`). Defaults to `FALSE`.

- as_tibble:

  Logical; if `TRUE` (default), converts returned `data.frame`s to
  `tbl_df` tibbles.

## Value

A `tibble` (or `data.frame` when `as_tibble = FALSE`) of per-document
counts and SHA-256 digests when `details = FALSE`, or a named
`CorpusScanBundle` list when `details = TRUE`.
