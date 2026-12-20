test_that("Corpus Explorer renders disabled fallback UI when duckdb/DBI are unavailable", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("htmltools")

  disabled_ui <- rword:::.build_corpus_explorer_ui(available = FALSE)
  rendered <- htmltools::renderTags(disabled_ui)
  html <- as.character(rendered$html)

  expect_match(html, "Standalone Mode", fixed = TRUE)
  expect_match(html, "duckdb", fixed = TRUE)
  expect_match(html, "DBI", fixed = TRUE)
  expect_false(grepl("scan_corpus_db_btn", html, fixed = TRUE))
  expect_false(grepl("run_corpus_preset_btn", html, fixed = TRUE))
  expect_false(grepl("run_corpus_sql_btn", html, fixed = TRUE))
  expect_false(grepl("corpus_sql_input", html, fixed = TRUE))

  enabled_ui <- rword:::.build_corpus_explorer_ui(
    available = TRUE,
    default_dir = tempdir(),
    scan_meta = list(n_docs = 2L, total_words = 50L, total_bindings = 1L, total_redlines = 3L),
    result_df = data.frame(path = "a.docx", words = 25L, stringsAsFactors = FALSE),
    notice = "Scanned 2 document(s)."
  )
  enabled_html <- as.character(htmltools::renderTags(enabled_ui)$html)
  expect_match(enabled_html, "corpus_dir_path", fixed = TRUE)
  expect_match(enabled_html, "corpus_regex_pattern", fixed = TRUE)
  expect_match(enabled_html, "scan_corpus_db_btn", fixed = TRUE)
  expect_match(enabled_html, "corpus_dplyr_preset", fixed = TRUE)
  expect_match(enabled_html, "run_corpus_preset_btn", fixed = TRUE)
  expect_match(enabled_html, "corpus_sql_input", fixed = TRUE)
  expect_match(enabled_html, "run_corpus_sql_btn", fixed = TRUE)
  expect_match(enabled_html, "Scanned 2 document(s).", fixed = TRUE)
  expect_match(enabled_html, "a.docx", fixed = TRUE)
})

test_that(".validate_readonly_corpus_sql() enforces single read-only queries and strips comments/literals safely", {
  expect_identical(
    rword:::.validate_readonly_corpus_sql("SELECT * FROM rword_corpus"),
    "SELECT * FROM rword_corpus"
  )
  expect_identical(
    rword:::.validate_readonly_corpus_sql("  -- leading note\n/* block */ SELECT path FROM rword_corpus; -- trailing "),
    "SELECT path FROM rword_corpus"
  )
  expect_match(
    rword:::.validate_readonly_corpus_sql("WITH cte AS (SELECT 1 AS x) SELECT * FROM cte;"),
    "^WITH cte AS"
  )
  expect_match(
    rword:::.validate_readonly_corpus_sql("DESCRIBE rword_corpus;"),
    "^DESCRIBE rword_corpus$"
  )
  expect_match(
    rword:::.validate_readonly_corpus_sql("SHOW TABLES"),
    "^SHOW TABLES$"
  )
  expect_match(
    rword:::.validate_readonly_corpus_sql("EXPLAIN SELECT * FROM rword_corpus"),
    "^EXPLAIN SELECT"
  )
  expect_match(
    rword:::.validate_readonly_corpus_sql("SUMMARIZE rword_corpus"),
    "^SUMMARIZE rword_corpus$"
  )
  # Keywords and semicolons inside single-quoted string literals are allowed
  lit_sql <- "SELECT 'CREATE DROP DELETE; UPDATE' AS note, '' AS empty_txt FROM rword_corpus;"
  expect_match(rword:::.validate_readonly_corpus_sql(lit_sql), "'CREATE DROP DELETE; UPDATE'", fixed = TRUE)

  bad_queries <- list(
    "",
    "   ",
    NA_character_,
    123,
    "DROP TABLE rword_corpus",
    "DELETE FROM rword_corpus",
    "UPDATE rword_corpus SET words = 0",
    "INSERT INTO rword_corpus VALUES ('x')",
    "ALTER TABLE rword_corpus ADD COLUMN x INT",
    "CREATE TABLE evil (x INT)",
    "ATTACH 'evil.duckdb'",
    "DETACH evil",
    "COPY rword_corpus TO 'out.csv'",
    "CALL pragma_version()",
    "EXPORT DATABASE 'out_dir'",
    "IMPORT DATABASE 'in_dir'",
    "PRAGMA version",
    "WITH cte AS (SELECT 1) DELETE FROM rword_corpus",
    "SELECT * FROM rword_corpus; DROP TABLE rword_corpus",
    "SELECT 1; SELECT 2",
    "SELECT 'unclosed",
    "/* unclosed SELECT 1"
  )
  for (q in bad_queries) {
    expect_error(rword:::.validate_readonly_corpus_sql(q))
  }
})

