.inches_to_twips <- function(inches, call = rlang::caller_env()) {
  vals <- suppressWarnings(as.numeric(inches))
  if (length(vals) == 0L || any(!is.finite(vals)) || any(vals <= 0)) {
    cli::cli_abort("{.arg inches} must contain finite positive numeric values.", call = call)
  }
  as.integer(pmax(1L, round(vals * 1440)))
}

.equal_twips_widths <- function(n_cols, total_twips = 9360L, call = rlang::caller_env()) {
  n <- suppressWarnings(as.integer(n_cols)[[1L]])
  if (is.na(n) || n < 1L) {
    cli::cli_abort("Table must have at least one column ({.code ncol >= 1L}).", call = call)
  }
  total <- as.integer(total_twips)[[1L]]
  base <- total %/% n
  rem <- total %% n
  widths <- rep.int(base, n)
  if (rem > 0L) {
    idx <- seq_len(rem)
    widths[idx] <- widths[idx] + 1L
  }
  as.integer(widths)
}

.normalize_hex_color <- function(col) {
  if (is.null(col) || length(col) == 0L) {
    return(NULL)
  }
  val <- trimws(as.character(col)[[1L]])
  if (is.na(val) || !nzchar(val)) {
    return(NULL)
  }
  low <- tolower(val)
  if (low %in% c("transparent", "none", "auto", "na")) {
    return(NULL)
  }
  if (grepl("^[0-9a-fA-F]{3}$", val) ||
      grepl("^[0-9a-fA-F]{6}$", val) ||
      grepl("^[0-9a-fA-F]{8}$", val)) {
    val <- paste0("#", val)
  }
  if (grepl("^#[0-9a-fA-F]{3}$", val)) {
    chars <- strsplit(substring(val, 2L), "", fixed = TRUE)[[1L]]
    val <- paste0("#", paste(rep(chars, each = 2L), collapse = ""))
  }
  rgba <- tryCatch(
    grDevices::col2rgb(val, alpha = TRUE),
    error = function(e) NULL
  )
  if (is.null(rgba) || nrow(rgba) < 4L || ncol(rgba) < 1L) {
    return(NULL)
  }
  if (as.integer(rgba[4L, 1L]) == 0L) {
    return(NULL)
  }
  sprintf(
    "%02X%02X%02X",
    as.integer(rgba[1L, 1L]),
    as.integer(rgba[2L, 1L]),
    as.integer(rgba[3L, 1L])
  )
}

.normalize_align <- function(val, default = "left") {
  if (is.null(val) || length(val) == 0L) {
    return(default)
  }
  s <- tolower(trimws(as.character(val)[[1L]]))
  if (is.na(s) || !nzchar(s)) {
    return(default)
  }
  switch(
    s,
    l = ,
    left = ,
    start = "left",
    c = ,
    center = ,
    centre = "center",
    r = ,
    right = ,
    end = "right",
    j = ,
    justify = ,
    both = "justify",
    default
  )
}

.rword_cell <- function(
  text = "",
  grid_span = 1L,
  shading_hex = NULL,
  align = "left",
  bold = FALSE,
  italic = FALSE,
  color_hex = NULL
) {
  txt <- if (is.null(text) || length(text) == 0L || is.na(text[[1L]])) {
    ""
  } else {
    as.character(text)[[1L]]
  }
  span <- suppressWarnings(as.integer(grid_span)[[1L]])
  if (is.na(span) || span < 1L) {
    span <- 1L
  }
  list(
    text = txt,
    grid_span = span,
    shading_hex = if (is.null(shading_hex)) NULL else as.character(shading_hex)[[1L]],
    align = if (is.null(align)) NULL else .normalize_align(align, default = NULL),
    bold = isTRUE(bold),
    italic = isTRUE(italic),
    color_hex = if (is.null(color_hex)) NULL else as.character(color_hex)[[1L]]
  )
}

.rword_row <- function(cells, is_header = FALSE, cant_split = is_header) {
  list(
    is_header = isTRUE(is_header),
    cant_split = isTRUE(cant_split),
    cells = cells
  )
}

.new_rword_table_spec <- function(
  column_widths_twips,
  rows,
  style_id = "TableGrid",
  call = rlang::caller_env()
) {
  widths <- as.integer(column_widths_twips)
  if (length(widths) < 1L || anyNA(widths) || any(widths < 1L)) {
    cli::cli_abort(
      "{.arg column_widths_twips} must contain at least one positive integer width.",
      call = call
    )
  }
  structure(
    list(
      style_id = as.character(style_id)[[1L]],
      column_widths_twips = widths,
      rows = rows
    ),
    class = "rword_table_spec"
  )
}

