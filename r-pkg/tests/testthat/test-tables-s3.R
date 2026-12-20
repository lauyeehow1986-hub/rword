.read_table_doc_xml <- function(docx_path) {
  con <- unz(docx_path, "word/document.xml")
  on.exit(close(con), add = TRUE)
  paste(readLines(con, warn = FALSE), collapse = "\n")
}

test_that("as_rword_table converts data.frame including NA, 0-row, and 1-col", {
  df <- data.frame(
    arm = c("Placebo", NA_character_),
    n = c(42L, NA_integer_),
    rate = c(0.25, 0.50),
    stringsAsFactors = FALSE
  )

  spec <- as_rword_table(df, na_string = "Missing")
  expect_s3_class(spec, "rword_table_spec")
  expect_equal(spec$style_id, "TableGrid")
  expect_equal(length(spec$column_widths_twips), 3L)
  expect_equal(sum(spec$column_widths_twips), 9360L)
  expect_equal(length(spec$rows), 3L)

  expect_true(spec$rows[[1L]]$is_header)
  expect_true(spec$rows[[1L]]$cant_split)
  expect_true(all(vapply(spec$rows[[1L]]$cells, function(c) c$bold, logical(1L))))
  expect_equal(
    vapply(spec$rows[[1L]]$cells, function(c) c$align, character(1L)),
    c("left", "right", "right")
  )

  expect_false(spec$rows[[2L]]$is_header)
  expect_equal(spec$rows[[2L]]$cells[[1L]]$text, "Placebo")
  expect_equal(spec$rows[[2L]]$cells[[2L]]$text, "42")
  expect_equal(spec$rows[[3L]]$cells[[1L]]$text, "Missing")
  expect_equal(spec$rows[[3L]]$cells[[2L]]$text, "Missing")

  expect_output(printed <- print(spec), "<rword_table_spec rows=3 cols=3 style=TableGrid>")
  expect_identical(printed, spec)

  empty_df <- df[0, , drop = FALSE]
  empty_spec <- as_rword_table(empty_df)
  expect_s3_class(empty_spec, "rword_table_spec")
  expect_equal(length(empty_spec$rows), 1L)
  expect_true(empty_spec$rows[[1L]]$is_header)

  one_col <- data.frame(only_col = c("A", "B"), stringsAsFactors = FALSE)
  one_spec <- as_rword_table(one_col)
  expect_equal(one_spec$column_widths_twips, 9360L)
  parsed_json <- jsonlite::fromJSON(.table_spec_to_json(one_spec), simplifyVector = FALSE)
  expect_true(is.list(parsed_json$column_widths_twips))
  expect_equal(length(parsed_json$column_widths_twips), 1L)
})

test_that("as_rword_table preserves exact tibble column names without syntactic mangling", {
  skip_if_not_installed("tibble")

  tbl <- tibble::tibble(
    `Treatment Arm` = c("Active", "Control"),
    `Mean (SD)` = c(12.4, 10.1),
    `95% CI` = c("10.1-14.7", NA_character_)
  )

  spec <- as_rword_table(tbl, na_string = "--")
  expect_s3_class(spec, "rword_table_spec")
  hdr_texts <- vapply(spec$rows[[1L]]$cells, function(c) c$text, character(1L))
  expect_equal(hdr_texts, c("Treatment Arm", "Mean (SD)", "95% CI"))
  expect_equal(spec$rows[[3L]]$cells[[3L]]$text, "--")
})

