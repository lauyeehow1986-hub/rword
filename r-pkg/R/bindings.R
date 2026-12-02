#' Append a live-linked statistical text region (`<w:sdt>` Content Control)
#'
#' Wraps computed R statistics in a tagged OOXML Content Control so subsequent
#' calls to `rword_refresh()` update ONLY the statistical region while leaving
#' reviewer prose edits, comments, and Track Changes untouched.
#'
#' @param doc An `rword_doc` object.
#' @param binding_id Unique identifier for this statistical region.
#' @param text Initial formatted statistic text (`NA` values are coerced to `""`).
#' @param alias Human-readable label shown on the Content Control in Word/WordCraft.
#' @return Invisibly returns `doc` for pipe chaining (`|>`).
#' @export
rword_add_bound_stat <- function(doc, binding_id, text, alias = binding_id) {
  .check_rword_doc(doc)
  bid <- .scalar_chr(binding_id, na_string = "")
  if (!nzchar(bid)) {
    stop("`binding_id` must be a non-empty scalar string.", call. = FALSE)
  }
  doc$add_bound_stat(
    bid,
    .scalar_chr(text, na_string = ""),
    .scalar_chr(alias, na_string = bid)
  )
  invisible(doc)
}

#' Append a live-linked tabular R object wrapped in `<w:sdt>`
#'
#' Converts `df` via [as_rword_table()] (supporting `data.frame`, `tibble`,
#' `gt`, `flextable`, and `knitr::kable`) and wraps the resulting WordprocessingML
#' table in a tagged Content Control.
#'
#' @param doc An `rword_doc` object.
#' @param binding_id Unique identifier for this bound table.
#' @param df A `data.frame`, `tbl_df`, `gt_tbl`, `flextable`, `knitr_kable`,
#'   or coercible tabular object.
#' @param alias Human-readable label for the Content Control.
#' @param na_string String used to replace `NA` values (default `""`).
#' @param ... Additional arguments passed to [as_rword_table()].
#' @return Invisibly returns `doc` for pipe chaining (`|>`).
#' @export
rword_add_bound_table <- function(doc, binding_id, df, alias = binding_id, na_string = "", ...) {
  .check_rword_doc(doc)
  bid <- .scalar_chr(binding_id, na_string = "")
  if (!nzchar(bid)) {
    stop("`binding_id` must be a non-empty scalar string.", call. = FALSE)
  }
  spec <- as_rword_table(df, na_string = na_string, ...)
  doc$add_bound_table_spec_json(
    bid,
    .scalar_chr(alias, na_string = bid),
    .table_spec_to_json(spec)
  )
  invisible(doc)
}

#' Surgically refresh bound `<w:sdt>` statistical regions in an existing `.docx`
#'
#' Updates ONLY matched Content Controls in `path` without modifying surrounding
#' prose, Track Changes, comments, themes, or media parts.
#'
#' @param path Path to an existing `.docx` file containing `rword` Content Controls.
#' @param bindings Named list mapping `binding_id` -> updated formatted text.
#' @param output_path Destination `.docx` path (defaults to updating `path` in-place).
#' @param na_string String used to replace `NA` or empty values (default `""`).
#' @return Integer count of matched Content Controls refreshed.
#' @export
rword_refresh <- function(path, bindings, output_path = path, na_string = "") {
  if (!is.character(path) || length(path) != 1L || is.na(path) || !nzchar(path) || !file.exists(path)) {
    stop("`path` must point to an existing `.docx` file.", call. = FALSE)
  }
  if (!is.character(output_path) || length(output_path) != 1L || is.na(output_path) || !nzchar(output_path)) {
    stop("`output_path` must be a non-empty scalar character file path.", call. = FALSE)
  }
  if (!is.list(bindings)) {
    stop("`bindings` must be a named list mapping binding IDs to text values.", call. = FALSE)
  }
  norm_path <- normalizePath(path, winslash = "/", mustWork = TRUE)
  if (length(bindings) == 0L) {
    norm_out <- normalizePath(output_path, winslash = "/", mustWork = FALSE)
    if (!identical(norm_path, norm_out)) {
      file.copy(norm_path, output_path, overwrite = TRUE)
    }
    return(0L)
  }
  bnames <- names(bindings)
  if (is.null(bnames) || anyNA(bnames) || any(!nzchar(bnames))) {
    stop("`bindings` must have non-empty names for every binding entry.", call. = FALSE)
  }
  na_fallback <- .scalar_chr(na_string, na_string = "")
  clean_bindings <- lapply(bindings, function(val) .scalar_chr(val, na_string = na_fallback))
  updates_json <- jsonlite::toJSON(clean_bindings, auto_unbox = TRUE)
  rword_refresh_text_json(
    norm_path,
    output_path,
    as.character(updates_json)
  )
}

