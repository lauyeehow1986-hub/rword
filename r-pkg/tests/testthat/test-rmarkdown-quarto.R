test_that("rword_document() constructs a valid rmarkdown_output_format", {
  skip_if_not_installed("rmarkdown")

  fmt <- rword_document()
  expect_s3_class(fmt, "rmarkdown_output_format")
  expect_true(is.function(fmt$post_processor))

  expect_error(rword_document(pdf_profile = "invalid-profile"))
})

test_that("rmarkdown::render() with rword_document() auto-tags tables and embeds sourcemap", {
  skip_if_not_installed("rmarkdown")
  skip_if_not(rmarkdown::pandoc_available())

  work_dir <- tempfile("rword_rmd_render_")
  dir.create(work_dir, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(work_dir, recursive = TRUE, force = TRUE), add = TRUE)

  rmd_path <- file.path(work_dir, "report.Rmd")
  out_docx <- file.path(work_dir, "report.docx")
  unzip_dir <- file.path(work_dir, "unzipped")

  writeLines(c(
    "---",
    "title: \"Clinical Report\"",
    "---",
    "",
    "# Summary",
    "",
    "Primary cohort summary paragraph.",
    "",
    "| Arm | N | HR |",
    "| --- | --- | --- |",
    "| Treatment | 120 | 0.72 |",
    "| Control | 118 | 1.00 |"
  ), rmd_path)

  rendered <- rmarkdown::render(
    input = rmd_path,
    output_format = rword_document(auto_tag_sdt = TRUE, embed_sourcemap = TRUE),
    output_file = out_docx,
    quiet = TRUE
  )

  expect_true(file.exists(rendered))

  zip_entries <- utils::unzip(rendered, list = TRUE)$Name
  expect_true("word/document.xml" %in% zip_entries)
  expect_true("customXml/rword-sourcemap.xml" %in% zip_entries)

  dir.create(unzip_dir, recursive = TRUE, showWarnings = FALSE)
  utils::unzip(rendered, exdir = unzip_dir)

  doc_xml <- paste(
    readLines(file.path(unzip_dir, "word", "document.xml"), warn = FALSE),
    collapse = "\n"
  )
  expect_match(doc_xml, "<w:sdt[ >]")
  expect_match(doc_xml, "rword:binding:tbl_1")
})

test_that("rword_use_quarto_extension() installs extension files and respects overwrite", {
  proj_dir <- tempfile("rword_quarto_ext_")
  dir.create(proj_dir, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(proj_dir, recursive = TRUE, force = TRUE), add = TRUE)

  ext_dir <- rword_use_quarto_extension(dir = proj_dir)
  yml_path <- file.path(proj_dir, "_extensions", "rword", "_extension.yml")
  lua_path <- file.path(proj_dir, "_extensions", "rword", "rword-sdt.lua")

  expect_identical(ext_dir, file.path(proj_dir, "_extensions", "rword"))
  expect_true(file.exists(yml_path))
  expect_true(file.exists(lua_path))

  # Respect overwrite = FALSE
  writeLines("sentinel", yml_path)
  rword_use_quarto_extension(dir = proj_dir, overwrite = FALSE)
  expect_identical(readLines(yml_path, warn = FALSE), "sentinel")

  # Respect overwrite = TRUE
  rword_use_quarto_extension(dir = proj_dir, overwrite = TRUE)
  expect_true(any(grepl("rword-sdt\\.lua", readLines(yml_path, warn = FALSE))))

  expect_error(rword_use_quarto_extension(), "non-empty character path")
  expect_error(rword_use_quarto_extension(dir = ""), "non-empty character path")
  expect_error(rword_use_quarto_extension(dir = NA_character_), "non-empty character path")
})

