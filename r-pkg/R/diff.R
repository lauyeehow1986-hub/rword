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
  norm_old <- as.character(.check_existing_file(old_docx))
  norm_new <- as.character(.check_existing_file(new_docx))
  .check_scalar_chr(output_docx, allow_blank = FALSE)
  .check_scalar_chr(author, allow_blank = FALSE)

  raw <- rword_diff_docx(
    norm_old,
    norm_new,
    as.character(fs::path_norm(output_docx)),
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
