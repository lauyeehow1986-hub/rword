#' Index all syncable `rword_*` bindings in an R script using `tree-sitter-r`
#'
#' @param script_path Path to an `.R` script.
#' @return Parsed SourceMap list containing `file_sha256` and an `entries` `tibble`.
#' @export
rword_index_script <- function(script_path) {
  norm <- normalizePath(.check_existing_file(script_path), winslash = "/", mustWork = TRUE)
  raw <- rword_index_script_json(norm)
  res <- jsonlite::fromJSON(raw, simplifyVector = TRUE)
  res$entries <- if (length(res$entries) == 0L) {
    tibble::tibble(
      binding_id = character(),
      file = character(),
      call_name = character(),
      byte_start = integer(),
      byte_end = integer(),
      line_start = integer(),
      col_start = integer(),
      line_end = integer(),
      col_end = integer(),
      expr_sha256 = character(),
      mutability = character(),
      sync_epoch = integer()
    )
  } else {
    tibble::as_tibble(res$entries)
  }
  res
}

#' Diff two versions of an R script and return ONLY the dirty `binding_id`s
#'
#' @param old_src Previous R script source text.
#' @param new_src Updated R script source text.
#' @param file Logical script filename for source-map metadata.
#' @return Character vector of modified or newly added `binding_id`s.
#' @export
rword_diff_bindings <- function(old_src, new_src, file = "script.R") {
  .check_scalar_chr(file, allow_empty = FALSE, allow_blank = FALSE)
  raw <- rword_diff_script_bindings_json(
    file,
    paste(old_src, collapse = "\n"),
    paste(new_src, collapse = "\n")
  )
  as.character(jsonlite::fromJSON(raw, simplifyVector = TRUE))
}

#' Apply pre-sorted AST text edits to an active RStudio/Positron editor buffer
#'
#' @param norm_path Normalized path to the target `.R` script.
#' @param outcome Parsed `PatchOutcome` list returned by Rust `rword_sync`.
#' @return Invisibly returns `TRUE` if edits were applied to the active IDE buffer,
#'   or `FALSE` if written to disk fallback.
#' @keywords internal
.apply_ide_edits <- function(norm_path, outcome) {
  ctx <- tryCatch(rstudioapi::getSourceEditorContext(), error = function(e) NULL)
  if (!is.null(ctx) && !is.null(ctx$path) && nzchar(ctx$path) &&
      identical(
        normalizePath(ctx$path, winslash = "/", mustWork = FALSE),
        normalizePath(norm_path, winslash = "/", mustWork = FALSE)
      )) {
    # Edits are pre-sorted descending by byte offset so sequential modifyRange calls stay valid
    for (ed in outcome$edits) {
      rng <- rstudioapi::document_range(
        rstudioapi::document_position(ed$line_start, ed$col_start),
        rstudioapi::document_position(ed$line_end, ed$col_end)
      )
      rstudioapi::modifyRange(location = rng, text = ed$new_text, id = ctx$id)
    }
    return(invisible(TRUE))
  }
  if (!is.null(outcome$new_source)) {
    writeBin(charToRaw(enc2utf8(outcome$new_source)), con = norm_path)
  }
  invisible(FALSE)
}

#' Apply a lens-checked reverse AST edit from the WordCraft viewer back to an R script
#'
#' Uses Rust `tree-sitter-r` to compute minimal `TextEdit` ranges preserving
#' comments, pipes, and formatting. When running inside RStudio or Positron with
#' `rstudioapi` available and `use_ide_buffer = TRUE`, patches the live open
#' editor buffer via `rstudioapi::modifyRange()` so Ctrl+Z undo works natively.
#' Refuses to overwrite `computed_locked` bindings (returning a review note).
#'
#' @param script_path Path to the target `.R` script.
#' @param mutation Named list describing the viewer mutation (e.g.,
#'   `list(kind = "resize_plot", binding_id = "fig_km", width_in = 5.5, height_in = 3.75)`).
#' @param expected_expr_hash Optional AST hash guard against concurrent edits.
#' @param dry_run If `TRUE`, computes edits without modifying IDE buffer or disk.
#' @param use_ide_buffer If `TRUE` and `rstudioapi::isAvailable()`, apply via `rstudioapi::modifyRange()`.
#' @return Parsed `PatchOutcome` list (`status = "applied" | "locked_review_note" | "conflict"`).
#' @export
rword_apply_reverse_patch <- function(
  script_path,
  mutation,
  expected_expr_hash = "",
  dry_run = FALSE,
  use_ide_buffer = TRUE
) {
  norm_path <- normalizePath(.check_existing_file(script_path), winslash = "/", mustWork = TRUE)
  if (!is.list(mutation)) {
    cli::cli_abort("{.arg mutation} must be a named list describing a viewer mutation.")
  }
  mut_json <- as.character(jsonlite::toJSON(mutation, auto_unbox = TRUE))
  exp_hash <- .scalar_chr(expected_expr_hash, na_string = "")

  can_use_ide <- rlang::is_true(use_ide_buffer) &&
    !rlang::is_true(dry_run) &&
    rlang::is_installed("rstudioapi") &&
    rlang::is_true(rstudioapi::isAvailable())

  raw <- rword_apply_viewer_mutation_json(
    norm_path,
    mut_json,
    exp_hash,
    write_disk = !rlang::is_true(dry_run) && !can_use_ide
  )
  outcome <- jsonlite::fromJSON(raw, simplifyVector = FALSE)

  if (can_use_ide && identical(outcome$status, "applied") && length(outcome$edits) > 0L) {
    .apply_ide_edits(norm_path, outcome)
  }
  outcome
}

