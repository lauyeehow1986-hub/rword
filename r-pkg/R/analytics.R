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

.coerce_df_or_empty <- function(x, empty_fn, as_tibble = TRUE) {
  df <- if (is.null(x) || length(x) == 0L) {
    empty_fn()
  } else {
    as.data.frame(x, stringsAsFactors = FALSE)
  }
  if (isTRUE(as_tibble)) {
    tibble::as_tibble(df)
  } else {
    df
  }
}

#' Extract Track Changes (`<w:ins>`, `<w:del>`, formatting revisions) and comments
#'
#' When `format = "data.frame"` (default), returns a structured `tibble` of
#' revisions and threaded margin comments. When `format = "patch"`, generates a
#' unified diff patch targeting a `.qmd`/`.Rmd`/`.R` `source_path` (or `source_qmd`).
#'
#' @param path Path to a `.docx` file.
#' @param source_path Path to the `.qmd`/`.Rmd`/`.R` source file when `format = "patch"`.
#' @param format Output format: `"data.frame"` (default) or `"patch"`.
#' @param source_qmd Alias for `source_path` (for Quarto/R Markdown workflows).
#' @return A `tibble` of redline/comment events (when `format = "data.frame"`)
#'   or a parsed `RedlinePatch` list with `source_path`, `unified_diff`,
#'   `hunks_applied`, and `unresolved_notes` (when `format = "patch"`).
#' @export
rword_pull_redlines <- function(path,
                                source_path = NULL,
                                format = c("data.frame", "patch"),
                                source_qmd = source_path) {
  format <- rlang::arg_match(format)
  norm_docx <- as.character(.check_existing_file(path))

  if (identical(format, "patch")) {
    target_src <- if (!is.null(source_path)) source_path else source_qmd
    src_arg <- if (!is.null(source_path) || is.null(source_qmd)) "source_path" else "source_qmd"
    norm_src <- as.character(.check_existing_file(target_src, arg = src_arg))
    raw <- rword_pull_redlines_patch_json(norm_docx, norm_src)
    return(jsonlite::fromJSON(raw, simplifyVector = TRUE))
  }

  raw <- rword_pull_redlines_json(norm_docx)
  res <- jsonlite::fromJSON(raw, simplifyDataFrame = TRUE)
  .coerce_df_or_empty(res, .empty_redlines_df, as_tibble = TRUE)
}

#' Scan a batch of `.docx` files in parallel using Rust `rayon` + `regex`
#'
#' @param paths Character vector of `.docx` file paths.
#' @param pattern Optional regular expression pattern to count across documents.
#' @param details Logical; if `TRUE`, returns the full relational and columnar
#'   `CorpusScanBundle` list (`rows`, `summary_table`, `tables`, `redlines`,
#'   `bindings`, `regex_matches`). Defaults to `FALSE`.
#' @param as_tibble Logical; if `TRUE` (default), converts returned `data.frame`s
#'   to `tbl_df` tibbles.
#' @return A `tibble` (or `data.frame` when `as_tibble = FALSE`) of per-document
#'   counts and SHA-256 digests when `details = FALSE`, or a named
#'   `CorpusScanBundle` list when `details = TRUE`.
#' @export
rword_scan_corpus <- function(paths, pattern = "", details = FALSE, as_tibble = TRUE) {
  if (!is.character(paths) || anyNA(paths)) {
    cli::cli_abort("{.arg paths} must be a character vector without {.code NA} values.")
  }
  .check_scalar_chr(pattern, allow_empty = TRUE)

  norm_paths <- paths
  non_empty <- nzchar(paths)
  if (any(non_empty)) {
    norm_paths[non_empty] <- as.character(fs::path_norm(paths[non_empty]))
  }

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
    raw <- rword_scan_corpus_columnar_json(norm_paths, pattern, TRUE, TRUE, TRUE)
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
  raw <- rword_scan_corpus_json(norm_paths, pattern)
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
  norm_in <- as.character(.check_existing_file(path))
  .check_scalar_chr(output_path, allow_blank = FALSE)
  .check_scalar_chr(r_version, allow_blank = FALSE)
  .check_scalar_chr(source_note, allow_empty = TRUE)

  renv_sha <- ""
  if (!is.null(renv_lock_path)) {
    norm_renv <- as.character(.check_existing_file(renv_lock_path))
    renv_sha <- rword_file_sha256(norm_renv)
  }

  session_sha <- ""
  if (isTRUE(include_session_info)) {
    tmp_sess <- withr::local_tempfile(pattern = "rword_session_", fileext = ".txt")
    sess_lines <- utils::capture.output(utils::sessionInfo())
    writeLines(sess_lines, con = tmp_sess, useBytes = TRUE)
    session_sha <- rword_file_sha256(tmp_sess)
  }

  raw <- rword_seal_docx_with_env(
    norm_in,
    as.character(fs::path_norm(output_path)),
    r_version,
    source_note,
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
  norm <- as.character(.check_existing_file(path))
  raw <- rword_verify_seal_docx(norm)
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
  norm_in <- as.character(.check_existing_file(path))
  .check_scalar_chr(output_path, allow_blank = FALSE)

  raw <- rword_sanitize_docx_full(
    norm_in,
    as.character(fs::path_norm(output_path)),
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
#' @return An S3 `rword_preflight` object (named list with `ok`, counters, and `issues` `tibble`).
#' @export
rword_preflight <- function(path) {
  norm <- as.character(.check_existing_file(path))
  raw <- rword_preflight_json(norm)
  report <- jsonlite::fromJSON(raw, simplifyVector = TRUE)
  report$issues <- if (is.null(report$issues) || length(report$issues) == 0L) {
    tibble::tibble(
      severity = character(),
      category = character(),
      message = character(),
      recommendation = character()
    )
  } else {
    tibble::as_tibble(report$issues)
  }
  structure(report, class = "rword_preflight")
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
