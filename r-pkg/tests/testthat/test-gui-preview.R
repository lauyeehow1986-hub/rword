test_that("rword_preview() renders standalone HTML5 from rword_doc and saved .docx with XSS escaping, bindings, PNG, Track Changes, and GxP seal", {
  tmp_dir <- tempfile("rword_gui_preview_")
  dir.create(tmp_dir, recursive = TRUE)
  on.exit(unlink(tmp_dir, recursive = TRUE, force = TRUE), add = TRUE)

  png_path <- file.path(tmp_dir, "plot.png")
  grDevices::png(png_path, width = 320, height = 240, res = 96)
  plot(1:5, (1:5)^2, type = "b", main = "Preview Plot")
  grDevices::dev.off()
  expect_true(file.exists(png_path))

  doc <- rword_new() |>
    rword_add_heading("Phase III Preview Report", level = 1L) |>
    rword_add_paragraph("Untrusted payload: <script>alert(1)</script> should be escaped.") |>
    rword_add_bound_stat("primary_hr", "HR = 0.72 (p = 0.002)", alias = "Primary HR") |>
    rword_add_bound_table("cohort_tbl", head(mtcars[, 1:3], 3), alias = "Cohort Table") |>
    rword_add_plot("fig_km", png_path, width_in = 4, height_in = 3, dpi = 96, alias = "KM Curve")

  # 1. Preview directly from an in-memory rword_doc object
  html_from_doc <- file.path(tmp_dir, "from_doc.html")
  ret_doc <- rword_preview(doc, output_html = html_from_doc, open = FALSE, inspector = TRUE)
  expect_identical(ret_doc, html_from_doc)
  expect_true(file.exists(html_from_doc))

  raw_doc_html <- paste(readLines(html_from_doc, encoding = "UTF-8", warn = FALSE), collapse = "\n")
  expect_match(raw_doc_html, "<!DOCTYPE html>", ignore.case = TRUE)
  expect_false(grepl("<script>alert\\(1\\)</script>", raw_doc_html, fixed = FALSE))
  expect_match(raw_doc_html, "&lt;script&gt;alert\\(1\\)&lt;/script&gt;")
  expect_match(raw_doc_html, "primary_hr")
  expect_match(raw_doc_html, "cohort_tbl")
  expect_match(raw_doc_html, "fig_km")
  expect_match(raw_doc_html, "data:image/png;base64,")

  # 2. Preview from saved + GxP-sealed .docx file
  saved_docx <- file.path(tmp_dir, "sealed_report.docx")
  rword_save(doc, saved_docx)
  seal <- rword_seal(saved_docx, source_note = "test-gui-preview.R")
  expect_match(seal$document_xml_sha256, "^[0-9a-f]{64}$")

  html_from_file <- rword_preview(saved_docx, open = FALSE, inspector = TRUE)
  on.exit(unlink(html_from_file, force = TRUE), add = TRUE)
  expect_true(file.exists(html_from_file))

  raw_file_html <- paste(readLines(html_from_file, encoding = "UTF-8", warn = FALSE), collapse = "\n")
  expect_match(raw_file_html, "<!DOCTYPE html>", ignore.case = TRUE)
  expect_false(grepl("<script>alert\\(1\\)</script>", raw_file_html, fixed = FALSE))
  expect_match(raw_file_html, "&lt;script&gt;alert\\(1\\)&lt;/script&gt;")
  expect_match(raw_file_html, "primary_hr")
  expect_match(raw_file_html, "cohort_tbl")
  expect_match(raw_file_html, "fig_km")
  expect_match(raw_file_html, "data:image/png;base64,")
  expect_match(raw_file_html, "SHA-256|seal|verified|intact", ignore.case = TRUE)

  # 3. Preview from a Track Changes diff .docx created via rword_diff()
  old_docx <- file.path(tmp_dir, "old.docx")
  new_docx <- file.path(tmp_dir, "new.docx")
  diff_docx <- file.path(tmp_dir, "diff.docx")
  rword_new() |>
    rword_add_paragraph("The primary endpoint was met.") |>
    rword_save(old_docx)
  rword_new() |>
    rword_add_paragraph("The primary endpoint was statistically significant.") |>
    rword_save(new_docx)
  diff_res <- rword_diff(old_docx, new_docx, diff_docx, author = "Reviewer")
  expect_true(diff_res$insertions >= 1L)
  rword_seal(diff_docx, source_note = "diff-seal")

  html_diff <- file.path(tmp_dir, "diff.html")
  rword_preview(diff_docx, output_html = html_diff, open = FALSE, inspector = TRUE)
  raw_diff_html <- paste(readLines(html_diff, encoding = "UTF-8", warn = FALSE), collapse = "\n")
  expect_match(raw_diff_html, "<!DOCTYPE html>", ignore.case = TRUE)
  expect_match(raw_diff_html, "statistically")
  expect_match(raw_diff_html, "met\\.")
  expect_match(raw_diff_html, "<ins|rword-ins|ins", ignore.case = TRUE)
  expect_match(raw_diff_html, "<del|rword-del|del", ignore.case = TRUE)
  expect_match(raw_diff_html, "SHA-256|seal|verified|intact", ignore.case = TRUE)
})

