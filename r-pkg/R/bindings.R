#' Append a live-linked statistical text region (`<w:sdt>` Content Control)
#'
#' Wraps computed R statistics in a tagged OOXML Content Control so subsequent
#' calls to `rword_refresh()` update ONLY the statistical region while leaving
#' reviewer prose edits, comments, and Track Changes untouched.
#'
#' @param doc An `rword_doc` (`RwordDoc`) object.
#' @param binding_id Unique identifier for this statistical region.
#' @param text Initial formatted statistic text (`NA` values are coerced to `""`).
#' @param alias Human-readable label shown on the Content Control in Word/WordCraft.
#' @return A new `rword_doc` (`RwordDoc`) object (copy-on-modify).
#' @export
rword_add_bound_stat <- function(doc, binding_id, text, alias = binding_id) {
  .check_rword_doc(doc)
  bid <- .check_scalar_chr(binding_id, allow_empty = FALSE, allow_blank = FALSE)
  txt <- .scalar_chr(text, na_string = "")
  al <- .scalar_chr(alias, na_string = bid)
  .as_rword_doc(doc$add_bound_stat(bid, txt, al))
}

#' Append a live-linked tabular R object wrapped in `<w:sdt>` (copy-on-modify S3 generic)
#'
#' Converts `data` via [as_rword_table()] (supporting `data.frame`, `tibble`,
#' `gt`, `flextable`, and `knitr::kable`) with `tidyselect` column selection and
#' renaming on data frames, and wraps the resulting WordprocessingML table in a
#' tagged Content Control in a new `rword_doc`. For backward compatibility, callers
#' may also supply `df = ...` via `...`.
#'
#' @param doc An `rword_doc` (`RwordDoc`) object.
#' @param binding_id Unique identifier for this bound table.
#' @param data A `data.frame`, `tbl_df`, `gt_tbl`, `flextable`, `knitr_kable`,
#'   or coercible tabular object.
#' @param cols `<tidy-select>` Columns to include (and optionally rename) for
#'   `data.frame` / `tbl_df` / coercible objects. Defaults to `everything()`.
#' @param alias Human-readable label for the Content Control (defaults to
#'   `binding_id`).
#' @param na_string String used to replace `NA` values (default `""`).
#' @param max_rows Positive integer row-guard parameter (default `1000L`).
#'   Enforced via SQL/DuckDB `LIMIT` pushdown for `tbl_lazy` and `duckplyr_df`
#'   inputs with a truncation warning when exceeded; in-memory data frames are
#'   not truncated.
#' @param ... Additional arguments passed to S3 methods or [as_rword_table()].
#' @return A new `rword_doc` (`RwordDoc`) object (copy-on-modify).
#' @export
rword_add_bound_table <- function(
  doc,
  binding_id,
  data,
  cols = tidyselect::everything(),
  alias = binding_id,
  na_string = "",
  max_rows = 1000L,
  ...
) {
  .check_rword_doc(doc)
  .check_scalar_chr(binding_id, allow_empty = FALSE, allow_blank = FALSE)
  if (missing(data)) {
    dots <- rlang::list2(...)
    if (!"df" %in% names(dots)) {
      cli::cli_abort("{.arg data} must be provided.")
    }
    df_val <- dots$df
    dots$df <- NULL
    return(rlang::inject(rword_add_bound_table(
      doc = doc,
      binding_id = binding_id,
      data = df_val,
      cols = !!rlang::enquo(cols),
      alias = alias,
      na_string = na_string,
      max_rows = max_rows,
      !!!dots
    )))
  }
  UseMethod("rword_add_bound_table", data)
}

#' @rdname rword_add_bound_table
#' @export
rword_add_bound_table.data.frame <- function(
  doc,
  binding_id,
  data,
  cols = tidyselect::everything(),
  alias = binding_id,
  na_string = "",
  max_rows = 1000L,
  ...
) {
  .check_rword_doc(doc)
  bid <- .check_scalar_chr(binding_id, allow_empty = FALSE, allow_blank = FALSE)
  .validate_max_rows(max_rows)
  al <- .scalar_chr(alias, na_string = bid)
  selected <- .select_df_columns(data, rlang::enquo(cols))
  spec <- as_rword_table(selected, na_string = na_string, ...)
  .as_rword_doc(doc$add_bound_table_spec_json(bid, al, .table_spec_to_json(spec)))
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
  norm_path <- .check_existing_file(path)
  .check_scalar_chr(output_path, allow_empty = FALSE, allow_blank = FALSE)
  if (!is.list(bindings)) {
    cli::cli_abort("{.arg bindings} must be a named list mapping binding IDs to text values.")
  }
  out_norm <- as.character(fs::path_norm(output_path))
  if (length(bindings) == 0L) {
    if (!identical(as.character(fs::path_norm(norm_path)), as.character(fs::path_norm(fs::path_abs(output_path))))) {
      fs::file_copy(norm_path, out_norm, overwrite = TRUE)
    }
    return(0L)
  }
  bnames <- names(bindings)
  if (is.null(bnames) || anyNA(bnames) || any(!nzchar(bnames))) {
    cli::cli_abort("{.arg bindings} must have non-empty names for every binding entry.")
  }
  na_fallback <- .scalar_chr(na_string, na_string = "")
  clean_bindings <- lapply(bindings, function(val) .scalar_chr(val, na_string = na_fallback))
  updates_json <- jsonlite::toJSON(clean_bindings, auto_unbox = TRUE)
  rword_refresh_text_json(
    norm_path,
    out_norm,
    as.character(updates_json)
  )
}

