# Look up an expected SHA-256 digest for an asset in a SHA256SUMS.txt file

Look up an expected SHA-256 digest for an asset in a SHA256SUMS.txt file

## Usage

``` r
.lookup_sha256sum(sums_path, asset_name)
```

## Arguments

- sums_path:

  Path to `SHA256SUMS.txt`.

- asset_name:

  Expected archive filename.

## Value

Lowercase 64-character hex digest, or `NULL` if not found.
