.empty_redlines_df <- function() {
  data.frame(
    kind = character(),
    id = character(),
    author = character(),
    date = character(),
    text = character(),
    para_id = character(),
    parent_id = character(),
    resolved = logical(),
    context_before = character(),
    context_after = character(),
    stringsAsFactors = FALSE
  )
}

.empty_scan_rows_df <- function() {
  data.frame(
    path = character(),
    ok = logical(),
    error = character(),
    paragraphs = integer(),
    tables = integer(),
    bindings = integer(),
    words = integer(),
    insertions = integer(),
    deletions = integer(),
    comments = integer(),
    regex_hits = integer(),
    document_sha256 = character(),
    format_changes = integer(),
    unresolved_comments = integer(),
    stringsAsFactors = FALSE
  )
}

.empty_corpus_tables_df <- function() {
  data.frame(
    path = character(),
    table_index = integer(),
    binding_id = character(),
    row_index = integer(),
    is_header = logical(),
    stringsAsFactors = FALSE
  )
}

.empty_corpus_bindings_df <- function() {
  data.frame(
    path = character(),
    binding_id = character(),
    alias = character(),
    kind = character(),
    preview_text = character(),
    stringsAsFactors = FALSE
  )
}

.empty_corpus_regex_df <- function() {
  data.frame(
    path = character(),
    match_index = integer(),
    matched_text = character(),
    context = character(),
    stringsAsFactors = FALSE
  )
}

.coerce_df_or_empty <- function(x, empty_fn, as_tibble = FALSE) {
  df <- if (is.null(x) || length(x) == 0L) {
    empty_fn()
  } else {
    as.data.frame(x, stringsAsFactors = FALSE)
  }
  if (isTRUE(as_tibble) && requireNamespace("tibble", quietly = TRUE)) {
    tibble::as_tibble(df)
  } else {
    df
  }
}

#' Extract Track Changes (`<w:ins>`, `<w:del>`, formatting revisions) and comments
#'
#' When `format = "data.frame"` (default), returns a structured `data.frame` of
#' revisions and threaded margin comments. When `format = "patch"`, generates a
#' unified diff patch targeting a `.qmd`/`.Rmd`/`.R` `source_path` (or `source_qmd`).
#'
#' @param path Path to a `.docx` file.
#' @param source_path Path to the `.qmd`/`.Rmd`/`.R` source file when `format = "patch"`.
#' @param format Output format: `"data.frame"` (default) or `"patch"`.
#' @param source_qmd Alias for `source_path` (for Quarto/R Markdown workflows).
#' @return A `data.frame` of redline/comment events (when `format = "data.frame"`)
#'   or a parsed `RedlinePatch` list with `source_path`, `unified_diff`,
#'   `hunks_applied`, and `unresolved_notes` (when `format = "patch"`).
#' @export
rword_pull_redlines <- function(path,
                                source_path = NULL,
                                format = c("data.frame", "patch"),
                                source_qmd = source_path) {
  format <- match.arg(format)
  if (!is.character(path) || length(path) != 1L || is.na(path) || !nzchar(path) || !file.exists(path)) {
    stop("`path` must point to an existing `.docx` file.", call. = FALSE)
  }
  norm_docx <- normalizePath(path, winslash = "/", mustWork = TRUE)

  if (identical(format, "patch")) {
    target_src <- if (!is.null(source_path)) source_path else source_qmd
    if (is.null(target_src) || !is.character(target_src) || length(target_src) != 1L ||
        is.na(target_src) || !nzchar(target_src) || !file.exists(target_src)) {
      stop("`source_path` must point to an existing source file when `format = \"patch\"`.", call. = FALSE)
    }
    norm_src <- normalizePath(target_src, winslash = "/", mustWork = TRUE)
    raw <- rword_pull_redlines_patch_json(norm_docx, norm_src)
    return(jsonlite::fromJSON(raw, simplifyVector = TRUE))
  }

  raw <- rword_pull_redlines_json(norm_docx)
  res <- jsonlite::fromJSON(raw, simplifyDataFrame = TRUE)
  .coerce_df_or_empty(res, .empty_redlines_df, as_tibble = FALSE)
}

