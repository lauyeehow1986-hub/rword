# Launch the self-contained rword Studio interactive GUI

Launches a responsive, zero-WordCraft `shiny` studio inside the
RStudio/Positron Viewer pane, modal dialog, or system web browser.
Provides live HTML5 `.docx` document inspection, `<w:sdt>` binding
editing and refresh, document authoring, Track Changes/preflight/GxP
SHA-256 sealing, `tree-sitter-r` AST code sync, and optional WordCraft
sidecar handoff when installed.

## Usage

``` r
rword_gui(
  path = NULL,
  script_path = NULL,
  viewer = c("pane", "browser", "dialog"),
  port = NULL,
  launch.browser = interactive()
)
```

## Arguments

- path:

  Optional path to an existing `.docx` file (or an `rword_doc` object).
  When `NULL` (default), creates a starter `.docx` in
  [`tempdir()`](https://rdrr.io/r/base/tempfile.html).

- script_path:

  Optional path to a companion `.R` script for the Code Sync
  (`tree-sitter-r` AST) tab.

- viewer:

  Target display surface: `"pane"` (default), `"browser"`, or
  `"dialog"`.

- port:

  Optional loopback TCP port passed to
  [`shiny::runApp()`](https://rdrr.io/pkg/shiny/man/runApp.html).

- launch.browser:

  Logical; when `TRUE` (default in interactive sessions), runs the app
  immediately. When `FALSE`, returns the `shiny.appobj` without
  blocking.

## Value

A `shiny.appobj` (invisibly if `launch.browser = TRUE` and `runApp()`
returns).

## Examples

``` r
if (FALSE) { # interactive() && requireNamespace("shiny", quietly = TRUE) && requireNamespace("htmltools", quietly = TRUE)
rword_gui()
}
```
