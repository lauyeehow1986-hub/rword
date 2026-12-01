test_that("rword_diff generates native Track Changes round-tripped by rword_pull_redlines", {
  work_dir <- tempfile("rword_diff_test_")
  dir.create(work_dir, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(work_dir, recursive = TRUE), add = TRUE)

  old_docx <- file.path(work_dir, "old.docx")
  new_docx <- file.path(work_dir, "new.docx")
  diff_docx <- file.path(work_dir, "diff.docx")

  rword_new() |>
    rword_add_heading("Phase III Interim Report", level = 1L) |>
    rword_add_paragraph("The primary endpoint HR was 0.72 in Cohort A.") |>
    rword_add_paragraph("Legacy draft note to remove.") |>
    rword_save(old_docx)

  rword_new() |>
    rword_add_heading("Phase III Interim Report", level = 1L) |>
    rword_add_paragraph("The primary endpoint HR was 0.68 in Cohort A.") |>
    rword_add_paragraph("Final DSMB addendum approved.") |>
    rword_save(new_docx)

  res <- rword_diff(old_docx, new_docx, diff_docx, author = "Biostatistician")

  expect_true(is.list(res))
  expect_true(res$insertions >= 1L)
  expect_true(res$deletions >= 1L)
  expect_true(res$unchanged_paragraphs >= 1L)
  expect_true(res$modified_paragraphs >= 1L)
  expect_identical(res$output_path, diff_docx)
  expect_true(file.exists(diff_docx))

  redlines <- rword_pull_redlines(diff_docx)
  expect_true(is.data.frame(redlines))
  expect_true(nrow(redlines) >= 2L)
  expect_true("insertion" %in% redlines$kind)
  expect_true("deletion" %in% redlines$kind)
  expect_true(all(redlines$author == "Biostatistician"))
  expect_true(any(redlines$kind == "deletion" & trimws(redlines$text) == "0.72"))
  expect_true(any(redlines$kind == "insertion" & trimws(redlines$text) == "0.68"))

  expect_error(rword_diff(file.path(work_dir, "missing.docx"), new_docx, diff_docx))
  expect_error(rword_diff(old_docx, file.path(work_dir, "missing.docx"), diff_docx))
  expect_error(rword_diff(old_docx, new_docx, "", author = "Biostatistician"))
  expect_error(rword_diff(old_docx, new_docx, diff_docx, author = "   "))
})
