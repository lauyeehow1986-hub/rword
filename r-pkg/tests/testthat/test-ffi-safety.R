test_that("exported R wrappers reject NA/empty scalars cleanly and coerce safe NA text values", {
  work_dir <- tempfile("rword_ffi_na_")
  dir.create(work_dir, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(work_dir, recursive = TRUE, force = TRUE), add = TRUE)

  valid_docx <- file.path(work_dir, "valid.docx")
  out_docx <- file.path(work_dir, "out.docx")
  rword_new() |>
    rword_add_heading("FFI Safety", level = 1L) |>
    rword_add_bound_stat("stat_1", "1.00") |>
    rword_save(valid_docx)

  bad_scalars <- list(NA_character_, NA_real_, NA_integer_, character(0), NULL)

  for (bad in bad_scalars) {
    expect_error(rword_read_docx(bad))
    expect_error(rword_refresh(bad, list(stat_1 = "2.00")))
    expect_error(rword_refresh(valid_docx, list(stat_1 = "2.00"), output_path = bad))
    expect_error(rword_pull_redlines(bad))
    expect_error(rword_seal(bad))
    expect_error(rword_seal(valid_docx, output_path = bad))
    expect_error(rword_verify_seal(bad))
    expect_error(rword_sanitize(bad, out_docx))
    expect_error(rword_sanitize(valid_docx, bad))
    expect_error(rword_preflight(bad))
    expect_error(rword_diff(bad, valid_docx, out_docx))
    expect_error(rword_diff(valid_docx, bad, out_docx))
    expect_error(rword_diff(valid_docx, valid_docx, bad))
    expect_error(rword_index_script(bad))
    expect_error(rword_apply_reverse_patch(bad, list(kind = "resize_plot")))
  }

  # rword_scan_corpus rejects NA vectors and non-character vectors, handles character(0)
  expect_error(rword_scan_corpus(NA_character_))
  expect_error(rword_scan_corpus(NA_real_))
  expect_error(rword_scan_corpus(NA_integer_))
  expect_error(rword_scan_corpus(c(valid_docx, NA_character_)))
  expect_error(rword_scan_corpus(valid_docx, pattern = "[unclosed_regex"))

  empty_scan <- rword_scan_corpus(character(0))
  expect_true(is.data.frame(empty_scan))
  expect_equal(nrow(empty_scan), 0L)

  empty_bundle <- rword_scan_corpus(character(0), details = TRUE)
  expect_true(is.list(empty_bundle))
  expect_equal(nrow(empty_bundle$rows), 0L)

  # rword_add_bound_stat rejects bad binding_id, safely coerces NA/empty stat text
  doc <- rword_new()
  for (bad in bad_scalars) {
    expect_error(rword_add_bound_stat(doc, bad, "1.0"))
  }
  expect_no_error(doc <- rword_add_bound_stat(doc, "stat_na_chr", NA_character_))
  expect_no_error(doc <- rword_add_bound_stat(doc, "stat_na_real", NA_real_))
  expect_no_error(doc <- rword_add_bound_stat(doc, "stat_na_int", NA_integer_))
  expect_no_error(doc <- rword_add_bound_stat(doc, "stat_empty", character(0)))
  expect_no_error(doc <- rword_add_paragraph(doc, NA_character_))
  expect_no_error(doc <- rword_add_paragraph(doc, character(0)))
  expect_equal(rword_stats(doc)$bindings, 4L)

  expect_error(rword_add_heading(doc, "Bad level", level = NA_integer_))
  expect_error(rword_add_heading(doc, "Bad level", level = 0L))
  expect_error(rword_add_heading(doc, "Bad level", level = 10L))
  expect_error(rword_save(doc, NA_character_))
  expect_error(rword_save(doc, character(0)))

  # rword_refresh safely coerces NA binding values to na_string
  expect_error(rword_refresh(valid_docx, NA_character_))
  expect_error(rword_refresh(valid_docx, character(0)))
  expect_equal(rword_refresh(valid_docx, list(stat_1 = NA_character_), output_path = out_docx), 1L)
  expect_equal(rword_refresh(valid_docx, list(stat_1 = NA_real_), output_path = out_docx), 1L)
  expect_equal(rword_refresh(valid_docx, list(stat_1 = NA_integer_), output_path = out_docx), 1L)

  # rword_refresh_plot rejects non-finite or non-positive dimensions
  png_path <- file.path(work_dir, "tiny.png")
  writeBin(as.raw(c(
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a,
    0x00, 0x00, 0x00, 0x0d, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53,
    0xde, 0x00, 0x00, 0x00, 0x0c, 0x49, 0x44, 0x41,
    0x54, 0x08, 0xd7, 0x63, 0xf8, 0xff, 0xff, 0x3f,
    0x00, 0x05, 0xfe, 0x02, 0xfe, 0xdc, 0xcc, 0x59,
    0xe7, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4e,
    0x44, 0xae, 0x42, 0x60, 0x82
  )), png_path)
  for (bad_dim in list(NA_real_, NA_integer_, Inf, -Inf, NaN, 0, -2, character(0))) {
    expect_error(rword_refresh_plot(valid_docx, "fig_1", png_path, width_in = bad_dim, height_in = 4))
    expect_error(rword_refresh_plot(valid_docx, "fig_1", png_path, width_in = 4, height_in = bad_dim))
  }
})