test_that("rword_document(auto_tag_sdt = FALSE, embed_sourcemap = TRUE) embeds sourcemap without wrapping tables", {
  skip_if_not_installed("rmarkdown")
  skip_if_not(rmarkdown::pandoc_available())

  work_dir <- tempfile("rword_rmd_nosdt_")
  dir.create(work_dir, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(work_dir, recursive = TRUE, force = TRUE), add = TRUE)

  rmd_path <- file.path(work_dir, "nosdt.Rmd")
  out_docx <- file.path(work_dir, "nosdt.docx")
  unzip_dir <- file.path(work_dir, "unzipped")

  writeLines(c(
    "---",
    "title: \"Sourcemap Only\"",
    "---",
    "",
    "| Arm | N |",
    "| --- | --- |",
    "| A | 10 |",
    "| B | 12 |"
  ), rmd_path)

  rendered <- rmarkdown::render(
    input = rmd_path,
    output_format = rword_document(auto_tag_sdt = FALSE, embed_sourcemap = TRUE),
    output_file = out_docx,
    quiet = TRUE
  )

  expect_true(file.exists(rendered))

  zip_entries <- utils::unzip(rendered, list = TRUE)$Name
  expect_true("word/document.xml" %in% zip_entries)
  expect_true("customXml/rword-sourcemap.xml" %in% zip_entries)

  sm_raw <- rword:::rword_read_sourcemap_docx(rendered)
  expect_true(is.character(sm_raw) && nzchar(sm_raw))
  sm <- jsonlite::fromJSON(sm_raw, simplifyVector = TRUE)
  expect_true(is.character(sm$source_path) && nzchar(sm$source_path))

  dir.create(unzip_dir, recursive = TRUE, showWarnings = FALSE)
  utils::unzip(rendered, exdir = unzip_dir)
  doc_xml <- paste(
    readLines(file.path(unzip_dir, "word", "document.xml"), warn = FALSE),
    collapse = "\n"
  )
  expect_false(grepl("rword:binding:tbl_1", doc_xml, fixed = TRUE))
  expect_false(grepl("<w:sdt[ >]", doc_xml))
})

test_that("rmarkdown::render() with rword_document() preserves Arc<Document> branching inside chunks", {
  skip_if_not_installed("rmarkdown")
  skip_if_not_installed("knitr")
  skip_if_not(rmarkdown::pandoc_available())

  work_dir <- tempfile("rword_rmd_arc_")
  dir.create(work_dir, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(work_dir, recursive = TRUE, force = TRUE), add = TRUE)

  rmd_path <- file.path(work_dir, "arc_branching.Rmd")
  out_docx <- file.path(work_dir, "arc_branching.docx")
  unzip_dir <- file.path(work_dir, "unzipped")

  writeLines(c(
    "---",
    "title: \"Arc Branching Report\"",
    "---",
    "",
    "```{r arc-branch, echo=FALSE}",
    "base_doc <- rword_new() |>",
    "  rword_add_heading(\"Cohort Overview\", level = 1L) |>",
    "  rword_add_bound_stat(\"n_subj\", \"238\")",
    "branch_doc <- base_doc |>",
    "  rword_add_table(head(mtcars[, 1:3], 3))",
    "base_stats <- rword_stats(base_doc)",
    "branch_stats <- rword_stats(branch_doc)",
    "stopifnot(base_stats$tables == 0L, branch_stats$tables == 1L)",
    "knitr::kable(head(mtcars[, 1:3], 3))",
    "```"
  ), rmd_path)

  chunk_env <- new.env(parent = globalenv())
  rendered <- rmarkdown::render(
    input = rmd_path,
    output_format = rword_document(auto_tag_sdt = TRUE, embed_sourcemap = TRUE),
    output_file = out_docx,
    envir = chunk_env,
    quiet = TRUE
  )

  expect_true(file.exists(rendered))
  expect_identical(chunk_env$base_stats$tables, 0L)
  expect_identical(chunk_env$branch_stats$tables, 1L)

  dir.create(unzip_dir, recursive = TRUE, showWarnings = FALSE)
  utils::unzip(rendered, exdir = unzip_dir)
  doc_xml <- paste(
    readLines(file.path(unzip_dir, "word", "document.xml"), warn = FALSE),
    collapse = "\n"
  )
  expect_match(doc_xml, "<w:sdt[ >]")
  expect_match(doc_xml, "rword:binding:tbl_1")
})

test_that("rword_pull_redlines() accepts source_qmd alias for format = 'patch'", {
  docx_path <- tempfile(fileext = ".docx")
  qmd_path <- tempfile(fileext = ".qmd")
  on.exit(unlink(c(docx_path, qmd_path)), add = TRUE)

  writeLines(c(
    "---",
    "title: \"Redline Test\"",
    "---",
    "",
    "The primary endpoint was met."
  ), qmd_path)

  rword_new() |>
    rword_add_paragraph("The primary endpoint was met.") |>
    rword_save(docx_path)

  patch <- rword_pull_redlines(docx_path, source_qmd = qmd_path, format = "patch")
  expect_true(is.list(patch))
  expect_true("unified_diff" %in% names(patch))
  expect_true("source_path" %in% names(patch))
})
