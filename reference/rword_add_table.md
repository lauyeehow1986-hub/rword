# Append a tabular R object as a native Word table (copy-on-modify S3 generic)

Converts `data` via
[`as_rword_table()`](https://lauyeehow1986-hub.github.io/rword/reference/as_rword_table.md)
(supporting `data.frame`, `tibble`, `gt`, `flextable`, and
[`knitr::kable`](https://rdrr.io/pkg/knitr/man/kable.html)) with
`tidyselect` column selection and renaming on data frames, and appends
the resulting WordprocessingML table to a new `rword_doc`. For backward
compatibility, callers may also supply `df = ...` via `...`.

## Usage

``` r
# S3 method for class 'tbl_lazy'
rword_add_table(
  doc,
  data,
  cols = tidyselect::everything(),
  na_string = "",
  max_rows = 1000L,
  ...
)

# S3 method for class 'duckplyr_df'
rword_add_table(
  doc,
  data,
  cols = tidyselect::everything(),
  na_string = "",
  max_rows = 1000L,
  ...
)

rword_add_table(
  doc,
  data,
  cols = tidyselect::everything(),
  na_string = "",
  max_rows = 1000L,
  ...
)

# S3 method for class 'data.frame'
rword_add_table(
  doc,
  data,
  cols = tidyselect::everything(),
  na_string = "",
  max_rows = 1000L,
  ...
)

# S3 method for class 'gt_tbl'
rword_add_table(
  doc,
  data,
  cols = tidyselect::everything(),
  na_string = "",
  max_rows = 1000L,
  ...
)

# S3 method for class 'flextable'
rword_add_table(
  doc,
  data,
  cols = tidyselect::everything(),
  na_string = "",
  max_rows = 1000L,
  ...
)

# S3 method for class 'knitr_kable'
rword_add_table(
  doc,
  data,
  cols = tidyselect::everything(),
  na_string = "",
  max_rows = 1000L,
  ...
)

# Default S3 method
rword_add_table(
  doc,
  data,
  cols = tidyselect::everything(),
  na_string = "",
  max_rows = 1000L,
  ...
)
```

## Arguments

- doc:

  An `rword_doc` (`RwordDoc`) object.

- data:

  A `data.frame`, `tbl_df`, `gt_tbl`, `flextable`, `knitr_kable`, or
  coercible tabular object.

- cols:

  `<tidy-select>` Columns to include (and optionally rename) for
  `data.frame` / `tbl_df` / coercible objects. Defaults to
  `everything()`.

- na_string:

  String used to replace `NA` values (default `""`).

- max_rows:

  Positive integer row-guard parameter (default `1000L`). Enforced via
  SQL/DuckDB `LIMIT` pushdown for `tbl_lazy` and `duckplyr_df` inputs
  with a truncation warning when exceeded; in-memory data frames are not
  truncated.

- ...:

  Additional arguments passed to S3 methods or
  [`as_rword_table()`](https://lauyeehow1986-hub.github.io/rword/reference/as_rword_table.md).

## Value

A new `rword_doc` (`RwordDoc`) object with the table appended.