.table_spec_to_json <- function(spec, call = rlang::caller_env()) {
  if (!inherits(spec, "rword_table_spec")) {
    cli::cli_abort("{.arg spec} must be an {.cls rword_table_spec} object.", call = call)
  }
  payload <- unclass(spec)
  # Wrap widths in a list so length-1 vectors stay JSON arrays under auto_unbox = TRUE.
  payload$column_widths_twips <- as.list(as.integer(spec$column_widths_twips))
  as.character(jsonlite::toJSON(payload, auto_unbox = TRUE, null = "null"))
}

#' Convert a tabular R object to a canonical `rword_table_spec`
#'
#' Normalizes `data.frame`, `tibble`, `gt`, `flextable`, and `knitr::kable`
#' objects into a canonical WordprocessingML table specification ready for
#' serialization into Rust `rword-ooxml`.
#'
#' @param x A tabular object (`data.frame`, `tbl_df`, `gt_tbl`, `flextable`,
#'   `knitr_kable`, or coercible object).
#' @param na_string String used to replace `NA` values (default `""`).
#' @param ... Additional arguments passed to S3 methods.
#' @return An S3 object of class `"rword_table_spec"`.
#' @export
as_rword_table <- function(x, na_string = "", ...) {
  UseMethod("as_rword_table")
}

#' @rdname as_rword_table
#' @export
as_rword_table.default <- function(x, na_string = "", ...) {
  if (is.null(x)) {
    cli::cli_abort("{.arg x} must be a non-NULL tabular object.")
  }
  df <- tryCatch(
    as.data.frame(x, stringsAsFactors = FALSE),
    error = function(e) {
      cli::cli_abort(
        "{.arg x} must be a {.cls data.frame} or coercible tabular object.",
        parent = e
      )
    }
  )
  as_rword_table.data.frame(df, na_string = na_string, ...)
}

#' @rdname as_rword_table
#' @export
as_rword_table.data.frame <- function(x, na_string = "", ...) {
  if (!is.data.frame(x)) {
    cli::cli_abort("{.arg x} must be a {.cls data.frame}.")
  }
  ncols <- ncol(x)
  if (ncols < 1L) {
    cli::cli_abort("{.arg x} must have at least one column ({.code ncol(x) >= 1L}).")
  }
  na_fallback <- .scalar_chr(na_string, na_string = "")
  widths <- .equal_twips_widths(ncols, 9360L)

  headers <- colnames(x)
  if (is.null(headers)) {
    headers <- paste0("V", seq_len(ncols))
  } else {
    headers <- as.character(headers)
    bad_hdr <- is.na(headers) | !nzchar(headers)
    if (any(bad_hdr)) {
      headers[bad_hdr] <- paste0("V", which(bad_hdr))
    }
  }

  col_aligns <- vapply(
    x,
    function(col) if (is.numeric(col) || is.integer(col)) "right" else "left",
    character(1L)
  )

  header_cells <- lapply(seq_len(ncols), function(j) {
    .rword_cell(
      text = headers[[j]],
      grid_span = 1L,
      shading_hex = NULL,
      align = col_aligns[[j]],
      bold = TRUE,
      italic = FALSE,
      color_hex = NULL
    )
  })
  rows <- list(.rword_row(header_cells, is_header = TRUE, cant_split = TRUE))

  nrows <- nrow(x)
  if (nrows > 0L) {
    coerced_cols <- lapply(x, .coerce_vec_chr, na_string = na_fallback)
    for (r in seq_len(nrows)) {
      row_cells <- lapply(seq_len(ncols), function(j) {
        .rword_cell(
          text = coerced_cols[[j]][[r]],
          grid_span = 1L,
          shading_hex = NULL,
          align = col_aligns[[j]],
          bold = FALSE,
          italic = FALSE,
          color_hex = NULL
        )
      })
      rows[[length(rows) + 1L]] <- .rword_row(row_cells, is_header = FALSE, cant_split = FALSE)
    }
  }

  .new_rword_table_spec(widths, rows)
}

#' @rdname as_rword_table
#' @export
as_rword_table.tbl_df <- function(x, na_string = "", ...) {
  orig_names <- colnames(x)
  df <- as.data.frame(x, stringsAsFactors = FALSE, check.names = FALSE)
  if (!is.null(orig_names) && length(orig_names) == ncol(df)) {
    colnames(df) <- orig_names
  }
  as_rword_table.data.frame(df, na_string = na_string, ...)
}

.gt_label_to_chr <- function(lbl, na_string = "") {
  if (is.null(lbl) || length(lbl) == 0L) {
    return(na_string)
  }
  vals <- unlist(lbl, use.names = FALSE)
  if (length(vals) == 0L || all(is.na(vals))) {
    return(na_string)
  }
  vals <- as.character(vals)
  vals[is.na(vals)] <- ""
  paste(vals, collapse = "")
}

