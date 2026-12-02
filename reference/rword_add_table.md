# Append a tabular R object as a native Word table

Converts `df` via
[`as_rword_table()`](https://lauyeehow1986-hub.github.io/rword/reference/as_rword_table.md)
(supporting `data.frame`, `tibble`, `gt`, `flextable`, and
[`knitr::kable`](https://rdrr.io/pkg/knitr/man/kable.html)) and appends
the resulting WordprocessingML table to `doc`.

## Usage

``` r
rword_add_table(doc, df, na_string = "", ...)
```

## Arguments

- doc:

  An `rword_doc` object.

- df:

  A `data.frame`, `tbl_df`, `gt_tbl`, `flextable`, `knitr_kable`, or
  coercible tabular object.

- na_string:

  String used to replace `NA` values (default `""`).

- ...:

  Additional arguments passed to
  [`as_rword_table()`](https://lauyeehow1986-hub.github.io/rword/reference/as_rword_table.md).

## Value

Invisibly returns `doc` for pipe chaining (`|>`).
