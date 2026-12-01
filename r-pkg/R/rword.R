.as_rword_doc <- function(ptr) {
  class(ptr) <- c("rword_doc", "RwordDoc")
  ptr
}

.check_rword_doc <- function(doc) {
  if (!inherits(doc, "RwordDoc") && !inherits(doc, "rword_doc")) {
    stop(
      "`doc` must be an `rword_doc` object created by `rword_new()` or `rword_read_docx()`.",
      call. = FALSE
    )
  }
  if (!identical(typeof(doc), "externalptr")) {
    stop("`doc` must be a valid external pointer to a Rust `RwordDoc`.", call. = FALSE)
  }
  invisible(doc)
}

.scalar_chr <- function(x, na_string = "", arg = deparse(substitute(x))) {
  na_fallback <- if (is.null(na_string) || length(na_string) == 0L) {
    ""
  } else {
    val_na <- as.character(na_string)[[1L]]
    if (is.na(val_na)) "" else val_na
  }
  if (is.null(x) || length(x) == 0L) {
    return(na_fallback)
  }
  if (length(x) != 1L) {
    stop("`", arg, "` must be a scalar value of length 1.", call. = FALSE)
  }
  if (inherits(x, "POSIXt")) {
    val <- if (is.na(x)) NA_character_ else format(x, "%Y-%m-%d %H:%M:%S")
  } else if (inherits(x, "Date")) {
    val <- if (is.na(x)) NA_character_ else format(x, "%Y-%m-%d")
  } else {
    val <- as.character(x)[[1L]]
  }
  if (is.na(val)) na_fallback else val
}

.coerce_vec_chr <- function(col, na_string = "") {
  na_fallback <- .scalar_chr(na_string, na_string = "")
  if (is.list(col)) {
    return(vapply(col, function(el) {
      if (is.null(el) || length(el) == 0L || all(is.na(el))) {
        na_fallback
      } else {
        vals <- as.character(el)
        vals[is.na(vals)] <- na_fallback
        paste(vals, collapse = ", ")
      }
    }, character(1L)))
  }
  na_idx <- is.na(col)
  if (is.factor(col)) {
    v <- as.character(col)
  } else if (inherits(col, "POSIXt")) {
    v <- format(col, "%Y-%m-%d %H:%M:%S")
  } else if (inherits(col, "Date")) {
    v <- format(col, "%Y-%m-%d")
  } else if (is.logical(col)) {
    v <- ifelse(col, "TRUE", "FALSE")
  } else {
    v <- as.character(col)
  }
  v <- as.character(v)
  v[na_idx | is.na(v)] <- na_fallback
  v
}

.flatten_df_for_rust <- function(df, na_string = "") {
  if (is.null(df)) {
    stop("`df` must be a data.frame or coercible tabular object.", call. = FALSE)
  }
  df <- as.data.frame(df, stringsAsFactors = FALSE)
  if (ncol(df) < 1L) {
    stop("`df` must have at least one column (`ncol(df) >= 1L`).", call. = FALSE)
  }
  na_fallback <- .scalar_chr(na_string, na_string = "")
  headers <- colnames(df)
  if (is.null(headers)) {
    headers <- paste0("V", seq_len(ncol(df)))
  } else {
    headers <- as.character(headers)
    bad_hdr <- is.na(headers) | !nzchar(headers)
    if (any(bad_hdr)) {
      headers[bad_hdr] <- paste0("V", which(bad_hdr))
    }
  }
  cols <- lapply(df, .coerce_vec_chr, na_string = na_fallback)
  rows_flat <- if (nrow(df) == 0L) {
    character()
  } else {
    as.character(t(do.call(cbind, cols)))
  }
  list(headers = headers, rows_flat = rows_flat, n_cols = as.integer(ncol(df)))
}

#' Create a new empty Word document (headless Rust engine)
#'
#' @return An `rword_doc` (`RwordDoc`) external pointer backed by `rword-ooxml`.
#' @export
rword_new <- function() {
  .as_rword_doc(RwordDoc$new())
}

