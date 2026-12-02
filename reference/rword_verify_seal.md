# Verify a `.docx` file's embedded SHA-256 provenance seal

Verify a `.docx` file's embedded SHA-256 provenance seal

## Usage

``` r
rword_verify_seal(path)
```

## Arguments

- path:

  Path to a previously sealed `.docx` file.

## Value

Named list with logical `intact` and embedded `seal` metadata.