#' Scan a batch of `.docx` files in parallel using Rust `rayon` + `regex`
#'
#' @param paths Character vector of `.docx` file paths.
#' @param pattern Optional regular expression pattern to count across documents.
#' @param details Logical; if `TRUE`, returns the full relational and columnar
#'   `CorpusScanBundle` list (`rows`, `summary_table`, `tables`, `redlines`,
#'   `bindings`, `regex_matches`). Defaults to `FALSE`.
#' @param as_tibble Logical; if `TRUE` and the `tibble` package is installed,
#'   converts returned `data.frame`s to `tbl_df` tibbles.
#' @return A `data.frame` (or tibble) of per-document counts and SHA-256 digests
#'   when `details = FALSE`, or a named `CorpusScanBundle` list when `details = TRUE`.
#' @export
rword_scan_corpus <- function(paths, pattern = "", details = FALSE, as_tibble = FALSE) {
  if (!is.character(paths) || anyNA(paths)) {
    stop("`paths` must be a character vector without `NA` values.", call. = FALSE)
  }
  pat <- .scalar_chr(pattern, na_string = "")

  if (isTRUE(details)) {
    if (length(paths) == 0L) {
      return(list(
        rows = .coerce_df_or_empty(NULL, .empty_scan_rows_df, as_tibble = as_tibble),
        summary_table = list(n_rows = 0L),
        tables = .coerce_df_or_empty(NULL, .empty_corpus_tables_df, as_tibble = as_tibble),
        redlines = .coerce_df_or_empty(NULL, .empty_redlines_df, as_tibble = as_tibble),
        bindings = .coerce_df_or_empty(NULL, .empty_corpus_bindings_df, as_tibble = as_tibble),
        regex_matches = .coerce_df_or_empty(NULL, .empty_corpus_regex_df, as_tibble = as_tibble)
      ))
    }
    raw <- rword_scan_corpus_columnar_json(paths, pat, TRUE, TRUE, TRUE)
    bundle <- jsonlite::fromJSON(raw, simplifyDataFrame = TRUE)
    return(list(
      rows = .coerce_df_or_empty(bundle$rows, .empty_scan_rows_df, as_tibble = as_tibble),
      summary_table = bundle$summary_table,
      tables = .coerce_df_or_empty(bundle$tables, .empty_corpus_tables_df, as_tibble = as_tibble),
      redlines = .coerce_df_or_empty(bundle$redlines, .empty_redlines_df, as_tibble = as_tibble),
      bindings = .coerce_df_or_empty(bundle$bindings, .empty_corpus_bindings_df, as_tibble = as_tibble),
      regex_matches = .coerce_df_or_empty(bundle$regex_matches, .empty_corpus_regex_df, as_tibble = as_tibble)
    ))
  }

  if (length(paths) == 0L) {
    return(.coerce_df_or_empty(NULL, .empty_scan_rows_df, as_tibble = as_tibble))
  }
  raw <- rword_scan_corpus_json(paths, pat)
  res <- jsonlite::fromJSON(raw, simplifyDataFrame = TRUE)
  .coerce_df_or_empty(res, .empty_scan_rows_df, as_tibble = as_tibble)
}

