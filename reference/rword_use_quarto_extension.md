# Install the bundled Quarto `rword` extension into a project directory

Copies the bundled Quarto `_extensions/rword` files (`_extension.yml`
and `rword-sdt.lua`) into `file.path(dir, "_extensions", "rword")`.

## Usage

``` r
rword_use_quarto_extension(dir, overwrite = FALSE)
```

## Arguments

- dir:

  Target project directory where `_extensions/rword/` will be created
  (required; for example
  [`tempdir()`](https://rdrr.io/r/base/tempfile.html) or a project
  directory).

- overwrite:

  Logical; if `TRUE`, overwrite existing files in the target extension
  directory (default `FALSE`).

## Value

Invisibly returns the path to the installed `_extensions/rword`
directory.