test_that("rword_preview() rejects invalid inputs cleanly", {
  expect_error(rword_preview(NA_character_, open = FALSE))
  expect_error(rword_preview(character(0), open = FALSE))
  expect_error(rword_preview(NULL, open = FALSE))
  expect_error(rword_preview("", open = FALSE))
  expect_error(rword_preview(file.path(tempdir(), "does-not-exist-12345.docx"), open = FALSE))
})

test_that("rword_gui() constructs a standalone shiny.appobj without WordCraft", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("htmltools")

  tmp_docx <- tempfile(fileext = ".docx")
  tmp_script <- tempfile(fileext = ".R")
  on.exit(unlink(c(tmp_docx, tmp_script), force = TRUE), add = TRUE)

  rword_new() |>
    rword_add_heading("GUI Test Doc", level = 1L) |>
    rword_add_bound_stat("stat_n", "N = 42", alias = "Sample Size") |>
    rword_add_bound_table("tbl_arm", data.frame(Arm = c("A", "B"), N = c(20L, 22L)), alias = "Arm Table") |>
    rword_add_plot("fig_km", NULL, alias = "KM Plot") |>
    rword_save(tmp_docx)

  writeLines(c(
    "doc <- rword_new() |>",
    '  rword_add_bound_stat("stat_n", sprintf("N = %d", 42L))'
  ), tmp_script)

  app_with_doc <- rword_gui(path = tmp_docx, script_path = tmp_script, launch.browser = FALSE)
  expect_s3_class(app_with_doc, "shiny.appobj")

  tags_rendered <- htmltools::renderTags(rword:::.build_gui_ui(tmp_docx, tmp_script))
  rendered_html <- as.character(tags_rendered$html)
  rendered_head <- as.character(tags_rendered$head)
  expect_match(rendered_html, "container-fluid", fixed = TRUE)
  expect_match(rendered_head, ".rword-sdt-badge", fixed = TRUE)
  expect_match(rendered_html, "download_docx", fixed = TRUE)
  expect_match(rendered_html, "studio_tabs", fixed = TRUE)

  suppressPackageStartupMessages(suppressWarnings(require("shiny", quietly = TRUE)))
  shiny::testServer(app_with_doc, {
    bindings_html <- as.character(output$bindings_editor$html)
    expect_match(bindings_html, "rword_bind_1", fixed = TRUE)
    expect_match(bindings_html, "<input", fixed = TRUE)
    expect_match(bindings_html, "rword_refresh_table()", fixed = TRUE)
    expect_match(bindings_html, "Read-only in GUI", fixed = TRUE)
  })

  # Verify read-only plot card helper when a DrawingML plot binding is present
  tmp_plot_docx <- tempfile(fileext = ".docx")
  tmp_png <- tempfile(fileext = ".png")
  on.exit(unlink(c(tmp_plot_docx, tmp_png), force = TRUE), add = TRUE)
  grDevices::png(tmp_png, width = 320, height = 240, res = 96)
  plot(1:3, 1:3)
  grDevices::dev.off()
  rword_new() |>
    rword_add_plot("fig_real", tmp_png, width_in = 3, height_in = 2, dpi = 72, alias = "Real Plot") |>
    rword_save(tmp_plot_docx)
  app_with_plot <- rword_gui(path = tmp_plot_docx, launch.browser = FALSE)
  shiny::testServer(app_with_plot, {
    bindings_html <- as.character(output$bindings_editor$html)
    expect_match(bindings_html, "rword_refresh_plot()", fixed = TRUE)
  })

  app_starter <- rword_gui(path = NULL, launch.browser = FALSE)
  expect_s3_class(app_starter, "shiny.appobj")
})

