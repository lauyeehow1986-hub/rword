# Surgically refresh a bound `<w:sdt>` table control from an updated tabular object

Converts `df` via
[`as_rword_table()`](https://lauyeehow1986-hub.github.io/rword/reference/as_rword_table.md)
(supporting `data.frame`, `tibble`, `gt`, `flextable`, and
[`knitr::kable`](https://rdrr.io/pkg/knitr/man/kable.html)) and
surgically updates the matched Content Control in `path`.

## Usage

``` r
rword_refresh_table(
  path,
  binding_id,
  df,
  output_path = path,
  na_string = "",
  ...
)
```

## Arguments

- path:

  Path to an existing `.docx` file.

- binding_id:

  Binding identifier used when creating the table with
  [`rword_add_bound_table()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_bound_table.md).

- df:

  Updated tabular object (`data.frame`, `tbl_df`, `gt_tbl`, `flextable`,
  `knitr_kable`, or coercible object).

- output_path:

  Destination `.docx` path (defaults to updating `path` in-place).

- na_string:

  String used to replace `NA` values (default `""`).

- ...:

  Additional arguments passed to
  [`as_rword_table()`](https://lauyeehow1986-hub.github.io/rword/reference/as_rword_table.md).

## Value

Integer count of matched table controls refreshed.
