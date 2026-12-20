# Evaluate plotting expressions on a temporary `rword_device` and embed into `doc`

Opens an
[`rword_device()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_device.md),
guarantees closure via
[`on.exit()`](https://rdrr.io/r/base/on.exit.html), evaluates `expr`,
and returns the new copy-on-modify `rword_doc` invisibly for pipe
chaining.

## Usage

``` r
rword_with_device(
  doc,
  binding_id,
  expr,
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

- expr:

  R plotting expression(s) to evaluate while the device is active.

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

Invisibly returns the updated copy-on-modify `rword_doc` (`RwordDoc`)
object.
