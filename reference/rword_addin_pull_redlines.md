# Pull reviewer Track Changes and margin comments to the R console

RStudio and Positron Addin binding
(`Pull Reviewer Redlines to Console`), also usable programmatically with
an explicit `path`.

## Usage

``` r
rword_addin_pull_redlines(path = NULL)
```

## Arguments

- path:

  Optional path to a `.docx` (or companion `.R`/`.Rmd`/`.qmd`) file.
  Defaults to the active RStudio/Positron editor document.

## Value

Returns the extracted redlines `data.frame` (or `tibble`), or `NULL`
invisibly if no target `.docx` file is available.
