test_that("rword_mail_merge generates per-row docx files with na_string replacement", {
  tpl <- tempfile(fileext = ".docx")
  out_dir <- tempfile("rword_mm_out_")
  on.exit(unlink(c(tpl, out_dir), recursive = TRUE), add = TRUE)

  rword_new() |>
    rword_add_heading("Site Enrollment Summary", level = 1L) |>
    rword_add_paragraph("Fixed regulatory preamble stays unchanged.") |>
    rword_add_bound_stat("site_id", "SITE-000", alias = "Site ID") |>
    rword_add_bound_stat("enrolled_n", "0", alias = "Enrolled N") |>
    rword_save(tpl)

  df <- data.frame(
    site_id = c("SG-01", "MY-02", "JP-03"),
    enrolled_n = c(42L, NA_integer_, 19L),
    stringsAsFactors = FALSE
  )

  res <- rword_mail_merge(
    template_docx = tpl,
    data_df = df,
    output_dir = out_dir,
    format = "docx",
    prefix = "site_",
    na_string = "TBD"
  )

  expect_s3_class(res, "data.frame")
  expect_equal(nrow(res), 3L)
  expect_equal(res$row, 1:3)
  expect_equal(res$matched_bindings, c(2L, 2L, 2L))
  expect_true(all(file.exists(res$docx_path)))
  expect_identical(res$docx_path, res$output_path)
  expect_true(all(grepl("^site_000[1-3]\\.docx$", basename(res$output_path))))

  read_doc_xml <- function(docx_path) {
    con <- unz(docx_path, "word/document.xml")
    on.exit(close(con), add = TRUE)
    paste(readLines(con, warn = FALSE), collapse = "\n")
  }

  xml1 <- read_doc_xml(res$output_path[[1L]])
  xml2 <- read_doc_xml(res$output_path[[2L]])
  expect_match(xml1, "SG-01")
  expect_match(xml1, ">42<")
  expect_match(xml1, "Fixed regulatory preamble stays unchanged\\.")
  expect_match(xml2, "MY-02")
  expect_match(xml2, ">TBD<")
})

test_that("rword_mail_merge sanitizes filename_col and handles 0-row data.frame", {
  tpl <- tempfile(fileext = ".docx")
  out_dir_san <- tempfile("rword_mm_san_")
  out_dir_empty <- tempfile("rword_mm_empty_")
  on.exit(unlink(c(tpl, out_dir_san, out_dir_empty), recursive = TRUE), add = TRUE)

  rword_new() |>
    rword_add_bound_stat("site_id", "INIT") |>
    rword_add_bound_stat("enrolled_n", "0") |>
    rword_save(tpl)

  dirty_df <- data.frame(
    site_id = c("Site A/B: 01", "../../escape", "///"),
    enrolled_n = c(10L, 20L, 30L),
    stringsAsFactors = FALSE
  )

  res_san <- rword_mail_merge(
    template_docx = tpl,
    data_df = dirty_df,
    output_dir = out_dir_san,
    format = "docx",
    filename_col = "site_id",
    prefix = "fallback_"
  )

  expect_equal(nrow(res_san), 3L)
  expect_true(all(file.exists(res_san$output_path)))
  norm_dir <- normalizePath(out_dir_san, winslash = "/", mustWork = TRUE)
  expect_true(all(dirname(normalizePath(res_san$output_path, winslash = "/")) == norm_dir))
  expect_false(any(grepl("\\.\\.", basename(res_san$output_path))))
  expect_match(basename(res_san$output_path[[1L]]), "^Site_A_B__01\\.docx$")
  expect_match(basename(res_san$output_path[[3L]]), "^fallback_0003\\.docx$")

  empty_df <- dirty_df[0, , drop = FALSE]
  res_empty <- rword_mail_merge(
    template_docx = tpl,
    data_df = empty_df,
    output_dir = out_dir_empty,
    format = "docx"
  )

  expect_s3_class(res_empty, "data.frame")
  expect_equal(nrow(res_empty), 0L)
  expect_equal(length(list.files(out_dir_empty)), 0L)
})

test_that("rword_mail_merge exports PDFs in batch when wordcraft-cli is available", {
  skip_on_cran()
  skip_if_not(nzchar(Sys.which("wordcraft-cli")), "wordcraft-cli not installed on PATH")

  tpl <- tempfile(fileext = ".docx")
  out_dir <- tempfile("rword_mm_pdf_")
  on.exit(unlink(c(tpl, out_dir), recursive = TRUE), add = TRUE)

  rword_new() |>
    rword_add_bound_stat("site_id", "SITE-000") |>
    rword_save(tpl)

  df <- data.frame(site_id = c("SG-01", "MY-02"), stringsAsFactors = FALSE)
  res <- rword_mail_merge(tpl, df, out_dir, format = "pdf", prefix = "pdf_")

  expect_equal(nrow(res), 2L)
  expect_true(all(grepl("\\.pdf$", res$output_path)))
  expect_true(all(file.exists(res$output_path)))
})
