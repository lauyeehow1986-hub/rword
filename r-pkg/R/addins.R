.rword_addin_state <- new.env(parent = emptyenv())
.rword_addin_state$session <- NULL
.rword_addin_state$watcher <- NULL

#' Query the active editor file path in RStudio or Positron
#'
#' @return Scalar character file path, or `""` when unavailable.
#' @keywords internal
.addin_active_path <- function() {
  if (!requireNamespace("rstudioapi", quietly = TRUE)) {
    return("")
  }
  avail <- tryCatch(isTRUE(rstudioapi::isAvailable()), error = function(e) FALSE)
  if (!avail) {
    return("")
  }

  ctx <- tryCatch(rstudioapi::getSourceEditorContext(), error = function(e) NULL)
  if (!is.null(ctx) && is.character(ctx$path) && length(ctx$path) == 1L &&
      !is.na(ctx$path) && nzchar(ctx$path)) {
    return(ctx$path)
  }

  ctx_active <- tryCatch(rstudioapi::getActiveDocumentContext(), error = function(e) NULL)
  if (!is.null(ctx_active) && is.character(ctx_active$path) && length(ctx_active$path) == 1L &&
      !is.na(ctx_active$path) && nzchar(ctx_active$path)) {
    return(ctx_active$path)
  }

  ""
}

#' Resolve a `.docx` path directly or from a companion `.R`/`.Rmd`/`.qmd` file
#'
#' @param path Optional file path; defaults to `.addin_active_path()`.
#' @return Resolved `.docx` path, or `""` when no matching `.docx` exists.
#' @keywords internal
.resolve_companion_docx <- function(path = NULL) {
  if (is.null(path)) {
    path <- .addin_active_path()
  }
  if (!is.character(path) || length(path) != 1L || is.na(path) || !nzchar(path)) {
    return("")
  }
  if (grepl("\\.docx$", path, ignore.case = TRUE)) {
    return(path)
  }
  if (grepl("\\.(R|Rmd|qmd)$", path, ignore.case = TRUE)) {
    candidate <- sub("\\.[^.]+$", ".docx", path)
    if (file.exists(candidate)) {
      return(candidate)
    }
  }
  ""
}

#' Open the active or companion `.docx` document in WordCraft
#'
#' RStudio and Positron Addin binding (`Open Active .docx in rword (WordCraft)`),
#' also usable programmatically with an explicit `path`. Stores the resulting
#' `rword_session` in internal addin state for subsequent addin calls.
#'
#' @param path Optional path to a `.docx` (or companion `.R`/`.Rmd`/`.qmd`) file.
#'   Defaults to the active RStudio/Positron editor document.
#' @param port Loopback TCP port for WordCraft's JSON control channel (default `7981L`).
#' @return Invisibly returns the live `rword_session` object, or `NULL` if no
#'   target `.docx` file is available.
#' @export
rword_addin_open_docx <- function(path = NULL, port = 7981L) {
  target_docx <- .resolve_companion_docx(path)
  if (!nzchar(target_docx) || !file.exists(target_docx)) {
    message(
      "No active or companion .docx file found. ",
      "Pass `path` explicitly or open a .docx/.R/.Rmd/.qmd file in RStudio/Positron."
    )
    return(invisible(NULL))
  }

  sess <- rword_open(target_docx, port = port)
  .rword_addin_state$session <- sess
  invisible(sess)
}

