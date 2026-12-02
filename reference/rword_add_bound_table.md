# Append a live-linked tabular R object wrapped in `<w:sdt>`

Converts `df` via
[`as_rword_table()`](https://lauyeehow1986-hub.github.io/rword/reference/as_rword_table.md)
(supporting `data.frame`, `tibble`, `gt`, `flextable`, and
[`knitr::kable`](https://rdrr.io/pkg/knitr/man/kable.html)) and wraps
the resulting WordprocessingML table in a tagged Content Control.

## Usage

``` r
rword_add_bound_table(
  doc,
  binding_id,
  df,
  alias = binding_id,
  na_string = "",
  ...
)
```

## Arguments

- doc:

  An `rword_doc` object.

- binding_id:

  Unique identifier for this bound table.

- df:

  A `data.frame`, `tbl_df`, `gt_tbl`, `flextable`, `knitr_kable`, or
  coercible tabular object.

- alias:

  Human-readable label for the Content Control.

- na_string:

  String used to replace `NA` values (default `""`).

- ...:

  Additional arguments passed to
  [`as_rword_table()`](https://lauyeehow1986-hub.github.io/rword/reference/as_rword_table.md).

## Value

Invisibly returns `doc` for pipe chaining (`|>`).