.gt_extract_cell_styles <- function(styles_df, vis_vars, nrows) {
  empty_grid <- list(
    shading = matrix(list(), nrow = nrows, ncol = length(vis_vars)),
    color = matrix(list(), nrow = nrows, ncol = length(vis_vars)),
    bold = matrix(FALSE, nrow = nrows, ncol = length(vis_vars)),
    italic = matrix(FALSE, nrow = nrows, ncol = length(vis_vars))
  )
  if (nrows < 1L || !is.data.frame(styles_df) || nrow(styles_df) == 0L) {
    return(empty_grid)
  }
  if (!all(c("locname", "colname", "rownum", "styles") %in% names(styles_df))) {
    return(empty_grid)
  }
  data_rows <- which(styles_df$locname == "data")
  for (idx in data_rows) {
    col_name <- as.character(styles_df$colname[[idx]])
    col_pos <- match(col_name, vis_vars)
    row_pos <- suppressWarnings(as.integer(styles_df$rownum[[idx]]))
    if (is.na(col_pos) || is.na(row_pos) || row_pos < 1L || row_pos > nrows) {
      next
    }
    st <- styles_df$styles[[idx]]
    if (!is.list(st)) {
      next
    }
    if (!is.null(st$cell_fill) && !is.null(st$cell_fill$color)) {
      hex <- .normalize_hex_color(st$cell_fill$color)
      if (!is.null(hex)) {
        empty_grid$shading[[row_pos, col_pos]] <- hex
      }
    }
    if (!is.null(st$cell_text)) {
      ct <- st$cell_text
      if (!is.null(ct$weight) && tolower(as.character(ct$weight)[[1L]]) %in% c("bold", "bolder")) {
        empty_grid$bold[[row_pos, col_pos]] <- TRUE
      }
      if (!is.null(ct$style) && tolower(as.character(ct$style)[[1L]]) == "italic") {
        empty_grid$italic[[row_pos, col_pos]] <- TRUE
      }
      if (!is.null(ct$color)) {
        hex <- .normalize_hex_color(ct$color)
        if (!is.null(hex)) {
          empty_grid$color[[row_pos, col_pos]] <- hex
        }
      }
    }
  }
  empty_grid
}

