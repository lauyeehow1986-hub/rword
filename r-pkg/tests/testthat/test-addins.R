test_that("inst/rstudio/addins.dcf registers all 6 RStudio/Positron addins and exported bindings", {
  dcf_path <- system.file("rstudio", "addins.dcf", package = "rword")
  if (!nzchar(dcf_path) || !file.exists(dcf_path)) {
    dcf_path <- testthat::test_path("..", "..", "inst", "rstudio", "addins.dcf")
  }
  expect_true(file.exists(dcf_path))

  dcf <- read.dcf(dcf_path)
  expect_equal(nrow(dcf), 6L)

  expected_names <- c(
    "Open Active .docx in rword (WordCraft)",
    "Refresh Bound R Stats in .docx",
    "Pull Reviewer Redlines to Console",
    "Push Last ggplot2 Figure to rword",
    "Toggle Live Bidirectional rword_watch()",
    "Open Self-Contained rword GUI"
  )
  expected_bindings <- c(
    "rword_addin_open_docx",
    "rword_addin_refresh_stats",
    "rword_addin_pull_redlines",
    "rword_addin_push_last_plot",
    "rword_addin_toggle_watch",
    "rword_addin_open_gui"
  )
  expected_interactive <- c("true", "false", "false", "false", "true", "true")

  expect_identical(unname(dcf[, "Name"]), expected_names)
  expect_identical(unname(dcf[, "Binding"]), expected_bindings)
  expect_identical(unname(dcf[, "Interactive"]), expected_interactive)
  expect_true(all(nzchar(dcf[, "Description"])))

  ns_exports <- getNamespaceExports("rword")
  expect_true(all(expected_bindings %in% ns_exports))
  for (fn in expected_bindings) {
    expect_true(is.function(getExportedValue("rword", fn)))
  }
})

test_that("addins degrade gracefully outside RStudio/Positron or without prerequisites", {
  if (requireNamespace("rstudioapi", quietly = TRUE)) {
    local_mocked_bindings(
      isAvailable = function(...) FALSE,
      .package = "rstudioapi"
    )
  }

  expect_message(res_open <- rword_addin_open_docx(), "No active or companion")
  expect_null(res_open)

  expect_message(res_pull <- rword_addin_pull_redlines(), "No target")
  expect_null(res_pull)

  expect_message(res_refresh <- rword_addin_refresh_stats(), "No target")
  expect_identical(res_refresh, 0L)

  expect_message(
    res_push <- rword_addin_push_last_plot(session = NULL),
    "No active WordCraft session|No recent ggplot2|Package 'ggplot2'"
  )
  expect_null(res_push)

  expect_message(res_watch <- rword_addin_toggle_watch(), "No active \\.R script")
  expect_null(res_watch)
})

test_that("programmatic rword_addin_refresh_stats() and rword_addin_pull_redlines() work on a temp .docx", {
  work_dir <- tempfile("rword_addin_doc_")
  dir.create(work_dir, recursive = TRUE)
  on.exit(unlink(work_dir, recursive = TRUE, force = TRUE), add = TRUE)

  docx_path <- file.path(work_dir, "report.docx")
  script_path <- file.path(work_dir, "report.R")
  writeLines("# companion script", script_path)

  rword_new() |>
    rword_add_paragraph("Clinical Report") |>
    rword_add_bound_stat("n_patients", "0", alias = "Sample Size") |>
    rword_save(docx_path)

  expect_message(
    cnt1 <- rword_addin_refresh_stats(path = docx_path, bindings = list(n_patients = "128")),
    "Refreshed 1 bound"
  )
  expect_identical(cnt1, 1L)

  expect_message(
    cnt2 <- rword_addin_refresh_stats(path = script_path, bindings = list(n_patients = "256")),
    "Refreshed 1 bound"
  )
  expect_identical(cnt2, 1L)

  con <- unz(docx_path, "word/document.xml")
  doc_xml <- paste(readLines(con, warn = FALSE), collapse = "\n")
  close(con)
  expect_match(doc_xml, ">256<")

  expect_message(
    rl <- rword_addin_pull_redlines(path = docx_path),
    "No Track Changes"
  )
  expect_s3_class(rl, "data.frame")
  expect_equal(nrow(rl), 0L)

  # Non-empty redlines: must produce zero stdout under suppressMessages() and return visibly
  v2_path <- file.path(work_dir, "report_v2.docx")
  diff_path <- file.path(work_dir, "report_diff.docx")
  rword_new() |>
    rword_add_paragraph("Clinical Report Updated") |>
    rword_add_bound_stat("n_patients", "300", alias = "Sample Size") |>
    rword_save(v2_path)
  rword_diff(docx_path, v2_path, diff_path, author = "Reviewer")

  vis <- NULL
  out <- utils::capture.output(
    suppressMessages(vis <- withVisible(rword_addin_pull_redlines(path = diff_path)))
  )
  expect_length(out, 0L)
  expect_true(vis$visible)
  expect_s3_class(vis$value, "data.frame")
  expect_gte(nrow(vis$value), 1L)
})

