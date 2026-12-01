test_that("rword v3 authors, surgically refreshes <w:sdt>, seals, verifies, and scans corpora", {
  out <- tempfile(fileext = ".docx")
  renv_lock <- tempfile(fileext = ".lock")
  qmd_src <- tempfile(fileext = ".qmd")
  on.exit(unlink(c(out, renv_lock, qmd_src)), add = TRUE)

  writeLines('{"R":{"Version":"4.5.0"}}', renv_lock)
  writeLines(c(
    "---",
    "title: \"Phase III Interim Report\"",
    "---",
    "",
    "Medical writer prose remains intact across data refreshes."
  ), qmd_src)

  doc <- rword_new() |>
    rword_add_heading("Phase III Interim Report", level = 1L) |>
    rword_add_paragraph("Medical writer prose remains intact across data refreshes.", bold = TRUE) |>
    rword_add_bound_stat("primary_hr", "HR = 0.72 (p = 0.002)", alias = "Primary HR") |>
    rword_add_bound_table("cohort_tbl", head(mtcars[, 1:3], 3), alias = "Cohort Table")

  expect_s3_class(doc, c("rword_doc", "RwordDoc"))
  expect_output(printed_doc <- print(doc), "<rword_doc ")
  expect_identical(printed_doc, doc)

  st <- rword_stats(doc)
  expect_equal(st$bindings, 2L)
  expect_equal(st$tables, 1L)

  rword_save(doc, out)
  expect_true(file.exists(out))

  # Surgical <w:sdt> refresh updates ONLY tagged stat & table controls
  matched <- rword_refresh(out, list(primary_hr = "HR = 0.68 (p = 0.0005)"))
  expect_equal(matched, 1L)
  matched_tbl <- rword_refresh_table(out, "cohort_tbl", head(mtcars[, 1:3], 4))
  expect_equal(matched_tbl, 1L)

  # Provenance seal + verification (schema v2 with renv.lock + sessionInfo)
  seal <- rword_seal(
    out,
    source_note = "test-rword.R",
    renv_lock_path = renv_lock,
    include_session_info = TRUE
  )
  expect_equal(as.integer(seal$schema_version), 2L)
  expect_true(nzchar(seal$document_xml_sha256))
  expect_equal(seal$renv_lock_sha256, rword:::rword_file_sha256(renv_lock))
  expect_match(seal$session_info_sha256, "^[0-9a-f]{64}$")

  ver <- rword_verify_seal(out)
  expect_true(isTRUE(ver$intact))

  # Parallel corpus analytics (summary + detailed bundle)
  scan_df <- rword_scan_corpus(out, pattern = "HR = 0\\.68")
  expect_equal(nrow(scan_df), 1L)
  expect_true(isTRUE(scan_df$ok[[1L]]))
  expect_equal(scan_df$regex_hits[[1L]], 1L)

  bundle <- rword_scan_corpus(out, pattern = "HR = 0\\.68", details = TRUE)
  expect_true(is.list(bundle))
  expect_true(all(c("rows", "summary_table", "tables", "redlines", "bindings", "regex_matches") %in% names(bundle)))
  expect_true(is.data.frame(bundle$rows))
  expect_true(is.data.frame(bundle$bindings))
  expect_true(nrow(bundle$bindings) >= 2L)
  expect_true(is.data.frame(bundle$regex_matches))
  expect_true(nrow(bundle$regex_matches) >= 1L)

  # Preflight S3 class & print() + redlines (data.frame & patch)
  pf <- rword_preflight(out)
  expect_s3_class(pf, "rword_preflight")
  expect_true(is.logical(pf$ok))
  expect_output(printed_pf <- print(pf), "<rword_preflight ")
  expect_identical(printed_pf, pf)

  rl <- rword_pull_redlines(out)
  expect_true(is.data.frame(rl))

  patch <- rword_pull_redlines(out, source_path = qmd_src, format = "patch")
  expect_true(is.list(patch))
  expect_true(all(c("source_path", "unified_diff", "hunks_applied", "unresolved_notes") %in% names(patch)))
  expect_equal(as.integer(patch$hunks_applied), 0L)
})

