# Append a live-linked statistical text region (`<w:sdt>` Content Control)

Wraps computed R statistics in a tagged OOXML Content Control so
subsequent calls to
[`rword_refresh()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_refresh.md)
update ONLY the statistical region while leaving reviewer prose edits,
comments, and Track Changes untouched.

## Usage

``` r
rword_add_bound_stat(doc, binding_id, text, alias = binding_id)
```

## Arguments

- doc:

  An `rword_doc` (`RwordDoc`) object.

- binding_id:

  Unique identifier for this statistical region.

- text:

  Initial formatted statistic text (`NA` values are coerced to `""`).

- alias:

  Human-readable label shown on the Content Control in Word/WordCraft.

## Value

A new `rword_doc` (`RwordDoc`) object (copy-on-modify).
