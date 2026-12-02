# Extract Track Changes (`<w:ins>`, `<w:del>`, formatting revisions) and comments

When `format = "data.frame"` (default), returns a structured
`data.frame` of revisions and threaded margin comments. When
`format = "patch"`, generates a unified diff patch targeting a
`.qmd`/`.Rmd`/`.R` `source_path` (or `source_qmd`).

## Usage

``` r
rword_pull_redlines(
  path,
  source_path = NULL,
  format = c("data.frame", "patch"),
  source_qmd = source_path
)
```

## Arguments

- path:

  Path to a `.docx` file.

- source_path:

  Path to the `.qmd`/`.Rmd`/`.R` source file when `format = "patch"`.

- format:

  Output format: `"data.frame"` (default) or `"patch"`.

- source_qmd:

  Alias for `source_path` (for Quarto/R Markdown workflows).

## Value

A `data.frame` of redline/comment events (when `format = "data.frame"`)
or a parsed `RedlinePatch` list with `source_path`, `unified_diff`,
`hunks_applied`, and `unresolved_notes` (when `format = "patch"`).
