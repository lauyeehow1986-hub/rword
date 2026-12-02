# Perform a surgical `<w:sdt>` mail merge across rows of a `data.frame`

For each row of `data_df`, clones `template_docx`, surgically refreshes
`<w:sdt>` bindings matching column names via
[`rword_refresh()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_refresh.md),
and optionally exports each merged `.docx` to `.pdf` using
`wordcraft-cli`.

## Usage

``` r
rword_mail_merge(
  template_docx,
  data_df,
  output_dir,
  format = c("docx", "pdf"),
  filename_col = NULL,
  prefix = "merged_",
  na_string = ""
)
```

## Arguments

- template_docx:

  Path to the template `.docx` file containing `<w:sdt>` bindings.

- data_df:

  A `data.frame` whose columns correspond to `<w:sdt>` binding IDs.

- output_dir:

  Directory where merged output files are written (created if needed).

- format:

  Output format: `"docx"` (default) or `"pdf"`.

- filename_col:

  Optional column name in `data_df` used to derive per-row output
  filenames (sanitized against `[^A-Za-z0-9._-]`, falling back to
  `prefix` + row index).

- prefix:

  Filename prefix used when `filename_col` is `NULL` or sanitizes to
  empty (default `"merged_"`).

- na_string:

  String used to replace `NA` cells (default `""`).

## Value

A `data.frame` with columns `row`, `docx_path`, `output_path`, and
`matched_bindings`.
