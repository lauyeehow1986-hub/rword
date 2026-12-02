# Pull the currently highlighted table from WordCraft directly into an R `data.frame`

Pull the currently highlighted table from WordCraft directly into an R
`data.frame`

## Usage

``` r
rword_pull_table(session, as_tibble = FALSE, na_string = "")
```

## Arguments

- session:

  An `rword_session` created by
  [`rword_open()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_open.md).

- as_tibble:

  Logical; if `TRUE`, return a `tibble` instead of a base `data.frame`.

- na_string:

  String value in table cells to convert to `NA_character_` (default
  `""` disables conversion).

## Value

A `data.frame` (or `tibble` when `as_tibble = TRUE`).
