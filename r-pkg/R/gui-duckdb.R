.corpus_db_available <- function() {
  rlang::is_installed("duckdb") && rlang::is_installed("DBI")
}

.corpus_dplyr_available <- function() {
  .corpus_db_available() &&
    rlang::is_installed("dplyr") &&
    rlang::is_installed("dbplyr")
}

.close_corpus_db_con <- function(state_env) {
  if (is.null(state_env) || !is.environment(state_env)) {
    return(invisible(FALSE))
  }
  con <- state_env$con
  state_env$con <- NULL
  if (!is.null(con) && rlang::is_installed("DBI")) {
    is_valid <- tryCatch(DBI::dbIsValid(con), error = function(e) FALSE)
    if (isTRUE(is_valid)) {
      tryCatch(DBI::dbDisconnect(con, shutdown = TRUE), error = function(e) NULL)
      return(invisible(TRUE))
    }
  }
  invisible(FALSE)
}

.scan_corpus_into_duckdb <- function(
  corpus_dir,
  pattern = "",
  table = "rword_corpus",
  con = NULL,
  call = rlang::caller_env()
) {
  rlang::check_installed(
    c("DBI", "duckdb"),
    reason = "to scan and explore corpora in DuckDB.",
    call = call
  )
  corpus_dir <- .check_scalar_chr(
    corpus_dir,
    arg = "corpus_dir",
    allow_empty = FALSE,
    allow_blank = FALSE,
    call = call
  )
  if (!fs::dir_exists(corpus_dir)) {
    cli::cli_abort(
      "Corpus directory {.path {corpus_dir}} does not exist.",
      call = call
    )
  }
  norm_dir <- as.character(fs::path_norm(corpus_dir))
  pattern <- .scalar_chr(pattern, na_string = "", arg = "pattern", call = call)
  table <- .check_scalar_chr(
    table,
    arg = "table",
    allow_empty = FALSE,
    allow_blank = FALSE,
    call = call
  )

  active_in_con <- NULL
  if (!is.null(con)) {
    if (isTRUE(tryCatch(DBI::dbIsValid(con), error = function(e) FALSE))) {
      active_in_con <- con
    }
  }

  res <- rword_corpus_db(
    paths = norm_dir,
    pattern = pattern,
    table = table,
    con = active_in_con,
    persist = FALSE
  )
  active_con <- if (inherits(res, "tbl_lazy")) {
    dbplyr::remote_con(res)
  } else {
    res$con
  }

  tbl_q <- as.character(DBI::dbQuoteIdentifier(active_con, table))
  summary_sql <- paste0(
    "SELECT ",
    "COUNT(*) AS n_docs, ",
    "COALESCE(SUM(CASE WHEN ok THEN 1 ELSE 0 END), 0) AS ok_docs, ",
    "COALESCE(SUM(words), 0) AS total_words, ",
    "COALESCE(SUM(bindings), 0) AS total_bindings, ",
    "COALESCE(SUM(insertions + deletions), 0) AS total_redlines, ",
    "COALESCE(SUM(regex_hits), 0) AS total_regex_hits ",
    "FROM ", tbl_q
  )
  summary_row <- DBI::dbGetQuery(active_con, summary_sql)

  to_count <- function(col_val) {
    if (is.null(col_val) || length(col_val) == 0L) {
      return(0L)
    }
    num <- suppressWarnings(as.numeric(col_val[[1L]]))
    if (is.na(num) || !is.finite(num)) {
      return(0L)
    }
    if (num <= .Machine$integer.max && num >= -.Machine$integer.max) {
      as.integer(num)
    } else {
      num
    }
  }

  cols <- tryCatch(DBI::dbListFields(active_con, table), error = function(e) character(0L))

  list(
    con = active_con,
    table = table,
    corpus_dir = norm_dir,
    pattern = pattern,
    n_docs = to_count(summary_row$n_docs),
    ok_docs = to_count(summary_row$ok_docs),
    total_words = to_count(summary_row$total_words),
    total_bindings = to_count(summary_row$total_bindings),
    total_redlines = to_count(summary_row$total_redlines),
    total_regex_hits = to_count(summary_row$total_regex_hits),
    columns = as.character(cols)
  )
}