#' Embed a tamper-evident SHA-256 provenance seal into a `.docx` file
#'
#' Records SHA-256 digests of all semantic OOXML parts (`customXml/rword-provenance.xml`
#' schema v2), R version, lineage note, optional `renv.lock` digest, and optional
#' `sessionInfo()` digest.
#'
#' @param path Input `.docx` file path.
#' @param output_path Output `.docx` path (defaults to sealing in-place).
#' @param r_version R version string recorded in the provenance manifest.
#' @param source_note Free-text script/pipeline lineage note (e.g. git SHA or script name).
#' @param renv_lock_path Optional path to `renv.lock` whose SHA-256 digest is embedded.
#' @param include_session_info Logical; if `TRUE` (default), hashes `utils::sessionInfo()`
#'   into `session_info_sha256`.
#' @return Parsed provenance seal list containing SHA-256 hashes and UTC timestamp.
#' @export
rword_seal <- function(
  path,
  output_path = path,
  r_version = R.version.string,
  source_note = "",
  renv_lock_path = NULL,
  include_session_info = TRUE
) {
  if (!is.character(path) || length(path) != 1L || is.na(path) || !nzchar(path) || !file.exists(path)) {
    stop("`path` must point to an existing `.docx` file.", call. = FALSE)
  }
  if (!is.character(output_path) || length(output_path) != 1L || is.na(output_path) || !nzchar(output_path)) {
    stop("`output_path` must be a non-empty scalar character file path.", call. = FALSE)
  }

  renv_sha <- ""
  if (!is.null(renv_lock_path)) {
    if (!is.character(renv_lock_path) || length(renv_lock_path) != 1L || is.na(renv_lock_path) ||
        !nzchar(renv_lock_path) || !file.exists(renv_lock_path)) {
      stop("`renv_lock_path` must point to an existing `renv.lock` file when provided.", call. = FALSE)
    }
    renv_sha <- rword_file_sha256(normalizePath(renv_lock_path, winslash = "/", mustWork = TRUE))
  }

  session_sha <- ""
  if (isTRUE(include_session_info)) {
    tmp_sess <- tempfile(pattern = "rword_session_", fileext = ".txt")
    on.exit(unlink(tmp_sess), add = TRUE)
    sess_lines <- utils::capture.output(utils::sessionInfo())
    writeLines(sess_lines, con = tmp_sess, useBytes = TRUE)
    session_sha <- rword_file_sha256(tmp_sess)
  }

  raw <- rword_seal_docx_with_env(
    normalizePath(path, winslash = "/", mustWork = TRUE),
    output_path,
    .scalar_chr(r_version, na_string = R.version.string),
    .scalar_chr(source_note, na_string = ""),
    renv_sha,
    session_sha
  )
  jsonlite::fromJSON(raw, simplifyVector = TRUE)
}

#' Verify a `.docx` file's embedded SHA-256 provenance seal
#'
#' @param path Path to a previously sealed `.docx` file.
#' @return Named list with logical `intact` and embedded `seal` metadata.
#' @export
rword_verify_seal <- function(path) {
  if (!is.character(path) || length(path) != 1L || is.na(path) || !nzchar(path) || !file.exists(path)) {
    stop("`path` must point to an existing `.docx` file.", call. = FALSE)
  }
  raw <- rword_verify_seal_docx(normalizePath(path, winslash = "/", mustWork = TRUE))
  jsonlite::fromJSON(raw, simplifyVector = TRUE)
}

#' Sanitize a `.docx` file before external sharing
#'
#' Strips `<w:del>` deleted draft text, accepts `<w:ins>` wrappers, removes
#' formatting revision histories (`<w:rPrChange>`, `<w:pPrChange>`), hidden runs
#' (`<w:vanish/>`), `word/comments*.xml`, and `docProps/core.xml` / `app.xml` PII.
#'
#' @param path Input `.docx` path.
#' @param output_path Output sanitized `.docx` path.
#' @param strip_deletions Logical; strip `<w:del>` elements (default `TRUE`).
#' @param accept_insertions Logical; unwrap `<w:ins>` elements while keeping text (default `TRUE`).
#' @param strip_format_changes Logical; strip `<w:rPrChange>` and `<w:pPrChange>` (default `TRUE`).
#' @param strip_comments Logical; strip comment markers and `word/comments*.xml` parts (default `TRUE`).
#' @param strip_core_props Logical; strip `docProps/core.xml` and `docProps/app.xml` (default `TRUE`).
#' @param strip_hidden_text Logical; strip hidden `<w:vanish/>` runs (default `TRUE`).
#' @param detailed Logical; if `TRUE`, returns the full `SanitizeReport` list; if
#'   `FALSE` (default), returns the integer `total_removed` count.
#' @param redact_text_pii Logical; if `TRUE`, redacts common visible body-text PII
#'   (Singapore NRIC/FIN, email addresses, phone numbers, and US SSN) inside
#'   document text runs (default `FALSE`).
#' @param pii_pattern Optional scalar regular expression string for custom body-text
#'   PII redaction (default `""`, disabled).
#' @param pii_replacement Replacement string inserted for matched PII spans
#'   (default `"[REDACTED]"`).
#' @return Integer `total_removed` count (when `detailed = FALSE`) or named
#'   `SanitizeReport` list (when `detailed = TRUE`).
#' @export
rword_sanitize <- function(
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
) {
  if (!is.character(path) || length(path) != 1L || is.na(path) || !nzchar(path) || !file.exists(path)) {
    stop("`path` must point to an existing `.docx` file.", call. = FALSE)
  }
  if (!is.character(output_path) || length(output_path) != 1L || is.na(output_path) || !nzchar(output_path)) {
    stop("`output_path` must be a non-empty scalar character file path.", call. = FALSE)
  }
  raw <- rword_sanitize_docx_full(
    normalizePath(path, winslash = "/", mustWork = TRUE),
    output_path,
    isTRUE(strip_deletions),
    isTRUE(accept_insertions),
    isTRUE(strip_format_changes),
    isTRUE(strip_comments),
    isTRUE(strip_core_props),
    isTRUE(strip_hidden_text),
    isTRUE(redact_text_pii),
    .scalar_chr(pii_pattern, na_string = ""),
    .scalar_chr(pii_replacement, na_string = "[REDACTED]")
  )
  report <- jsonlite::fromJSON(raw, simplifyVector = TRUE)
  if (isTRUE(detailed)) {
    return(report)
  }
  as.integer(report$total_removed)
}

