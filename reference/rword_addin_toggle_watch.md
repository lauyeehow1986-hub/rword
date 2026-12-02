# Toggle non-blocking bidirectional `rword_watch()` sync on the active R script

RStudio and Positron Addin binding
(`Toggle Live Bidirectional rword_watch()`), also usable
programmatically with explicit `script_path` and `docx_path`.

## Usage

``` r
rword_addin_toggle_watch(
  script_path = NULL,
  docx_path = NULL,
  session = .rword_addin_state$session
)
```

## Arguments

- script_path:

  Optional path to the `.R` script to watch. Defaults to the active
  RStudio/Positron editor document.

- docx_path:

  Optional path to the target `.docx` document. Defaults to the
  companion `.docx` resolved from `script_path`.

- session:

  Optional live `rword_session` object (defaults to the session stored
  by
  [`rword_addin_open_docx()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_addin_open_docx.md)).

## Value

Invisibly returns `TRUE` when watching starts, `FALSE` when an active
watcher is stopped, or `NULL` if prerequisites are missing.