test_that("rword_addin_toggle_watch() starts and stops watcher cleanly under tempdir()", {
  skip_if_not_installed("later")

  state_env <- rword:::.rword_addin_state
  on.exit({
    if (inherits(state_env$watcher, "rword_watcher") && isTRUE(state_env$watcher$active)) {
      rword_stop_watch(state_env$watcher)
    }
    state_env$watcher <- NULL
  }, add = TRUE)

  if (inherits(state_env$watcher, "rword_watcher") && isTRUE(state_env$watcher$active)) {
    rword_stop_watch(state_env$watcher)
  }
  state_env$watcher <- NULL

  script_path <- tempfile("rword_addin_watch_", tmpdir = tempdir(), fileext = ".R")
  docx_path <- tempfile("rword_addin_watch_", tmpdir = tempdir(), fileext = ".docx")
  on.exit(unlink(c(script_path, docx_path)), add = TRUE)

  writeLines(c(
    "doc <- rword_new() |>",
    '  rword_add_bound_stat("stat_a", "10")'
  ), script_path)

  expect_message(
    started <- rword_addin_toggle_watch(script_path = script_path, docx_path = docx_path),
    "Started live bidirectional"
  )
  expect_true(isTRUE(started))
  expect_s3_class(state_env$watcher, "rword_watcher")
  expect_true(isTRUE(state_env$watcher$active))

  expect_message(
    stopped <- rword_addin_toggle_watch(),
    "Stopped live bidirectional"
  )
  expect_false(isTRUE(stopped))
  expect_null(state_env$watcher)
})

test_that("rword_addin_open_docx() opens .docx and companion .R files and stores session", {
  work_dir <- tempfile("rword_addin_open_")
  dir.create(work_dir, recursive = TRUE)
  on.exit(unlink(work_dir, recursive = TRUE, force = TRUE), add = TRUE)

  docx_path <- file.path(work_dir, "study.docx")
  script_path <- file.path(work_dir, "study.R")
  writeLines("# study script", script_path)
  rword_new() |> rword_add_paragraph("Study") |> rword_save(docx_path)

  state_env <- rword:::.rword_addin_state
  old_session <- state_env$session
  on.exit({
    state_env$session <- old_session
  }, add = TRUE)

  opened_calls <- list()
  local_mocked_bindings(
    rword_open = function(path, port = 7981L) {
      opened_calls[[length(opened_calls) + 1L]] <<- list(path = path, port = port)
      structure(list(path = path, port = as.integer(port)), class = "rword_session")
    },
    .package = "rword"
  )

  sess1 <- rword_addin_open_docx(path = docx_path, port = 7992L)
  expect_s3_class(sess1, "rword_session")
  expect_identical(opened_calls[[1L]]$path, docx_path)
  expect_identical(opened_calls[[1L]]$port, 7992L)
  expect_identical(state_env$session, sess1)

  sess2 <- rword_addin_open_docx(path = script_path, port = 7993L)
  expect_s3_class(sess2, "rword_session")
  expect_identical(opened_calls[[2L]]$path, docx_path)
  expect_identical(opened_calls[[2L]]$port, 7993L)
  expect_identical(state_env$session, sess2)
})

