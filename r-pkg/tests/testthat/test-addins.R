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
