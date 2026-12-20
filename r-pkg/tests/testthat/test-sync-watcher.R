test_that("rword_apply_reverse_patch patches live IDE buffer via rstudioapi::modifyRange() in descending order", {
  skip_if_not_installed("rstudioapi")

  script <- tempfile(fileext = ".R")
  on.exit(unlink(script), add = TRUE)

  orig_lines <- c(
    "# Clinical Figure",
    "doc <- rword_new() |>",
    '  rword_add_plot("fig_km", NULL, width_in = 6.00, height_in = 4.00, dpi = 300)'
  )
  writeLines(orig_lines, script)
  norm_script <- normalizePath(script, winslash = "/", mustWork = TRUE)

  ide_buf <- orig_lines
  recorded_calls <- list()

  local_mocked_bindings(
    isAvailable = function(...) TRUE,
    getSourceEditorContext = function(...) list(id = "mock-doc-id", path = norm_script),
    document_position = function(row, column) list(row = as.integer(row), column = as.integer(column)),
    document_range = function(start, end) list(start = start, end = end),
    modifyRange = function(location, text, id = NULL) {
      recorded_calls[[length(recorded_calls) + 1L]] <<- list(
        location = location,
        text = text,
        id = id
      )
      r1 <- location$start$row
      c1 <- location$start$column
      r2 <- location$end$row
      c2 <- location$end$column
      expect_equal(r1, r2)
      ln <- ide_buf[[r1]]
      prefix <- if (c1 > 1L) substr(ln, 1L, c1 - 1L) else ""
      suffix <- if (c2 <= nchar(ln)) substr(ln, c2, nchar(ln)) else ""
      ide_buf[[r1]] <<- paste0(prefix, text, suffix)
      invisible(NULL)
    },
    .package = "rstudioapi"
  )

  outcome <- rword_apply_reverse_patch(
    script_path = script,
    mutation = list(kind = "resize_plot", binding_id = "fig_km", width_in = 5.25, height_in = 3.50),
    use_ide_buffer = TRUE
  )

  expect_equal(outcome$status, "applied")
  expect_equal(length(recorded_calls), 2L)
  expect_equal(recorded_calls[[1L]]$id, "mock-doc-id")
  expect_equal(recorded_calls[[2L]]$id, "mock-doc-id")

  # Verify exact document_range coordinates match Rust TextEdits and arrive descending
  expect_equal(recorded_calls[[1L]]$location$start$row, outcome$edits[[1L]]$line_start)
  expect_equal(recorded_calls[[1L]]$location$start$column, outcome$edits[[1L]]$col_start)
  expect_equal(recorded_calls[[1L]]$location$end$row, outcome$edits[[1L]]$line_end)
  expect_equal(recorded_calls[[1L]]$location$end$column, outcome$edits[[1L]]$col_end)

  first_start <- recorded_calls[[1L]]$location$start
  second_start <- recorded_calls[[2L]]$location$start
  expect_true(
    first_start$row > second_start$row ||
      (first_start$row == second_start$row && first_start$column > second_start$column)
  )

  # IDE buffer patched cleanly; disk file untouched while IDE buffer owns edits
  patched_ide <- paste(ide_buf, collapse = "\n")
  expect_match(patched_ide, "width_in = 5\\.25")
  expect_match(patched_ide, "height_in = 3\\.50")
  expect_identical(readLines(script, warn = FALSE), orig_lines)
})

test_that("computed_locked bindings refuse silent edits and emit locked_review_note", {
  script <- tempfile(fileext = ".R")
  on.exit(unlink(script), add = TRUE)

  orig_lines <- c(
    "doc <- rword_new() |>",
    '  rword_add_bound_stat("primary_hr", sprintf("HR = %.2f", 0.72), alias = "Primary HR")'
  )
  writeLines(orig_lines, script)

  locked_val <- rword_apply_reverse_patch(
    script_path = script,
    mutation = list(
      kind = "edit_computed_value",
      binding_id = "primary_hr",
      proposed_text = "HR = 0.50",
      author = "Reviewer"
    ),
    use_ide_buffer = FALSE
  )
  expect_equal(locked_val$status, "locked_review_note")
  expect_equal(locked_val$binding_id, "primary_hr")
  expect_true(nzchar(locked_val$suggested_comment))
  expect_match(locked_val$reason, "computed_locked")

  locked_lit <- rword_apply_reverse_patch(
    script_path = script,
    mutation = list(
      kind = "edit_literal_text",
      binding_id = "primary_hr",
      new_text = "HR = 0.50"
    ),
    use_ide_buffer = FALSE
  )
  expect_equal(locked_lit$status, "locked_review_note")
  expect_identical(readLines(script, warn = FALSE), orig_lines)
})

