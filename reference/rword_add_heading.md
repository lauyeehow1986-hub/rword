# Append a heading paragraph (copy-on-modify)

Append a heading paragraph (copy-on-modify)

## Usage

``` r
rword_add_heading(doc, text, level = 1L)
```

## Arguments

- doc:

  An `rword_doc` (`RwordDoc`) object.

- text:

  Heading text (`NA` or empty values are coerced to `""`).

- level:

  Integer heading level from `1L` to `9L`.

## Value

A new `rword_doc` (`RwordDoc`) object with the heading appended.
