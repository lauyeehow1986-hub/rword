# DuckDB, duckplyr, dbplyr & nanoarrow Integration Layer ----------------------

.materialize_for_word <- function(
  data,
  cols_quo,
  max_rows = 1000L,
  call = rlang::caller_env()
) {
  max_rows <- .validate_max_rows(max_rows, call = call)
  is_lazy <- inherits(data, "tbl_lazy")
  is_duckplyr <- inherits(data, "duckplyr_df")

  if (is_lazy || is_duckplyr) {
    if (is_lazy) {
      rlang::check_installed(
        c("dplyr", "dbplyr"),
        reason = "to materialize lazy DuckDB/dbplyr tables for Word.",
        call = call
      )
    } else {
      rlang::check_installed(
        c("dplyr", "duckplyr"),
        reason = "to materialize duckplyr tables for Word.",
        call = call
      )
    }

    # Push column selection + LIMIT into SQL/DuckDB before collecting into R RAM.
    selected <- dplyr::select(data, !!cols_quo)
    if (length(colnames(selected)) == 0L) {
      cli::cli_abort(
        "Column selection {.arg cols} must match at least one column.",
        call = call
      )
    }
    limited <- selected |>
      utils::head(n = max_rows + 1L) |>
      dplyr::collect()

    if (ncol(limited) == 0L) {
      cli::cli_abort(
        "Column selection {.arg cols} must match at least one column.",
        call = call
      )
    }

    if (nrow(limited) > max_rows) {
      kind_msg <- if (is_duckplyr) {
        "{.cls duckplyr_df} exceeded {.arg max_rows} ({max_rows}); truncated for Word rendering."
      } else {
        "Lazy table exceeded {.arg max_rows} ({max_rows}); truncated for Word rendering."
      }
      hint_msg <- if (is_duckplyr) {
        "Summarize via {.pkg duckplyr} first or raise {.arg max_rows} explicitly."
      } else {
        "Aggregate in DuckDB/dplyr first or raise {.arg max_rows} explicitly."
      }
      cli::cli_warn(c(kind_msg, "i" = hint_msg), call = call)
      limited <- limited[seq_len(max_rows), , drop = FALSE]
    }
    return(tibble::as_tibble(limited))
  }

  .select_df_columns(data, cols_quo, call = call)
}

.add_materialized_table <- function(
  doc,
  data,
  cols_quo,
  na_string = "",
  max_rows = 1000L,
  ...,
  call = rlang::caller_env()
) {
  .check_rword_doc(doc, call = call)
  df <- .materialize_for_word(data, cols_quo = cols_quo, max_rows = max_rows, call = call)
  spec <- as_rword_table(df, na_string = na_string, ...)
  .as_rword_doc(doc$add_table_spec_json(.table_spec_to_json(spec, call = call)))
}

.add_materialized_bound_table <- function(
  doc,
  binding_id,
  data,
  cols_quo,
  alias = binding_id,
  na_string = "",
  max_rows = 1000L,
  ...,
  call = rlang::caller_env()
) {
  .check_rword_doc(doc, call = call)
  bid <- .check_scalar_chr(binding_id, allow_empty = FALSE, allow_blank = FALSE, call = call)
  al <- .scalar_chr(alias, na_string = bid, call = call)
  df <- .materialize_for_word(data, cols_quo = cols_quo, max_rows = max_rows, call = call)
  spec <- as_rword_table(df, na_string = na_string, ...)
  .as_rword_doc(doc$add_bound_table_spec_json(bid, al, .table_spec_to_json(spec, call = call)))
}

#' @rdname rword_add_table
#' @export
rword_add_table.tbl_lazy <- function(
  doc,
  data,
  cols = tidyselect::everything(),
  na_string = "",
  max_rows = 1000L,
  ...
) {
  .add_materialized_table(
    doc = doc,
    data = data,
    cols_quo = rlang::enquo(cols),
    na_string = na_string,
    max_rows = max_rows,
    ...
  )
}

#' @rdname rword_add_table
#' @export
rword_add_table.duckplyr_df <- function(
  doc,
  data,
  cols = tidyselect::everything(),
  na_string = "",
  max_rows = 1000L,
  ...
) {
  .add_materialized_table(
    doc = doc,
    data = data,
    cols_quo = rlang::enquo(cols),
    na_string = na_string,
    max_rows = max_rows,
    ...
  )
}

#' @rdname rword_add_bound_table
#' @export
rword_add_bound_table.tbl_lazy <- function(
  doc,
  binding_id,
  data,
  cols = tidyselect::everything(),
  alias = binding_id,
  na_string = "",
  max_rows = 1000L,
  ...
) {
  .add_materialized_bound_table(
    doc = doc,
    binding_id = binding_id,
    data = data,
    cols_quo = rlang::enquo(cols),
    alias = alias,
    na_string = na_string,
    max_rows = max_rows,
    ...
  )
}

#' @rdname rword_add_bound_table
#' @export
rword_add_bound_table.duckplyr_df <- function(
  doc,
  binding_id,
  data,
  cols = tidyselect::everything(),
  alias = binding_id,
  na_string = "",
  max_rows = 1000L,
  ...
) {
  .add_materialized_bound_table(
    doc = doc,
    binding_id = binding_id,
    data = data,
    cols_quo = rlang::enquo(cols),
    alias = alias,
    na_string = na_string,
    max_rows = max_rows,
    ...
  )
}

