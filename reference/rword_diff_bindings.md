# Diff two versions of an R script and return ONLY the dirty `binding_id`s

Diff two versions of an R script and return ONLY the dirty `binding_id`s

## Usage

``` r
rword_diff_bindings(old_src, new_src, file = "script.R")
```

## Arguments

- old_src:

  Previous R script source text.

- new_src:

  Updated R script source text.

- file:

  Logical script filename for source-map metadata.

## Value

Character vector of modified or newly added `binding_id`s.
