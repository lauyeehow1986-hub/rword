# Sanitize a `.docx` file before external sharing

Strips `<w:del>` deleted draft text, accepts `<w:ins>` wrappers, removes
formatting revision histories (`<w:rPrChange>`, `<w:pPrChange>`), hidden
runs (`<w:vanish/>`), `word/comments*.xml`, and `docProps/core.xml` /
`app.xml` PII.

## Usage

``` r
rword_sanitize(
  path,
  output_path,
  strip_deletions = TRUE,
  accept_insertions = TRUE,
  strip_format_changes = TRUE,
  strip_comments = TRUE,
  strip_core_props = TRUE,
  strip_hidden_text = TRUE,
  detailed = FALSE,
  redact_text_pii = FALSE,
  pii_pattern = "",
  pii_replacement = "[REDACTED]"
)
```

## Arguments

- path:

  Input `.docx` path.

- output_path:

  Output sanitized `.docx` path.

- strip_deletions:

  Logical; strip `<w:del>` elements (default `TRUE`).

- accept_insertions:

  Logical; unwrap `<w:ins>` elements while keeping text (default
  `TRUE`).

- strip_format_changes:

  Logical; strip `<w:rPrChange>` and `<w:pPrChange>` (default `TRUE`).

- strip_comments:

  Logical; strip comment markers and `word/comments*.xml` parts (default
  `TRUE`).

- strip_core_props:

  Logical; strip `docProps/core.xml` and `docProps/app.xml` (default
  `TRUE`).

- strip_hidden_text:

  Logical; strip hidden `<w:vanish/>` runs (default `TRUE`).

- detailed:

  Logical; if `TRUE`, returns the full `SanitizeReport` list; if `FALSE`
  (default), returns the integer `total_removed` count.

- redact_text_pii:

  Logical; if `TRUE`, redacts common visible body-text PII (Singapore
  NRIC/FIN, email addresses, phone numbers, and US SSN) inside document
  text runs (default `FALSE`).

- pii_pattern:

  Optional scalar regular expression string for custom body-text PII
  redaction (default `""`, disabled).

- pii_replacement:

  Replacement string inserted for matched PII spans (default
  `"[REDACTED]"`).

## Value

Integer `total_removed` count (when `detailed = FALSE`) or named
`SanitizeReport` list (when `detailed = TRUE`).
