# Open the self-contained rword Studio GUI on the active `.docx` or `.R` context

RStudio and Positron Addin binding (`Open Self-Contained rword GUI`),
also usable programmatically with explicit `path` and `script_path`.
Resolves the active editor file (`.docx` or companion
`.R`/`.Rmd`/`.qmd`) and launches
[`rword_gui()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_gui.md)
without requiring WordCraft.

## Usage

``` r
rword_addin_open_gui(path = NULL, script_path = NULL, ...)
```

## Arguments

- path:

  Optional path to a `.docx` (or companion `.R`/`.Rmd`/`.qmd`) file.
  Defaults to the active RStudio/Positron editor document.

- script_path:

  Optional path to the companion `.R` script for the Code Sync
  (`tree-sitter-r` AST) tab. Defaults to the active `.R` file when one
  is open.

- ...:

  Additional arguments passed to
  [`rword_gui()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_gui.md)
  (for example `viewer`, `port`, or `launch.browser`).

## Value

Result of
[`rword_gui()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_gui.md)
(a `shiny.appobj` when `launch.browser = FALSE`).
