# Internal tidyverse validation & column-flattening helpers -------------------

.as_rword_doc <- function(ptr) {
  class(ptr) <- c("rword_doc", "RwordDoc")
  ptr
}

.check_rword_doc <- function(doc, call = rlang::caller_env(), arg = rlang::caller_arg(doc)) {
  if (!inherits(doc, "RwordDoc") && !inherits(doc, "rword_doc")) {
    cli::cli_abort(
      c(
        "{.arg {arg}} must be an {.cls rword_doc} ({.cls RwordDoc}) object created by {.fn rword_new} or {.fn rword_read_docx}.",
        "x" = "You supplied {.obj_type_friendly {doc}}."
      ),
      call = call
    )
  }
  if (!identical(typeof(doc), "externalptr")) {
    cli::cli_abort(
      "{.arg {arg}} must be a valid external pointer to a Rust {.cls RwordDoc}.",
      call = call
    )
  }
  invisible(doc)
}

.check_scalar_chr <- function(
  x,
  arg = rlang::caller_arg(x),
  allow_empty = FALSE,
  allow_blank = TRUE,
  call = rlang::caller_env()
) {
  if (!rlang::is_string(x)) {
    cli::cli_abort(
      c(
        "{.arg {arg}} must be a single non-NA string.",
        "x" = "You supplied {.obj_type_friendly {x}}."
      ),
      call = call
    )
  }
  if (!isTRUE(allow_empty) && !nzchar(x)) {
    cli::cli_abort("{.arg {arg}} must be a non-empty string.", call = call)
  }
  if (!isTRUE(allow_blank) && !nzchar(trimws(x))) {
    cli::cli_abort("{.arg {arg}} must not be blank or whitespace-only.", call = call)
  }
  x[[1L]]
}

.check_existing_file <- function(path, arg = rlang::caller_arg(path), call = rlang::caller_env()) {
  .check_scalar_chr(path, arg = arg, allow_empty = FALSE, allow_blank = FALSE, call = call)
  if (!fs::file_exists(path)) {
    cli::cli_abort(
      c(
        "File specified by {.arg {arg}} does not exist.",
        "x" = "Path not found: {.path {path}}."
      ),
      call = call
    )
  }
  as.character(fs::path_abs(path))
}

