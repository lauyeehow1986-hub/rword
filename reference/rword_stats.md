# Inspect document statistics, bound controls, and estimated page count

Inspect document statistics, bound controls, and estimated page count

## Usage

``` r
rword_stats(doc)
```

## Arguments

- doc:

  An `rword_doc` (`RwordDoc`) object.

## Value

A one-row `tibble` with `paragraphs`, `tables`, `bindings`, `words`, and
`pages`.
