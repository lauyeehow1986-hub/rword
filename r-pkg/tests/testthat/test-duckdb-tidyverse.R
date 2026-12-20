test_that("tbl_lazy supports SQL pushdown, tidyselect renaming, max_rows warning, and copy-on-modify", {
  skip_if_not_installed("DBI")
  skip_if_not_installed("duckdb")
  skip_if_not_installed("dplyr")
  skip_if_not_installed("dbplyr")

  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)

  df_big <- data.frame(
    arm = sprintf("Arm_%02d", 1:12),
    n_patients = seq(10L, 120L, by = 10L),
    median_os = seq(11.5, 22.5, by = 1.0),
    stringsAsFactors = FALSE
  )
  DBI::dbWriteTable(con, "trial_arms", df_big, overwrite = TRUE)
  lazy_tbl <- dplyr::tbl(con, "trial_arms") |>
    dplyr::filter(n_patients >= 30L)

  work_dir <- tempfile("rword_lazy_tbl_")
  dir.create(work_dir, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(work_dir, recursive = TRUE, force = TRUE), add = TRUE)

  base_doc <- rword_new() |>
    rword_add_heading("Lazy SQL Table Test", level = 1L)
  base_stats <- rword_stats(base_doc)

  # Expect truncation warning on each call when max_rows = 4L and > 4 matching rows exist
  expect_warning(
    doc_tbl <- base_doc |>
      rword_add_table(lazy_tbl, cols = c(Cohort = arm, Median_OS = median_os), max_rows = 4L),
    "max_rows"
  )
  expect_warning(
    doc_tbl <- doc_tbl |>
      rword_add_bound_table(
        "tbl_lazy_bound",
        lazy_tbl,
        cols = c(Cohort = arm, Enrolled = n_patients),
        alias = "Bound Lazy Cohort",
        max_rows = 4L
      ),
    "max_rows"
  )

  # Copy-on-modify isolation check
  expect_identical(rword_stats(base_doc), base_stats)
  expect_equal(rword_stats(doc_tbl)$tables, 2L)
  expect_equal(rword_stats(doc_tbl)$bindings, 1L)

  out_docx <- file.path(work_dir, "lazy.docx")
  rword_save(doc_tbl, out_docx)
  html <- rword_render_html(out_docx, FALSE)
  expect_match(html, "Cohort", fixed = TRUE)
  expect_match(html, "Median_OS", fixed = TRUE)
  expect_match(html, "Enrolled", fixed = TRUE)
  expect_match(html, "Arm_03", fixed = TRUE)
  expect_match(html, "Arm_06", fixed = TRUE)
  expect_false(grepl("Arm_07", html, fixed = TRUE))

  # Surgical refresh of bound table directly from a filtered tbl_lazy (no warning when <= max_rows)
  small_lazy <- dplyr::tbl(con, "trial_arms") |>
    dplyr::filter(n_patients >= 110L)
  expect_no_warning(
    matched <- rword_refresh_table(
      out_docx,
      "tbl_lazy_bound",
      small_lazy,
      cols = c(UpdatedArm = arm, TotalN = n_patients),
      max_rows = 5L
    )
  )
  expect_equal(matched, 1L)
  html2 <- rword_render_html(out_docx, FALSE)
  expect_match(html2, "UpdatedArm", fixed = TRUE)
  expect_match(html2, "Arm_11", fixed = TRUE)
  expect_match(html2, "Arm_12", fixed = TRUE)
})

test_that("duckplyr_df supports tidyselect renaming and max_rows truncation", {
  skip_if_not_installed("duckplyr")
  skip_if_not_installed("dplyr")

  dp <- duckplyr::as_duckdb_tibble(data.frame(
    model_id = paste0("M", 1:6),
    auc = c(0.81, 0.84, 0.88, 0.79, 0.91, 0.86),
    brier = c(0.14, 0.13, 0.11, 0.16, 0.09, 0.12),
    stringsAsFactors = FALSE
  ))

  out_docx <- tempfile(fileext = ".docx")
  on.exit(unlink(out_docx), add = TRUE)

  expect_warning(
    doc <- rword_new() |>
      rword_add_table(dp, cols = c(Model = model_id, AUC = auc), max_rows = 3L),
    "max_rows"
  )
  expect_warning(
    doc <- doc |>
      rword_add_bound_table("tbl_dp", dp, cols = c(Model = model_id, Brier = brier), max_rows = 3L),
    "max_rows"
  )

  rword_save(doc, out_docx)
  html <- rword_render_html(out_docx, FALSE)
  expect_match(html, "Model", fixed = TRUE)
  expect_match(html, "AUC", fixed = TRUE)
  expect_match(html, "Brier", fixed = TRUE)
  expect_match(html, "M1", fixed = TRUE)
  expect_match(html, "M3", fixed = TRUE)
  expect_false(grepl("M4", html, fixed = TRUE))
})

