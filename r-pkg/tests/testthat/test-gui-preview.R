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
    'doc <- rword_add_paragraph(doc, "Executed script update marker.")',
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

test_that("rword_gui() authoring callbacks persist headings, paragraphs, stats, and plots via copy-on-modify", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("htmltools")

  tmp_docx <- tempfile(fileext = ".docx")
  tmp_png <- tempfile(fileext = ".png")
  on.exit(unlink(c(tmp_docx, tmp_png), force = TRUE), add = TRUE)

  grDevices::png(tmp_png, width = 320, height = 240, res = 96)
  plot(1:4, (1:4)^2, main = "Authored Plot")
  grDevices::dev.off()

  rword_new() |>
    rword_add_paragraph("Initial baseline prose.") |>
    rword_save(tmp_docx)

  app <- rword_gui(path = tmp_docx, launch.browser = FALSE)
  suppressPackageStartupMessages(suppressWarnings(require("shiny", quietly = TRUE)))
  shiny::testServer(app, {
    session$setInputs(
      heading_text = "Authored Results Section",
      heading_level = 2L,
      add_heading_btn = 1L
    )
    session$setInputs(
      para_text = "Authored bold narrative paragraph.",
      para_bold = TRUE,
      para_italic = FALSE,
      add_para_btn = 1L
    )
    session$setInputs(
      stat_binding_id = "authored_hr",
      stat_alias = "Authored HR",
      stat_text = "HR = 0.65 (95% CI 0.50-0.84)",
      add_stat_btn = 1L
    )
    session$setInputs(
      new_plot_binding_id = "authored_fig",
      new_plot_alias = "Authored Figure",
      new_plot_upload = data.frame(name = "authored.png", datapath = tmp_png, stringsAsFactors = FALSE),
      new_plot_width = 5,
      new_plot_height = 3.5,
      add_plot_btn = 1L
    )
  })

  reloaded <- rword_read_docx(tmp_docx)
  st <- rword_stats(reloaded)
  expect_true(st$paragraphs >= 4L)
  expect_equal(st$bindings, 2L)

  rendered <- rword_render_html(tmp_docx, FALSE)
  expect_match(rendered, "Authored Results Section", fixed = TRUE)
  expect_match(rendered, "Authored bold narrative paragraph.", fixed = TRUE)
  expect_match(rendered, "HR = 0.65 (95% CI 0.50-0.84)", fixed = TRUE)
  expect_match(rendered, "data:image/png;base64,", fixed = TRUE)

  entries <- utils::unzip(tmp_docx, list = TRUE)$Name
  expect_true(any(grepl("^word/media/", entries)))
})

test_that(".list_env_ggplot_names() and .resolve_env_ggplot() discover plots safely and skip active bindings", {
  test_env <- new.env(parent = emptyenv())
  test_env$z_plot <- structure(list(), class = c("gg", "ggplot"))
  test_env$a_plot <- structure(list(), class = "ggplot")
  test_env$.hidden_plot <- structure(list(), class = c("gg", "ggplot"))
  test_env$not_a_plot <- data.frame(x = 1:3)
  test_env$num_val <- 42

  active_called <- FALSE
  makeActiveBinding("active_trap", function() {
    active_called <<- TRUE
    stop("active binding should not be evaluated")
  }, test_env)

  found <- rword:::.list_env_ggplot_names(test_env)
  expect_identical(found, c("a_plot", "z_plot"))
  expect_false(active_called)

  expect_identical(rword:::.list_env_ggplot_names(new.env(parent = emptyenv())), character(0L))
  expect_identical(rword:::.list_env_ggplot_names(NULL), character(0L))

  resolved <- rword:::.resolve_env_ggplot("a_plot", envir = test_env)
  expect_s3_class(resolved, "ggplot")

  expect_error(rword:::.resolve_env_ggplot("", envir = test_env))
  expect_error(rword:::.resolve_env_ggplot("   ", envir = test_env))
  expect_error(rword:::.resolve_env_ggplot(NA_character_, envir = test_env))
  expect_error(rword:::.resolve_env_ggplot("missing_obj", envir = test_env))
  expect_error(rword:::.resolve_env_ggplot("not_a_plot", envir = test_env))
  expect_error(rword:::.resolve_env_ggplot("active_trap", envir = test_env))
  expect_false(active_called)
})