#' Read an existing `.docx` file losslessly
#'
#' @param path Path to an existing `.docx` file.
#' @return An `rword_doc` (`RwordDoc`) object retaining untouched OPC parts for round-tripping.
#' @export
rword_read_docx <- function(path) {
  if (!is.character(path) || length(path) != 1L || is.na(path) || !nzchar(path) || !file.exists(path)) {
    stop("`path` must point to an existing `.docx` file.", call. = FALSE)
  }
  .as_rword_doc(RwordDoc$read_docx(normalizePath(path, winslash = "/", mustWork = TRUE)))
}

#' Append a heading paragraph
#'
#' @param doc An `rword_doc` object.
#' @param text Heading text.
#' @param level Integer heading level from 1 to 9.
#' @return Invisibly returns `doc` for pipe chaining (`|>`).
#' @export
rword_add_heading <- function(doc, text, level = 1L) {
  .check_rword_doc(doc)
  lvl <- suppressWarnings(as.integer(level)[[1L]])
  if (length(level) != 1L || is.na(lvl)) {
    stop("`level` must be a non-NA integer between 1 and 9.", call. = FALSE)
  }
  doc$add_heading(.scalar_chr(text, na_string = ""), lvl)
  invisible(doc)
}

#' Append a styled paragraph
#'
#' @param doc An `rword_doc` object.
#' @param text Paragraph text.
#' @param bold Logical; bold run styling.
#' @param italic Logical; italic run styling.
#' @return Invisibly returns `doc` for pipe chaining (`|>`).
#' @export
rword_add_paragraph <- function(doc, text, bold = FALSE, italic = FALSE) {
  .check_rword_doc(doc)
  doc$add_paragraph(.scalar_chr(text, na_string = ""), isTRUE(bold), isTRUE(italic))
  invisible(doc)
}

#' Append a tabular R object as a native Word table
#'
#' Converts `df` via [as_rword_table()] (supporting `data.frame`, `tibble`,
#' `gt`, `flextable`, and `knitr::kable`) and appends the resulting WordprocessingML
#' table to `doc`.
#'
#' @param doc An `rword_doc` object.
#' @param df A `data.frame`, `tbl_df`, `gt_tbl`, `flextable`, `knitr_kable`,
#'   or coercible tabular object.
#' @param na_string String used to replace `NA` values (default `""`).
#' @param ... Additional arguments passed to [as_rword_table()].
#' @return Invisibly returns `doc` for pipe chaining (`|>`).
#' @export
rword_add_table <- function(doc, df, na_string = "", ...) {
  .check_rword_doc(doc)
  spec <- as_rword_table(df, na_string = na_string, ...)
  doc$add_table_spec_json(.table_spec_to_json(spec))
  invisible(doc)
}

#' Save an `rword_doc` to `.docx`
#'
#' @param doc An `rword_doc` object.
#' @param path Output `.docx` file path.
#' @return Invisibly returns `path`.
#' @export
rword_save <- function(doc, path) {
  .check_rword_doc(doc)
  if (!is.character(path) || length(path) != 1L || is.na(path) || !nzchar(path)) {
    stop("`path` must be a non-empty scalar character file path.", call. = FALSE)
  }
  doc$save(path)
  invisible(path)
}

#' Inspect document statistics, bound controls, and estimated page count
#'
#' @param doc An `rword_doc` object.
#' @return Named list with `paragraphs`, `tables`, `bindings`, `words`, and `pages`.
#' @export
rword_stats <- function(doc) {
  .check_rword_doc(doc)
  doc$stats()
}

#' Print a concise summary of an `rword_doc` object
#'
#' @param x An `rword_doc` object created by `rword_new()` or `rword_read_docx()`.
#' @param ... Additional arguments (unused).
#' @return Invisibly returns `x`.
#' @export
print.rword_doc <- function(x, ...) {
  .check_rword_doc(x)
  st <- x$stats()
  cat(sprintf(
    "<rword_doc paragraphs=%d tables=%d bindings=%d words=%d pages=%d>\n",
    st$paragraphs, st$tables, st$bindings, st$words, st$pages
  ))
  invisible(x)
}