test_that("rword_corpus_db scans docx corpora into in-memory Arrow/DuckDB and persistent .duckdb", {
  skip_if_not_installed("DBI")
  skip_if_not_installed("duckdb")
  skip_if_not_installed("dplyr")
  skip_if_not_installed("dbplyr")

  ns_exports <- getNamespaceExports("rword")
  expect_true("rword_corpus_db" %in% ns_exports)
  expect_false(".normalize_corpus_for_duckdb" %in% ns_exports)

  corpus_dir <- tempfile("rword_corpus_dir_")
  sub_dir <- file.path(corpus_dir, "nested")
  dir.create(sub_dir, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(corpus_dir, recursive = TRUE, force = TRUE), add = TRUE)

  d1 <- file.path(corpus_dir, "doc1.docx")
  d2 <- file.path(sub_dir, "doc2.docx")
  rword_new() |>
    rword_add_heading("Report Alpha", level = 1L) |>
    rword_add_bound_stat("hr_main", "HR = 0.72") |>
    rword_save(d1)
  rword_new() |>
    rword_add_heading("Report Beta", level = 1L) |>
    rword_add_paragraph("Safety follow-up summary.") |>
    rword_save(d2)

  # 1. In-memory mode scanning a directory recursively
  mem_tbl <- rword_corpus_db(corpus_dir, pattern = "HR =|Safety")
  on.exit(DBI::dbDisconnect(dbplyr::remote_con(mem_tbl), shutdown = TRUE), add = TRUE)

  mem_res <- mem_tbl |>
    dplyr::arrange(path) |>
    dplyr::collect()
  expect_equal(nrow(mem_res), 2L)
  expect_true(all(mem_res$ok))
  expect_equal(sum(mem_res$regex_hits), 2L)

  agg <- mem_tbl |>
    dplyr::summarise(n_docs = dplyr::n(), total_bindings = sum(bindings, na.rm = TRUE)) |>
    dplyr::collect()
  expect_equal(as.integer(agg$n_docs), 2L)
  expect_equal(as.integer(agg$total_bindings), 1L)

  # 2. Reused connection overwrite + 0-file directory handling
  mem_con <- dbplyr::remote_con(mem_tbl)
  empty_dir <- tempfile("rword_empty_corpus_")
  dir.create(empty_dir, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(empty_dir, recursive = TRUE, force = TRUE), add = TRUE)

  overwritten_tbl <- rword_corpus_db(
    c(d1, d2),
    con = mem_con,
    table = "rword_corpus",
    persist = FALSE
  )
  expect_equal(nrow(dplyr::collect(overwritten_tbl)), 2L)

  zero_tbl <- rword_corpus_db(empty_dir, con = mem_con, table = "empty_corpus", persist = FALSE)
  expect_equal(nrow(dplyr::collect(zero_tbl)), 0L)

  # 3. Persistent .duckdb database verification across fresh connection
  db_file <- tempfile(fileext = ".duckdb")
  on.exit(unlink(db_file), add = TRUE)
  persisted_tbl <- rword_corpus_db(c(d1, d2), dbdir = db_file, table = "audit_corpus")
  DBI::dbDisconnect(dbplyr::remote_con(persisted_tbl), shutdown = TRUE)

  reopened_con <- DBI::dbConnect(duckdb::duckdb(), dbdir = db_file, read_only = TRUE)
  on.exit(DBI::dbDisconnect(reopened_con, shutdown = TRUE), add = TRUE)
  reopened_rows <- DBI::dbGetQuery(reopened_con, "SELECT COUNT(*) AS n FROM audit_corpus")
  expect_equal(as.integer(reopened_rows$n), 2L)
})