#' Surgically refresh bound `<w:sdt>` R statistics in the target `.docx`
#'
#' RStudio and Positron Addin binding (`Refresh Bound R Stats in .docx`),
#' also usable programmatically with explicit `path` and `bindings`.
#'
#' @param path Optional path to a `.docx` (or companion `.R`/`.Rmd`/`.qmd`) file.
#'   Defaults to the active RStudio/Positron editor document.
#' @param bindings Named list mapping `binding_id` strings to updated formatted
#'   values (defaults to `getOption("rword.addin_bindings", list())`).
#' @return Invisibly returns the integer count of matched `<w:sdt>` Content
#'   Controls refreshed (`0L` if prerequisites are absent).
#' @export
rword_addin_refresh_stats <- function(path = NULL, bindings = getOption("rword.addin_bindings", list())) {
  target <- .resolve_companion_docx(path)
  if (!nzchar(target) || !file.exists(target)) {
    message(
      "No target .docx file found to refresh. ",
      "Pass `path` or open a .docx or companion .R/.Rmd/.qmd document."
    )
    return(invisible(0L))
  }
  if (!is.list(bindings) || length(bindings) == 0L) {
    message("No bindings provided (pass `bindings` or set options(rword.addin_bindings = list(...))).")
    return(invisible(0L))
  }

  matched <- as.integer(rword_refresh(target, bindings))
  message(sprintf("Refreshed %d bound <w:sdt> region(s) in %s.", matched, basename(target)))
  invisible(matched)
}

#' Pull reviewer Track Changes and margin comments to the R console
#'
#' RStudio and Positron Addin binding (`Pull Reviewer Redlines to Console`),
#' also usable programmatically with an explicit `path`.
#'
#' @param path Optional path to a `.docx` (or companion `.R`/`.Rmd`/`.qmd`) file.
#'   Defaults to the active RStudio/Positron editor document.
#' @return Invisibly returns the extracted redlines `data.frame`, or `NULL` if
#'   no target `.docx` file is available.
#' @export
rword_addin_pull_redlines <- function(path = NULL) {
  target <- .resolve_companion_docx(path)
  if (!nzchar(target) || !file.exists(target)) {
    message(
      "No target .docx file found to pull redlines from. ",
      "Pass `path` or open a .docx or companion .R/.Rmd/.qmd document."
    )
    return(invisible(NULL))
  }

  rl <- rword_pull_redlines(target)
  if (nrow(rl) == 0L) {
    message(sprintf("No Track Changes or margin comments found in %s.", basename(target)))
  } else {
    message(sprintf("Pulled %d redline/comment event(s) from %s:", nrow(rl), basename(target)))
    print(rl)
  }
  invisible(rl)
}

#' Push the most recent ggplot2 figure into the active WordCraft window
#'
#' RStudio and Positron Addin binding (`Push Last ggplot2 Figure to rword`),
#' also usable programmatically with an explicit `session`.
#'
#' @param session An active `rword_session` created by `rword_open()` (defaults
#'   to the session stored by `rword_addin_open_docx()`).
#' @param width_in Figure width in inches (default `6`).
#' @param height_in Figure height in inches (default `4`).
#' @param dpi Raster resolution in DPI (default `300`).
#' @return Invisibly returns the parsed WordCraft response list, or `NULL` if
#'   `ggplot2`, a recent plot, or a live `rword_session` is unavailable.
#' @export
rword_addin_push_last_plot <- function(
  session = .rword_addin_state$session,
  width_in = 6,
  height_in = 4,
  dpi = 300
) {
  if (!requireNamespace("ggplot2", quietly = TRUE)) {
    message("Package 'ggplot2' is required for rword_addin_push_last_plot().")
    return(invisible(NULL))
  }

  plt <- ggplot2::last_plot()
  if (is.null(plt)) {
    message("No recent ggplot2 figure found (ggplot2::last_plot() returned NULL).")
    return(invisible(NULL))
  }

  if (is.null(session) || !inherits(session, "rword_session")) {
    message("No active WordCraft session found. Launch one via rword_addin_open_docx() or rword_open().")
    return(invisible(NULL))
  }

  resp <- rword_send_plot(session, plt, width_in = width_in, height_in = height_in, dpi = dpi)
  invisible(resp)
}

