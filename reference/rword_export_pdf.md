# Export a document to PDF via the headless `wordcraft-cli` binary

Export a document to PDF via the headless `wordcraft-cli` binary

## Usage

``` r
rword_export_pdf(
  input_docx,
  output_pdf = sub("\\.docx$", ".pdf", input_docx, ignore.case = TRUE),
  profile = c("standard", "pdf-a", "pdf-ua")
)
```

## Arguments

- input_docx:

  Path to the input `.docx` (or WordCraft-supported) document.

- output_pdf:

  Destination `.pdf` file path (defaults to replacing `.docx` with
  `.pdf`).

- profile:

  PDF conformance profile: `"standard"`, `"pdf-a"`, or `"pdf-ua"`.

## Value

Invisibly returns `output_pdf`.
