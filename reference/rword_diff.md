# Diff two `.docx` files and write native Word Track Changes

Compares `old_docx` and `new_docx` at paragraph and word granularity and
writes a redlined `.docx` file to `output_docx` containing native OOXML
Track Changes (`<w:ins>` and `<w:del>`/`<w:delText>`) attributed to
`author`.

## Usage

``` r
rword_diff(old_docx, new_docx, output_docx, author = "rword")
```

## Arguments

- old_docx:

  Path to the baseline `.docx` file.

- new_docx:

  Path to the revised `.docx` file.

- output_docx:

  Destination path for the redlined `.docx` output file.

- author:

  Revision author name recorded on `w:author` attributes (default
  `"rword"`).

## Value

A named list containing integer counts `insertions`, `deletions`,
`unchanged_paragraphs`, `modified_paragraphs`, and `output_path`.
