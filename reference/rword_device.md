# Open a prototype native vector/raster graphics device backed by `RwordDoc`

Opens an SVG (`svglite`) or PNG (`ragg` / `grDevices`) graphics device
bound to `doc`. Draw base R or grid graphics onto the device, then close
and embed into a new `rword_doc` with
[`rword_dev_off()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_dev_off.md).

## Usage

``` r
rword_device(
  doc,
  binding_id,
  width_in = 6,
  height_in = 4,
  dpi = 300,
  format = c("svg", "png"),
  font_family = "Liberation Sans",
  alias = binding_id,
  alt_text = alias
)
```

## Arguments

- doc:

  An `rword_doc` (`RwordDoc`) object.

- binding_id:

  Unique binding identifier for the `<w:sdt>` Content Control.

- width_in:

  Width in inches (default `6`).

- height_in:

  Height in inches (default `4`).

- dpi:

  Resolution in DPI for `"png"` format (default `300`).

- format:

  Graphics device format, either `"svg"` (default) or `"png"`.

- font_family:

  Sans-serif font family for `"svg"` output (default
  `"Liberation Sans"`).

- alias:

  Human-readable label shown on the Content Control.

- alt_text:

  Alternative text description stored on the embedded image.

## Value

An `rword_device` handle to be closed with
[`rword_dev_off()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_dev_off.md).
