#' Diff two `.docx` files and write native Word Track Changes
#'
#' Compares `old_docx` and `new_docx` at paragraph and word granularity and
#' writes a redlined `.docx` file to `output_docx` containing native OOXML
#' Track Changes (`<w:ins>` and `<w:del>`/`<w:delText>`) attributed to `author`.
#'
#' @param old_docx Path to the baseline `.docx` file.
#' @param new_docx Path to the revised `.docx` file.
#' @param output_docx Destination path for the redlined `.docx` output file.
#' @param author Revision author name recorded on `w:author` attributes (default `"rword"`).
#' @return A named list containing integer counts `insertions`, `deletions`,
#'   `unchanged_paragraphs`, `modified_paragraphs`, and `output_path`.
#' @export
rword_diff <- function(old_docx, new_docx, output_docx, author = "rword") {
  if (!is.character(old_docx) || length(old_docx) != 1L || is.na(old_docx) ||
      !nzchar(old_docx) || !file.exists(old_docx)) {
    stop("`old_docx` must point to an existing `.docx` file.", call. = FALSE)
  }
  if (!is.character(new_docx) || length(new_docx) != 1L || is.na(new_docx) ||
      !nzchar(new_docx) || !file.exists(new_docx)) {
    stop("`new_docx` must point to an existing `.docx` file.", call. = FALSE)
  }
  if (!is.character(output_docx) || length(output_docx) != 1L || is.na(output_docx) ||
      !nzchar(output_docx)) {
    stop("`output_docx` must be a non-empty scalar character file path.", call. = FALSE)
  }
  if (!is.character(author) || length(author) != 1L || is.na(author) ||
      !nzchar(trimws(author))) {
    stop("`author` must be a non-empty scalar character string.", call. = FALSE)
  }

  raw <- rword_diff_docx(
    normalizePath(old_docx, winslash = "/", mustWork = TRUE),
    normalizePath(new_docx, winslash = "/", mustWork = TRUE),
    output_docx,
    author
  )
  summary <- jsonlite::fromJSON(raw, simplifyVector = TRUE)

  list(
    insertions = as.integer(summary$insertions),
    deletions = as.integer(summary$deletions),
    unchanged_paragraphs = as.integer(summary$unchanged_paragraphs),
    modified_paragraphs = as.integer(summary$modified_paragraphs),
    output_path = output_docx
  )
}