.validate_readonly_corpus_sql <- function(sql, call = rlang::caller_env()) {
  sql <- .check_scalar_chr(
    sql,
    arg = "sql",
    allow_empty = FALSE,
    allow_blank = FALSE,
    call = call
  )

  readonly_err <- function() {
    cli::cli_abort(
      "Corpus Explorer only permits single read-only SELECT/WITH/DESCRIBE/SHOW/EXPLAIN/SUMMARIZE queries.",
      call = call
    )
  }

  chars <- strsplit(sql, "", fixed = TRUE)[[1L]]
  n <- length(chars)
  no_comments <- character(0L)
  sanitized <- character(0L)

  i <- 1L
  state <- "normal"
  in_escape <- FALSE
  dollar_tag <- ""
  tag_len <- 0L
  while (i <= n) {
    ch <- chars[[i]]
    nxt <- if (i < n) chars[[i + 1L]] else ""

    if (identical(state, "normal")) {
      if (identical(ch, "'")) {
        prev_ch <- if (i > 1L) chars[[i - 1L]] else ""
        prev2_ch <- if (i > 2L) chars[[i - 2L]] else ""
        is_escape_prefix <- prev_ch %in% c("E", "e") &&
          (!nzchar(prev2_ch) || !grepl("^[A-Za-z0-9_$]$", prev2_ch, perl = TRUE))
        state <- "single_quote"
        in_escape <- is_escape_prefix
        no_comments <- c(no_comments, ch)
        sanitized <- c(sanitized, "''")
        i <- i + 1L
      } else if (identical(ch, "\"")) {
        state <- "double_quote"
        no_comments <- c(no_comments, ch)
        sanitized <- c(sanitized, "\"ident\"")
        i <- i + 1L
      } else if (identical(ch, "$")) {
        rest <- substr(sql, i, n)
        dm <- regexpr("^\\$([A-Za-z_][A-Za-z0-9_]*)?\\$", rest, perl = TRUE)
        if (dm[[1L]] == 1L) {
          dollar_tag <- regmatches(rest, dm)
          tag_len <- nchar(dollar_tag)
          state <- "dollar_quote"
          no_comments <- c(no_comments, dollar_tag)
          sanitized <- c(sanitized, "''")
          i <- i + tag_len
        } else {
          no_comments <- c(no_comments, ch)
          sanitized <- c(sanitized, ch)
          i <- i + 1L
        }
      } else if (identical(ch, "-") && identical(nxt, "-")) {
        state <- "line_comment"
        no_comments <- c(no_comments, " ")
        sanitized <- c(sanitized, " ")
        i <- i + 2L
      } else if (identical(ch, "/") && identical(nxt, "*")) {
        state <- "block_comment"
        no_comments <- c(no_comments, " ")
        sanitized <- c(sanitized, " ")
        i <- i + 2L
      } else {
        no_comments <- c(no_comments, ch)
        sanitized <- c(sanitized, ch)
        i <- i + 1L
      }
    } else if (identical(state, "single_quote")) {
      if (isTRUE(in_escape) && identical(ch, "\\") && i < n) {
        no_comments <- c(no_comments, ch, nxt)
        i <- i + 2L
      } else {
        no_comments <- c(no_comments, ch)
        if (identical(ch, "'")) {
          if (identical(nxt, "'")) {
            no_comments <- c(no_comments, nxt)
            i <- i + 2L
          } else {
            state <- "normal"
            in_escape <- FALSE
            i <- i + 1L
          }
        } else {
          i <- i + 1L
        }
      }
    } else if (identical(state, "double_quote")) {
      no_comments <- c(no_comments, ch)
      if (identical(ch, "\"")) {
        if (identical(nxt, "\"")) {
          no_comments <- c(no_comments, nxt)
          i <- i + 2L
        } else {
          state <- "normal"
          i <- i + 1L
        }
      } else {
        i <- i + 1L
      }
    } else if (identical(state, "dollar_quote")) {
      if (i + tag_len - 1L <= n && identical(substr(sql, i, i + tag_len - 1L), dollar_tag)) {
        no_comments <- c(no_comments, dollar_tag)
        step <- tag_len
        state <- "normal"
        dollar_tag <- ""
        tag_len <- 0L
        i <- i + step
      } else {
        no_comments <- c(no_comments, ch)
        i <- i + 1L
      }
    } else if (identical(state, "line_comment")) {
      if (identical(ch, "\n")) {
        no_comments <- c(no_comments, "\n")
        sanitized <- c(sanitized, "\n")
        state <- "normal"
      }
      i <- i + 1L
    } else if (identical(state, "block_comment")) {
      if (identical(ch, "*") && identical(nxt, "/")) {
        state <- "normal"
        i <- i + 2L
      } else {
        i <- i + 1L
      }
    }
  }

  if (state %in% c("single_quote", "double_quote", "dollar_quote", "block_comment")) {
    readonly_err()
  }

  sanitized_str <- trimws(paste(sanitized, collapse = ""))
  if (!nzchar(sanitized_str)) {
    readonly_err()
  }

  # Allow at most one optional trailing semicolon followed only by whitespace/comments
  sanitized_no_trailing <- trimws(sub(";\\s*$", "", sanitized_str))
  if (!nzchar(sanitized_no_trailing)) {
    readonly_err()
  }
  if (grepl(";", sanitized_no_trailing, fixed = TRUE)) {
    readonly_err()
  }

  m <- regexpr("^[A-Za-z]+\\b", sanitized_no_trailing, perl = TRUE)
  if (m[[1L]] != 1L) {
    readonly_err()
  }
  lead_kw <- toupper(regmatches(sanitized_no_trailing, m))
  allowed_kw <- c("SELECT", "WITH", "DESCRIBE", "SHOW", "EXPLAIN", "SUMMARIZE")
  if (!(lead_kw %in% allowed_kw)) {
    readonly_err()
  }

  mut_re <- "\\b(DROP|DELETE|UPDATE|INSERT|ALTER|CREATE|ATTACH|DETACH|COPY|CALL|EXPORT|IMPORT|PRAGMA|MERGE|TRUNCATE)\\b"
  if (grepl(mut_re, sanitized_no_trailing, ignore.case = TRUE, perl = TRUE)) {
    readonly_err()
  }

  trimws(sub(";\\s*$", "", trimws(paste(no_comments, collapse = ""))))
}