#' Surgically refresh a bound `<w:sdt>` table control from an updated tabular object
#'
#' Converts `data` via [as_rword_table()] (supporting `data.frame`, `tibble`,
#' `gt`, `flextable`, and `knitr::kable`) with `tidyselect` column selection and
#' renaming on data frames, and surgically updates the matched Content Control in
#' `path`. For backward compatibility, callers may also supply `df = ...` via `...`.
#'
#' @param path Path to an existing `.docx` file.
#' @param binding_id Binding identifier used when creating the table with
#'   `rword_add_bound_table()`.
#' @param data Updated tabular object (`data.frame`, `tbl_df`, `gt_tbl`,
#'   `flextable`, `knitr_kable`, or coercible object).
#' @param cols `<tidy-select>` Columns to include (and optionally rename) for
#'   `data.frame` / `tbl_df` / coercible objects. Defaults to `everything()`.
#' @param output_path Destination `.docx` path (defaults to updating `path` in-place).
#' @param na_string String used to replace `NA` values (default `""`).
#' @param max_rows Positive integer row-guard parameter (default `1000L`).
#'   Enforced via SQL/DuckDB `LIMIT` pushdown for `tbl_lazy` and `duckplyr_df`
#'   inputs with a truncation warning when exceeded; in-memory data frames are
#'   not truncated.
#' @param ... Additional arguments passed to [as_rword_table()].
#' @return Integer count of matched table controls refreshed.
#' @export
rword_refresh_table <- function(
  path,
  binding_id,
  data,
  cols = tidyselect::everything(),
  output_path = path,
  na_string = "",
  max_rows = 1000L,
  ...
) {
  if (missing(data)) {
    dots <- rlang::list2(...)
    if (!"df" %in% names(dots)) {
      cli::cli_abort("{.arg data} must be provided.")
    }
    df_val <- dots$df
    dots$df <- NULL
    return(rlang::inject(rword_refresh_table(
      path = path,
      binding_id = binding_id,
      data = df_val,
      cols = !!rlang::enquo(cols),
      output_path = output_path,
      na_string = na_string,
      max_rows = max_rows,
      !!!dots
    )))
  }

  norm_path <- .check_existing_file(path)
  .check_scalar_chr(output_path, allow_empty = FALSE, allow_blank = FALSE)
  bid <- .check_scalar_chr(binding_id, allow_empty = FALSE, allow_blank = FALSE)
  .validate_max_rows(max_rows)

  spec <- if (inherits(data, c("gt_tbl", "flextable", "knitr_kable"))) {
    as_rword_table(data, na_string = na_string, ...)
  } else if (inherits(data, c("tbl_lazy", "duckplyr_df"))) {
    materialized <- .materialize_for_word(data, cols_quo = rlang::enquo(cols), max_rows = max_rows)
    as_rword_table(materialized, na_string = na_string, ...)
  } else {
    selected <- .select_df_columns(data, rlang::enquo(cols))
    as_rword_table(selected, na_string = na_string, ...)
  }

  rword_refresh_table_spec_json(
    norm_path,
    as.character(fs::path_norm(output_path)),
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
  norm_path <- .check_existing_file(path)
  if (is.null(image_path)) {
    cli::cli_abort("{.arg image_path} must be an existing image file path or a plot object.")
  }
  if (is.character(image_path)) {
    resolved_image_path <- .check_existing_file(image_path)
  } else {
    format <- rlang::arg_match(format)
    rendered <- .render_plot_to_file(
      plot = image_path,
      width_in = width_in,
      height_in = height_in,
      dpi = dpi,
      format = format
    )
    withr::defer({
      if (isTRUE(rendered$temporary) && fs::file_exists(rendered$path)) {
        fs::file_delete(rendered$path)
      }
    })
    resolved_image_path <- as.character(fs::path_abs(rendered$path))
  }
  .check_scalar_chr(output_path, allow_empty = FALSE, allow_blank = FALSE)
  bid <- .check_scalar_chr(binding_id, allow_empty = FALSE, allow_blank = FALSE)
  if (!is.numeric(width_in) || length(width_in) != 1L || !is.finite(width_in) || width_in <= 0) {
    cli::cli_abort("{.arg width_in} must be a finite positive number.")
  }
  if (!is.numeric(height_in) || length(height_in) != 1L || !is.finite(height_in) || height_in <= 0) {
    cli::cli_abort("{.arg height_in} must be a finite positive number.")
  }
  width_emu <- as.numeric(width_in)[[1L]] * 914400
  height_emu <- as.numeric(height_in)[[1L]] * 914400
  al <- .scalar_chr(alias, na_string = bid)
  alt <- .scalar_chr(alt_text, na_string = al)

  rword_refresh_plot_file(
    norm_path,
    as.character(fs::path_norm(output_path)),
    bid,
    al,
    resolved_image_path,
    width_emu,
    height_emu,
    alt
  )
}

#' Perform a surgical `<w:sdt>` mail merge (including out-of-core DuckDB streaming)
#'
#' For each row of `data_df` (or `data`), clones `template_docx`, surgically
#' refreshes `<w:sdt>` bindings matching selected column names via
#' [rword_refresh()], and optionally exports each merged `.docx` to `.pdf`
#' using `wordcraft-cli`. For `tbl_lazy` (`dbplyr`/DuckDB) and `DBIResult`
#' inputs, rows are streamed out-of-core in chunks via `DBI::dbFetch()`.
#'
#' @param template_docx Path to the template `.docx` file containing `<w:sdt>` bindings.
#' @param data_df A `data.frame`, `tibble`, `duckplyr_df`, `tbl_lazy`, or `DBIResult`
#'   whose selected columns correspond to `<w:sdt>` binding IDs.
#' @param output_dir Directory where merged output files are written (created if needed).
#' @param format Output format: `"docx"` (default) or `"pdf"`.
#' @param filename_col Optional column name supplying per-row output filenames
#'   (sanitized against `[^A-Za-z0-9._-]`, falling back to `prefix` + row index).
#' @param prefix Filename prefix used when `filename_col` is `NULL` or sanitizes to empty
#'   (default `"merged_"`).
#' @param na_string String used to replace `NA` cells (default `""`).
#' @param cols `<tidy-select>` Columns mapped to `<w:sdt>` binding IDs. Defaults
#'   to `everything()`.
#' @param batch_size Positive integer number of rows fetched per DuckDB/DBI batch
#'   when streaming out-of-core (default `500L`).
#' @param data Optional alias for `data_df` used when `data_df` is omitted.
#' @return A `tibble` with columns `row`, `docx_path`, `output_path`, and `matched_bindings`.
#' @export
rword_mail_merge <- function(
  template_docx,
  data_df,
  output_dir,
  format = c("docx", "pdf"),
  filename_col = NULL,
  prefix = "merged_",
  na_string = "",
  cols = tidyselect::everything(),
  batch_size = 500L,
  data = NULL
) {
  format <- rlang::arg_match(format)
  norm_template <- .check_existing_file(template_docx)
  .check_scalar_chr(output_dir, allow_empty = FALSE, allow_blank = FALSE)
  call <- rlang::current_env()

  data_src <- if (missing(data_df)) data else data_df
  if (is.null(data_src)) {
    cli::cli_abort(
      "{.arg data_df} must be a {.cls data.frame}, {.cls tbl_lazy}, {.cls duckplyr_df}, or {.cls DBIResult}.",
      call = call
    )
  }

  batch_size_int <- tryCatch(
    vctrs::vec_cast(batch_size, integer(), x_arg = "batch_size", call = call),
    error = function(e) {
      cli::cli_abort(
        "{.arg batch_size} must be a positive scalar integer (>= 1).",
        parent = e,
        call = call
      )
    }
  )
  if (length(batch_size_int) != 1L || is.na(batch_size_int) || batch_size_int < 1L) {
    cli::cli_abort("{.arg batch_size} must be a positive scalar integer (>= 1).", call = call)
  }

  na_fallback <- .scalar_chr(na_string, na_string = "", call = call)
  prefix_str <- .scalar_chr(prefix, na_string = "merged_", call = call)

  if (!is.null(filename_col)) {
    filename_col <- .scalar_chr(filename_col, na_string = "", call = call)
    if (!nzchar(filename_col)) {
      cli::cli_abort("{.arg filename_col} must name an existing column in {.arg data_df}.", call = call)
    }
  }

  fs::dir_create(output_dir)
  cols_quo <- rlang::enquo(cols)

  empty_result <- function() {
    tibble::tibble(
      row = integer(),
      docx_path = character(),
      output_path = character(),
      matched_bindings = integer()
    )
  }

  process_chunk <- function(chunk_df, start_idx) {
    n_chunk <- nrow(chunk_df)
    if (n_chunk == 0L) {
      return(empty_result())
    }
    if (!is.null(filename_col) && !(filename_col %in% colnames(chunk_df))) {
      cli::cli_abort("{.arg filename_col} must name an existing column in {.arg data_df}.", call = call)
    }

    loc <- tidyselect::eval_select(cols_quo, data = chunk_df, error_call = call)
    if (ncol(chunk_df) > 0L && length(loc) == 0L) {
      cli::cli_abort("Column selection {.arg cols} must match at least one column.", call = call)
    }

    selected <- if (length(loc) > 0L) {
      rlang::set_names(chunk_df[loc], names(loc))
    } else {
      chunk_df
    }
    col_names <- colnames(selected)
    if (is.null(col_names)) {
      col_names <- paste0("V", seq_len(ncol(selected)))
    }
    coerced_cols <- lapply(selected, .coerce_vec_chr, na_string = na_fallback)
    names(coerced_cols) <- col_names

    stem_vec <- if (!is.null(filename_col)) {
      .coerce_vec_chr(chunk_df[[filename_col]], na_string = na_fallback)
    } else {
      NULL
    }

    docx_paths <- character(n_chunk)
    out_paths <- character(n_chunk)
    matched_counts <- integer(n_chunk)

    for (i in seq_len(n_chunk)) {
      row_idx <- start_idx + i - 1L
      if (!is.null(stem_vec)) {
        raw_stem <- stem_vec[[i]]
        stem <- gsub("[^A-Za-z0-9._-]", "_", raw_stem)
        stem <- gsub("^[_.-]+|[_.-]+$", "", stem)
        if (!nzchar(stem)) {
          stem <- as.character(glue::glue("{prefix_str}{sprintf('%04d', row_idx)}"))
        }
      } else {
        stem <- as.character(glue::glue("{prefix_str}{sprintf('%04d', row_idx)}"))
      }

      row_docx <- as.character(fs::path(output_dir, glue::glue("{stem}.docx")))
      row_bindings <- lapply(coerced_cols, function(col) col[[i]])
      matched <- if (length(row_bindings) > 0L) {
        rword_refresh(norm_template, row_bindings, output_path = row_docx, na_string = na_fallback)
      } else {
        fs::file_copy(norm_template, row_docx, overwrite = TRUE)
        0L
      }

      out_path <- row_docx
      if (identical(format, "pdf")) {
        row_pdf <- as.character(fs::path(output_dir, glue::glue("{stem}.pdf")))
        wordcraft_cli_export_pdf(row_docx, row_pdf, "standard")
        out_path <- row_pdf
      }

      docx_paths[[i]] <- row_docx
      out_paths[[i]] <- out_path
      matched_counts[[i]] <- as.integer(matched)
    }

    tibble::tibble(
      row = seq.int(start_idx, length.out = n_chunk),
      docx_path = docx_paths,
      output_path = out_paths,
      matched_bindings = matched_counts
    )
  }

  stream_dbi_result <- function(res) {
    logs <- list()
    row_cursor <- 1L
    repeat {
      chunk <- DBI::dbFetch(res, n = batch_size_int)
      if (nrow(chunk) == 0L) {
        break
      }
      logs[[length(logs) + 1L]] <- process_chunk(tibble::as_tibble(chunk), row_cursor)
      row_cursor <- row_cursor + nrow(chunk)
    }
    if (length(logs) == 0L) {
      return(empty_result())
    }
    rlang::exec(vctrs::vec_rbind, !!!logs)
  }

  if (inherits(data_src, "tbl_lazy")) {
    rlang::check_installed(
      c("DBI", "dbplyr"),
      reason = "to stream mail merge batches from a lazy database table.",
      call = call
    )
    con <- dbplyr::remote_con(data_src)
    sql <- as.character(dbplyr::sql_render(data_src))
    res <- DBI::dbSendQuery(con, sql)
    withr::defer(DBI::dbClearResult(res))
    return(stream_dbi_result(res))
  }

  if (inherits(data_src, "DBIResult")) {
    rlang::check_installed(
      "DBI",
      reason = "to stream mail merge batches from a DBI result set.",
      call = call
    )
    return(stream_dbi_result(data_src))
  }

  if (inherits(data_src, "duckplyr_df")) {
    rlang::check_installed("dplyr", reason = "to materialize duckplyr_df for mail merge.", call = call)
    data_src <- dplyr::collect(data_src)
  }

  tbl <- if (is.data.frame(data_src)) {
    tibble::as_tibble(data_src)
  } else {
    tryCatch(
      tibble::as_tibble(as.data.frame(data_src, stringsAsFactors = FALSE)),
      error = function(e) {
        cli::cli_abort(
          "{.arg data_df} must be a {.cls data.frame} or coercible tabular object.",
          parent = e,
          call = call
        )
      }
    )
  }

  process_chunk(tbl, 1L)
}