#' Surgically refresh a bound `<w:sdt>` table control from an updated tabular object
#'
#' Converts `df` via [as_rword_table()] (supporting `data.frame`, `tibble`,
#' `gt`, `flextable`, and `knitr::kable`) and surgically updates the matched
#' Content Control in `path`.
#'
#' @param path Path to an existing `.docx` file.
#' @param binding_id Binding identifier used when creating the table with `rword_add_bound_table()`.
#' @param df Updated tabular object (`data.frame`, `tbl_df`, `gt_tbl`,
#'   `flextable`, `knitr_kable`, or coercible object).
#' @param output_path Destination `.docx` path (defaults to updating `path` in-place).
#' @param na_string String used to replace `NA` values (default `""`).
#' @param ... Additional arguments passed to [as_rword_table()].
#' @return Integer count of matched table controls refreshed.
#' @export
rword_refresh_table <- function(path, binding_id, df, output_path = path, na_string = "", ...) {
  if (!is.character(path) || length(path) != 1L || is.na(path) || !nzchar(path) || !file.exists(path)) {
    stop("`path` must point to an existing `.docx` file.", call. = FALSE)
  }
  if (!is.character(output_path) || length(output_path) != 1L || is.na(output_path) || !nzchar(output_path)) {
    stop("`output_path` must be a non-empty scalar character file path.", call. = FALSE)
  }
  bid <- .scalar_chr(binding_id, na_string = "")
  if (!nzchar(bid)) {
    stop("`binding_id` must be a non-empty scalar string.", call. = FALSE)
  }
  spec <- as_rword_table(df, na_string = na_string, ...)
  rword_refresh_table_spec_json(
    normalizePath(path, winslash = "/", mustWork = TRUE),
    output_path,
    bid,
    .table_spec_to_json(spec)
  )
}

#' Surgically refresh a bound `<w:sdt>` plot control with an updated image or plot object
#'
#' Embeds `image_path` (an existing `.png`, `.jpg`/`.jpeg`, or `.svg` file, or a
#' `ggplot` / plotting closure / printable plot object rendered automatically)
#' into `word/media/` and replaces ONLY the matching `<w:sdt>` Content Control
#' with `DrawingML` XML.
#'
#' @param path Path to an existing `.docx` file.
#' @param binding_id Binding identifier used for the plot Content Control.
#' @param image_path Path to the updated image file (`.png`, `.jpg`, `.jpeg`, or
#'   `.svg`), or a `ggplot` object, zero-argument plotting function, or printable
#'   plot object.
#' @param width_in Width in inches (exact EMU conversion: `width_in * 914400`).
#' @param height_in Height in inches (exact EMU conversion: `height_in * 914400`).
#' @param alias Human-readable label for the Content Control (defaults to `binding_id`).
#' @param alt_text Accessibility alternative text for `wp:docPr` (defaults to `alias`).
#' @param output_path Destination `.docx` path (defaults to updating `path` in-place).
#' @param dpi Resolution in DPI when `image_path` is a plot object (default `300`).
#' @param format Output format when `image_path` is a plot object (`"png"` or `"svg"`).
#' @return Integer count of matched plot controls refreshed.
#' @export
rword_refresh_plot <- function(
  path,
  binding_id,
  image_path,
  width_in = 6,
  height_in = 4,
  alias = binding_id,
  alt_text = alias,
  output_path = path,
  dpi = 300,
  format = c("png", "svg")
) {
  if (!is.character(path) || length(path) != 1L || is.na(path) || !nzchar(path) || !file.exists(path)) {
    stop("`path` must point to an existing `.docx` file.", call. = FALSE)
  }
  if (is.null(image_path)) {
    stop("`image_path` must be an existing image file path or a plot object.", call. = FALSE)
  }
  if (is.character(image_path)) {
    if (length(image_path) != 1L || is.na(image_path) || !nzchar(image_path) || !file.exists(image_path)) {
      stop("`image_path` must point to an existing image file.", call. = FALSE)
    }
    resolved_image_path <- normalizePath(image_path, winslash = "/", mustWork = TRUE)
  } else {
    format <- match.arg(format)
    rendered <- .render_plot_to_file(
      plot = image_path,
      width_in = width_in,
      height_in = height_in,
      dpi = dpi,
      format = format
    )
    on.exit({
      if (isTRUE(rendered$temporary) && file.exists(rendered$path)) {
        unlink(rendered$path, force = TRUE)
      }
    }, add = TRUE)
    resolved_image_path <- normalizePath(rendered$path, winslash = "/", mustWork = TRUE)
  }
  if (!is.character(output_path) || length(output_path) != 1L || is.na(output_path) || !nzchar(output_path)) {
    stop("`output_path` must be a non-empty scalar character file path.", call. = FALSE)
  }
  bid <- .scalar_chr(binding_id, na_string = "")
  if (!nzchar(bid)) {
    stop("`binding_id` must be a non-empty scalar string.", call. = FALSE)
  }
  if (!is.numeric(width_in) || length(width_in) != 1L || !is.finite(width_in) || width_in <= 0) {
    stop("`width_in` must be a finite positive number.", call. = FALSE)
  }
  if (!is.numeric(height_in) || length(height_in) != 1L || !is.finite(height_in) || height_in <= 0) {
    stop("`height_in` must be a finite positive number.", call. = FALSE)
  }
  width_emu <- as.numeric(width_in)[[1L]] * 914400
  height_emu <- as.numeric(height_in)[[1L]] * 914400
  al <- .scalar_chr(alias, na_string = bid)
  alt <- .scalar_chr(alt_text, na_string = al)

  rword_refresh_plot_file(
    normalizePath(path, winslash = "/", mustWork = TRUE),
    output_path,
    bid,
    al,
    resolved_image_path,
    width_emu,
    height_emu,
    alt
  )
}

