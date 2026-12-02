# Resolve platform-specific WordCraft release asset metadata

Computes the expected GitHub release asset archive name, desktop GUI
binary name, headless CLI binary name, and canonical release URL for a
given WordCraft version and host OS/CPU architecture.

## Usage

``` r
.wordcraft_platform_spec(
  version = "0.19.1",
  sysname = Sys.info()[["sysname"]],
  machine = Sys.info()[["machine"]]
)
```

## Arguments

- version:

  WordCraft release version string (default `"0.19.1"`).

- sysname:

  Operating system name (defaults to `Sys.info()[["sysname"]]`).

- machine:

  CPU architecture string (defaults to `Sys.info()[["machine"]]`).

## Value

A named list with elements `asset`, `bin_name`, `cli_name`, and `url`.