test_that("direct Rust extendr FFI entrypoints handle NA, empty vectors, and invalid payloads without panicking", {
  work_dir <- tempfile("rword_ffi_direct_")
  dir.create(work_dir, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(work_dir, recursive = TRUE, force = TRUE), add = TRUE)

  valid_docx <- file.path(work_dir, "valid.docx")
  out_docx <- file.path(work_dir, "out.docx")
  rword_new() |>
    rword_add_bound_stat("stat_1", "1.00") |>
    rword_save(valid_docx)

  bad_scalars <- list(NA_character_, NA_real_, NA_integer_, character(0))
  for (bad in bad_scalars) {
    expect_error(rword:::RwordDoc$read_docx(bad))
    expect_error(rword:::rword_refresh_text_json(bad, out_docx, "{}"))
    expect_error(rword:::rword_pull_redlines_json(bad))
    expect_error(rword:::rword_seal_docx(bad, out_docx, "R 4.5", "note"))
    expect_error(rword:::rword_verify_seal_docx(bad))
    expect_error(rword:::rword_sanitize_docx(bad, out_docx))
    expect_error(rword:::rword_preflight_json(bad))
    expect_error(rword:::rword_file_sha256(bad))
    expect_error(rword:::rword_diff_docx(bad, valid_docx, out_docx, "author"))
    expect_error(rword:::rword_index_script_json(bad))
  }

  doc <- rword:::RwordDoc$new()
  expect_error(doc$add_paragraph(NA_character_, FALSE, FALSE))
  expect_error(doc$add_paragraph("ok", NA, FALSE))
  expect_error(doc$add_heading("ok", NA_integer_))
  expect_error(doc$add_bound_stat(NA_character_, "1", "a"))
  expect_error(doc$add_table_matrix(c("A"), c("1"), 0L))
  expect_error(doc$add_table_matrix(c("A"), c("1"), -3L))
  expect_error(doc$add_table_matrix(c("A"), c("1"), NA_integer_))
  expect_error(doc$add_table_spec_json("{not valid json"))
  expect_error(doc$add_bound_image("fig", "Fig", file.path(work_dir, "missing.png"), NaN, 1000, "alt"))
  expect_error(doc$add_bound_image("fig", "Fig", file.path(work_dir, "missing.png"), -5, 1000, "alt"))

  expect_error(rword:::rword_scan_corpus_json(c(valid_docx, NA_character_), ""))
  expect_error(rword:::rword_scan_corpus_columnar_json(c(valid_docx, NA_character_), "", TRUE, TRUE, TRUE))
  expect_identical(rword:::rword_scan_corpus_json(character(0), ""), "[]")

  expect_error(rword:::rword_refresh_text_json(valid_docx, out_docx, "{bad json"))
  expect_error(rword:::rword_apply_viewer_mutation_json(file.path(work_dir, "missing.R"), "{}", "", FALSE))
  expect_error(rword:::RwordWatcher$start(work_dir, -1L))
  expect_error(rword:::RwordWatcher$start(work_dir, NA_integer_))
  expect_error(rword:::wordcraft_control_send(-1L, "ping", "{}", ""))
  expect_error(rword:::wordcraft_pull_table_json(70000L, ""))
})

