# Parse a structured pulled-table JSON payload into an R `data.frame` or `tibble`

Parse a structured pulled-table JSON payload into an R `data.frame` or
`tibble`

## Usage

``` r
.parse_pulled_table_payload(parsed, as_tibble = FALSE, na_string = "")
```

## Arguments

- parsed:

  Decoded JSON list from `wordcraft_pull_table_json()` or
  `inspect_document`.

- as_tibble:

  Logical; if `TRUE`, coerce result via
  [`tibble::as_tibble()`](https://tibble.tidyverse.org/reference/as_tibble.html).

- na_string:

  Cell string to convert to `NA_character_` when non-empty.

## Value

A `data.frame` (or `tibble` when `as_tibble = TRUE`).