test_that(".validate_readonly_corpus_sql() handles EOF line comments, double-quoted identifiers, dollar-quoted strings, and MERGE", {
  expect_identical(
    rword:::.validate_readonly_corpus_sql("SELECT path FROM rword_corpus -- eof no newline"),
    "SELECT path FROM rword_corpus"
  )
  expect_match(
    rword:::.validate_readonly_corpus_sql('SELECT 1 AS "a;b" FROM rword_corpus'),
    '"a;b"',
    fixed = TRUE
  )

  bypass_queries <- list(
    'SELECT "a\'b" FROM rword_corpus; DROP TABLE rword_corpus; SELECT "c\'d"',
    "SELECT $$foo'$$; DROP TABLE rword_corpus; SELECT $$'bar$$",
    "SELECT $x$foo'$x$; DELETE FROM rword_corpus; SELECT $x$'bar$x$",
    "SELECT E'foo\\''; DROP TABLE rword_corpus; --'",
    "SELECT e'foo\\''; DROP TABLE rword_corpus; --'",
    "WITH c AS (SELECT 1 AS w) MERGE INTO rword_corpus USING c ON TRUE WHEN NOT MATCHED THEN DO NOTHING"
  )
  for (q in bypass_queries) {
    expect_error(rword:::.validate_readonly_corpus_sql(q))
  }
})