test_that("rword_watch completes Forward -> Reverse -> Forward cycle with zero echo-loop ping-pong", {
  skip_if_not_installed("later")

  script <- tempfile(fileext = ".R")
  docx <- tempfile(fileext = ".docx")
  on.exit(unlink(c(script, docx)), add = TRUE)

  write_script <- function(hr_val, width_in = 6.00, height_in = 4.00) {
    txt <- paste0(
      c(
        "doc <- rword_new() |>",
        sprintf('  rword_add_bound_stat("primary_hr", sprintf("HR = %%.2f", %.2f)) |>', hr_val),
        sprintf('  rword_add_plot("fig_km", NULL, width_in = %.2f, height_in = %.2f, dpi = 300)', width_in, height_in)
      ),
      collapse = "\n"
    )
    writeBin(charToRaw(enc2utf8(paste0(txt, "\n"))), script)
  }

  write_script(0.72)

  forward_calls <- list()
  pending_mutations <- list()

  w <- rword_watch(
    script_path = script,
    docx_path = docx,
    interval_sec = 0.02,
    debounce_ms = 50L,
    on_forward = function(path, dirty, state) {
      forward_calls[[length(forward_calls) + 1L]] <<- list(
        dirty = dirty,
        epoch = state$sync_epoch
      )
    },
    poll_mutations_fn = function(session, since_epoch, state) {
      if (length(pending_mutations) == 0L) {
        return(NULL)
      }
      muts <- pending_mutations
      pending_mutations <<- list()
      list(result = list(mutations = muts))
    }
  )
  on.exit(rword_stop_watch(w), add = TRUE)

  expect_s3_class(w, "rword_watcher")
  expect_true(isTRUE(w$active))
  expect_equal(w$eval_count, 0L)
  expect_equal(w$reverse_count, 0L)
  expect_output(print(w), "<rword_watcher \\[watching\\]")

  pump_until <- function(cond_fn, timeout_sec = 3.0) {
    deadline <- proc.time()[["elapsed"]] + timeout_sec
    while (proc.time()[["elapsed"]] < deadline) {
      later::run_now(0.05)
      if (isTRUE(cond_fn())) return(TRUE)
      Sys.sleep(0.03)
    }
    isTRUE(cond_fn())
  }

  # 1. Forward edit: modify computed stat expression on disk
  Sys.sleep(0.08)
  write_script(0.68)
  expect_true(pump_until(function() w$eval_count == 1L))
  expect_equal(w$eval_count, 1L)
  expect_equal(w$reverse_count, 0L)
  expect_true("primary_hr" %in% forward_calls[[1L]]$dirty)

  # 2. Reverse mutation: resize fig_km from viewer & verify SyncEpochGuard blocks disk echo
  pending_mutations <- list(
    list(kind = "resize_plot", binding_id = "fig_km", width_in = 5.50, height_in = 3.75)
  )
  expect_true(pump_until(function() w$reverse_count == 1L))

  # Pump beyond notify debounce window so any filesystem echo arrives and is suppressed
  echo_deadline <- proc.time()[["elapsed"]] + 0.30
  while (proc.time()[["elapsed"]] < echo_deadline) {
    later::run_now(0.05)
    Sys.sleep(0.03)
  }
  expect_equal(w$reverse_count, 1L)
  expect_equal(w$eval_count, 1L)

  script_after_rev <- paste(readLines(script, warn = FALSE), collapse = "\n")
  expect_match(script_after_rev, "width_in = 5\\.50")
  expect_match(script_after_rev, "height_in = 3\\.75")

  # 3. Second Forward edit: subsequent user edit still triggers forward refresh normally
  Sys.sleep(0.08)
  write_script(0.61, width_in = 5.50, height_in = 3.75)
  expect_true(pump_until(function() w$eval_count == 2L))
  expect_equal(w$eval_count, 2L)
  expect_equal(w$reverse_count, 1L)
  expect_true("primary_hr" %in% forward_calls[[2L]]$dirty)

  # Stop handle cleanly
  stopped <- rword_stop_watch(w)
  expect_identical(stopped, w)
  expect_false(isTRUE(w$active))
  expect_null(w$watcher)
  expect_output(print(w), "<rword_watcher \\[stopped\\]")

  write_script(0.55, width_in = 5.50, height_in = 3.75)
  Sys.sleep(0.10)
  later::run_now(0.05)
  expect_equal(w$eval_count, 2L)
})