#' @rdname as_rword_table
#' @export
as_rword_table.gt_tbl <- function(x, na_string = "", ...) {
  rlang::check_installed("gt", reason = "to convert `gt_tbl` objects.")
  na_fallback <- .scalar_chr(na_string, na_string = "")
  data_df <- x[["_data"]]
  boxhead <- x[["_boxhead"]]
  spanners <- x[["_spanners"]]
  footnotes <- x[["_footnotes"]]
  stubhead <- x[["_stubhead"]]

  if (is.data.frame(boxhead) && nrow(boxhead) > 0L) {
    vis_mask <- boxhead$type %in% c("default", "stub")
    if (!any(vis_mask)) {
      vis_mask <- boxhead$type != "hidden"
    }
    vis_bh <- boxhead[vis_mask, , drop = FALSE]
  } else if (is.data.frame(data_df) && ncol(data_df) > 0L) {
    vis_bh <- data.frame(
      var = colnames(data_df),
      type = rep("default", ncol(data_df)),
      column_align = rep("left", ncol(data_df)),
      stringsAsFactors = FALSE
    )
    vis_bh$column_label <- as.list(colnames(data_df))
  } else {
    cli::cli_abort("{.cls gt_tbl} object has no visible columns.")
  }

  ncols <- nrow(vis_bh)
  if (ncols < 1L) {
    cli::cli_abort("{.cls gt_tbl} object has no visible columns.")
  }

  vis_vars <- as.character(vis_bh$var)
  vis_aligns <- vapply(vis_bh$column_align, .normalize_align, character(1L), default = "left")
  stub_lbl <- if (is.list(stubhead) && !is.null(stubhead$label)) {
    .gt_label_to_chr(stubhead$label, na_string = "")
  } else {
    ""
  }

  vis_labels <- vapply(seq_len(ncols), function(j) {
    lbl <- .gt_label_to_chr(vis_bh$column_label[[j]], na_string = "")
    if (identical(vis_vars[[j]], "__GT_ROWNAME_PRIVATE__") &&
        identical(lbl, "__GT_ROWNAME_PRIVATE__")) {
      stub_lbl
    } else {
      lbl
    }
  }, character(1L))

  widths <- .equal_twips_widths(ncols, 9360L)
  rows <- list()

  if (is.data.frame(spanners) && nrow(spanners) > 0L && "vars" %in% names(spanners)) {
    levels <- if ("spanner_level" %in% names(spanners)) {
      sort(unique(suppressWarnings(as.integer(spanners$spanner_level))), decreasing = TRUE)
    } else {
      1L
    }
    levels <- levels[!is.na(levels)]
    if (length(levels) == 0L) {
      levels <- 1L
    }
    for (lvl in levels) {
      sp_sub <- if ("spanner_level" %in% names(spanners)) {
        spanners[suppressWarnings(as.integer(spanners$spanner_level)) == lvl, , drop = FALSE]
      } else {
        spanners
      }
      if (nrow(sp_sub) == 0L) {
        next
      }
      col_sp_idx <- integer(ncols)
      for (s_i in seq_len(nrow(sp_sub))) {
        sp_vars <- as.character(unlist(sp_sub$vars[[s_i]], use.names = FALSE))
        matched_cols <- which(vis_vars %in% sp_vars)
        col_sp_idx[matched_cols] <- s_i
      }
      if (!any(col_sp_idx > 0L)) {
        next
      }
      sp_cells <- list()
      j <- 1L
      while (j <= ncols) {
        owner <- col_sp_idx[[j]]
        if (owner == 0L) {
          sp_cells[[length(sp_cells) + 1L]] <- .rword_cell(
            text = "",
            grid_span = 1L,
            shading_hex = NULL,
            align = "center",
            bold = TRUE,
            italic = FALSE,
            color_hex = NULL
          )
          j <- j + 1L
        } else {
          k <- j
          while (k + 1L <= ncols && col_sp_idx[[k + 1L]] == owner) {
            k <- k + 1L
          }
          span_len <- as.integer(k - j + 1L)
          sp_lbl <- .gt_label_to_chr(sp_sub$spanner_label[[owner]], na_string = "")
          sp_cells[[length(sp_cells) + 1L]] <- .rword_cell(
            text = sp_lbl,
            grid_span = span_len,
            shading_hex = NULL,
            align = "center",
            bold = TRUE,
            italic = FALSE,
            color_hex = NULL
          )
          j <- k + 1L
        }
      }
      rows[[length(rows) + 1L]] <- .rword_row(sp_cells, is_header = TRUE, cant_split = TRUE)
    }
  }

  hdr_cells <- lapply(seq_len(ncols), function(j) {
    .rword_cell(
      text = vis_labels[[j]],
      grid_span = 1L,
      shading_hex = NULL,
      align = vis_aligns[[j]],
      bold = TRUE,
      italic = FALSE,
      color_hex = NULL
    )
  })
  rows[[length(rows) + 1L]] <- .rword_row(hdr_cells, is_header = TRUE, cant_split = TRUE)

  nrows <- if (is.data.frame(data_df)) nrow(data_df) else 0L
  if (nrows > 0L) {
    col_texts <- lapply(vis_vars, function(vname) {
      raw_col <- if (vname %in% names(data_df)) data_df[[vname]] else rep(NA_character_, nrows)
      extracted <- tryCatch(
        do.call(gt::extract_cells, list(data = x, columns = vname)),
        error = function(e) NULL
      )
      if (is.null(extracted) || length(extracted) != nrows) {
        return(.coerce_vec_chr(raw_col, na_string = na_fallback))
      }
      vals <- as.character(extracted)
      na_mask <- is.na(vals) | (is.na(raw_col) & vals == "NA")
      vals[na_mask] <- na_fallback
      vals
    })
    style_grid <- .gt_extract_cell_styles(x[["_styles"]], vis_vars, nrows)

    for (r in seq_len(nrows)) {
      body_cells <- lapply(seq_len(ncols), function(j) {
        shd <- style_grid$shading[[r, j]]
        col_hex <- style_grid$color[[r, j]]
        .rword_cell(
          text = col_texts[[j]][[r]],
          grid_span = 1L,
          shading_hex = if (length(shd) == 0L) NULL else shd,
          align = vis_aligns[[j]],
          bold = isTRUE(style_grid$bold[[r, j]]),
          italic = isTRUE(style_grid$italic[[r, j]]),
          color_hex = if (length(col_hex) == 0L) NULL else col_hex
        )
      })
      rows[[length(rows) + 1L]] <- .rword_row(body_cells, is_header = FALSE, cant_split = FALSE)
    }
  }

  if (is.data.frame(footnotes) && nrow(footnotes) > 0L && "footnotes" %in% names(footnotes)) {
    fn_texts <- vapply(footnotes$footnotes, .gt_label_to_chr, character(1L), na_string = "")
    fn_texts <- unique(fn_texts[nzchar(trimws(fn_texts))])
    for (fn_txt in fn_texts) {
      rows[[length(rows) + 1L]] <- .rword_row(
        cells = list(.rword_cell(
          text = fn_txt,
          grid_span = ncols,
          shading_hex = NULL,
          align = "left",
          bold = FALSE,
          italic = TRUE,
          color_hex = NULL
        )),
        is_header = FALSE,
        cant_split = FALSE
      )
    }
  }

  .new_rword_table_spec(widths, rows)
}

.ft_mat_val <- function(mat, r, c, default = NULL) {
  if (is.null(mat)) {
    return(default)
  }
  d <- dim(mat)
  if (is.null(d) || length(d) != 2L || r > d[[1L]] || c > d[[2L]]) {
    return(default)
  }
  val <- mat[r, c]
  if (is.list(val)) {
    val <- val[[1L]]
  }
  if (is.null(val) || length(val) == 0L || is.na(val[[1L]])) {
    return(default)
  }
  val[[1L]]
}

