# Append a styled paragraph (copy-on-modify)

Append a styled paragraph (copy-on-modify)

## Usage

``` r
rword_add_paragraph(doc, text, bold = FALSE, italic = FALSE)
```

## Arguments

- doc:

  An `rword_doc` (`RwordDoc`) object.

- text:

  Paragraph text (`NA` or empty values are coerced to `""`).

- bold:

  Logical scalar; bold run styling.

- italic:

  Logical scalar; italic run styling.

## Value

A new `rword_doc` (`RwordDoc`) object with the paragraph appended.