test_that("rword_watch(on_forward = NULL) materializes Arc<Document> script, handles reverse edits, and survives transient reverse errors", {
  skip_if_not_installed("later")

  work_dir <- tempfile("rword_watch_default_")
  dir.create(work_dir, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(work_dir, recursive = TRUE, force = TRUE), add = TRUE)

  script <- file.path(work_dir, "report.R")
  docx <- file.path(work_dir, "report.docx")

  write_arc_script <- function(title_txt, hr_val, width_in = 6.00, height_in = 4.00) {
    txt <- paste0(
      c(
        "stopifnot(exists('rword_docx_path'), nzchar(rword_docx_path))",
        "doc <- rword_new() |>",
        sprintf('  rword_add_heading("%s", level = 1L) |>', title_txt),
        sprintf('  rword_add_bound_stat("primary_hr", sprintf("HR = %%.2f", %.2f)) |>', hr_val),
        sprintf('  rword_add_plot("fig_km", NULL, width_in = %.2f, height_in = %.2f, dpi = 300)', width_in, height_in)
      ),
      collapse = "\n"
    )
    writeBin(charToRaw(enc2utf8(paste0(txt, "\n"))), script)
  }

  write_arc_script("Baseline Title", 0.72)

  sm0 <- rword_index_script(script)
  heading_bid <- sm0$entries$binding_id[sm0$entries$call_name == "rword_add_heading"][[1L]]
  expect_true(nzchar(heading_bid))

  pending_mutations <- list()
  w <- rword_watch(
    script_path = script,
    docx_path = docx,
    interval_sec = 0.02,
    debounce_ms = 50L,
    on_forward = NULL,
    poll_mutations_fn = function(session, since_epoch, state) {
      if (length(pending_mutations) == 0L) {
        return(NULL)
      }
      muts <- pending_mutations
      pending_mutations <<- list()
      list(result = list(mutations = muts))
    }
  )
  on.exit(rword_stop_watch(w), add = TRUE)

  pump_until <- function(cond_fn, timeout_sec = 3.0) {
    deadline <- proc.time()[["elapsed"]] + timeout_sec
    while (proc.time()[["elapsed"]] < deadline) {
      later::run_now(0.05)
      if (isTRUE(cond_fn())) return(TRUE)
      Sys.sleep(0.03)
    }
    isTRUE(cond_fn())
  }

  # 1. Default Forward Loop materializes docx from run_env$doc without explicit rword_save()
  Sys.sleep(0.08)
  write_arc_script("Baseline Title", 0.68)
  expect_true(pump_until(function() w$eval_count == 1L && file.exists(docx)))
  expect_true(file.exists(docx))

  con1 <- unz(docx, "word/document.xml")
  xml1 <- paste(readLines(con1, warn = FALSE), collapse = "\n")
  close(con1)
  expect_match(xml1, "Baseline Title")
  expect_match(xml1, "HR = 0\\.68")
  expect_match(xml1, "6\\.00 x 4\\.00 in")

  # 2. Reverse Loop: ResizePlot + EditLiteralText + transient error resilience
  pending_mutations <- list(
    list(kind = "resize_plot", binding_id = "nonexistent_binding", width_in = 4.0, height_in = 3.0),
    list(kind = "resize_plot", binding_id = "fig_km", width_in = 5.50, height_in = 3.75),
    list(kind = "edit_literal_text", binding_id = heading_bid, new_text = "Revised Title")
  )
  expect_warning(
    ok_rev <- pump_until(function() w$reverse_count == 2L),
    "Reverse patch error"
  )
  expect_true(ok_rev)
  expect_true(isTRUE(w$active))

  # Pump beyond debounce window to verify SyncEpochGuard prevents echo ping-pong
  echo_deadline <- proc.time()[["elapsed"]] + 0.30
  while (proc.time()[["elapsed"]] < echo_deadline) {
    later::run_now(0.05)
    Sys.sleep(0.03)
  }
  expect_equal(w$reverse_count, 2L)
  expect_equal(w$eval_count, 1L)

  patched_src <- paste(readLines(script, warn = FALSE), collapse = "\n")
  expect_match(patched_src, "Revised Title")
  expect_match(patched_src, "width_in = 5\\.50")
  expect_match(patched_src, "height_in = 3\\.75")

  # 3. Subsequent Forward edit after reverse patch & error still refreshes docx on disk
  Sys.sleep(0.08)
  write_arc_script("Revised Title", 0.59, width_in = 5.50, height_in = 3.75)
  expect_true(pump_until(function() w$eval_count == 2L))

  con2 <- unz(docx, "word/document.xml")
  xml2 <- paste(readLines(con2, warn = FALSE), collapse = "\n")
  close(con2)
  expect_match(xml2, "Revised Title")
  expect_match(xml2, "HR = 0\\.59")
  expect_match(xml2, "5\\.50 x 3\\.75 in")
})