test_that("rword_sanitize() redacts body-text PII and preserves statistical prose", {
  tmp_in <- tempfile(fileext = ".docx")
  tmp_out <- tempfile(fileext = ".docx")
  on.exit(unlink(c(tmp_in, tmp_out), force = TRUE), add = TRUE)

  rword_new() |>
    rword_add_paragraph("Patient S1234567A, email patient@hospital.sg, tel +65 9123 4567.") |>
    rword_add_paragraph("HR = 0.68 (95% CI: 0.54-0.84, p = 0.0004)") |>
    rword_save(tmp_in)

  rep <- rword_sanitize(tmp_in, tmp_out, redact_text_pii = TRUE, detailed = TRUE)
  expect_true(isTRUE(rep$text_redactions >= 3L))
  expect_true(file.exists(tmp_out))

  html_out <- rword_render_html(tmp_out, FALSE)
  expect_false(grepl("S1234567A", html_out, fixed = TRUE))
  expect_false(grepl("patient@hospital.sg", html_out, fixed = TRUE))
  expect_false(grepl("9123 4567", html_out, fixed = TRUE))
  expect_match(html_out, "[REDACTED]", fixed = TRUE)
  expect_match(html_out, "HR = 0.68 (95% CI: 0.54-0.84, p = 0.0004)", fixed = TRUE)
})

test_that("paragraph update/delete FFI and GUI tryCatch protect Studio from crashes", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("htmltools")

  tmp_docx <- tempfile(fileext = ".docx")
  tmp_script <- tempfile(fileext = ".R")
  on.exit(unlink(c(tmp_docx, tmp_script), force = TRUE), add = TRUE)

  rword_new() |>
    rword_add_heading("Keep Heading", level = 1L) |>
    rword_add_paragraph("Draft paragraph 1") |>
    rword_save(tmp_docx)

  expect_true(rword:::rword_update_paragraph_docx(tmp_docx, 1L, "Edited paragraph 1", TRUE, FALSE))
  snap_after_edit <- jsonlite::fromJSON(rword:::rword_gui_snapshot_json(tmp_docx), simplifyVector = FALSE)
  expect_equal(snap_after_edit$paragraphs[[2L]]$text, "Edited paragraph 1")
  expect_true(isTRUE(snap_after_edit$paragraphs[[2L]]$bold))

  expect_true(rword:::rword_delete_paragraph_docx(tmp_docx, 1L))
  snap_after_del <- jsonlite::fromJSON(rword:::rword_gui_snapshot_json(tmp_docx), simplifyVector = FALSE)
  expect_equal(length(snap_after_del$paragraphs), 1L)

  writeLines(c(
    "doc <- rword_new() |>",
    '  rword_add_plot("fig_km", NULL, alias = "KM")'
  ), tmp_script)
  app_null_plot <- rword_gui(path = tmp_docx, script_path = tmp_script, launch.browser = FALSE)
  suppressPackageStartupMessages(suppressWarnings(require("shiny", quietly = TRUE)))
  shiny::testServer(app_null_plot, {
    expect_no_error({
      session$setInputs(
        ast_binding_id = "fig_km",
        ast_lab_title = "New Title",
        apply_labs_btn = 1L
      )
    })
    cs_html <- as.character(output$codesync_panel$html)
    expect_match(cs_html, "Error:", fixed = TRUE)
    expect_match(cs_html, "NULL", fixed = TRUE)
  })
})