test_that("rword_addin_push_last_plot() forwards ggplot2::last_plot() to rword_send_plot()", {
  skip_if_not_installed("ggplot2")

  tmp_png <- tempfile(fileext = ".png")
  on.exit(unlink(tmp_png), add = TRUE)

  plt <- ggplot2::ggplot(mtcars, ggplot2::aes(wt, mpg)) + ggplot2::geom_point()
  grDevices::png(tmp_png)
  dev_id <- grDevices::dev.cur()
  on.exit({
    if (dev_id %in% grDevices::dev.list()) {
      grDevices::dev.off(dev_id)
    }
  }, add = TRUE)
  print(plt)
  grDevices::dev.off(dev_id)

  mock_sess <- structure(list(port = 7981L), class = "rword_session")
  captured <- NULL
  local_mocked_bindings(
    rword_send_plot = function(session, plot, width_in = 6, height_in = 4, dpi = 300, ...) {
      captured <<- list(
        session = session,
        plot = plot,
        width_in = width_in,
        height_in = height_in,
        dpi = dpi
      )
      list(ok = TRUE, width_in = width_in, height_in = height_in, dpi = dpi)
    },
    .package = "rword"
  )

  res <- rword_addin_push_last_plot(
    session = mock_sess,
    width_in = 5.5,
    height_in = 3.75,
    dpi = 250
  )
  expect_true(is.list(res))
  expect_true(isTRUE(res$ok))
  expect_identical(captured$session, mock_sess)
  expect_true(inherits(captured$plot, "ggplot") || inherits(captured$plot, "gg"))
  expect_equal(captured$width_in, 5.5)
  expect_equal(captured$height_in, 3.75)
  expect_equal(captured$dpi, 250)
})

test_that("rword_addin_open_gui() resolves companion files and forwards rword_doc handles", {
  work_dir <- tempfile("rword_addin_gui_")
  dir.create(work_dir, recursive = TRUE)
  on.exit(unlink(work_dir, recursive = TRUE, force = TRUE), add = TRUE)

  docx_path <- file.path(work_dir, "analysis.docx")
  script_path <- file.path(work_dir, "analysis.R")
  writeLines("doc <- rword_new()", script_path)
  rword_new() |> rword_add_heading("Analysis", level = 1L) |> rword_save(docx_path)

  captured_calls <- list()
  local_mocked_bindings(
    rword_gui = function(path = NULL, script_path = NULL, ...) {
      captured_calls[[length(captured_calls) + 1L]] <<- list(
        path = path,
        script_path = script_path,
        dots = list(...)
      )
      structure(list(path = path, script_path = script_path), class = "mock_gui_app")
    },
    .package = "rword"
  )

  # 1. Companion .R script resolves both script_path and companion .docx
  res_companion <- rword_addin_open_gui(path = script_path, launch.browser = FALSE)
  expect_s3_class(res_companion, "mock_gui_app")
  expect_identical(captured_calls[[1L]]$path, docx_path)
  expect_identical(captured_calls[[1L]]$script_path, script_path)

  # 2. Direct rword_doc (Arc<Document>) handle is forwarded intact to rword_gui()
  doc <- rword_new() |>
    rword_add_heading("Direct Arc Handle", level = 1L) |>
    rword_add_paragraph("Copy-on-modify content.")
  res_doc <- rword_addin_open_gui(path = doc, launch.browser = FALSE)
  expect_s3_class(res_doc, "mock_gui_app")
  expect_true(inherits(captured_calls[[2L]]$path, "rword_doc"))
  expect_identical(captured_calls[[2L]]$path, doc)
  expect_null(captured_calls[[2L]]$script_path)

  # 3. Active editor context via mocked rstudioapi resolves companion files
  if (requireNamespace("rstudioapi", quietly = TRUE)) {
    local_mocked_bindings(
      isAvailable = function(...) TRUE,
      getSourceEditorContext = function(...) list(path = script_path),
      .package = "rstudioapi"
    )
    res_active <- rword_addin_open_gui(launch.browser = FALSE)
    expect_s3_class(res_active, "mock_gui_app")
    expect_identical(captured_calls[[3L]]$path, docx_path)
    expect_identical(captured_calls[[3L]]$script_path, script_path)
  }
})

test_that("rword_addin_open_gui() launches a shiny.appobj directly from an rword_doc handle", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("htmltools")

  doc <- rword_new() |>
    rword_add_heading("Studio From Addin", level = 1L) |>
    rword_add_bound_stat("stat_n", "42")

  app <- rword_addin_open_gui(path = doc, launch.browser = FALSE)
  expect_s3_class(app, "shiny.appobj")
})
