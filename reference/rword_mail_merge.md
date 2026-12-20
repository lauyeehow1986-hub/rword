# Perform a surgical `<w:sdt>` mail merge (including out-of-core DuckDB streaming)

For each row of `data_df` (or `data`), clones `template_docx`,
surgically refreshes `<w:sdt>` bindings matching selected column names
via
[`rword_refresh()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_refresh.md),
and optionally exports each merged `.docx` to `.pdf` using
`wordcraft-cli`. For `tbl_lazy` (`dbplyr`/DuckDB) and `DBIResult`
inputs, rows are streamed out-of-core in chunks via
[`DBI::dbFetch()`](https://dbi.r-dbi.org/reference/dbFetch.html).

## Usage

``` r
rword_mail_merge(
  template_docx,
  data_df,
  output_dir,
  format = c("docx", "pdf"),
  filename_col = NULL,
  prefix = "merged_",
  na_string = "",
  cols = tidyselect::everything(),
  batch_size = 500L,
  data = NULL
)
```

## Arguments

- template_docx:

  Path to the template `.docx` file containing `<w:sdt>` bindings.

- data_df:

  A `data.frame`, `tibble`, `duckplyr_df`, `tbl_lazy`, or `DBIResult`
  whose selected columns correspond to `<w:sdt>` binding IDs.

- output_dir:

  Directory where merged output files are written (created if needed).

- format:

  Output format: `"docx"` (default) or `"pdf"`.

- filename_col:

  Optional column name supplying per-row output filenames (sanitized
  against `[^A-Za-z0-9._-]`, falling back to `prefix` + row index).

- prefix:

  Filename prefix used when `filename_col` is `NULL` or sanitizes to
  empty (default `"merged_"`).

- na_string:

  String used to replace `NA` cells (default `""`).

- cols:

  `<tidy-select>` Columns mapped to `<w:sdt>` binding IDs. Defaults to
  `everything()`.

- batch_size:

  Positive integer number of rows fetched per DuckDB/DBI batch when
  streaming out-of-core (default `500L`).

- data:

  Optional alias for `data_df` used when `data_df` is omitted.

## Value

A `tibble` with columns `row`, `docx_path`, `output_path`, and
`matched_bindings`.