test_that("as_rword_table converts gt_tbl with spanners, styles, and footnotes", {
  skip_if_not_installed("gt")

  df <- data.frame(
    group = c("Cohort A", "Cohort B"),
    n = c(25L, NA_integer_),
    mean_age = c(54.2, 61.8),
    stringsAsFactors = FALSE
  )

  gt_obj <- gt::gt(df) |>
    gt::tab_spanner(label = "Demographics", columns = c("n", "mean_age")) |>
    gt::tab_style(
      style = gt::cell_fill(color = "#EEF2FF"),
      locations = gt::cells_body(columns = "n", rows = 1L)
    ) |>
    gt::tab_footnote(
      footnote = "All patients aged >= 18 years.",
      locations = gt::cells_column_labels(columns = "mean_age")
    )

  spec <- as_rword_table(gt_obj, na_string = "NR")
  expect_s3_class(spec, "rword_table_spec")
  expect_equal(length(spec$column_widths_twips), 3L)

  # Spanner row + column header row + 2 body rows + 1 footnote row = 5 rows
  expect_equal(length(spec$rows), 5L)

  spanner_row <- spec$rows[[1L]]
  expect_true(spanner_row$is_header)
  expect_true(spanner_row$cant_split)
  expect_equal(length(spanner_row$cells), 2L)
  expect_equal(spanner_row$cells[[1L]]$grid_span, 1L)
  expect_equal(spanner_row$cells[[2L]]$text, "Demographics")
  expect_equal(spanner_row$cells[[2L]]$grid_span, 2L)

  header_row <- spec$rows[[2L]]
  expect_true(header_row$is_header)
  expect_equal(
    vapply(header_row$cells, function(c) c$text, character(1L)),
    c("group", "n", "mean_age")
  )

  expect_equal(spec$rows[[3L]]$cells[[2L]]$shading_hex, "EEF2FF")
  expect_equal(spec$rows[[4L]]$cells[[2L]]$text, "NR")

  footnote_row <- spec$rows[[5L]]
  expect_false(footnote_row$is_header)
  expect_equal(length(footnote_row$cells), 1L)
  expect_equal(footnote_row$cells[[1L]]$grid_span, 3L)
  expect_true(footnote_row$cells[[1L]]$italic)
  expect_equal(footnote_row$cells[[1L]]$text, "All patients aged >= 18 years.")
})

test_that("as_rword_table converts flextable with header lines, merge_h, styles, widths, and footer", {
  skip_if_not_installed("flextable")

  df <- data.frame(
    arm = c("Drug X", "Placebo"),
    n = c(100L, 98L),
    rate = c(0.45, NA_real_),
    stringsAsFactors = FALSE
  )

  ft <- flextable::flextable(df) |>
    flextable::add_header_lines("Efficacy Summary") |>
    flextable::merge_h(part = "header") |>
    flextable::bg(i = 1L, j = 2L, bg = "#FFE0B2", part = "body") |>
    flextable::bold(i = 1L, j = 1L, bold = TRUE, part = "body") |>
    flextable::italic(i = 2L, j = 2L, italic = TRUE, part = "body") |>
    flextable::color(i = 2L, j = 1L, color = "red", part = "body") |>
    flextable::align(j = 1L, align = "center", part = "body") |>
    flextable::width(width = c(2.0, 1.5, 1.5)) |>
    flextable::add_footer_lines("ITT population")

  spec <- as_rword_table(ft, na_string = "N/A")
  expect_s3_class(spec, "rword_table_spec")
  expect_equal(spec$column_widths_twips, c(2880L, 2160L, 2160L))

  # 2 header rows + 2 body rows + 1 footer row = 5 rows
  expect_equal(length(spec$rows), 5L)

  top_hdr <- spec$rows[[1L]]
  expect_true(top_hdr$is_header)
  expect_true(top_hdr$cant_split)
  expect_equal(length(top_hdr$cells), 1L)
  expect_equal(top_hdr$cells[[1L]]$text, "Efficacy Summary")
  expect_equal(top_hdr$cells[[1L]]$grid_span, 3L)

  body1 <- spec$rows[[3L]]
  expect_false(body1$is_header)
  expect_true(body1$cells[[1L]]$bold)
  expect_equal(body1$cells[[1L]]$align, "center")
  expect_equal(body1$cells[[2L]]$shading_hex, "FFE0B2")

  body2 <- spec$rows[[4L]]
  expect_equal(body2$cells[[1L]]$color_hex, "FF0000")
  expect_true(body2$cells[[2L]]$italic)
  expect_equal(body2$cells[[3L]]$text, "N/A")

  ftr <- spec$rows[[5L]]
  expect_false(ftr$is_header)
  expect_equal(length(ftr$cells), 1L)
  expect_equal(ftr$cells[[1L]]$text, "ITT population")
  expect_equal(ftr$cells[[1L]]$grid_span, 3L)
})