.ft_cell_text <- function(part, r, c, col_keys, na_fallback) {
  content_data <- part$content$data
  txt <- ""
  has_txt <- FALSE
  d <- dim(content_data)
  if (!is.null(content_data) && !is.null(d) && length(d) == 2L && r <= d[[1L]] && c <= d[[2L]]) {
    cell_obj <- content_data[r, c][[1L]]
    if (is.data.frame(cell_obj) && "txt" %in% names(cell_obj)) {
      chunks <- as.character(cell_obj$txt)
      if (length(chunks) == 0L || all(is.na(chunks))) {
        txt <- na_fallback
      } else {
        chunks[is.na(chunks)] <- na_fallback
        txt <- paste(chunks, collapse = "")
      }
      has_txt <- TRUE
    } else if (!is.null(cell_obj)) {
      txt <- .scalar_chr(cell_obj, na_string = na_fallback)
      has_txt <- TRUE
    }
  }
  if (!has_txt && !is.null(part$dataset) && is.data.frame(part$dataset) && r <= nrow(part$dataset)) {
    key <- if (c <= length(col_keys)) col_keys[[c]] else NULL
    if (!is.null(key) && key %in% names(part$dataset)) {
      txt <- .scalar_chr(part$dataset[[key]][[r]], na_string = na_fallback)
      has_txt <- TRUE
    }
  }
  if (identical(txt, "") && nzchar(na_fallback) && !is.null(part$dataset) &&
      is.data.frame(part$dataset) && r <= nrow(part$dataset) && c <= length(col_keys)) {
    key <- col_keys[[c]]
    if (key %in% names(part$dataset) && is.na(part$dataset[[key]][[r]])) {
      txt <- na_fallback
    }
  }
  txt
}

.extract_flextable_part_rows <- function(part, is_header_part, col_keys, na_fallback) {
  if (is.null(part) || is.null(part$content)) {
    return(list())
  }
  nr <- suppressWarnings(as.integer(part$content$nrow)[[1L]])
  nc <- suppressWarnings(as.integer(part$content$ncol)[[1L]])
  if (is.na(nr) || nr < 1L || is.na(nc) || nc < 1L) {
    return(list())
  }

  spans_rows <- if (!is.null(part$spans)) part$spans$rows else NULL
  bg_mat <- if (!is.null(part$styles$cells$background.color)) part$styles$cells$background.color$data else NULL
  align_mat <- if (!is.null(part$styles$pars$text.align)) part$styles$pars$text.align$data else NULL
  bold_mat <- if (!is.null(part$styles$text$bold)) part$styles$text$bold$data else NULL
  italic_mat <- if (!is.null(part$styles$text$italic)) part$styles$text$italic$data else NULL
  color_mat <- if (!is.null(part$styles$text$color)) part$styles$text$color$data else NULL

  out_rows <- vector("list", nr)
  for (r in seq_len(nr)) {
    cells <- list()
    for (c in seq_len(nc)) {
      span_val <- suppressWarnings(as.integer(.ft_mat_val(spans_rows, r, c, default = 1L)))
      if (is.na(span_val)) {
        span_val <- 1L
      }
      if (span_val == 0L) {
        next
      }
      grid_span <- max(1L, span_val)
      txt <- .ft_cell_text(part, r, c, col_keys, na_fallback)
      shd <- .normalize_hex_color(.ft_mat_val(bg_mat, r, c, default = NA_character_))
      alg <- .normalize_align(.ft_mat_val(align_mat, r, c, default = "left"), default = "left")
      bld <- isTRUE(.ft_mat_val(bold_mat, r, c, default = is_header_part))
      itl <- isTRUE(.ft_mat_val(italic_mat, r, c, default = FALSE))
      col_hex <- .normalize_hex_color(.ft_mat_val(color_mat, r, c, default = NA_character_))

      cells[[length(cells) + 1L]] <- .rword_cell(
        text = txt,
        grid_span = grid_span,
        shading_hex = shd,
        align = alg,
        bold = bld,
        italic = itl,
        color_hex = col_hex
      )
    }
    out_rows[[r]] <- .rword_row(
      cells = cells,
      is_header = is_header_part,
      cant_split = is_header_part
    )
  }
  out_rows
}

#' @rdname as_rword_table
#' @export
as_rword_table.flextable <- function(x, na_string = "", ...) {
  rlang::check_installed("flextable", reason = "to convert `flextable` objects.")
  na_fallback <- .scalar_chr(na_string, na_string = "")
  col_keys <- as.character(x$col_keys)
  ncols <- length(col_keys)
  if (ncols < 1L && !is.null(x$body$content$ncol)) {
    ncols <- as.integer(x$body$content$ncol)[[1L]]
    col_keys <- paste0("V", seq_len(ncols))
  }
  if (ncols < 1L) {
    cli::cli_abort("{.cls flextable} object has no columns.")
  }

  cw <- x$body$colwidths
  if (is.null(cw) || length(cw) != ncols || any(!is.finite(cw)) || any(cw <= 0)) {
    cw <- x$header$colwidths
  }
  widths <- if (!is.null(cw) && length(cw) == ncols && all(is.finite(cw)) && all(cw > 0)) {
    .inches_to_twips(cw)
  } else {
    .equal_twips_widths(ncols, 9360L)
  }

  rows <- c(
    .extract_flextable_part_rows(x$header, is_header_part = TRUE, col_keys = col_keys, na_fallback = na_fallback),
    .extract_flextable_part_rows(x$body, is_header_part = FALSE, col_keys = col_keys, na_fallback = na_fallback),
    .extract_flextable_part_rows(x$footer, is_header_part = FALSE, col_keys = col_keys, na_fallback = na_fallback)
  )

  .new_rword_table_spec(widths, rows)
}

