# Convert a tabular R object to a canonical `rword_table_spec`

Normalizes `data.frame`, `tibble`, `gt`, `flextable`, and
[`knitr::kable`](https://rdrr.io/pkg/knitr/man/kable.html) objects into
a canonical WordprocessingML table specification ready for serialization
into Rust `rword-ooxml`.

## Usage

``` r
as_rword_table(x, na_string = "", ...)

# Default S3 method
as_rword_table(x, na_string = "", ...)

# S3 method for class 'data.frame'
as_rword_table(x, na_string = "", ...)

# S3 method for class 'tbl_df'
as_rword_table(x, na_string = "", ...)

# S3 method for class 'gt_tbl'
as_rword_table(x, na_string = "", ...)

# S3 method for class 'flextable'
as_rword_table(x, na_string = "", ...)

# S3 method for class 'knitr_kable'
as_rword_table(x, na_string = "", ...)
```

## Arguments

- x:

  A tabular object (`data.frame`, `tbl_df`, `gt_tbl`, `flextable`,
  `knitr_kable`, or coercible object).

- na_string:

  String used to replace `NA` values (default `""`).

- ...:

  Additional arguments passed to S3 methods.

## Value

An S3 object of class `"rword_table_spec"`.
