# Append a live-bound plot or image wrapped in a `<w:sdt>` Content Control

Renders `plot` at print DPI (preferring
[`ragg::agg_png`](https://ragg.r-lib.org/reference/agg_png.html) for PNG
and
[`svglite::svglite`](https://svglite.r-lib.org/reference/svglite.html)
for SVG when installed), converts physical dimensions to exact integer
EMUs (`round(inches * 914400)`), and embeds the DrawingML image inside a
tagged Content Control (`rword:binding:<binding_id>`) using
copy-on-modify semantics. When `plot` is `NULL`, inserts a bound
placeholder text caption for AST-only workflows.

## Usage

``` r
rword_add_plot(
  doc,
  binding_id,
  plot = NULL,
  width_in = 6,
  height_in = 4,
  dpi = 300,
  format = c("png", "svg"),
  alias = binding_id,
  alt_text = alias
)
```

## Arguments

- doc:

  An `rword_doc` (`RwordDoc`) object.

- binding_id:

  Unique binding identifier (e.g. `"fig_survival_km"`).

- plot:

  A `ggplot` object, zero-argument plotting function, existing image
  file path, or `NULL` to insert a placeholder caption only.

- width_in:

  Width in inches (converted to exact integer EMUs).

- height_in:

  Height in inches (converted to exact integer EMUs).

- dpi:

  Resolution in DPI (default `300`).

- format:

  Output image format (`"png"` or `"svg"`).

- alias:

  Human-readable label shown on the Content Control.

- alt_text:

  Alternative text description stored on the embedded image.

## Value

A new `rword_doc` (`RwordDoc`) object (copy-on-modify).