test_that("rword_pull_redlines(format = 'patch') and rword_sanitize(detailed = TRUE) process Track Changes and comments", {
  base_docx <- tempfile(fileext = ".docx")
  redlined_docx <- tempfile(fileext = ".docx")
  sanitized_docx <- tempfile(fileext = ".docx")
  qmd_src <- tempfile(fileext = ".qmd")
  work_dir <- tempfile("rword_redline_zip_")
  on.exit(unlink(c(base_docx, redlined_docx, sanitized_docx, qmd_src, work_dir), recursive = TRUE), add = TRUE)

  writeLines(c(
    "# Clinical Summary",
    "The primary endpoint was met."
  ), qmd_src)

  rword_new() |>
    rword_add_paragraph("Placeholder prose.") |>
    rword_save(base_docx)

  # Detailed sanitize report works on any valid .docx
  rep_clean <- rword_sanitize(base_docx, sanitized_docx, detailed = TRUE)
  expect_true(is.list(rep_clean))
  expect_true(all(c(
    "deletions_removed",
    "insertions_accepted",
    "format_changes_stripped",
    "hidden_runs_removed",
    "parts_removed",
    "total_removed"
  ) %in% names(rep_clean)))

  skip_if_not(nzchar(Sys.which("zip")), "zip utility required to assemble tracked-changes docx fixture")

  dir.create(work_dir, recursive = TRUE, showWarnings = FALSE)
  utils::unzip(base_docx, exdir = work_dir)

  doc_xml_path <- file.path(work_dir, "word", "document.xml")
  doc_xml <- paste(readLines(doc_xml_path, warn = FALSE), collapse = "\n")
  tracked_para <- paste0(
    '<w:p>',
    '<w:r><w:t xml:space="preserve">The primary endpoint was </w:t></w:r>',
    '<w:del w:id="1" w:author="Reviewer" w:date="2026-01-15T10:00:00Z">',
    '<w:r><w:delText>met.</w:delText></w:r>',
    '</w:del>',
    '<w:ins w:id="2" w:author="Reviewer" w:date="2026-01-15T10:01:00Z">',
    '<w:r><w:t>statistically significant.</w:t></w:r>',
    '</w:ins>',
    '</w:p>'
  )
  doc_xml <- sub("<w:p>.*?</w:p>", tracked_para, doc_xml)
  writeBin(charToRaw(enc2utf8(doc_xml)), doc_xml_path)

  # Add comments.xml to exercise parts_removed in detailed sanitize report
  comments_xml <- paste0(
    '<?xml version="1.0" encoding="UTF-8"?>',
    '<w:comments xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">',
    '<w:comment w:id="10" w:author="Reviewer" w:date="2026-01-15T10:02:00Z">',
    '<w:p><w:r><w:t>Please verify HR confidence interval.</w:t></w:r></w:p>',
    '</w:comment>',
    '</w:comments>'
  )
  writeBin(charToRaw(enc2utf8(comments_xml)), file.path(work_dir, "word", "comments.xml"))

  old_wd <- setwd(work_dir)
  on.exit(setwd(old_wd), add = TRUE, after = FALSE)
  utils::zip(
    zipfile = redlined_docx,
    files = list.files(".", recursive = TRUE, include.dirs = FALSE),
    flags = "-r9Xq"
  )
  setwd(old_wd)

  rl_df <- rword_pull_redlines(redlined_docx)
  expect_true(nrow(rl_df) >= 3L)
  expect_true(all(c("deletion", "insertion", "comment") %in% rl_df$kind))

  patch <- rword_pull_redlines(redlined_docx, source_path = qmd_src, format = "patch")
  expect_true(patch$hunks_applied >= 1L)
  expect_match(patch$unified_diff, "@@")
  expect_true(length(patch$unresolved_notes) >= 1L)

  san_rep <- rword_sanitize(redlined_docx, sanitized_docx, detailed = TRUE)
  expect_true(san_rep$deletions_removed >= 1L)
  expect_true(san_rep$insertions_accepted >= 1L)
  expect_true(san_rep$parts_removed >= 1L)
  expect_true(san_rep$total_removed >= 2L)

  rl_after <- rword_pull_redlines(sanitized_docx)
  expect_equal(nrow(rl_after), 0L)
})