.run_corpus_sql_query <- function(
  con,
  sql,
  max_rows = 200L,
  call = rlang::caller_env()
) {
  rlang::check_installed(
    c("DBI", "duckdb"),
    reason = "to run Corpus Explorer SQL queries.",
    call = call
  )
  if (is.null(con) || !isTRUE(tryCatch(DBI::dbIsValid(con), error = function(e) FALSE))) {
    cli::cli_abort(
      "Corpus DuckDB connection is not active. Scan a corpus directory first.",
      call = call
    )
  }
  clean_sql <- .validate_readonly_corpus_sql(sql, call = call)
  max_rows <- .validate_max_rows(max_rows, call = call)

  res <- DBI::dbSendQuery(con, clean_sql)
  withr::defer(tryCatch(DBI::dbClearResult(res), error = function(e) NULL))
  df <- DBI::dbFetch(res, n = max_rows + 1L)

  truncated <- nrow(df) > max_rows
  if (truncated) {
    df <- df[seq_len(max_rows), , drop = FALSE]
  }
  tbl_out <- tibble::as_tibble(df)
  list(
    data = tbl_out,
    total_returned = nrow(tbl_out),
    truncated = truncated
  )
}

.run_corpus_dplyr_preset <- function(
  con,
  table = "rword_corpus",
  preset = c(
    "all_docs",
    "with_redlines",
    "with_bindings",
    "regex_hits_only",
    "summary_stats"
  ),
  max_rows = 200L,
  call = rlang::caller_env()
) {
  rlang::check_installed(
    c("DBI", "duckdb"),
    reason = "to run Corpus Explorer presets.",
    call = call
  )
  if (is.null(con) || !isTRUE(tryCatch(DBI::dbIsValid(con), error = function(e) FALSE))) {
    cli::cli_abort(
      "Corpus DuckDB connection is not active. Scan a corpus directory first.",
      call = call
    )
  }
  table <- .check_scalar_chr(
    table,
    arg = "table",
    allow_empty = FALSE,
    allow_blank = FALSE,
    call = call
  )
  preset <- rlang::arg_match(preset, error_call = call)
  max_rows <- .validate_max_rows(max_rows, call = call)

  if (.corpus_dplyr_available()) {
    .data <- rlang::.data
    tbl_ref <- dplyr::tbl(con, table)
    lazy_q <- switch(
      preset,
      all_docs = tbl_ref |>
        dplyr::select(
          "path", "ok", "paragraphs", "tables", "bindings",
          "words", "insertions", "deletions", "comments", "regex_hits"
        ) |>
        dplyr::arrange(dplyr::desc(.data$words), .data$path),
      with_redlines = tbl_ref |>
        dplyr::filter((.data$insertions + .data$deletions + .data$comments) > 0L) |>
        dplyr::select(
          "path", "insertions", "deletions", "comments",
          "format_changes", "unresolved_comments", "words"
        ) |>
        dplyr::arrange(
          dplyr::desc(.data$insertions + .data$deletions + .data$comments),
          .data$path
        ),
      with_bindings = tbl_ref |>
        dplyr::filter(.data$bindings > 0L) |>
        dplyr::select("path", "bindings", "paragraphs", "tables", "words") |>
        dplyr::arrange(dplyr::desc(.data$bindings), .data$path),
      regex_hits_only = tbl_ref |>
        dplyr::filter(.data$regex_hits > 0L) |>
        dplyr::select("path", "regex_hits", "words", "bindings", "ok") |>
        dplyr::arrange(dplyr::desc(.data$regex_hits), .data$path),
      summary_stats = tbl_ref |>
        dplyr::summarise(
          documents = dplyr::n(),
          ok_docs = sum(dplyr::if_else(.data$ok, 1L, 0L), na.rm = TRUE),
          total_words = sum(.data$words, na.rm = TRUE),
          total_bindings = sum(.data$bindings, na.rm = TRUE),
          total_insertions = sum(.data$insertions, na.rm = TRUE),
          total_deletions = sum(.data$deletions, na.rm = TRUE),
          total_comments = sum(.data$comments, na.rm = TRUE),
          total_regex_hits = sum(.data$regex_hits, na.rm = TRUE)
        )
    )
    df <- lazy_q |>
      utils::head(n = max_rows + 1L) |>
      dplyr::collect()
    truncated <- nrow(df) > max_rows
    if (truncated) {
      df <- df[seq_len(max_rows), , drop = FALSE]
    }
    if (identical(preset, "summary_stats") && nrow(df) > 0L) {
      for (col_nm in colnames(df)) {
        if (is.numeric(df[[col_nm]]) && anyNA(df[[col_nm]])) {
          df[[col_nm]][is.na(df[[col_nm]])] <- 0L
        }
      }
    }
    return(list(
      data = tibble::as_tibble(df),
      preset = preset,
      truncated = truncated
    ))
  }

  tbl_q <- as.character(DBI::dbQuoteIdentifier(con, table))
  sql <- switch(
    preset,
    all_docs = paste0(
      "SELECT path, ok, paragraphs, tables, bindings, words, ",
      "insertions, deletions, comments, regex_hits ",
      "FROM ", tbl_q, " ORDER BY words DESC, path ASC"
    ),
    with_redlines = paste0(
      "SELECT path, insertions, deletions, comments, ",
      "format_changes, unresolved_comments, words ",
      "FROM ", tbl_q, " ",
      "WHERE (insertions + deletions + comments) > 0 ",
      "ORDER BY (insertions + deletions + comments) DESC, path ASC"
    ),
    with_bindings = paste0(
      "SELECT path, bindings, paragraphs, tables, words ",
      "FROM ", tbl_q, " WHERE bindings > 0 ORDER BY bindings DESC, path ASC"
    ),
    regex_hits_only = paste0(
      "SELECT path, regex_hits, words, bindings, ok ",
      "FROM ", tbl_q, " WHERE regex_hits > 0 ORDER BY regex_hits DESC, path ASC"
    ),
    summary_stats = paste0(
      "SELECT COUNT(*) AS documents, ",
      "COALESCE(SUM(CASE WHEN ok THEN 1 ELSE 0 END), 0) AS ok_docs, ",
      "COALESCE(SUM(words), 0) AS total_words, ",
      "COALESCE(SUM(bindings), 0) AS total_bindings, ",
      "COALESCE(SUM(insertions), 0) AS total_insertions, ",
      "COALESCE(SUM(deletions), 0) AS total_deletions, ",
      "COALESCE(SUM(comments), 0) AS total_comments, ",
      "COALESCE(SUM(regex_hits), 0) AS total_regex_hits ",
      "FROM ", tbl_q
    )
  )
  sql_res <- .run_corpus_sql_query(con, sql, max_rows = max_rows, call = call)
  list(
    data = sql_res$data,
    preset = preset,
    truncated = sql_res$truncated
  )
}

