# Export a document to PDF via the headless `wordcraft-cli` binary

Export a document to PDF via the headless `wordcraft-cli` binary

## Usage

``` r
rword_export_pdf(
  input_docx,
  output_pdf,
  profile = c("standard", "pdf-a", "pdf-ua")
)
```

## Arguments

- input_docx:

  Path to the input `.docx` (or WordCraft-supported) document.

- output_pdf:

  Destination `.pdf` file path (required; no default write path is set).

- profile:

  PDF conformance profile: `"standard"`, `"pdf-a"`, or `"pdf-ua"`.

## Value

Invisibly returns `output_pdf`.
