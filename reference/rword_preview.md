# Render a self-contained HTML5 visual preview of a `.docx` document

Renders an `rword_doc` object or `.docx` file directly to standalone
UTF-8 HTML5 using the embedded Rust OOXML engine
(`rword_render_html()`), requiring neither WordCraft, Shiny, nor an
internet connection.

## Usage

``` r
rword_preview(x, output_html = NULL, open = interactive(), inspector = TRUE)
```

## Arguments

- x:

  An `rword_doc` object or path to an existing `.docx` file.

- output_html:

  Optional destination `.html` file path. Defaults to a temporary
  `.html` file created via
  [`tempfile()`](https://rdrr.io/r/base/tempfile.html).

- open:

  Logical; if `TRUE` (default in interactive sessions), opens the
  rendered HTML preview in the RStudio/Positron Viewer pane when
  available or the system web browser.

- inspector:

  Logical; if `TRUE` (default), includes interactive `<w:sdt>` binding
  and provenance inspector badges in the rendered HTML.

## Value

Invisibly returns the output `.html` file path.

## Examples

``` r
if (FALSE) { # interactive()
doc <- rword_new() |>
  rword_add_heading("Clinical Summary", level = 1L) |>
  rword_add_bound_stat("primary_hr", "HR = 0.72 (p = 0.002)")
rword_preview(doc)
}
```