.invoke_sync_hook <- function(fn, args) {
  fmls <- formals(fn)
  if (is.null(fmls) || "..." %in% names(fmls) || length(fmls) >= length(args)) {
    return(do.call(fn, args))
  }
  do.call(fn, args[seq_len(length(fmls))])
}

.read_exact_utf8 <- function(path) {
  sz <- fs::file_info(path)$size
  if (is.na(sz) || as.numeric(sz) <= 0) return("")
  txt <- rawToChar(readBin(path, what = "raw", n = as.integer(sz)))
  Encoding(txt) <- "UTF-8"
  txt
}

#' Start non-blocking automatic two-way sync between an R script and a live WordCraft viewer
#'
#' Uses `later::later()` on R's top-level event loop (keeping the console 100%
#' responsive) with a debounced Rust filesystem watcher (`RwordWatcher`) and a
#' monotonic `sync_epoch` + SHA-256 echo-guard:
#' 1. Forward Loop: drains `RwordWatcher` events (falling back to SHA-256 polling
#'    if the OS watcher cannot be initialized), detects dirty AST bindings via
#'    `tree-sitter-r`, optionally updates a `targets` pipeline (`targets::tar_make()`),
#'    re-runs the script/dirty bindings, and refreshes `docx_path` / live `session`.
#' 2. Reverse Loop: polls structured mutations from `session` (`poll_mutations`)
#'    and patches `script_path` via `rword_apply_reverse_patch()` while locking
#'    computed statistical expressions against silent hardcoding.
#'
#' Note: Unlike copy-on-modify `rword_doc` (`RwordDoc`) values, an
#' `rword_watcher` is an explicit reference-semantic handle to a running
#' background `later` event loop and native filesystem watcher.
#'
#' @param script_path Path to the `.R` script generating the document.
#' @param docx_path Target `.docx` path displayed in WordCraft.
#' @param session Optional live `rword_session` from `rword_open()`.
#' @param interval_sec Poll interval in seconds (default `0.5`).
#' @param debounce_ms Debounce interval in milliseconds for `RwordWatcher` (default `150L`).
#' @param use_targets Logical; when `TRUE`, `targets` is installed, and `_targets.R`
#'   exists, invokes `targets::tar_make()` before sourcing dirty bindings so heavy
#'   models are skipped on cosmetic edits (default `FALSE`).
#' @param on_forward Optional callback function invoked on forward refresh with
#'   `(script_path, dirty_bindings, state)`. Defaults to sourcing `script_path` in
#'   a fresh environment.
#' @param poll_mutations_fn Optional callback function invoked on each tick to poll
#'   viewer mutations with `(session, since_epoch, state)`. Defaults to polling
#'   `rword_cmd(session, "poll_mutations", ...)` when a live `rword_session` is attached.
#' @return An `rword_watcher` reference-semantic environment handle; stop it with `rword_stop_watch()`.
#' @export
rword_watch <- function(
  script_path,
  docx_path,
  session = NULL,
  interval_sec = 0.5,
  debounce_ms = 150L,
  use_targets = FALSE,
  on_forward = NULL,
  poll_mutations_fn = NULL
) {
  rlang::check_installed("later", reason = "for non-blocking rword_watch() event loops.")
  norm_script <- normalizePath(.check_existing_file(script_path), winslash = "/", mustWork = TRUE)
  .check_scalar_chr(docx_path, allow_empty = TRUE, allow_blank = TRUE)

  if (!is.null(on_forward) && !is.function(on_forward)) {
    cli::cli_abort("{.arg on_forward} must be NULL or a function.")
  }
  if (!is.null(poll_mutations_fn) && !is.function(poll_mutations_fn)) {
    cli::cli_abort("{.arg poll_mutations_fn} must be NULL or a function.")
  }
  if (!is.numeric(interval_sec) || length(interval_sec) != 1L || is.na(interval_sec) ||
      !is.finite(interval_sec) || interval_sec <= 0) {
    cli::cli_abort("{.arg interval_sec} must be a single finite positive number.")
  }
  if (is.null(debounce_ms) || length(debounce_ms) != 1L || !rlang::is_scalar_integerish(debounce_ms)) {
    cli::cli_abort("{.arg debounce_ms} must be a non-negative integer.")
  }
  debounce_int <- vctrs::vec_cast(debounce_ms, integer())[[1L]]
  if (is.na(debounce_int) || debounce_int < 0L) {
    cli::cli_abort("{.arg debounce_ms} must be a non-negative integer.")
  }

  watcher <- tryCatch(
    RwordWatcher$start(norm_script, debounce_int),
    error = function(e) NULL
  )

  state <- new.env(parent = emptyenv())
  state$active <- TRUE
  state$script_path <- norm_script
  state$docx_path <- if (nzchar(docx_path)) as.character(fs::path_norm(docx_path)) else ""
  state$session <- session
  state$interval_sec <- as.numeric(interval_sec)[[1L]]
  state$debounce_ms <- debounce_int
  state$use_targets <- rlang::is_true(use_targets)
  state$on_forward <- on_forward
  state$poll_mutations_fn <- poll_mutations_fn
  state$watcher <- watcher
  state$sync_epoch <- 0L
  state$eval_count <- 0L
  state$reverse_count <- 0L
  state$last_source <- .read_exact_utf8(norm_script)
  state$last_sha256 <- rword_file_sha256(norm_script)
  state$suppressed_sha256 <- ""

  tick <- function() {
    if (!rlang::is_true(state$active)) return(invisible(NULL))
    on.exit(
      if (rlang::is_true(state$active)) {
        later::later(tick, delay = state$interval_sec)
      },
      add = TRUE
    )

    # 1. Forward Loop: drain OS watcher events (or fall back to SHA-256 polling)
    has_fs_event <- FALSE
    if (!is.null(state$watcher)) {
      events_json <- tryCatch(state$watcher$drain_events_json(), error = function(e) "[]")
      events <- tryCatch(jsonlite::fromJSON(events_json, simplifyVector = FALSE), error = function(e) list())
      has_fs_event <- length(events) > 0L
    }

    if (is.null(state$watcher) || has_fs_event) {
      cur_sha <- tryCatch(rword_file_sha256(state$script_path), error = function(e) state$last_sha256)
      if (!identical(cur_sha, state$last_sha256)) {
        new_src <- tryCatch(.read_exact_utf8(state$script_path), error = function(e) NULL)
        if (is.null(new_src)) {
          return(invisible(NULL))
        }
        is_echo <- if (!is.null(state$watcher)) {
          rlang::is_true(tryCatch(
            state$watcher$should_ignore_disk_event(state$script_path, new_src),
            error = function(e) FALSE
          ))
        } else {
          FALSE
        }

        if (is_echo || identical(cur_sha, state$suppressed_sha256)) {
          state$suppressed_sha256 <- ""
          state$last_sha256 <- cur_sha
          state$last_source <- new_src
        } else {
          dirty <- tryCatch(
            rword_diff_bindings(state$last_source, new_src, state$script_path),
            error = function(e) character()
          )
          state$last_source <- new_src
          state$last_sha256 <- cur_sha
          if (length(dirty) > 0L) {
            state$sync_epoch <- state$sync_epoch + 1L
            state$eval_count <- state$eval_count + 1L
            cli::cli_inform(
              "[rword sync epoch {state$sync_epoch}] Forward refresh dirty bindings: {.val {dirty}}"
            )
            if (rlang::is_true(state$use_targets) &&
                rlang::is_installed("targets") &&
                fs::file_exists("_targets.R")) {
              tryCatch(getExportedValue("targets", "tar_make")(), error = function(e) {
                cli::cli_warn("[rword sync] targets::tar_make() error: {conditionMessage(e)}")
              })
            }
            if (is.function(state$on_forward)) {
              tryCatch(.invoke_sync_hook(state$on_forward, list(state$script_path, dirty, state)), error = function(e) {
                cli::cli_warn("[rword sync] Forward callback error: {conditionMessage(e)}")
              })
            } else {
              tryCatch({
                run_env <- new.env(parent = globalenv())
                if (nzchar(state$docx_path)) {
                  run_env$rword_docx_path <- state$docx_path
                }
                before_sha <- if (nzchar(state$docx_path) && fs::file_exists(state$docx_path)) {
                  rword_file_sha256(state$docx_path)
                } else {
                  ""
                }
                source(state$script_path, local = run_env)
                after_sha <- if (nzchar(state$docx_path) && fs::file_exists(state$docx_path)) {
                  rword_file_sha256(state$docx_path)
                } else {
                  ""
                }
                if (nzchar(state$docx_path) &&
                    identical(before_sha, after_sha) &&
                    exists("doc", envir = run_env, inherits = FALSE) &&
                    (inherits(run_env$doc, "rword_doc") || inherits(run_env$doc, "RwordDoc"))) {
                  rword_save(run_env$doc, state$docx_path)
                }
              }, error = function(e) {
                cli::cli_warn("[rword sync] Forward evaluation error: {conditionMessage(e)}")
              })
            }
            if (!is.null(state$session) && inherits(state$session, "rword_session")) {
              tryCatch(rword_cmd(state$session, "execute", list(command = "file.reload")), error = function(e) NULL)
            }
          }
        }
      }
    }

    # 2. Reverse Loop: poll WordCraft mutations via custom hook or live session
    mutations <- NULL
    if (is.function(state$poll_mutations_fn)) {
      resp <- tryCatch(
        .invoke_sync_hook(state$poll_mutations_fn, list(state$session, state$sync_epoch, state)),
        error = function(e) {
          cli::cli_warn("[rword sync] Reverse poll error: {conditionMessage(e)}")
          NULL
        }
      )
      if (is.list(resp) && !is.null(resp$result$mutations)) {
        mutations <- resp$result$mutations
      } else if (is.list(resp) && !is.null(resp$mutations)) {
        mutations <- resp$mutations
      } else if (is.list(resp) && length(resp) > 0L && is.list(resp[[1L]]) && !is.null(resp[[1L]]$kind)) {
        mutations <- resp
      }
    } else if (!is.null(state$session) && inherits(state$session, "rword_session") && state$session$process$is_alive()) {
      resp <- tryCatch(
        rword_cmd(state$session, "poll_mutations", list(since_epoch = state$sync_epoch)),
        error = function(e) NULL
      )
      if (!is.null(resp$result$mutations)) {
        mutations <- resp$result$mutations
      }
    }

    if (!is.null(mutations) && length(mutations) > 0L) {
      for (mut in mutations) {
        tryCatch({
          outcome <- rword_apply_reverse_patch(state$script_path, mut)
          if (identical(outcome$status, "applied")) {
            state$reverse_count <- state$reverse_count + 1L
            new_ep <- suppressWarnings(as.integer(outcome$new_epoch))
            if (length(new_ep) != 1L || is.na(new_ep) || new_ep <= state$sync_epoch) {
              state$sync_epoch <- state$sync_epoch + 1L
            } else {
              state$sync_epoch <- new_ep
            }
            state$suppressed_sha256 <- .scalar_chr(outcome$new_file_sha256, na_string = "")
            if (!is.null(state$watcher) && !is.null(outcome$new_source)) {
              tryCatch(
                state$watcher$record_reverse_write(state$script_path, outcome$new_source),
                error = function(e) NULL
              )
            }
            cli::cli_inform(
              "[rword sync epoch {state$sync_epoch}] Reverse-patched {.val {outcome$binding_id}} back to {.file {basename(state$script_path)}}"
            )
          } else if (identical(outcome$status, "locked_review_note")) {
            cli::cli_inform(c("!" = "[rword sync LOCKED] {outcome$suggested_comment}"))
          }
        }, error = function(e) {
          cli::cli_warn("[rword sync] Reverse patch error: {conditionMessage(e)}")
          NULL
        })
      }
    }
  }

  later::later(tick, delay = state$interval_sec)
  class(state) <- "rword_watcher"
  state
}

#' Stop a running `rword_watch()` bidirectional sync loop
#'
#' @param watcher An `rword_watcher` handle returned by `rword_watch()`.
#' @return Invisibly returns `watcher`.
#' @export
rword_stop_watch <- function(watcher) {
  if (!inherits(watcher, "rword_watcher")) {
    cli::cli_abort("{.arg watcher} must be an {.cls rword_watcher} handle.")
  }
  watcher$active <- FALSE
  watcher$watcher <- NULL
  invisible(watcher)
}

#' Print a concise summary of an `rword_watcher` sync handle
#'
#' @param x An `rword_watcher` object returned by `rword_watch()`.
#' @param ... Additional arguments (unused).
#' @return Invisibly returns `x`.
#' @export
print.rword_watcher <- function(x, ...) {
  status <- if (rlang::is_true(x$active)) "watching" else "stopped"
  cat(sprintf("<rword_watcher [%s] epoch=%d script=%s>\n", status, x$sync_epoch, basename(x$script_path)))
  invisible(x)
}
