# Index all syncable `rword_*` bindings in an R script using `tree-sitter-r`

Index all syncable `rword_*` bindings in an R script using
`tree-sitter-r`

## Usage

``` r
rword_index_script(script_path)
```

## Arguments

- script_path:

  Path to an `.R` script.

## Value

Parsed SourceMap list containing `file_sha256` and an `entries`
`tibble`.
