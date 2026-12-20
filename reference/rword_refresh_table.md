# Surgically refresh a bound `<w:sdt>` table control from an updated tabular object

Converts `data` via
[`as_rword_table()`](https://lauyeehow1986-hub.github.io/rword/reference/as_rword_table.md)
(supporting `data.frame`, `tibble`, `gt`, `flextable`, and
[`knitr::kable`](https://rdrr.io/pkg/knitr/man/kable.html)) with
`tidyselect` column selection and renaming on data frames, and
surgically updates the matched Content Control in `path`. For backward
compatibility, callers may also supply `df = ...` via `...`.

## Usage

``` r
rword_refresh_table(
  path,
  binding_id,
  data,
  cols = tidyselect::everything(),
  output_path = path,
  na_string = "",
  max_rows = 1000L,
  ...
)
```

## Arguments

- path:

  Path to an existing `.docx` file.

- binding_id:

  Binding identifier used when creating the table with
  [`rword_add_bound_table()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_bound_table.md).

- data:

  Updated tabular object (`data.frame`, `tbl_df`, `gt_tbl`, `flextable`,
  `knitr_kable`, or coercible object).

- cols:

  `<tidy-select>` Columns to include (and optionally rename) for
  `data.frame` / `tbl_df` / coercible objects. Defaults to
  `everything()`.

- output_path:

  Destination `.docx` path (defaults to updating `path` in-place).

- na_string:

  String used to replace `NA` values (default `""`).

- max_rows:

  Positive integer row-guard parameter (default `1000L`). Enforced via
  SQL/DuckDB `LIMIT` pushdown for `tbl_lazy` and `duckplyr_df` inputs
  with a truncation warning when exceeded; in-memory data frames are not
  truncated.

- ...:

  Additional arguments passed to
  [`as_rword_table()`](https://lauyeehow1986-hub.github.io/rword/reference/as_rword_table.md).

## Value

Integer count of matched table controls refreshed.
