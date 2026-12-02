# R Markdown output format with surgical `<w:sdt>` auto-tagging and WordCraft hooks

Wraps
[`rmarkdown::word_document()`](https://pkgs.rstudio.com/rmarkdown/reference/word_document.html)
with a post-processor that automatically wraps top-level tables in
live-linked `<w:sdt>` content controls (`rword:binding:tbl_1`, ...),
embeds `customXml/rword-sourcemap.xml` for source traceability,
optionally recalculates Word fields via `wordcraft-cli`, exports PDF via
[`rword_export_pdf()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_export_pdf.md),
and opens the rendered document in the live WordCraft GUI via
[`rword_open()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_open.md).

## Usage

``` r
rword_document(
  reference_docx = "default",
  auto_tag_sdt = TRUE,
  embed_sourcemap = TRUE,
  update_fields = FALSE,
  export_pdf = FALSE,
  pdf_profile = c("standard", "pdf-a", "pdf-ua"),
  open_gui = FALSE,
  port = 7981L,
  ...
)
```

## Arguments

- reference_docx:

  Path to a reference `.docx` template or `"default"`.

- auto_tag_sdt:

  Logical; if `TRUE` (default), automatically wrap top-level `<w:tbl>`
  elements in `<w:sdt>` controls (`rword:binding:tbl_1`, ...).

- embed_sourcemap:

  Logical; if `TRUE` (default), embed `customXml/rword-sourcemap.xml`
  referencing the source input file.

- update_fields:

  Logical; if `TRUE` and `wordcraft-cli` is available on `PATH`,
  recalculate document fields after rendering.

- export_pdf:

  Logical; if `TRUE`, export a PDF alongside the `.docx` using
  [`rword_export_pdf()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_export_pdf.md).

- pdf_profile:

  PDF conformance profile passed to
  [`rword_export_pdf()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_export_pdf.md):
  `"standard"` (default), `"pdf-a"`, or `"pdf-ua"`.

- open_gui:

  Logical; if `TRUE`, open the rendered `.docx` in the native WordCraft
  GUI via
  [`rword_open()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_open.md).

- port:

  Loopback TCP port passed to
  [`rword_open()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_open.md)
  when `open_gui = TRUE` (default `7981L`).

- ...:

  Additional arguments forwarded to
  [`rmarkdown::word_document()`](https://pkgs.rstudio.com/rmarkdown/reference/word_document.html).

## Value

An `rmarkdown_output_format` object for
[`rmarkdown::render()`](https://pkgs.rstudio.com/rmarkdown/reference/render.html)
or R Markdown YAML front matter.