#' Perform a surgical `<w:sdt>` mail merge across rows of a `data.frame`
#'
#' For each row of `data_df`, clones `template_docx`, surgically refreshes
#' `<w:sdt>` bindings matching column names via `rword_refresh()`, and optionally
#' exports each merged `.docx` to `.pdf` using `wordcraft-cli`.
#'
#' @param template_docx Path to the template `.docx` file containing `<w:sdt>` bindings.
#' @param data_df A `data.frame` whose columns correspond to `<w:sdt>` binding IDs.
#' @param output_dir Directory where merged output files are written (created if needed).
#' @param format Output format: `"docx"` (default) or `"pdf"`.
#' @param filename_col Optional column name in `data_df` used to derive per-row output
#'   filenames (sanitized against `[^A-Za-z0-9._-]`, falling back to `prefix` + row index).
#' @param prefix Filename prefix used when `filename_col` is `NULL` or sanitizes to empty
#'   (default `"merged_"`).
#' @param na_string String used to replace `NA` cells (default `""`).
#' @return A `data.frame` with columns `row`, `docx_path`, `output_path`, and `matched_bindings`.
#' @export
rword_mail_merge <- function(
  template_docx,
  data_df,
  output_dir,
  format = c("docx", "pdf"),
  filename_col = NULL,
  prefix = "merged_",
  na_string = ""
) {
  format <- match.arg(format)
  if (!is.character(template_docx) || length(template_docx) != 1L || is.na(template_docx) ||
      !nzchar(template_docx) || !file.exists(template_docx)) {
    stop("`template_docx` must point to an existing `.docx` file.", call. = FALSE)
  }
  if (!is.character(output_dir) || length(output_dir) != 1L || is.na(output_dir) || !nzchar(output_dir)) {
    stop("`output_dir` must be a non-empty scalar directory path.", call. = FALSE)
  }
  if (is.null(data_df)) {
    stop("`data_df` must be a data.frame or coercible tabular object.", call. = FALSE)
  }
  data_df <- as.data.frame(data_df, stringsAsFactors = FALSE)
  dir.create(output_dir, recursive = TRUE, showWarnings = FALSE)

  n <- nrow(data_df)
  if (n == 0L) {
    return(data.frame(
      row = integer(),
      docx_path = character(),
      output_path = character(),
      matched_bindings = integer(),
      stringsAsFactors = FALSE
    ))
  }

  na_fallback <- .scalar_chr(na_string, na_string = "")
  prefix_str <- .scalar_chr(prefix, na_string = "merged_")
  norm_template <- normalizePath(template_docx, winslash = "/", mustWork = TRUE)

  if (!is.null(filename_col)) {
    filename_col <- .scalar_chr(filename_col, na_string = "")
    if (!nzchar(filename_col) || !(filename_col %in% colnames(data_df))) {
      stop("`filename_col` must name an existing column in `data_df`.", call. = FALSE)
    }
  }

  col_names <- colnames(data_df)
  if (is.null(col_names)) {
    col_names <- paste0("V", seq_len(ncol(data_df)))
  }
  coerced_cols <- lapply(data_df, .coerce_vec_chr, na_string = na_fallback)
  names(coerced_cols) <- col_names

  docx_paths <- character(n)
  out_paths <- character(n)
  matched_counts <- integer(n)

  for (i in seq_len(n)) {
    if (!is.null(filename_col)) {
      raw_stem <- coerced_cols[[filename_col]][[i]]
      stem <- gsub("[^A-Za-z0-9._-]", "_", raw_stem)
      stem <- gsub("^[_.-]+|[_.-]+$", "", stem)
      if (!nzchar(stem)) {
        stem <- sprintf("%s%04d", prefix_str, i)
      }
    } else {
      stem <- sprintf("%s%04d", prefix_str, i)
    }

    row_docx <- file.path(output_dir, paste0(stem, ".docx"))
    row_bindings <- lapply(coerced_cols, function(col) col[[i]])
    matched <- if (length(row_bindings) > 0L) {
      rword_refresh(norm_template, row_bindings, output_path = row_docx, na_string = na_fallback)
    } else {
      file.copy(norm_template, row_docx, overwrite = TRUE)
      0L
    }

    out_path <- row_docx
    if (identical(format, "pdf")) {
      row_pdf <- file.path(output_dir, paste0(stem, ".pdf"))
      wordcraft_cli_export_pdf(row_docx, row_pdf, "standard")
      out_path <- row_pdf
    }

    docx_paths[[i]] <- row_docx
    out_paths[[i]] <- out_path
    matched_counts[[i]] <- as.integer(matched)
  }

  data.frame(
    row = seq_len(n),
    docx_path = docx_paths,
    output_path = out_paths,
    matched_bindings = matched_counts,
    stringsAsFactors = FALSE
  )
}