.normalize_corpus_for_duckdb <- function(scanned) {
  schema <- .empty_scan_rows_df()
  if (is.null(scanned) || !is.data.frame(scanned) || nrow(scanned) == 0L) {
    return(tibble::as_tibble(schema))
  }
  out <- list()
  for (nm in names(schema)) {
    target <- schema[[nm]]
    if (nm %in% names(scanned)) {
      col <- scanned[[nm]]
      out[[nm]] <- if (is.integer(target)) {
        suppressWarnings(as.integer(col))
      } else if (is.logical(target)) {
        as.logical(col)
      } else {
        as.character(col)
      }
    } else {
      out[[nm]] <- if (is.integer(target)) {
        rep(NA_integer_, nrow(scanned))
      } else if (is.logical(target)) {
        rep(NA, nrow(scanned))
      } else {
        rep(NA_character_, nrow(scanned))
      }
    }
  }
  tibble::as_tibble(out)
}

#' Scan a `.docx` corpus in parallel (Rust `rayon`) and expose it in DuckDB
#'
#' Runs [rword_scan_corpus()] across CPU cores, then loads the scanned table
#' into DuckDB via zero-copy Arrow C Stream transfer
#' (`nanoarrow::as_nanoarrow_array_stream()` + `DBI::dbWriteTableArrow()`) when
#' `nanoarrow` is installed, falling back to `DBI::dbWriteTable()` (when
#' `persist = TRUE`) or `duckdb::duckdb_register()` (for in-memory views).
#'
#' @details
#' When `con = NULL`, `rword_corpus_db()` opens a new `duckdb` connection (either
#' in-memory or backed by `dbdir`). Callers own the resulting connection and
#' should close it when finished via
#' `DBI::dbDisconnect(dbplyr::remote_con(tbl), shutdown = TRUE)` (or
#' `DBI::dbDisconnect(res$con, shutdown = TRUE)` if `dplyr`/`dbplyr` are not
#' installed).
#'
#' @param paths Character vector of `.docx` paths (or a single directory path
#'   scanned recursively for `*.docx` files via `fs::dir_ls()`).
#' @param pattern Optional regular expression pattern to count across documents.
#' @param dbdir DuckDB database path (defaults to `":memory:"`). Ignored when
#'   `con` is supplied.
#' @param table Target table name inside DuckDB (default `"rword_corpus"`).
#' @param con Optional existing `duckdb_connection`.
#' @param persist If `TRUE` (the default when `dbdir != ":memory:"`), writes a
#'   persistent DuckDB table; if `FALSE`, targets an in-memory DuckDB table or
#'   virtual registered view.
#' @return A lazy `dplyr::tbl(con, table)` (when `dplyr` and `dbplyr` are
#'   installed) or a named list with `con`, `table`, and `rows`.
#' @export
rword_corpus_db <- function(
  paths,
  pattern = "",
  dbdir = ":memory:",
  table = "rword_corpus",
  con = NULL,
  persist = !identical(dbdir, ":memory:")
) {
  rlang::check_installed(
    c("DBI", "duckdb"),
    reason = "to query rword corpus analytics in DuckDB."
  )
  if (!is.character(paths) || anyNA(paths)) {
    cli::cli_abort("{.arg paths} must be a character vector without {.code NA} values.")
  }
  .check_scalar_chr(pattern, allow_empty = TRUE)
  table <- .check_scalar_chr(table, allow_empty = FALSE, allow_blank = FALSE)
  if (is.null(con)) {
    dbdir <- .check_scalar_chr(dbdir, allow_empty = FALSE, allow_blank = FALSE)
  }

  if (length(paths) == 1L && nzchar(paths) && fs::is_dir(paths)) {
    paths <- as.character(fs::dir_ls(paths, glob = "*.docx", recurse = TRUE))
  }
  scanned <- .normalize_corpus_for_duckdb(
    rword_scan_corpus(paths, pattern = pattern, as_tibble = TRUE)
  )

  owns_con <- is.null(con)
  if (owns_con) {
    con <- DBI::dbConnect(duckdb::duckdb(), dbdir = dbdir)
  }

  use_arrow <- rlang::is_installed("nanoarrow") &&
    exists("dbWriteTableArrow", envir = asNamespace("DBI"), inherits = FALSE)

  fallback_write <- function() {
    if (isTRUE(persist)) {
      DBI::dbWriteTable(con, name = table, value = scanned, overwrite = TRUE)
    } else {
      duckdb::duckdb_register(con, name = table, df = scanned, overwrite = TRUE)
    }
  }

  if (use_arrow) {
    ok_arrow <- tryCatch(
      {
        stream <- nanoarrow::as_nanoarrow_array_stream(scanned)
        DBI::dbWriteTableArrow(con, name = table, value = stream, overwrite = TRUE)
        TRUE
      },
      error = function(e) FALSE
    )
    if (!isTRUE(ok_arrow)) {
      fallback_write()
    }
  } else {
    fallback_write()
  }

  if (rlang::is_installed("dplyr") && rlang::is_installed("dbplyr")) {
    return(dplyr::tbl(con, table))
  }
  list(con = con, table = table, rows = nrow(scanned))
}