test_that("rword v4 bidirectional tree-sitter-r AST lens patches plots and locks computed stats", {
  script <- tempfile(fileext = ".R")
  on.exit(unlink(script), add = TRUE)

  writeLines(c(
    "# Clinical Report",
    "doc <- rword_new() |>",
    "  rword_add_heading(\"Phase III Interim\", level = 1L) |>",
    "  rword_add_bound_stat(\"primary_hr\", sprintf(\"HR = %.2f\", 0.72)) |>",
    "  rword_add_plot(\"fig_km\", NULL, width_in = 6.00, height_in = 4.00, dpi = 300)"
  ), script)

  sm <- rword_index_script(script)
  expect_equal(nrow(sm$entries), 3L)
  expect_true("fig_km" %in% sm$entries$binding_id)

  # Reverse patch presentation_only figure dimensions back to R script
  res <- rword_apply_reverse_patch(
    script,
    list(kind = "resize_plot", binding_id = "fig_km", width_in = 5.25, height_in = 3.5),
    use_ide_buffer = FALSE
  )
  expect_equal(res$status, "applied")
  patched <- paste(readLines(script), collapse = "\n")
  expect_match(patched, "width_in = 5\\.25")
  expect_match(patched, "height_in = 3\\.50")

  # Scientific integrity guardrail: computed_locked stat refuses silent hardcoding
  locked <- rword_apply_reverse_patch(
    script,
    list(kind = "edit_computed_value", binding_id = "primary_hr", proposed_text = "HR = 0.50", author = "Reviewer"),
    use_ide_buffer = FALSE
  )
  expect_equal(locked$status, "locked_review_note")
})

test_that("rword reverse patches ggplot2::labs() and structural pipe step reordering", {
  script <- tempfile(fileext = ".R")
  on.exit(unlink(script), add = TRUE)

  writeLines(c(
    "p_km <- ggplot(mtcars, aes(wt, mpg)) + geom_point()",
    "doc <- rword_new() |>",
    "  rword_add_heading(\"Phase III Interim\", level = 1L) |>",
    "  rword_add_bound_stat(\"primary_hr\", sprintf(\"HR = %.2f\", 0.72)) |>",
    "  rword_add_plot(\"fig_km\", p_km, width_in = 6.00, height_in = 4.00, dpi = 300)"
  ), script)

  labs_res <- rword_apply_reverse_patch(
    script,
    list(
      kind = "update_ggplot_labs",
      binding_id = "fig_km",
      title = "Kaplan-Meier Survival",
      caption = "Data cutoff: 2026"
    ),
    use_ide_buffer = FALSE
  )
  expect_equal(labs_res$status, "applied")
  patched <- paste(readLines(script), collapse = "\n")
  expect_match(patched, 'ggplot2::labs\\(title = "Kaplan-Meier Survival", caption = "Data cutoff: 2026"\\)')

  reorder_res <- rword_apply_reverse_patch(
    script,
    list(kind = "reorder_pipe_step", binding_id = "fig_km", target_index = 1L),
    use_ide_buffer = FALSE
  )
  expect_equal(reorder_res$status, "applied")
  expect_equal(reorder_res$mutability, "structural")
  reordered <- paste(readLines(script), collapse = "\n")
  expect_lt(
    regexpr('rword_add_plot\\("fig_km"', reordered)[[1L]],
    regexpr('rword_add_heading\\("Phase III Interim"', reordered)[[1L]]
  )
})

test_that("RwordWatcher emits debounced filesystem change events and guards reverse writes", {
  script <- tempfile(fileext = ".R")
  on.exit(unlink(script), add = TRUE)
  writeLines("x <- 1", script)

  watcher <- RwordWatcher$start(script, 50L)
  Sys.sleep(0.08)
  writeLines("x <- 2", script)

  events <- list()
  for (i in seq_len(20L)) {
    Sys.sleep(0.05)
    raw <- watcher$drain_events_json()
    parsed <- jsonlite::fromJSON(raw, simplifyVector = FALSE)
    if (length(parsed) > 0L) {
      events <- c(events, parsed)
      break
    }
  }
  expect_true(length(events) >= 1L)

  rec <- watcher$record_reverse_write(script, "x <- 3\n")
  expect_true(rec$epoch >= 1L)
  expect_true(isTRUE(watcher$should_ignore_disk_event(script, "x <- 3\n")))
  expect_false(isTRUE(watcher$should_ignore_disk_event(script, "x <- 3\n")))
})
