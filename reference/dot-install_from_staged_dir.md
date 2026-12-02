# Copy extracted WordCraft binaries from a staging directory into `dest_dir`

Copy extracted WordCraft binaries from a staging directory into
`dest_dir`

## Usage

``` r
.install_from_staged_dir(stage_dir, dest_dir, bin_name, cli_name)
```

## Arguments

- stage_dir:

  Temporary directory containing extracted archive files.

- dest_dir:

  Target cache directory.

- bin_name:

  Expected GUI executable filename.

- cli_name:

  Expected CLI executable filename.

## Value

Path to the installed GUI binary in `dest_dir`.
