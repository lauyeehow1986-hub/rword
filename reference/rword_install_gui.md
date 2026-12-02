# Locate or install the verified native WordCraft desktop GUI sidecar

Resolves `wordcraft` from `tools::R_user_dir("rword", "cache")` or
`PATH`, or installs a SHA-256 verified binary archive from a local
mirror directory, local archive/binary path, or release URL into the R
user cache directory.

## Usage

``` r
rword_install_gui(
  version = "0.19.1",
  url = NULL,
  sha256 = NULL,
  dest_dir = tools::R_user_dir("rword", "cache"),
  mirror_dir = getOption("rword.mirror_dir", NULL),
  force = FALSE
)
```

## Arguments

- version:

  WordCraft release version string (default `"0.19.1"`).

- url:

  Optional release archive URL, `file://` URI, or local file path to
  install.

- sha256:

  Expected lowercase hex SHA-256 checksum for mandatory archive
  verification.

- dest_dir:

  Target cache directory (defaults to
  `tools::R_user_dir("rword", "cache")`).

- mirror_dir:

  Optional local offline mirror directory containing the platform
  release asset and optional `SHA256SUMS.txt` (defaults to
  `getOption("rword.mirror_dir", NULL)`).

- force:

  Logical; if `TRUE`, bypass existing cached/`PATH` binaries and
  reinstall.

## Value

Character path to the resolved or installed `wordcraft` executable.
