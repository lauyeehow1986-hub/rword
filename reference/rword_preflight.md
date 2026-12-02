# Run font-determinism and review-readiness preflight checks on a `.docx`

Detects proprietary Windows fonts (Calibri, Cambria, Times New Roman,
Arial, Courier New, Consolas) and recommends exact metric-compatible
open substitutes (Carlito, Caladea, Liberation Serif/Sans/Mono,
Inconsolata), plus unresolved Track Changes, margin comments, broken
bookmark references, and missing alt text.

## Usage

``` r
rword_preflight(path)
```

## Arguments

- path:

  Path to a `.docx` file.

## Value

An S3 `rword_preflight` object (named list with `ok`, counters, and
`issues` `data.frame`).