test_that("rword_refresh_plot() accepts plot objects, rword_remove_binding_docx() removes charts, and Studio manager/run-script work E2E", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("htmltools")

  tmp_docx <- tempfile(fileext = ".docx")
  tmp_png1 <- tempfile(fileext = ".png")
  tmp_png2 <- tempfile(fileext = ".png")
  tmp_script <- tempfile(fileext = ".R")
  on.exit(unlink(c(tmp_docx, tmp_png1, tmp_png2, tmp_script), force = TRUE), add = TRUE)

  grDevices::png(tmp_png1, width = 320, height = 240, res = 96)
  plot(1:4, 1:4, col = "blue", main = "Initial Chart")
  grDevices::dev.off()

  grDevices::png(tmp_png2, width = 320, height = 240, res = 96)
  plot(1:5, (1:5)^2, col = "red", main = "Uploaded Replacement Chart")
  grDevices::dev.off()

  rword_new() |>
    rword_add_heading("Chart Document", level = 1L) |>
    rword_add_plot("fig_km", tmp_png1, width_in = 5, height_in = 3.5, dpi = 96, alias = "KM Chart") |>
    rword_save(tmp_docx)

  html_before <- rword_render_html(tmp_docx, FALSE)

  # 1. rword_refresh_plot() directly with a plotting closure
  matched <- rword_refresh_plot(
    tmp_docx,
    "fig_km",
    function() plot(1:6, sin(1:6), main = "Closure Plot"),
    width_in = 5,
    height_in = 3.5,
    dpi = 96
  )
  expect_equal(matched, 1L)
  html_after_closure <- rword_render_html(tmp_docx, FALSE)
  expect_false(identical(html_before, html_after_closure))

  # 2. Studio testServer: replace chart via upload, then run companion script, then remove chart
  writeLines(c(
    "doc <- rword_read_docx(rword_docx_path)",
    'rword_add_paragraph(doc, "Executed script update marker.")',
    "rword_save(doc, rword_docx_path)"
  ), tmp_script)

  app <- rword_gui(path = tmp_docx, script_path = tmp_script, launch.browser = FALSE)
  suppressPackageStartupMessages(suppressWarnings(require("shiny", quietly = TRUE)))
  shiny::testServer(app, {
    pm_html <- as.character(output$plot_manager$html)
    expect_match(pm_html, "Chart Image Manager", fixed = TRUE)

    # Replace chart via uploaded fileInput payload
    session$setInputs(
      plot_mgr_binding_id = "fig_km",
      plot_mgr_upload = data.frame(name = "replacement.png", datapath = tmp_png2, stringsAsFactors = FALSE),
      plot_mgr_width = 5,
      plot_mgr_height = 3.5,
      replace_plot_btn = 1L
    )
    html_after_upload <- rword_render_html(tmp_docx, FALSE)
    expect_false(identical(html_after_closure, html_after_upload))

    # Run companion script & refresh preview
    session$setInputs(run_script_btn = 1L)
    expect_match(rword_render_html(tmp_docx, FALSE), "Executed script update marker.", fixed = TRUE)
    expect_match(as.character(output$codesync_panel$html), "Executed", fixed = TRUE)

    # Remove chart binding
    session$setInputs(
      plot_mgr_binding_id = "fig_km",
      remove_plot_btn = 1L
    )
    snap_after_remove <- jsonlite::fromJSON(rword:::rword_gui_snapshot_json(tmp_docx), simplifyVector = FALSE)
    expect_equal(length(snap_after_remove$bindings), 0L)
    expect_match(rword_render_html(tmp_docx, FALSE), "Chart Document", fixed = TRUE)
  })
})