.split_kable_pipe_row <- function(line) {
  s <- trimws(line)
  if (startsWith(s, "|")) {
    s <- substring(s, 2L)
  }
  if (endsWith(s, "|")) {
    s <- substring(s, 1L, nchar(s) - 1L)
  }
  parts <- strsplit(s, "\\|", perl = TRUE)[[1L]]
  trimws(parts)
}

.parse_kable_pipe <- function(lines, na_fallback, call = rlang::caller_env()) {
  non_empty <- lines[nzchar(trimws(lines))]
  if (length(non_empty) == 0L) {
    cli::cli_abort("{.cls knitr_kable} pipe table contains no rows.", call = call)
  }
  parsed <- lapply(non_empty, .split_kable_pipe_row)
  is_sep <- vapply(parsed, function(cells) {
    length(cells) > 0L && all(grepl("^:?-{1,}:?$", cells))
  }, logical(1L))

  sep_idx <- which(is_sep)
  if (length(sep_idx) > 0L) {
    sep_pos <- sep_idx[[1L]]
    sep_cells <- parsed[[sep_pos]]
    col_aligns <- vapply(sep_cells, function(tok) {
      if (grepl("^:-+:$", tok)) {
        "center"
      } else if (grepl("^-+:$", tok)) {
        "right"
      } else {
        "left"
      }
    }, character(1L))
    hdr_rows <- if (sep_pos > 1L) parsed[seq_len(sep_pos - 1L)] else list()
    body_rows <- if (sep_pos < length(parsed)) parsed[(sep_pos + 1L):length(parsed)] else list()
    body_rows <- body_rows[!is_sep[(sep_pos + 1L):length(parsed)]]
  } else {
    col_aligns <- rep("left", length(parsed[[1L]]))
    hdr_rows <- parsed[1L]
    body_rows <- if (length(parsed) > 1L) parsed[-1L] else list()
  }

  ncols <- max(c(length(col_aligns), vapply(parsed, length, integer(1L))))
  if (length(col_aligns) < ncols) {
    col_aligns <- c(col_aligns, rep("left", ncols - length(col_aligns)))
  }

  make_row <- function(vec, is_hdr) {
    if (length(vec) < ncols) {
      vec <- c(vec, rep("", ncols - length(vec)))
    }
    cells <- lapply(seq_len(ncols), function(j) {
      txt <- if (is.na(vec[[j]])) na_fallback else vec[[j]]
      .rword_cell(
        text = txt,
        grid_span = 1L,
        shading_hex = NULL,
        align = col_aligns[[j]],
        bold = is_hdr,
        italic = FALSE,
        color_hex = NULL
      )
    })
    .rword_row(cells, is_header = is_hdr, cant_split = is_hdr)
  }

  rows <- c(
    lapply(hdr_rows, make_row, is_hdr = TRUE),
    lapply(body_rows, make_row, is_hdr = FALSE)
  )
  .new_rword_table_spec(.equal_twips_widths(ncols, 9360L, call = call), rows, call = call)
}