.scalar_chr <- function(
  x,
  na_string = "",
  arg = rlang::caller_arg(x),
  call = rlang::caller_env()
) {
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
    cli::cli_abort("{.arg {arg}} must be a scalar value of length 1.", call = call)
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

.validate_max_rows <- function(max_rows, call = rlang::caller_env()) {
  mr <- tryCatch(
    vctrs::vec_cast(max_rows, integer(), x_arg = "max_rows", call = call),
    error = function(e) {
      cli::cli_abort(
        "{.arg max_rows} must be a positive scalar integer (>= 1).",
        parent = e,
        call = call
      )
    }
  )
  if (length(mr) != 1L || is.na(mr) || mr < 1L) {
    cli::cli_abort(
      "{.arg max_rows} must be a positive scalar integer (>= 1).",
      call = call
    )
  }
  mr
}

.select_df_columns <- function(df, cols_quo, call = rlang::caller_env()) {
  if (is.null(df)) {
    cli::cli_abort("{.arg data} must be a non-NULL tabular object.", call = call)
  }
  df_tbl <- if (is.data.frame(df)) {
    tibble::as_tibble(df)
  } else {
    tryCatch(
      tibble::as_tibble(as.data.frame(df, stringsAsFactors = FALSE)),
      error = function(e) {
        cli::cli_abort(
          "{.arg data} must be a {.cls data.frame} or coercible tabular object.",
          parent = e,
          call = call
        )
      }
    )
  }
  loc <- tidyselect::eval_select(cols_quo, data = df_tbl, error_call = call)
  if (length(loc) == 0L) {
    cli::cli_abort(
      "Column selection {.arg cols} must match at least one column.",
      call = call
    )
  }
  rlang::set_names(df_tbl[loc], names(loc))
}

.select_and_flatten_df <- function(df, cols_quo, na_string = "", call = rlang::caller_env()) {
  selected <- .select_df_columns(df, cols_quo, call = call)
  na_fallback <- .scalar_chr(na_string, na_string = "", call = call)
  headers <- colnames(selected)
  if (is.null(headers)) {
    headers <- paste0("V", seq_len(ncol(selected)))
  } else {
    headers <- as.character(headers)
    bad_hdr <- is.na(headers) | !nzchar(headers)
    if (any(bad_hdr)) {
      headers[bad_hdr] <- paste0("V", which(bad_hdr))
    }
  }
  cols_chr <- lapply(selected, .coerce_vec_chr, na_string = na_fallback)
  rows_flat <- if (nrow(selected) == 0L) {
    character()
  } else {
    as.character(t(do.call(cbind, cols_chr)))
  }
  list(
    headers = headers,
    rows_flat = rows_flat,
    n_cols = as.integer(length(headers))
  )
}

# Public Core Document API (Immutable Copy-on-Modify Semantics) ---------------

#' Create a new empty Word document (copy-on-modify Rust engine)
#'
#' Returns an immutable copy-on-write `rword_doc` (`RwordDoc`) handle backed by
#' Rust `Arc<Document>`. Branching a document (`draft_b <- base |> ...`) leaves
#' `base` unchanged, matching tidyverse / R copy-on-modify semantics.
#'
#' @return An `rword_doc` (`RwordDoc`) external pointer backed by `rword-ooxml`.
#' @export
rword_new <- function() {
  .as_rword_doc(RwordDoc$new())
}

#' Read an existing `.docx` file losslessly
#'
#' @param path Path to an existing `.docx` file.
#' @return An `rword_doc` (`RwordDoc`) object retaining untouched OPC parts for
#'   round-tripping.
#' @export
rword_read_docx <- function(path) {
  norm <- .check_existing_file(path)
  .as_rword_doc(RwordDoc$read_docx(norm))
}

#' Append a heading paragraph (copy-on-modify)
#'
#' @param doc An `rword_doc` (`RwordDoc`) object.
#' @param text Heading text (`NA` or empty values are coerced to `""`).
#' @param level Integer heading level from `1L` to `9L`.
#' @return A new `rword_doc` (`RwordDoc`) object with the heading appended.
#' @export
rword_add_heading <- function(doc, text, level = 1L) {
  .check_rword_doc(doc)
  lvl <- tryCatch(
    vctrs::vec_cast(level, integer(), x_arg = "level"),
    error = function(e) {
      cli::cli_abort(
        "{.arg level} must be an integer between 1 and 9, not {.val {level}}.",
        parent = e
      )
    }
  )
  if (length(lvl) != 1L || is.na(lvl) || lvl < 1L || lvl > 9L) {
    cli::cli_abort("{.arg level} must be an integer between 1 and 9, not {.val {level}}.")
  }
  txt <- .scalar_chr(text, na_string = "")
  .as_rword_doc(doc$add_heading(txt, lvl))
}

#' Append a styled paragraph (copy-on-modify)
#'
#' @param doc An `rword_doc` (`RwordDoc`) object.
#' @param text Paragraph text (`NA` or empty values are coerced to `""`).
#' @param bold Logical scalar; bold run styling.
#' @param italic Logical scalar; italic run styling.
#' @return A new `rword_doc` (`RwordDoc`) object with the paragraph appended.
#' @export
rword_add_paragraph <- function(doc, text, bold = FALSE, italic = FALSE) {
  .check_rword_doc(doc)
  txt <- .scalar_chr(text, na_string = "")
  .as_rword_doc(doc$add_paragraph(txt, rlang::is_true(bold), rlang::is_true(italic)))
}

#' Append a tabular R object as a native Word table (copy-on-modify S3 generic)
#'
#' Converts `data` via [as_rword_table()] (supporting `data.frame`, `tibble`,
#' `gt`, `flextable`, and `knitr::kable`) with `tidyselect` column selection and
#' renaming on data frames, and appends the resulting WordprocessingML table to
#' a new `rword_doc`. For backward compatibility, callers may also supply `df = ...`
#' via `...`.
#'
#' @param doc An `rword_doc` (`RwordDoc`) object.
#' @param data A `data.frame`, `tbl_df`, `gt_tbl`, `flextable`, `knitr_kable`,
#'   or coercible tabular object.
#' @param cols `<tidy-select>` Columns to include (and optionally rename) for
#'   `data.frame` / `tbl_df` / coercible objects. Defaults to `everything()`.
#' @param na_string String used to replace `NA` values (default `""`).
#' @param max_rows Positive integer row-guard parameter (default `1000L`).
#'   Enforced via SQL/DuckDB `LIMIT` pushdown for `tbl_lazy` and `duckplyr_df`
#'   inputs with a truncation warning when exceeded; in-memory data frames are
#'   not truncated.
#' @param ... Additional arguments passed to S3 methods or [as_rword_table()].
#' @return A new `rword_doc` (`RwordDoc`) object with the table appended.
#' @export
rword_add_table <- function(
  doc,
  data,
  cols = tidyselect::everything(),
  na_string = "",
  max_rows = 1000L,
  ...
) {
  .check_rword_doc(doc)
  if (missing(data)) {
    dots <- rlang::list2(...)
    if (!"df" %in% names(dots)) {
      cli::cli_abort("{.arg data} must be provided.")
    }
    df_val <- dots$df
    dots$df <- NULL
    return(rlang::inject(rword_add_table(
      doc = doc,
      data = df_val,
      cols = !!rlang::enquo(cols),
      na_string = na_string,
      max_rows = max_rows,
      !!!dots
    )))
  }
  UseMethod("rword_add_table", data)
}

#' @rdname rword_add_table
#' @export
rword_add_table.data.frame <- function(
  doc,
  data,
  cols = tidyselect::everything(),
  na_string = "",
  max_rows = 1000L,
  ...
) {
  .check_rword_doc(doc)
  .validate_max_rows(max_rows)
  selected <- .select_df_columns(data, rlang::enquo(cols))
  spec <- as_rword_table(selected, na_string = na_string, ...)
  .as_rword_doc(doc$add_table_spec_json(.table_spec_to_json(spec)))
}

#' Save an `rword_doc` to `.docx`
#'
#' @param doc An `rword_doc` (`RwordDoc`) object.
#' @param path Output `.docx` file path (parent directory must exist).
#' @return Invisibly returns normalized `fs_path`.
#' @export
rword_save <- function(doc, path) {
  .check_rword_doc(doc)
  .check_scalar_chr(path, allow_empty = FALSE, allow_blank = FALSE)
  out_path <- fs::path_norm(path)
  doc$save(as.character(out_path))
  invisible(out_path)
}

#' Inspect document statistics, bound controls, and estimated page count
#'
#' @param doc An `rword_doc` (`RwordDoc`) object.
#' @return A one-row `tibble` with `paragraphs`, `tables`, `bindings`, `words`,
#'   and `pages`.
#' @export
rword_stats <- function(doc) {
  .check_rword_doc(doc)
  tibble::as_tibble(doc$stats())
}

#' Print a concise summary of an `rword_doc` object
#'
#' @param x An `rword_doc` (`RwordDoc`) object created by `rword_new()` or
#'   `rword_read_docx()`.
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

#' @rdname print.rword_doc
#' @export
print.RwordDoc <- print.rword_doc