test_that("Corpus Explorer helpers scan 0-file and multi-file corpora, reuse connections, run all 5 presets, and bound SQL rows", {
  skip_if_not_installed("DBI")
  skip_if_not_installed("duckdb")

  empty_dir <- tempfile("rword_gui_empty_corpus_")
  corpus_dir <- tempfile("rword_gui_corpus_")
  dir.create(empty_dir, recursive = TRUE, showWarnings = FALSE)
  dir.create(corpus_dir, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(c(empty_dir, corpus_dir), recursive = TRUE, force = TRUE), add = TRUE)

  state_env <- new.env(parent = emptyenv())
  state_env$con <- NULL
  on.exit(rword:::.close_corpus_db_con(state_env), add = TRUE)

  expect_error(rword:::.scan_corpus_into_duckdb(file.path(corpus_dir, "missing_dir")))

  # 1. 0-file directory returns 0 (never NA)
  zero_meta <- rword:::.scan_corpus_into_duckdb(empty_dir, pattern = "HR =")
  state_env$con <- zero_meta$con
  expect_identical(zero_meta$n_docs, 0L)
  expect_identical(zero_meta$ok_docs, 0L)
  expect_identical(zero_meta$total_words, 0L)
  expect_identical(zero_meta$total_bindings, 0L)
  expect_identical(zero_meta$total_redlines, 0L)
  expect_identical(zero_meta$total_regex_hits, 0L)
  expect_true(length(zero_meta$columns) > 0L)

  # 2. Populate corpus with 3 .docx files (binding, redline, plain prose)
  d_bind <- file.path(corpus_dir, "01_bound.docx")
  d_plain <- file.path(corpus_dir, "02_plain.docx")
  d_redline <- file.path(corpus_dir, "03_redline.docx")

  rword_new() |>
    rword_add_heading("Bound Study Report", level = 1L) |>
    rword_add_bound_stat("primary_hr", "HR = 0.72 (p = 0.002)", alias = "Primary HR") |>
    rword_save(d_bind)

  rword_new() |>
    rword_add_heading("Plain Narrative", level = 1L) |>
    rword_add_paragraph("Background methods and enrollment summary without regex.") |>
    rword_save(d_plain)

  old_tmp <- tempfile(fileext = ".docx")
  new_tmp <- tempfile(fileext = ".docx")
  on.exit(unlink(c(old_tmp, new_tmp), force = TRUE), add = TRUE)
  rword_new() |>
    rword_add_paragraph("Baseline safety text.") |>
    rword_save(old_tmp)
  rword_new() |>
    rword_add_paragraph("Updated safety text with extra words.") |>
    rword_save(new_tmp)
  rword_diff(old_tmp, new_tmp, d_redline, author = "Reviewer")

  # Reuse connection across scan
  meta1 <- rword:::.scan_corpus_into_duckdb(corpus_dir, pattern = "HR =", con = state_env$con)
  expect_true(identical(meta1$con, state_env$con))
  expect_true(DBI::dbIsValid(meta1$con))
  expect_identical(meta1$n_docs, 3L)
  expect_identical(meta1$ok_docs, 3L)
  expect_true(meta1$total_words > 0L)
  expect_true(meta1$total_bindings >= 1L)
  expect_true(meta1$total_redlines >= 1L)
  expect_true(meta1$total_regex_hits >= 1L)

  # Repeated scan reuses exact same valid connection
  meta2 <- rword:::.scan_corpus_into_duckdb(corpus_dir, pattern = "HR =", con = meta1$con)
  expect_true(identical(meta2$con, meta1$con))
  expect_true(DBI::dbIsValid(meta2$con))

  # 3. All 5 presets
  p_all <- rword:::.run_corpus_dplyr_preset(meta2$con, preset = "all_docs")
  expect_equal(nrow(p_all$data), 3L)
  expect_false(p_all$truncated)

  p_red <- rword:::.run_corpus_dplyr_preset(meta2$con, preset = "with_redlines")
  expect_equal(nrow(p_red$data), 1L)
  expect_match(basename(p_red$data$path[[1L]]), "03_redline.docx", fixed = TRUE)

  p_bind <- rword:::.run_corpus_dplyr_preset(meta2$con, preset = "with_bindings")
  expect_equal(nrow(p_bind$data), 1L)
  expect_match(basename(p_bind$data$path[[1L]]), "01_bound.docx", fixed = TRUE)

  p_rx <- rword:::.run_corpus_dplyr_preset(meta2$con, preset = "regex_hits_only")
  expect_equal(nrow(p_rx$data), 1L)
  expect_match(basename(p_rx$data$path[[1L]]), "01_bound.docx", fixed = TRUE)

  p_sum <- rword:::.run_corpus_dplyr_preset(meta2$con, preset = "summary_stats")
  expect_equal(nrow(p_sum$data), 1L)
  expect_equal(as.integer(p_sum$data$documents), 3L)

  # 4. Read-only SQL execution + max_rows truncation
  q_select <- rword:::.run_corpus_sql_query(
    meta2$con,
    "SELECT path, 'CREATE' AS tag, words FROM rword_corpus ORDER BY words DESC;"
  )
  expect_equal(q_select$total_returned, 3L)
  expect_false(q_select$truncated)
  expect_true(all(q_select$data$tag == "CREATE"))

  q_with <- rword:::.run_corpus_sql_query(
    meta2$con,
    "WITH sub AS (SELECT path, words FROM rword_corpus) SELECT * FROM sub"
  )
  expect_equal(q_with$total_returned, 3L)

  q_sum <- rword:::.run_corpus_sql_query(meta2$con, "SUMMARIZE rword_corpus")
  expect_true(q_sum$total_returned >= 1L)

  q_exp <- rword:::.run_corpus_sql_query(meta2$con, "EXPLAIN SELECT * FROM rword_corpus")
  expect_true(q_exp$total_returned >= 1L)

  q_trunc <- rword:::.run_corpus_sql_query(
    meta2$con,
    "SELECT path, words FROM rword_corpus ORDER BY words DESC",
    max_rows = 1L
  )
  expect_equal(q_trunc$total_returned, 1L)
  expect_equal(nrow(q_trunc$data), 1L)
  expect_true(q_trunc$truncated)

  expect_error(rword:::.run_corpus_sql_query(meta2$con, "DROP TABLE rword_corpus"))

  # Clean disconnect
  expect_true(rword:::.close_corpus_db_con(state_env))
  expect_false(DBI::dbIsValid(meta2$con))
  expect_null(state_env$con)
})