test_that("rword_mail_merge streams tbl_lazy batches out-of-core, handles duckplyr_df, and empty lazy tables", {
  skip_if_not_installed("DBI")
  skip_if_not_installed("duckdb")
  skip_if_not_installed("dplyr")
  skip_if_not_installed("dbplyr")

  tpl <- tempfile(fileext = ".docx")
  out_lazy_dir <- tempfile("rword_mm_lazy_")
  out_dp_dir <- tempfile("rword_mm_dp_")
  out_empty_dir <- tempfile("rword_mm_lazy_empty_")
  on.exit(unlink(c(tpl, out_lazy_dir, out_dp_dir, out_empty_dir), recursive = TRUE), add = TRUE)

  rword_new() |>
    rword_add_heading("Country Briefing", level = 1L) |>
    rword_add_bound_stat("site_id", "SITE-000") |>
    rword_add_bound_stat("enrolled_n", "0") |>
    rword_save(tpl)

  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)

  sites_df <- data.frame(
    out_stem = c("sg_01", "my_02", "jp_03", "kr_04", "au_05"),
    site_code = c("SG-01", "MY-02", "JP-03", "KR-04", "AU-05"),
    enrolled = c(12L, NA_integer_, 34L, 45L, 56L),
    ignored_extra = letters[1:5],
    stringsAsFactors = FALSE
  )
  DBI::dbWriteTable(con, "sites", sites_df, overwrite = TRUE)
  lazy_sites <- dplyr::tbl(con, "sites") |>
    dplyr::arrange(site_code)

  # Out-of-core streaming with batch_size = 2L across 5 rows (2 + 2 + 1)
  res_lazy <- rword_mail_merge(
    template_docx = tpl,
    data = lazy_sites,
    output_dir = out_lazy_dir,
    filename_col = "out_stem",
    cols = c(site_id = site_code, enrolled_n = enrolled),
    batch_size = 2L,
    na_string = "MISSING"
  )

  expect_s3_class(res_lazy, "tbl_df")
  expect_equal(nrow(res_lazy), 5L)
  expect_equal(res_lazy$row, 1:5)
  expect_equal(res_lazy$matched_bindings, rep(2L, 5L))
  expect_true(all(file.exists(res_lazy$output_path)))

  au_xml <- paste(readLines(unz(file.path(out_lazy_dir, "au_05.docx"), "word/document.xml"), warn = FALSE), collapse = "\n")
  my_xml <- paste(readLines(unz(file.path(out_lazy_dir, "my_02.docx"), "word/document.xml"), warn = FALSE), collapse = "\n")
  expect_match(au_xml, "AU-05", fixed = TRUE)
  expect_match(au_xml, ">56<", fixed = TRUE)
  expect_match(my_xml, ">MISSING<", fixed = TRUE)

  # 0-row tbl_lazy
  empty_lazy <- dplyr::tbl(con, "sites") |>
    dplyr::filter(enrolled < 0L)
  res_empty <- rword_mail_merge(
    template_docx = tpl,
    data_df = empty_lazy,
    output_dir = out_empty_dir,
    batch_size = 2L
  )
  expect_s3_class(res_empty, "tbl_df")
  expect_equal(nrow(res_empty), 0L)
  expect_equal(length(list.files(out_empty_dir)), 0L)

  # duckplyr_df mail merge
  if (rlang::is_installed("duckplyr")) {
    dp_sites <- duckplyr::as_duckdb_tibble(sites_df[1:2, ])
    res_dp <- rword_mail_merge(
      template_docx = tpl,
      data_df = dp_sites,
      output_dir = out_dp_dir,
      cols = c(site_id = site_code, enrolled_n = enrolled),
      prefix = "dp_"
    )
    expect_equal(nrow(res_dp), 2L)
    expect_true(all(grepl("^dp_000[1-2]\\.docx$", basename(res_dp$output_path))))
    expect_true(all(file.exists(res_dp$output_path)))
  }
})

test_that("Phase 2 DuckDB guards validate max_rows, batch_size, and 0-column selections", {
  skip_if_not_installed("DBI")
  skip_if_not_installed("duckdb")
  skip_if_not_installed("dplyr")
  skip_if_not_installed("dbplyr")

  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
  DBI::dbWriteTable(con, "mini", data.frame(a = 1:3, b = 4:6), overwrite = TRUE)
  lazy_mini <- dplyr::tbl(con, "mini")

  doc <- rword_new()
  expect_error(rword_add_table(doc, lazy_mini, max_rows = 0L), "max_rows")
  expect_error(rword_add_table(doc, lazy_mini, max_rows = -5L), "max_rows")
  expect_error(rword_add_table(doc, lazy_mini, cols = tidyselect::starts_with("nope")), "at least one column")
  expect_error(rword_add_bound_table(doc, "id1", lazy_mini, cols = tidyselect::starts_with("nope")), "at least one column")

  tpl <- tempfile(fileext = ".docx")
  out_dir <- tempfile("rword_mm_err_")
  on.exit(unlink(c(tpl, out_dir), recursive = TRUE), add = TRUE)
  doc |> rword_add_bound_stat("a", "0") |> rword_save(tpl)

  expect_error(rword_mail_merge(tpl, lazy_mini, out_dir, batch_size = 0L), "batch_size")
  expect_error(rword_mail_merge(tpl, lazy_mini, out_dir, cols = tidyselect::starts_with("nope")), "at least one column")
})