#' Toggle non-blocking bidirectional `rword_watch()` sync on the active R script
#'
#' RStudio and Positron Addin binding (`Toggle Live Bidirectional rword_watch()`),
#' also usable programmatically with explicit `script_path` and `docx_path`.
#'
#' @param script_path Optional path to the `.R` script to watch. Defaults to the
#'   active RStudio/Positron editor document.
#' @param docx_path Optional path to the target `.docx` document. Defaults to
#'   the companion `.docx` resolved from `script_path`.
#' @param session Optional live `rword_session` object (defaults to the session
#'   stored by `rword_addin_open_docx()`).
#' @return Invisibly returns `TRUE` when watching starts, `FALSE` when an active
#'   watcher is stopped, or `NULL` if prerequisites are missing.
#' @export
rword_addin_toggle_watch <- function(
  script_path = NULL,
  docx_path = NULL,
  session = .rword_addin_state$session
) {
  cur_watcher <- .rword_addin_state$watcher
  if (inherits(cur_watcher, "rword_watcher") && isTRUE(cur_watcher$active)) {
    rword_stop_watch(cur_watcher)
    .rword_addin_state$watcher <- NULL
    message("Stopped live bidirectional rword_watch() sync.")
    return(invisible(FALSE))
  }

  if (!requireNamespace("later", quietly = TRUE)) {
    message("Package 'later' is required for non-blocking rword_watch(). Install with install.packages('later').")
    return(invisible(NULL))
  }

  if (is.null(script_path) || !is.character(script_path) || length(script_path) != 1L ||
      is.na(script_path) || !nzchar(script_path)) {
    script_path <- .addin_active_path()
  }
  if (!is.character(script_path) || length(script_path) != 1L || is.na(script_path) ||
      !nzchar(script_path) || !file.exists(script_path) ||
      !grepl("\\.R$", script_path, ignore.case = TRUE)) {
    message(
      "No active .R script found to watch. ",
      "Open an .R script in RStudio/Positron or pass `script_path`."
    )
    return(invisible(NULL))
  }

  if (is.null(docx_path) || !is.character(docx_path) || length(docx_path) != 1L ||
      is.na(docx_path) || !nzchar(docx_path)) {
    docx_path <- .resolve_companion_docx(script_path)
  }

  w <- rword_watch(script_path, docx_path, session = session)
  .rword_addin_state$watcher <- w
  message(sprintf("Started live bidirectional rword_watch() on %s.", basename(script_path)))
  invisible(TRUE)
}

#' Open the self-contained rword Studio GUI on the active `.docx` or `.R` context
#'
#' RStudio and Positron Addin binding (`Open Self-Contained rword GUI`), also
#' usable programmatically with explicit `path` and `script_path`. Resolves the
#' active editor file (`.docx` or companion `.R`/`.Rmd`/`.qmd`) and launches
#' [rword_gui()] without requiring WordCraft.
#'
#' @param path Optional path to a `.docx` (or companion `.R`/`.Rmd`/`.qmd`) file.
#'   Defaults to the active RStudio/Positron editor document.
#' @param script_path Optional path to the companion `.R` script for the Code
#'   Sync (`tree-sitter-r` AST) tab. Defaults to the active `.R` file when one
#'   is open.
#' @param ... Additional arguments passed to [rword_gui()] (for example
#'   `viewer`, `port`, or `launch.browser`).
#' @return Result of [rword_gui()] (a `shiny.appobj` when `launch.browser = FALSE`).
#' @export
rword_addin_open_gui <- function(path = NULL, script_path = NULL, ...) {
  is_doc_obj <- inherits(path, "rword_doc") || inherits(path, "RwordDoc")
  active <- if (is.null(path) || is.null(script_path)) .addin_active_path() else ""

  resolved_script <- script_path
  if (is.null(resolved_script)) {
    candidate_script <- if (!is_doc_obj && is.character(path) && length(path) == 1L && !is.na(path) && nzchar(path)) {
      path
    } else {
      active
    }
    if (is.character(candidate_script) && length(candidate_script) == 1L &&
        !is.na(candidate_script) && nzchar(candidate_script) &&
        grepl("\\.R$", candidate_script, ignore.case = TRUE) &&
        file.exists(candidate_script)) {
      resolved_script <- candidate_script
    }
  }

  resolved_docx <- if (is_doc_obj) {
    path
  } else {
    docx_candidate <- .resolve_companion_docx(if (is.null(path)) active else path)
    if (nzchar(docx_candidate) && file.exists(docx_candidate)) docx_candidate else NULL
  }

  rword_gui(path = resolved_docx, script_path = resolved_script, ...)
}
