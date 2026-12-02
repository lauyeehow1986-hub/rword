# Scan a batch of `.docx` files in parallel using Rust `rayon` + `regex`

Scan a batch of `.docx` files in parallel using Rust `rayon` + `regex`

## Usage

``` r
rword_scan_corpus(paths, pattern = "", details = FALSE, as_tibble = FALSE)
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

  Logical; if `TRUE` and the `tibble` package is installed, converts
  returned `data.frame`s to `tbl_df` tibbles.

## Value

A `data.frame` (or tibble) of per-document counts and SHA-256 digests
when `details = FALSE`, or a named `CorpusScanBundle` list when
`details = TRUE`.