test_that(".swap_plot_from_env() and Studio GlobalEnv ggplot picker swap charts cleanly", {
  skip_if_not_installed("ggplot2")

  tmp_docx <- tempfile(fileext = ".docx")
  tmp_png <- tempfile(fileext = ".png")
  on.exit(unlink(c(tmp_docx, tmp_png), force = TRUE), add = TRUE)

  grDevices::png(tmp_png, width = 320, height = 240, res = 96)
  plot(1:3, 1:3, main = "Baseline PNG")
  grDevices::dev.off()

  rword_new() |>
    rword_add_heading("GlobalEnv Chart Swap", level = 1L) |>
    rword_add_paragraph("Surrounding prose remains intact.") |>
    rword_add_plot("fig_km", tmp_png, width_in = 5, height_in = 3.5, dpi = 96, alias = "KM Chart") |>
    rword_save(tmp_docx)

  test_env <- new.env(parent = emptyenv())
  test_env$p_alpha <- ggplot2::ggplot(mtcars, ggplot2::aes(x = wt, y = mpg)) +
    ggplot2::geom_point(color = "steelblue") +
    ggplot2::labs(title = "Alpha Plot")
  test_env$other_df <- mtcars

  html_before <- rword_render_html(tmp_docx, FALSE)
  matched <- rword:::.swap_plot_from_env(
    tmp_docx,
    binding_id = "fig_km",
    plot_name = "p_alpha",
    width_in = NA_real_,
    height_in = -1,
    dpi = 96,
    envir = test_env
  )
  expect_identical(matched, 1L)

  html_after_helper <- rword_render_html(tmp_docx, FALSE)
  expect_false(identical(html_before, html_after_helper))
  expect_match(html_after_helper, "Surrounding prose remains intact.", fixed = TRUE)
  expect_match(html_after_helper, "data:image/png;base64,", fixed = TRUE)

  skip_if_not_installed("shiny")
  skip_if_not_installed("htmltools")

  suppressPackageStartupMessages(suppressWarnings(require("shiny", quietly = TRUE)))
  app <- shiny::shinyApp(
    ui = rword:::.build_gui_ui(tmp_docx, NULL),
    server = rword:::.build_gui_server(tmp_docx, NULL, plot_env = test_env)
  )

  shiny::testServer(app, {
    pm_html <- as.character(output$plot_manager$html)
    expect_match(pm_html, "plot_mgr_env_obj", fixed = TRUE)
    expect_match(pm_html, "refresh_env_plots_btn", fixed = TRUE)
    expect_match(pm_html, "swap_env_plot_btn", fixed = TRUE)
    expect_match(pm_html, "p_alpha", fixed = TRUE)

    test_env$p_beta <- ggplot2::ggplot(mtcars, ggplot2::aes(x = hp, y = mpg)) +
      ggplot2::geom_point(color = "firebrick") +
      ggplot2::labs(title = "Beta Plot")

    rev_before <- doc_rev()
    session$setInputs(
      plot_mgr_binding_id = "fig_km",
      plot_mgr_env_obj = "p_alpha",
      plot_mgr_width = 5,
      plot_mgr_height = 3.5,
      refresh_env_plots_btn = 1L
    )
    pm_refreshed <- as.character(output$plot_manager$html)
    expect_match(pm_refreshed, "p_beta", fixed = TRUE)
    expect_match(pm_refreshed, '<option value="p_alpha" selected', fixed = TRUE)

    session$setInputs(
      plot_mgr_binding_id = "fig_km",
      plot_mgr_env_obj = "p_beta",
      plot_mgr_width = 5,
      plot_mgr_height = 3.5,
      swap_env_plot_btn = 1L
    )
    expect_equal(doc_rev(), rev_before + 1L)
    html_after_swap <- rword_render_html(tmp_docx, FALSE)
    expect_false(identical(html_after_helper, html_after_swap))
    expect_match(html_after_swap, "Surrounding prose remains intact.", fixed = TRUE)
  })

  empty_env <- new.env(parent = emptyenv())
  app_empty <- shiny::shinyApp(
    ui = rword:::.build_gui_ui(tmp_docx, NULL),
    server = rword:::.build_gui_server(tmp_docx, NULL, plot_env = empty_env)
  )
  shiny::testServer(app_empty, {
    pm_empty <- as.character(output$plot_manager$html)
    expect_match(pm_empty, "(No ggplot objects in GlobalEnv)", fixed = TRUE)
    expect_no_error(session$setInputs(
      plot_mgr_binding_id = "fig_km",
      plot_mgr_env_obj = "",
      swap_env_plot_btn = 1L
    ))
  })
})