.default_corpus_sql <- function() {
  paste0(
    "SELECT path, paragraphs, tables, bindings, words, ",
    "(insertions + deletions) AS redlines, comments, regex_hits ",
    "FROM rword_corpus ORDER BY words DESC LIMIT 100"
  )
}

.build_corpus_explorer_ui <- function(
  available = .corpus_db_available(),
  default_dir = ".",
  scan_meta = NULL,
  result_df = NULL,
  notice = NULL,
  default_pattern = "",
  selected_preset = "all_docs",
  default_sql = .default_corpus_sql()
) {
  if (!isTRUE(available)) {
    return(htmltools::tags$div(
      class = "rword-card",
      style = "background:#f8fafc;border-color:#cbd5e1;",
      htmltools::tags$span(class = "rword-badge", "Standalone Mode"),
      htmltools::tags$p(
        style = "font-size:13px;margin:8px 0 0 0;color:#334155;",
        "Corpus DuckDB Explorer requires 'duckdb' and 'DBI' (optional Suggests). ",
        "Install them with install.packages(c('duckdb', 'DBI')) to enable multi-document SQL/dplyr analytics."
      )
    ))
  }

  preset_choices <- c(
    "All Documents" = "all_docs",
    "With Redlines" = "with_redlines",
    "With Bindings" = "with_bindings",
    "Regex Hits Only" = "regex_hits_only",
    "Summary Statistics" = "summary_stats"
  )
  if (!(selected_preset %in% unname(preset_choices))) {
    selected_preset <- "all_docs"
  }

  summary_block <- if (!is.null(scan_meta)) {
    htmltools::tags$div(
      class = "rword-pills",
      .gui_status_pill("Docs", .gui_or(scan_meta$n_docs, 0L)),
      .gui_status_pill("Words", .gui_or(scan_meta$total_words, 0L)),
      .gui_status_pill("Bindings", .gui_or(scan_meta$total_bindings, 0L)),
      .gui_status_pill("Redlines", .gui_or(scan_meta$total_redlines, 0L))
    )
  }

  notice_block <- if (!is.null(notice) && nzchar(trimws(as.character(notice)[[1L]]))) {
    htmltools::tags$div(
      class = "rword-card",
      style = "background:#eff6ff;border-color:#bfdbfe;color:#1e3a8a;font-size:12px;",
      as.character(notice)[[1L]]
    )
  }

  htmltools::tagList(
    htmltools::tags$div(
      class = "rword-card",
      htmltools::tags$strong("Scan .docx Corpus into DuckDB"),
      shiny::textInput(
        "corpus_dir_path",
        "Corpus directory",
        value = .scalar_chr(default_dir, na_string = "."),
        width = "100%"
      ),
      shiny::textInput(
        "corpus_regex_pattern",
        "Regex pattern (optional)",
        value = .scalar_chr(default_pattern, na_string = ""),
        placeholder = "e.g. HR =|p < 0.05",
        width = "100%"
      ),
      shiny::actionButton(
        "scan_corpus_db_btn",
        "Scan Corpus into DuckDB",
        class = "btn-primary"
      )
    ),
    summary_block,
    htmltools::tags$div(
      class = "rword-card",
      htmltools::tags$strong("Preset Queries (dplyr / DuckDB)"),
      shiny::selectInput(
        "corpus_dplyr_preset",
        "Preset",
        choices = preset_choices,
        selected = selected_preset,
        width = "100%"
      ),
      shiny::actionButton("run_corpus_preset_btn", "Run dplyr Preset")
    ),
    htmltools::tags$div(
      class = "rword-card",
      htmltools::tags$strong("Ad-Hoc Read-Only DuckDB SQL"),
      shiny::textAreaInput(
        "corpus_sql_input",
        "SQL query (SELECT / WITH / DESCRIBE / SHOW / EXPLAIN / SUMMARIZE)",
        value = .scalar_chr(default_sql, na_string = .default_corpus_sql()),
        rows = 4L,
        width = "100%"
      ),
      shiny::actionButton(
        "run_corpus_sql_btn",
        "Run SQL Query",
        class = "btn-primary"
      )
    ),
    notice_block,
    .gui_df_to_html_table(
      result_df,
      "Scan a corpus directory and run a preset or read-only SQL query to inspect results."
    )
  )
}

