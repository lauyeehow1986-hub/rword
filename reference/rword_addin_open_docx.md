# Open the active or companion `.docx` document in WordCraft

RStudio and Positron Addin binding
(`Open Active .docx in rword (WordCraft)`), also usable programmatically
with an explicit `path`. Stores the resulting `rword_session` in
internal addin state for subsequent addin calls.

## Usage

``` r
rword_addin_open_docx(path = NULL, port = 7981L)
```

## Arguments

- path:

  Optional path to a `.docx` (or companion `.R`/`.Rmd`/`.qmd`) file.
  Defaults to the active RStudio/Positron editor document.

- port:

  Loopback TCP port for WordCraft's JSON control channel (default
  `7981L`).

## Value

Invisibly returns the live `rword_session` object, or `NULL` if no
target `.docx` file is available.
