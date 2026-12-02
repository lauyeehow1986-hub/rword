# Push the most recent ggplot2 figure into the active WordCraft window

RStudio and Positron Addin binding
(`Push Last ggplot2 Figure to rword`), also usable programmatically with
an explicit `session`.

## Usage

``` r
rword_addin_push_last_plot(
  session = .rword_addin_state$session,
  width_in = 6,
  height_in = 4,
  dpi = 300
)
```

## Arguments

- session:

  An active `rword_session` created by
  [`rword_open()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_open.md)
  (defaults to the session stored by
  [`rword_addin_open_docx()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_addin_open_docx.md)).

- width_in:

  Figure width in inches (default `6`).

- height_in:

  Figure height in inches (default `4`).

- dpi:

  Raster resolution in DPI (default `300`).

## Value

Invisibly returns the parsed WordCraft response list, or `NULL` if
`ggplot2`, a recent plot, or a live `rword_session` is unavailable.
