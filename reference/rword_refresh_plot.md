# Surgically refresh a bound `<w:sdt>` plot control with an updated image or plot object

Embeds `image_path` (an existing `.png`, `.jpg`/`.jpeg`, or `.svg` file,
or a `ggplot` / plotting closure / printable plot object rendered
automatically) into `word/media/` and replaces ONLY the matching
`<w:sdt>` Content Control with `DrawingML` XML.

## Usage

``` r
rword_refresh_plot(
  path,
  binding_id,
  image_path,
  width_in = 6,
  height_in = 4,
  alias = binding_id,
  alt_text = alias,
  output_path = path,
  dpi = 300,
  format = c("png", "svg")
)
```

## Arguments

- path:

  Path to an existing `.docx` file.

- binding_id:

  Binding identifier used for the plot Content Control.

- image_path:

  Path to the updated image file (`.png`, `.jpg`, `.jpeg`, or `.svg`),
  or a `ggplot` object, zero-argument plotting function, or printable
  plot object.

- width_in:

  Width in inches (exact EMU conversion: `width_in * 914400`).

- height_in:

  Height in inches (exact EMU conversion: `height_in * 914400`).

- alias:

  Human-readable label for the Content Control (defaults to
  `binding_id`).

- alt_text:

  Accessibility alternative text for `wp:docPr` (defaults to `alias`).

- output_path:

  Destination `.docx` path (defaults to updating `path` in-place).

- dpi:

  Resolution in DPI when `image_path` is a plot object (default `300`).

- format:

  Output format when `image_path` is a plot object (`"png"` or `"svg"`).

## Value

Integer count of matched plot controls refreshed.