test_that("malformed, truncated, empty, random-byte, and non-UTF-8 files raise clean R errors", {
  work_dir <- tempfile("rword_ffi_corrupt_")
  dir.create(work_dir, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(work_dir, recursive = TRUE, force = TRUE), add = TRUE)

  valid_docx <- file.path(work_dir, "valid.docx")
  empty_docx <- file.path(work_dir, "empty.docx")
  random_docx <- file.path(work_dir, "random.docx")
  trunc_docx <- file.path(work_dir, "truncated.docx")
  bad_utf8_r <- file.path(work_dir, "bad_utf8.R")
  out_docx <- file.path(work_dir, "out.docx")

  rword_new() |>
    rword_add_paragraph("Valid baseline document.") |>
    rword_save(valid_docx)

  # 0-byte empty file
  file.create(empty_docx)
  # Deterministic pseudo-random binary payload
  writeBin(as.raw((seq_len(512L) * 73L + 19L) %% 256L), random_docx)
  # Truncated prefix of a valid .docx ZIP archive
  valid_bytes <- readBin(valid_docx, what = "raw", n = file.info(valid_docx)$size)
  writeBin(valid_bytes[seq_len(min(100L, length(valid_bytes)))], trunc_docx)
  # Invalid UTF-8 bytes in an R script
  writeBin(as.raw(c(0xff, 0xfe, 0x80, 0x81, 0x0a)), bad_utf8_r)

  # Empty valid ZIP (End of Central Directory only, 22 bytes) missing word/document.xml
  empty_zip_docx <- file.path(work_dir, "empty_zip.docx")
  writeBin(as.raw(c(
    0x50, 0x4b, 0x05, 0x06, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00
  )), empty_zip_docx)

  for (bad_file in c(empty_docx, random_docx, trunc_docx)) {
    expect_error(rword_read_docx(bad_file))
    expect_error(rword_refresh(bad_file, list(a = "1"), output_path = out_docx))
    expect_error(rword_pull_redlines(bad_file))
    expect_error(rword_seal(bad_file, output_path = out_docx))
    expect_error(rword_verify_seal(bad_file))
    expect_error(rword_sanitize(bad_file, out_docx))
    expect_error(rword_preflight(bad_file))
    expect_error(rword_diff(bad_file, valid_docx, out_docx))
    expect_error(rword_diff(valid_docx, bad_file, out_docx))
  }

  # Valid empty ZIP missing word/document.xml errors cleanly on document readers/diff
  # and safely returns empty/status objects on package-level scanners without crashing
  expect_error(rword_read_docx(empty_zip_docx))
  expect_error(rword_diff(empty_zip_docx, valid_docx, out_docx))
  expect_error(rword_diff(valid_docx, empty_zip_docx, out_docx))
  expect_equal(nrow(rword_pull_redlines(empty_zip_docx)), 0L)
  expect_s3_class(rword_preflight(empty_zip_docx), "rword_preflight")

  expect_error(rword_index_script(bad_utf8_r))
  expect_error(rword:::rword_index_script_json(bad_utf8_r))

  # Batch corpus scan should degrade gracefully per-file without aborting
  scan_res <- rword_scan_corpus(c(valid_docx, empty_docx, random_docx, trunc_docx, empty_zip_docx))
  expect_equal(nrow(scan_res), 5L)
  expect_identical(scan_res$ok, c(TRUE, FALSE, FALSE, FALSE, FALSE))
  expect_true(all(nzchar(scan_res$error[2:5])))
})

test_that("missing paths and directory traversal targets return clean R errors", {
  work_dir <- tempfile("rword_ffi_paths_")
  dir.create(work_dir, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(work_dir, recursive = TRUE, force = TRUE), add = TRUE)

  valid_docx <- file.path(work_dir, "valid.docx")
  rword_new() |>
    rword_add_paragraph("Path safety test.") |>
    rword_save(valid_docx)

  missing_path <- file.path(work_dir, "missing_12345.docx")
  traversal_in <- file.path(work_dir, "..", "..", "nonexistent_rword_dir_xyz", "missing.docx")
  traversal_out <- file.path(work_dir, "..", "nonexistent_rword_dir_xyz", "out.docx")

  for (bad_in in c(missing_path, traversal_in)) {
    expect_error(rword_read_docx(bad_in))
    expect_error(rword:::RwordDoc$read_docx(bad_in))
    expect_error(rword:::rword_file_sha256(bad_in))
    expect_error(rword_refresh(bad_in, list(a = "1")))
    expect_error(rword_pull_redlines(bad_in))
    expect_error(rword_seal(bad_in))
    expect_error(rword_verify_seal(bad_in))
    expect_error(rword_sanitize(bad_in, file.path(work_dir, "out.docx")))
    expect_error(rword_preflight(bad_in))
    expect_error(rword_diff(bad_in, valid_docx, file.path(work_dir, "diff.docx")))
  }

  doc <- rword_new()
  expect_error(rword_save(doc, traversal_out))
  expect_error(doc$save(traversal_out))
  expect_error(rword_sanitize(valid_docx, traversal_out))
  expect_error(rword_seal(valid_docx, output_path = traversal_out))
  expect_error(rword_diff(valid_docx, valid_docx, traversal_out))

  scan_missing <- rword_scan_corpus(c(missing_path, traversal_in))
  expect_equal(nrow(scan_missing), 2L)
  expect_identical(scan_missing$ok, c(FALSE, FALSE))
  expect_true(all(nzchar(scan_missing$error)))
})