.parse_kable_simple <- function(lines, na_fallback, call = rlang::caller_env()) {
  non_empty <- lines[nzchar(trimws(lines))]
  ruler_mask <- grepl("^\\s*-+(\\s+-+)*\\s*$", non_empty)
  ruler_idx <- which(ruler_mask)
  if (length(ruler_idx) == 0L) {
    cli::cli_abort("Could not locate column ruler in {.val simple} kable output.", call = call)
  }
  ruler_pos <- ruler_idx[[1L]]
  ruler <- non_empty[[ruler_pos]]
  m <- gregexpr("-+", ruler)[[1L]]
  starts <- as.integer(m)
  lens <- attr(m, "match.length")
  ends <- starts + lens - 1L
  ncols <- length(starts)
  max_len <- max(c(nchar(non_empty), ends))
  ends[[ncols]] <- max(ends[[ncols]], max_len)

  slice_row <- function(line) {
    padded <- if (nchar(line) < max_len) {
      paste0(line, paste(rep(" ", max_len - nchar(line)), collapse = ""))
    } else {
      line
    }
    vapply(seq_len(ncols), function(j) {
      val <- trimws(substr(padded, starts[[j]], ends[[j]]))
      if (is.na(val)) na_fallback else val
    }, character(1L))
  }

  hdr_lines <- if (ruler_pos > 1L) non_empty[seq_len(ruler_pos - 1L)] else character()
  body_idx <- if (ruler_pos < length(non_empty)) (ruler_pos + 1L):length(non_empty) else integer()
  body_idx <- body_idx[!ruler_mask[body_idx]]
  body_lines <- non_empty[body_idx]

  hdr_mat <- lapply(hdr_lines, slice_row)
  body_mat <- lapply(body_lines, slice_row)

  col_aligns <- vapply(seq_len(ncols), function(j) {
    vals <- vapply(body_mat, `[[`, character(1L), j)
    vals <- vals[nzchar(vals)]
    if (length(vals) > 0L && all(grepl("^[-+]?[0-9]+(\\.[0-9]+)?$", vals))) {
      "right"
    } else {
      "left"
    }
  }, character(1L))

  make_row <- function(vec, is_hdr) {
    cells <- lapply(seq_len(ncols), function(j) {
      .rword_cell(
        text = vec[[j]],
        grid_span = 1L,
        shading_hex = NULL,
        align = col_aligns[[j]],
        bold = is_hdr,
        italic = FALSE,
        color_hex = NULL
      )
    })
    .rword_row(cells, is_header = is_hdr, cant_split = is_hdr)
  }

  rows <- c(
    lapply(hdr_mat, make_row, is_hdr = TRUE),
    lapply(body_mat, make_row, is_hdr = FALSE)
  )
  .new_rword_table_spec(.equal_twips_widths(ncols, 9360L, call = call), rows, call = call)
}

.parse_kable_html <- function(lines, na_fallback, call = rlang::caller_env()) {
  rlang::check_installed("xml2", reason = "to parse HTML `knitr_kable` tables.", call = call)
  doc <- xml2::read_html(paste(lines, collapse = "\n"))
  tr_nodes <- xml2::xml_find_all(doc, ".//tr")
  if (length(tr_nodes) == 0L) {
    cli::cli_abort("HTML {.cls knitr_kable} contains no {.code <tr>} rows.", call = call)
  }

  rows <- vector("list", length(tr_nodes))
  row_col_counts <- integer(length(tr_nodes))

  for (r in seq_along(tr_nodes)) {
    tr <- tr_nodes[[r]]
    cell_nodes <- xml2::xml_find_all(tr, "./th|./td")
    in_thead <- length(xml2::xml_find_all(tr, "./ancestor::thead")) > 0L
    cell_names <- xml2::xml_name(cell_nodes)
    is_hdr <- in_thead || (length(cell_names) > 0L && all(cell_names == "th"))

    cells <- lapply(seq_along(cell_nodes), function(j) {
      node <- cell_nodes[[j]]
      txt <- trimws(xml2::xml_text(node))
      if (is.na(txt)) {
        txt <- na_fallback
      }
      span <- suppressWarnings(as.integer(xml2::xml_attr(node, "colspan")))
      if (is.na(span) || span < 1L) {
        span <- 1L
      }
      style_attr <- xml2::xml_attr(node, "style")
      alg <- "left"
      if (!is.na(style_attr) && nzchar(style_attr)) {
        m <- regexec("text-align\\s*:\\s*([A-Za-z]+)", style_attr, ignore.case = TRUE)
        reg <- regmatches(style_attr, m)[[1L]]
        if (length(reg) >= 2L) {
          alg <- .normalize_align(reg[[2L]], default = "left")
        }
      }
      .rword_cell(
        text = txt,
        grid_span = span,
        shading_hex = NULL,
        align = alg,
        bold = identical(cell_names[[j]], "th") || is_hdr,
        italic = FALSE,
        color_hex = NULL
      )
    })

    row_col_counts[[r]] <- sum(vapply(cells, function(cl) cl$grid_span, integer(1L)))
    rows[[r]] <- .rword_row(cells, is_header = is_hdr, cant_split = is_hdr)
  }

  ncols <- max(1L, max(row_col_counts))
  .new_rword_table_spec(.equal_twips_widths(ncols, 9360L, call = call), rows, call = call)
}

#' @rdname as_rword_table
#' @export
as_rword_table.knitr_kable <- function(x, na_string = "", ...) {
  na_fallback <- .scalar_chr(na_string, na_string = "")
  lines <- unlist(strsplit(as.character(x), "\r?\n", perl = TRUE), use.names = FALSE)
  fmt <- attr(x, "format")
  if (is.null(fmt)) {
    fmt <- ""
  }
  fmt <- tolower(as.character(fmt)[[1L]])

  if (identical(fmt, "html") || any(grepl("<table\\b", lines, ignore.case = TRUE))) {
    return(.parse_kable_html(lines, na_fallback))
  }
  if (fmt %in% c("pipe", "markdown") || any(grepl("^\\s*\\|.*\\|\\s*$", lines))) {
    return(.parse_kable_pipe(lines, na_fallback))
  }
  .parse_kable_simple(lines, na_fallback)
}