.register_corpus_explorer_server <- function(input, output, session, docx_path) {
  corpus_state <- new.env(parent = emptyenv())
  corpus_state$con <- NULL
  corpus_state$table <- "rword_corpus"

  session$onSessionEnded(function() {
    .close_corpus_db_con(corpus_state)
  })

  corpus_meta <- shiny::reactiveVal(NULL)
  corpus_df <- shiny::reactiveVal(NULL)
  corpus_notice <- shiny::reactiveVal(NULL)
  default_dir <- dirname(docx_path)

  output$corpus_explorer_panel <- shiny::renderUI({
    meta <- corpus_meta()
    df <- corpus_df()
    notice <- corpus_notice()
    cur_dir <- shiny::isolate(.scalar_chr(input$corpus_dir_path, na_string = ""))
    cur_pat <- shiny::isolate(.scalar_chr(input$corpus_regex_pattern, na_string = ""))
    cur_preset <- shiny::isolate(.scalar_chr(input$corpus_dplyr_preset, na_string = ""))
    cur_sql <- shiny::isolate(.scalar_chr(input$corpus_sql_input, na_string = ""))

    .build_corpus_explorer_ui(
      available = .corpus_db_available(),
      default_dir = if (nzchar(cur_dir)) cur_dir else default_dir,
      scan_meta = meta,
      result_df = df,
      notice = notice,
      default_pattern = cur_pat,
      selected_preset = if (nzchar(cur_preset)) cur_preset else "all_docs",
      default_sql = if (nzchar(cur_sql)) cur_sql else .default_corpus_sql()
    )
  })

  shiny::observeEvent(input$scan_corpus_db_btn, {
    tryCatch({
      dir_in <- trimws(.scalar_chr(input$corpus_dir_path, na_string = ""))
      target_dir <- if (nzchar(dir_in)) dir_in else default_dir
      pat_in <- .scalar_chr(input$corpus_regex_pattern, na_string = "")

      meta <- .scan_corpus_into_duckdb(
        corpus_dir = target_dir,
        pattern = pat_in,
        table = corpus_state$table,
        con = corpus_state$con
      )
      corpus_state$con <- meta$con
      corpus_meta(meta)

      preset_res <- .run_corpus_dplyr_preset(
        corpus_state$con,
        table = corpus_state$table,
        preset = "all_docs"
      )
      corpus_df(preset_res$data)
      corpus_notice(sprintf(
        "Scanned %d document(s) into DuckDB table '%s'.",
        as.integer(meta$n_docs),
        meta$table
      ))
    }, error = function(e) .gui_notify_error(e, corpus_notice))
  })

  shiny::observeEvent(input$run_corpus_preset_btn, {
    tryCatch({
      if (is.null(corpus_state$con) || !isTRUE(tryCatch(DBI::dbIsValid(corpus_state$con), error = function(e) FALSE))) {
        msg <- "Scan a corpus directory into DuckDB first."
        corpus_notice(msg)
        .gui_notify_message(msg, type = "warning")
        return()
      }
      preset_nm <- .scalar_chr(input$corpus_dplyr_preset, na_string = "all_docs")
      res <- .run_corpus_dplyr_preset(
        corpus_state$con,
        table = corpus_state$table,
        preset = preset_nm
      )
      corpus_df(res$data)
      corpus_notice(sprintf(
        "Preset '%s' returned %d row(s)%s.",
        res$preset,
        nrow(res$data),
        if (isTRUE(res$truncated)) " (truncated)" else ""
      ))
    }, error = function(e) .gui_notify_error(e, corpus_notice))
  })

  shiny::observeEvent(input$run_corpus_sql_btn, {
    tryCatch({
      if (is.null(corpus_state$con) || !isTRUE(tryCatch(DBI::dbIsValid(corpus_state$con), error = function(e) FALSE))) {
        msg <- "Scan a corpus directory into DuckDB first."
        corpus_notice(msg)
        .gui_notify_message(msg, type = "warning")
        return()
      }
      sql_txt <- .scalar_chr(input$corpus_sql_input, na_string = "")
      res <- .run_corpus_sql_query(corpus_state$con, sql_txt)
      corpus_df(res$data)
      corpus_notice(sprintf(
        "Query returned %d row(s)%s.",
        as.integer(res$total_returned),
        if (isTRUE(res$truncated)) " (truncated to max_rows)" else ""
      ))
    }, error = function(e) .gui_notify_error(e, corpus_notice))
  })

  invisible(corpus_state)
}