#' Run font-determinism and review-readiness preflight checks on a `.docx`
#'
#' Detects proprietary Windows fonts (Calibri, Cambria, Times New Roman, Arial,
#' Courier New, Consolas) and recommends exact metric-compatible open substitutes
#' (Carlito, Caladea, Liberation Serif/Sans/Mono, Inconsolata), plus unresolved
#' Track Changes, margin comments, broken bookmark references, and missing alt text.
#'
#' @param path Path to a `.docx` file.
#' @return An S3 `rword_preflight` object (named list with `ok`, counters, and `issues` `data.frame`).
#' @export
rword_preflight <- function(path) {
  if (!is.character(path) || length(path) != 1L || is.na(path) || !nzchar(path) || !file.exists(path)) {
    stop("`path` must point to an existing `.docx` file.", call. = FALSE)
  }
  raw <- rword_preflight_json(normalizePath(path, winslash = "/", mustWork = TRUE))
  report <- jsonlite::fromJSON(raw, simplifyVector = TRUE)
  if (is.null(report$issues) || length(report$issues) == 0L) {
    report$issues <- data.frame(
      severity = character(),
      category = character(),
      message = character(),
      recommendation = character(),
      stringsAsFactors = FALSE
    )
  } else {
    report$issues <- as.data.frame(report$issues, stringsAsFactors = FALSE)
  }
  class(report) <- "rword_preflight"
  report
}

#' Print a concise summary of an `rword_preflight` audit report
#'
#' @param x An `rword_preflight` object returned by `rword_preflight()`.
#' @param ... Additional arguments (unused).
#' @return Invisibly returns `x`.
#' @export
print.rword_preflight <- function(x, ...) {
  status <- if (isTRUE(x$ok)) "PASS" else "WARN"
  cnt <- function(val) if (is.null(val)) 0L else as.integer(val)
  cat(sprintf(
    "<rword_preflight [%s] fonts=%d redlines=%d comments=%d broken_refs=%d missing_alt=%d>\n",
    status,
    cnt(x$font_substitutions),
    cnt(x$unresolved_redlines),
    cnt(x$unresolved_comments),
    cnt(x$broken_refs),
    cnt(x$missing_alt_text)
  ))
  if (is.data.frame(x$issues) && nrow(x$issues) > 0L) {
    for (i in seq_len(nrow(x$issues))) {
      cat(sprintf(
        "  - [%s/%s] %s (%s)\n",
        x$issues$severity[[i]],
        x$issues$category[[i]],
        x$issues$message[[i]],
        x$issues$recommendation[[i]]
      ))
    }
  }
  invisible(x)
}
