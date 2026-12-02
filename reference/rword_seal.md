# Embed a tamper-evident SHA-256 provenance seal into a `.docx` file

Records SHA-256 digests of all semantic OOXML parts
(`customXml/rword-provenance.xml` schema v2), R version, lineage note,
optional `renv.lock` digest, and optional
[`sessionInfo()`](https://rdrr.io/r/utils/sessionInfo.html) digest.

## Usage

``` r
rword_seal(
  path,
  output_path = path,
  r_version = R.version.string,
  source_note = "",
  renv_lock_path = NULL,
  include_session_info = TRUE
)
```

## Arguments

- path:

  Input `.docx` file path.

- output_path:

  Output `.docx` path (defaults to sealing in-place).

- r_version:

  R version string recorded in the provenance manifest.

- source_note:

  Free-text script/pipeline lineage note (e.g. git SHA or script name).

- renv_lock_path:

  Optional path to `renv.lock` whose SHA-256 digest is embedded.

- include_session_info:

  Logical; if `TRUE` (default), hashes
  [`utils::sessionInfo()`](https://rdrr.io/r/utils/sessionInfo.html)
  into `session_info_sha256`.

## Value

Parsed provenance seal list containing SHA-256 hashes and UTC timestamp.
