# Read-only lookup for an installed WordCraft executable

Checks `dest_dir` (if provided), `tools::R_user_dir("rword", "cache")`,
and `PATH` without creating any directories or writing files.

## Usage

``` r
.find_wordcraft_bin(version = "0.19.1", dest_dir = NULL)
```

## Arguments

- version:

  WordCraft release version string (default `"0.19.1"`).

- dest_dir:

  Optional directory to inspect first (read-only).

## Value

Character path to the executable if found, otherwise `NULL`.