#' Print a concise summary of an `rword_table_spec` object
#'
#' @param x An `rword_table_spec` object created by [as_rword_table()].
#' @param ... Additional arguments (unused).
#' @return Invisibly returns `x`.
#' @export
print.rword_table_spec <- function(x, ...) {
  n_rows <- length(x$rows)
  n_cols <- length(x$column_widths_twips)
  style_id <- if (is.null(x$style_id)) "TableGrid" else x$style_id
  cat(sprintf("<rword_table_spec rows=%d cols=%d style=%s>\n", n_rows, n_cols, style_id))
  invisible(x)
}

.is_default_cols_quo <- function(cols_quo, is_missing) {
  if (isTRUE(is_missing)) {
    return(TRUE)
  }
  expr <- rlang::quo_get_expr(cols_quo)
  identical(expr, quote(tidyselect::everything())) ||
    identical(expr, quote(everything()))
}

# S3 methods for rword_add_table() --------------------------------------------

#' @rdname rword_add_table
#' @export
rword_add_table.gt_tbl <- function(
  doc,
  data,
  cols = tidyselect::everything(),
  na_string = "",
  max_rows = 1000L,
  ...
) {
  .check_rword_doc(doc)
  .validate_max_rows(max_rows)
  spec <- as_rword_table(data, na_string = na_string, ...)
  .as_rword_doc(doc$add_table_spec_json(.table_spec_to_json(spec)))
}

#' @rdname rword_add_table
#' @export
rword_add_table.flextable <- function(
  doc,
  data,
  cols = tidyselect::everything(),
  na_string = "",
  max_rows = 1000L,
  ...
) {
  .check_rword_doc(doc)
  .validate_max_rows(max_rows)
  spec <- as_rword_table(data, na_string = na_string, ...)
  .as_rword_doc(doc$add_table_spec_json(.table_spec_to_json(spec)))
}

#' @rdname rword_add_table
#' @export
rword_add_table.knitr_kable <- function(
  doc,
  data,
  cols = tidyselect::everything(),
  na_string = "",
  max_rows = 1000L,
  ...
) {
  .check_rword_doc(doc)
  .validate_max_rows(max_rows)
  spec <- as_rword_table(data, na_string = na_string, ...)
  .as_rword_doc(doc$add_table_spec_json(.table_spec_to_json(spec)))
}

#' @rdname rword_add_table
#' @export
rword_add_table.default <- function(
  doc,
  data,
  cols = tidyselect::everything(),
  na_string = "",
  max_rows = 1000L,
  ...
) {
  .check_rword_doc(doc)
  .validate_max_rows(max_rows)
  if (is.null(data)) {
    cli::cli_abort("{.arg data} must be a non-NULL tabular object.")
  }
  cols_quo <- rlang::enquo(cols)
  spec <- if (.is_default_cols_quo(cols_quo, missing(cols))) {
    as_rword_table(data, na_string = na_string, ...)
  } else {
    selected <- .select_df_columns(data, cols_quo)
    as_rword_table(selected, na_string = na_string, ...)
  }
  .as_rword_doc(doc$add_table_spec_json(.table_spec_to_json(spec)))
}

# S3 methods for rword_add_bound_table() --------------------------------------

#' @rdname rword_add_bound_table
#' @export
rword_add_bound_table.gt_tbl <- function(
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
  spec <- as_rword_table(data, na_string = na_string, ...)
  .as_rword_doc(doc$add_bound_table_spec_json(bid, al, .table_spec_to_json(spec)))
}

#' @rdname rword_add_bound_table
#' @export
rword_add_bound_table.flextable <- function(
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
  spec <- as_rword_table(data, na_string = na_string, ...)
  .as_rword_doc(doc$add_bound_table_spec_json(bid, al, .table_spec_to_json(spec)))
}

#' @rdname rword_add_bound_table
#' @export
rword_add_bound_table.knitr_kable <- function(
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
  spec <- as_rword_table(data, na_string = na_string, ...)
  .as_rword_doc(doc$add_bound_table_spec_json(bid, al, .table_spec_to_json(spec)))
}

#' @rdname rword_add_bound_table
#' @export
rword_add_bound_table.default <- function(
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
  if (is.null(data)) {
    cli::cli_abort("{.arg data} must be a non-NULL tabular object.")
  }
  al <- .scalar_chr(alias, na_string = bid)
  cols_quo <- rlang::enquo(cols)
  spec <- if (.is_default_cols_quo(cols_quo, missing(cols))) {
    as_rword_table(data, na_string = na_string, ...)
  } else {
    selected <- .select_df_columns(data, cols_quo)
    as_rword_table(selected, na_string = na_string, ...)
  }
  .as_rword_doc(doc$add_bound_table_spec_json(bid, al, .table_spec_to_json(spec)))
}