test_that("rword_gui() Corpus Explorer tab works end-to-end via testServer() and disconnects DuckDB on session end", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("htmltools")
  skip_if_not_installed("DBI")
  skip_if_not_installed("duckdb")

  corpus_dir <- tempfile("rword_gui_ts_corpus_")
  dir.create(corpus_dir, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(corpus_dir, recursive = TRUE, force = TRUE), add = TRUE)

  d1 <- file.path(corpus_dir, "alpha.docx")
  d2 <- file.path(corpus_dir, "beta.docx")
  rword_new() |>
    rword_add_heading("Alpha Study", level = 1L) |>
    rword_add_bound_stat("hr_alpha", "HR = 0.70") |>
    rword_save(d1)
  rword_new() |>
    rword_add_heading("Beta Study", level = 1L) |>
    rword_add_paragraph("Plain narrative report.") |>
    rword_save(d2)

  ui_tags <- htmltools::renderTags(rword:::.build_gui_ui(d1, NULL))
  expect_match(as.character(ui_tags$html), "Corpus Explorer", fixed = TRUE)
  expect_match(as.character(ui_tags$html), "corpus_explorer_panel", fixed = TRUE)

  app <- rword_gui(path = d1, launch.browser = FALSE)
  expect_s3_class(app, "shiny.appobj")

  suppressPackageStartupMessages(suppressWarnings(require("shiny", quietly = TRUE)))
  shiny::testServer(app, {
    init_html <- as.character(output$corpus_explorer_panel$html)
    expect_match(init_html, "scan_corpus_db_btn", fixed = TRUE)

    # Scan corpus directory
    session$setInputs(
      corpus_dir_path = corpus_dir,
      corpus_regex_pattern = "HR =",
      scan_corpus_db_btn = 1L
    )
    scanned_html <- as.character(output$corpus_explorer_panel$html)
    expect_match(scanned_html, "Scanned 2 document(s)", fixed = TRUE)
    expect_match(scanned_html, "alpha.docx", fixed = TRUE)
    expect_match(scanned_html, "beta.docx", fixed = TRUE)

    # Run dplyr preset
    session$setInputs(
      corpus_dplyr_preset = "with_bindings",
      run_corpus_preset_btn = 1L
    )
    preset_html <- as.character(output$corpus_explorer_panel$html)
    expect_match(preset_html, "with_bindings", fixed = TRUE)
    expect_match(preset_html, "alpha.docx", fixed = TRUE)

    # Run valid read-only SQL
    session$setInputs(
      corpus_sql_input = "SELECT path, words FROM rword_corpus ORDER BY words DESC;",
      run_corpus_sql_btn = 1L
    )
    sql_html <- as.character(output$corpus_explorer_panel$html)
    expect_match(sql_html, "Query returned 2 row(s)", fixed = TRUE)

    # Reject mutating SQL cleanly inside GUI without crashing
    expect_no_error(session$setInputs(
      corpus_sql_input = "DROP TABLE rword_corpus",
      run_corpus_sql_btn = 1L
    ))
    err_html <- as.character(output$corpus_explorer_panel$html)
    expect_match(err_html, "Error:", fixed = TRUE)
  })

  # Explicitly verify session$onSessionEnded() disconnects the DuckDB handle
  captured_state <- NULL
  captured_con <- NULL
  state_app <- shiny::shinyApp(
    ui = rword:::.build_gui_ui(d1, NULL),
    server = function(input, output, session) {
      captured_state <<- rword:::.register_corpus_explorer_server(input, output, session, d1)
    }
  )
  shiny::testServer(state_app, {
    session$setInputs(
      corpus_dir_path = corpus_dir,
      corpus_regex_pattern = "",
      scan_corpus_db_btn = 1L
    )
    captured_con <<- captured_state$con
    expect_true(!is.null(captured_con))
    expect_true(DBI::dbIsValid(captured_con))
  })
  expect_null(captured_state$con)
  expect_false(DBI::dbIsValid(captured_con))
})
