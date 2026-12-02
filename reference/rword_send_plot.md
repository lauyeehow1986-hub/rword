# Render an R plot and push it straight into the active WordCraft window

Render an R plot and push it straight into the active WordCraft window

## Usage

``` r
rword_send_plot(
  session,
  plot,
  width_in = 6,
  height_in = 4,
  dpi = 300,
  format = c("png", "svg")
)
```

## Arguments

- session:

  An `rword_session` created by
  [`rword_open()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_open.md).

- plot:

  A `ggplot` object, zero-argument plotting function, or image path.

- width_in:

  Width in inches (default `6`).

- height_in:

  Height in inches (default `4`).

- dpi:

  Resolution in DPI (default `300`).

- format:

  Output image format (`"png"` or `"svg"`).

## Value

Parsed response list from WordCraft.