test_that("as_rword_table parses knitr::kable pipe, simple, and html formats", {
  skip_if_not_installed("knitr")

  df <- data.frame(
    item = c("Alpha", "Beta"),
    count = c(10L, 20L),
    score = c(1.5, 2.5),
    stringsAsFactors = FALSE
  )

  k_pipe <- knitr::kable(df, format = "pipe", align = c("l", "c", "r"))
  spec_pipe <- as_rword_table(k_pipe)
  expect_s3_class(spec_pipe, "rword_table_spec")
  expect_equal(length(spec_pipe$rows), 3L)
  expect_true(spec_pipe$rows[[1L]]$is_header)
  expect_equal(
    vapply(spec_pipe$rows[[1L]]$cells, function(c) c$align, character(1L)),
    c("left", "center", "right")
  )
  expect_equal(
    vapply(spec_pipe$rows[[2L]]$cells, function(c) c$text, character(1L)),
    c("Alpha", "10", "1.5")
  )

  k_simple <- knitr::kable(df, format = "simple")
  spec_simple <- as_rword_table(k_simple)
  expect_s3_class(spec_simple, "rword_table_spec")
  expect_equal(length(spec_simple$rows), 3L)
  expect_equal(
    vapply(spec_simple$rows[[3L]]$cells, function(c) c$text, character(1L)),
    c("Beta", "20", "2.5")
  )

  skip_if_not_installed("xml2")
  k_html <- knitr::kable(df, format = "html")
  spec_html <- as_rword_table(k_html)
  expect_s3_class(spec_html, "rword_table_spec")
  expect_equal(length(spec_html$rows), 3L)
  expect_true(spec_html$rows[[1L]]$is_header)
  expect_equal(
    vapply(spec_html$rows[[2L]]$cells, function(c) c$text, character(1L)),
    c("Alpha", "10", "1.5")
  )
})

test_that("rword_add_table, rword_add_bound_table, and rword_refresh_table emit valid OOXML table tags", {
  skip_if_not_installed("gt")
  skip_if_not_installed("flextable")

  out_docx <- tempfile(fileext = ".docx")
  on.exit(unlink(out_docx), add = TRUE)

  ft <- flextable::flextable(data.frame(
    arm = c("Drug", "Placebo"),
    n = c(50L, 48L),
    stringsAsFactors = FALSE
  )) |>
    flextable::add_header_lines("Study Arm Counts") |>
    flextable::merge_h(part = "header") |>
    flextable::bg(i = 1L, j = 2L, bg = "#DDEEFF", part = "body") |>
    flextable::width(width = c(2.0, 1.5))

  gt_init <- gt::gt(data.frame(metric = "ORR", value = "42%", stringsAsFactors = FALSE))
  gt_updated <- gt::gt(data.frame(metric = "ORR", value = "48%", stringsAsFactors = FALSE))

  doc <- rword_new() |>
    rword_add_table(ft) |>
    rword_add_bound_table("tbl_eff", gt_init, alias = "Efficacy Table")

  rword_save(doc, out_docx)
  expect_true(file.exists(out_docx))

  matched <- rword_refresh_table(out_docx, "tbl_eff", gt_updated)
  expect_equal(matched, 1L)

  doc_xml <- .read_table_doc_xml(out_docx)
  expect_match(doc_xml, "<w:gridCol\\b")
  expect_match(doc_xml, "<w:gridSpan\\b")
  expect_match(doc_xml, "<w:shd\\b")
  expect_match(doc_xml, "<w:tblHeader\\s*/>")
  expect_match(doc_xml, "<w:sdt\\b")
  expect_match(doc_xml, "48%")
})

test_that("rword_add_table, rword_add_bound_table, and rword_refresh_table support legacy df = argument", {
  out_docx <- tempfile(fileext = ".docx")
  on.exit(unlink(out_docx), add = TRUE)

  df1 <- data.frame(arm = c("A", "B"), n = c(10L, 12L), stringsAsFactors = FALSE)
  df2 <- data.frame(arm = c("A", "B"), n = c(15L, 18L), stringsAsFactors = FALSE)

  doc <- rword_new() |>
    rword_add_table(df = df1) |>
    rword_add_bound_table("tbl_legacy", df = df1, alias = "Legacy Table")

  st <- rword_stats(doc)
  expect_equal(st$tables, 2L)
  expect_equal(st$bindings, 1L)

  rword_save(doc, out_docx)
  matched <- rword_refresh_table(out_docx, "tbl_legacy", df = df2)
  expect_equal(matched, 1L)

  doc_xml <- .read_table_doc_xml(out_docx)
  expect_match(doc_xml, "15")
  expect_match(doc_xml, "18")
})
