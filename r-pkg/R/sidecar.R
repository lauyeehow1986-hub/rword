#' Resolve platform-specific WordCraft release asset metadata
#'
#' Computes the expected GitHub release asset archive name, desktop GUI binary
#' name, headless CLI binary name, and canonical release URL for a given
#' WordCraft version and host OS/CPU architecture.
#'
#' @param version WordCraft release version string (default `"0.19.1"`).
#' @param sysname Operating system name (defaults to `Sys.info()[["sysname"]]`).
#' @param machine CPU architecture string (defaults to `Sys.info()[["machine"]]`).
#' @return A named list with elements `asset`, `bin_name`, `cli_name`, and `url`.
#' @keywords internal
.wordcraft_platform_spec <- function(version = "0.19.1",
                                     sysname = Sys.info()[["sysname"]],
                                     machine = Sys.info()[["machine"]]) {
  version <- as.character(version)[[1L]]
  if (is.na(version) || !nzchar(version)) {
    stop("`version` must be a non-empty string.", call. = FALSE)
  }

  sys <- tolower(as.character(sysname)[[1L]])
  mach <- tolower(as.character(machine)[[1L]])

  is_x64 <- mach %in% c("x86_64", "x64", "amd64", "x86-64")
  is_arm64 <- mach %in% c("arm64", "aarch64")

  if (sys == "windows") {
    if (is_x64) {
      asset <- sprintf("wordcraft-%s-windows-x64-portable.zip", version)
    } else if (is_arm64) {
      asset <- sprintf("wordcraft-%s-windows-arm64-portable.zip", version)
    } else {
      stop("Unsupported Windows architecture for WordCraft: ", machine, call. = FALSE)
    }
    bin_name <- "wordcraft.exe"
    cli_name <- "wordcraft-cli.exe"
  } else if (sys == "darwin") {
    asset <- sprintf("wordcraft-%s-macos-universal.dmg", version)
    bin_name <- "wordcraft"
    cli_name <- "wordcraft-cli"
  } else if (sys == "linux") {
    if (is_x64) {
      asset <- sprintf("wordcraft-%s-linux-x86_64.tar.gz", version)
    } else if (is_arm64) {
      asset <- sprintf("wordcraft-%s-linux-aarch64.tar.gz", version)
    } else {
      stop("Unsupported Linux architecture for WordCraft: ", machine, call. = FALSE)
    }
    bin_name <- "wordcraft"
    cli_name <- "wordcraft-cli"
  } else {
    stop("Unsupported operating system for WordCraft: ", sysname, call. = FALSE)
  }

  list(
    asset = asset,
    bin_name = bin_name,
    cli_name = cli_name,
    url = sprintf("https://github.com/storytold/wordcraft/releases/download/v%s/%s", version, asset)
  )
}

#' Look up an expected SHA-256 digest for an asset in a SHA256SUMS.txt file
#'
#' @param sums_path Path to `SHA256SUMS.txt`.
#' @param asset_name Expected archive filename.
#' @return Lowercase 64-character hex digest, or `NULL` if not found.
#' @keywords internal
.lookup_sha256sum <- function(sums_path, asset_name) {
  if (!file.exists(sums_path)) {
    return(NULL)
  }
  lines <- readLines(sums_path, warn = FALSE)
  for (ln in lines) {
    m <- regexec("^\\s*([0-9a-fA-F]{64})\\s+\\*?(.+?)\\s*$", ln)
    parts <- regmatches(ln, m)[[1L]]
    if (length(parts) == 3L) {
      entry <- parts[[3L]]
      if (identical(entry, asset_name) || identical(basename(entry), asset_name)) {
        return(tolower(parts[[2L]]))
      }
    }
  }
  NULL
}

#' Copy extracted WordCraft binaries from a staging directory into `dest_dir`
#'
#' @param stage_dir Temporary directory containing extracted archive files.
#' @param dest_dir Target cache directory.
#' @param bin_name Expected GUI executable filename.
#' @param cli_name Expected CLI executable filename.
#' @return Path to the installed GUI binary in `dest_dir`.
#' @keywords internal
.install_from_staged_dir <- function(stage_dir, dest_dir, bin_name, cli_name) {
  all_files <- list.files(stage_dir, recursive = TRUE, full.names = TRUE, include.dirs = FALSE)
  base_names <- basename(all_files)

  bin_matches <- all_files[base_names == bin_name]
  if (length(bin_matches) == 0L) {
    stop("Extracted WordCraft archive did not contain '", bin_name, "'.", call. = FALSE)
  }

  cached_bin <- file.path(dest_dir, bin_name)
  if (!isTRUE(file.copy(bin_matches[[1L]], cached_bin, overwrite = TRUE))) {
    stop("Failed to copy WordCraft binary to ", cached_bin, call. = FALSE)
  }

  cli_matches <- all_files[base_names == cli_name]
  if (length(cli_matches) > 0L) {
    cached_cli <- file.path(dest_dir, cli_name)
    file.copy(cli_matches[[1L]], cached_cli, overwrite = TRUE)
  }

  cached_bin
}

#' Locate or install the verified native WordCraft desktop GUI sidecar
#'
#' Resolves `wordcraft` from `tools::R_user_dir("rword", "cache")` or `PATH`,
#' or installs a SHA-256 verified binary archive from a local mirror directory,
#' local archive/binary path, or release URL into the R user cache directory.
#'
#' @param version WordCraft release version string (default `"0.19.1"`).
#' @param url Optional release archive URL, `file://` URI, or local file path to install.
#' @param sha256 Expected lowercase hex SHA-256 checksum for mandatory archive verification.
#' @param dest_dir Target cache directory (defaults to `tools::R_user_dir("rword", "cache")`).
#' @param mirror_dir Optional local offline mirror directory containing the platform
#'   release asset and optional `SHA256SUMS.txt` (defaults to `getOption("rword.mirror_dir", NULL)`).
#' @param force Logical; if `TRUE`, bypass existing cached/`PATH` binaries and reinstall.
#' @return Character path to the resolved or installed `wordcraft` executable.
#' @export
rword_install_gui <- function(version = "0.19.1",
                              url = NULL,
                              sha256 = NULL,
                              dest_dir = tools::R_user_dir("rword", "cache"),
                              mirror_dir = getOption("rword.mirror_dir", NULL),
                              force = FALSE) {
  dir.create(dest_dir, recursive = TRUE, showWarnings = FALSE)
  spec <- .wordcraft_platform_spec(version = version)
  cached_bin <- file.path(dest_dir, spec$bin_name)
  cached_cli <- file.path(dest_dir, spec$cli_name)

  if (is.null(url) && is.null(mirror_dir) && !isTRUE(force)) {
    if (file.exists(cached_bin)) {
      return(cached_bin)
    }
    on_path <- unname(Sys.which(spec$bin_name))
    if (nzchar(on_path)) {
      return(on_path)
    }
    stop(
      "WordCraft GUI binary ('", spec$bin_name, "') not found in cache (", dest_dir, ") or PATH. ",
      "Supply `url` + `sha256` (e.g. ", spec$url, ") or `mirror_dir` containing ", spec$asset, ".",
      call. = FALSE
    )
  }

  if (is.null(url) && !is.null(mirror_dir)) {
    mirror_asset <- file.path(mirror_dir, spec$asset)
    if (!file.exists(mirror_asset)) {
      stop(
        "WordCraft asset '", spec$asset, "' not found in mirror_dir (", mirror_dir, ").",
        call. = FALSE
      )
    }
    if (is.null(sha256) || !nzchar(sha256)) {
      sha256 <- .lookup_sha256sum(file.path(mirror_dir, "SHA256SUMS.txt"), spec$asset)
    }
    source_loc <- mirror_asset
  } else if (!is.null(url)) {
    source_loc <- as.character(url)[[1L]]
  } else {
    if (is.null(sha256) || !is.character(sha256) || length(sha256) != 1L || is.na(sha256) || !nzchar(sha256)) {
      stop(
        "Cannot force-install WordCraft without `sha256` (and `url` or `mirror_dir`).",
        call. = FALSE
      )
    }
    source_loc <- spec$url
  }

  clean_src <- sub("[?#].*$", "", source_loc)
  archive <- file.path(dest_dir, basename(clean_src))

  local_src <- NULL
  if (file.exists(source_loc)) {
    local_src <- source_loc
  } else if (grepl("^file://", source_loc, ignore.case = TRUE)) {
    candidate <- sub("^file://", "", source_loc, ignore.case = TRUE)
    if (.Platform$OS.type == "windows" && grepl("^/[A-Za-z]:", candidate)) {
      candidate <- substring(candidate, 2L)
    }
    if (file.exists(candidate)) {
      local_src <- candidate
    }
  }

  copied_to_archive <- TRUE
  if (!is.null(local_src)) {
    same_path <- identical(
      normalizePath(local_src, winslash = "/", mustWork = FALSE),
      normalizePath(archive, winslash = "/", mustWork = FALSE)
    )
    if (same_path) {
      copied_to_archive <- FALSE
    } else if (!isTRUE(file.copy(local_src, archive, overwrite = TRUE))) {
      stop("Failed to copy local WordCraft artifact from ", local_src, " to ", archive, call. = FALSE)
    }
  } else {
    utils::download.file(source_loc, destfile = archive, mode = "wb", quiet = FALSE)
  }

  if (is.null(sha256) || !is.character(sha256) || length(sha256) != 1L || is.na(sha256) || !nzchar(sha256)) {
    if (copied_to_archive) unlink(archive)
    stop(
      "SHA-256 checksum is required to install WordCraft; refusing unverified artifact.",
      call. = FALSE
    )
  }

  actual <- rword_file_sha256(archive)
  if (!identical(tolower(actual), tolower(sha256))) {
    if (copied_to_archive) unlink(archive)
    stop(
      "SHA-256 mismatch for WordCraft binary archive (expected ",
      sha256, ", got ", actual, ").",
      call. = FALSE
    )
  }

  if (grepl("\\.zip$", archive, ignore.case = TRUE)) {
    stage_dir <- tempfile("wordcraft_unzip_")
    on.exit(unlink(stage_dir, recursive = TRUE, force = TRUE), add = TRUE)
    dir.create(stage_dir, recursive = TRUE, showWarnings = FALSE)
    utils::unzip(archive, exdir = stage_dir)
    .install_from_staged_dir(stage_dir, dest_dir, spec$bin_name, spec$cli_name)
  } else if (grepl("\\.(tar\\.gz|tgz)$", archive, ignore.case = TRUE)) {
    stage_dir <- tempfile("wordcraft_untar_")
    on.exit(unlink(stage_dir, recursive = TRUE, force = TRUE), add = TRUE)
    dir.create(stage_dir, recursive = TRUE, showWarnings = FALSE)
    rc <- utils::untar(archive, exdir = stage_dir)
    if (!identical(as.integer(rc), 0L)) {
      stop("Failed to extract tar archive: ", archive, call. = FALSE)
    }
    .install_from_staged_dir(stage_dir, dest_dir, spec$bin_name, spec$cli_name)
  } else if (grepl("\\.dmg$", archive, ignore.case = TRUE)) {
    if (!identical(tolower(Sys.info()[["sysname"]]), "darwin")) {
      stop("Cannot extract macOS .dmg archive on non-macOS host: ", archive, call. = FALSE)
    }
    mnt_dir <- tempfile("wordcraft_dmg_")
    on.exit({
      system2("hdiutil", c("detach", shQuote(mnt_dir), "-quiet"), stdout = FALSE, stderr = FALSE)
      unlink(mnt_dir, recursive = TRUE, force = TRUE)
    }, add = TRUE)
    dir.create(mnt_dir, recursive = TRUE, showWarnings = FALSE)
    rc <- system2("hdiutil", c("attach", shQuote(archive), "-nobrowse", "-readonly", "-mountpoint", shQuote(mnt_dir)))
    if (!identical(as.integer(rc), 0L)) {
      stop("Failed to mount macOS disk image: ", archive, call. = FALSE)
    }
    .install_from_staged_dir(mnt_dir, dest_dir, spec$bin_name, spec$cli_name)
  } else {
    same_bin <- identical(
      normalizePath(archive, winslash = "/", mustWork = FALSE),
      normalizePath(cached_bin, winslash = "/", mustWork = FALSE)
    )
    if (!same_bin && !isTRUE(file.copy(archive, cached_bin, overwrite = TRUE))) {
      stop("Failed to install raw WordCraft binary to ", cached_bin, call. = FALSE)
    }
  }

  if (.Platform$OS.type != "windows") {
    Sys.chmod(cached_bin, mode = "0755")
    if (file.exists(cached_cli)) {
      Sys.chmod(cached_cli, mode = "0755")
    }
  }

  if (!file.exists(cached_bin)) {
    stop("WordCraft binary was not found after installation at ", cached_bin, call. = FALSE)
  }

  cached_bin
}

#' Launch native WordCraft desktop word processor attached to R
#'
#' Spawns the pure-Rust `wordcraft` GUI out-of-process via `processx` with its
#' local JSON control channel enabled (`--control <port>`), keeping RStudio,
#' Positron, and R console sessions completely non-blocking and main-thread safe.
#'
#' @param path Optional `.docx` (or `.odt`/`.rtf`/`.md`/`.doc`) file path to open.
#' @param port Loopback TCP port for WordCraft's JSON control channel (default `7981L`).
#' @param control_key Optional control-channel authentication key.
#' @param wordcraft_bin Optional explicit path to the `wordcraft` executable.
#' @param wgpu_backend Optional GPU backend override (`"dx12"`, `"vulkan"`, `"gl"`,
#'   `"metal"`, `"dx11"`, or `"auto"`), passed as `WGPU_BACKEND` in the child
#'   process environment (defaults to `getOption("rword.wgpu_backend", NULL)`).
#' @return An S3 `rword_session` object wrapping the live `processx::process`.
#' @export
rword_open <- function(path = NULL,
                       port = 7981L,
                       control_key = "",
                       wordcraft_bin = NULL,
                       wgpu_backend = getOption("rword.wgpu_backend", NULL)) {
  port <- as.integer(port)[[1L]]
  valid_backends <- c("dx12", "vulkan", "gl", "metal", "dx11", "auto")
  if (!is.null(wgpu_backend)) {
    if (!is.character(wgpu_backend) || length(wgpu_backend) != 1L || is.na(wgpu_backend)) {
      stop("`wgpu_backend` must be NULL or a single string.", call. = FALSE)
    }
    wgpu_backend <- tolower(wgpu_backend)
    if (!wgpu_backend %in% valid_backends) {
      stop(
        "Invalid `wgpu_backend` ('", wgpu_backend, "'). Must be one of: ",
        paste(valid_backends, collapse = ", "), ".",
        call. = FALSE
      )
    }
  }

  if (is.null(wordcraft_bin)) {
    wordcraft_bin <- rword_install_gui()
  }

  args <- c("--control", as.character(port))
  if (!is.null(path)) {
    args <- c(args, normalizePath(path, winslash = "/", mustWork = FALSE))
  }

  env_arg <- NULL
  if (!is.null(wgpu_backend)) {
    env_map <- Sys.getenv()
    env_map[["WGPU_BACKEND"]] <- wgpu_backend
    env_arg <- env_map
  }

  proc <- processx::process$new(
    command = wordcraft_bin,
    args = args,
    cleanup = FALSE,
    stdout = "|",
    stderr = "|",
    env = env_arg
  )

  structure(
    list(
      process = proc,
      port = port,
      control_key = as.character(control_key)[[1L]],
      path = path,
      binary = wordcraft_bin,
      wgpu_backend = wgpu_backend
    ),
    class = "rword_session"
  )
}

#' Send any WordCraft JSON control command from R
#'
#' @param session An `rword_session` created by `rword_open()`.
#' @param method Control method (`"execute"`, `"type_text"`, `"select_text"`,
#'   `"inspect_document"`, `"list_commands"`, `"render_page"`, `"save_document"`).
#' @param params Named list of parameters serialized to JSON.
#' @return Parsed R list returned by WordCraft.
#' @export
rword_cmd <- function(session, method, params = list()) {
  stopifnot(inherits(session, "rword_session"))
  params_json <- jsonlite::toJSON(params, auto_unbox = TRUE)
  raw <- wordcraft_control_send(
    session$port,
    as.character(method)[[1L]],
    as.character(params_json),
    session$control_key
  )
  jsonlite::fromJSON(raw, simplifyVector = FALSE)
}

#' Execute a batch of WordCraft commands atomically
#'
#' @param session An `rword_session` created by `rword_open()`.
#' @param commands List of command lists forwarded to WordCraft's `batch` endpoint.
#' @return Parsed R list returned by WordCraft.
#' @export
rword_batch <- function(session, commands) {
  rword_cmd(session, "batch", list(commands = commands))
}

#' List all 422 live commands exposed by the running WordCraft session
#'
#' @param session An `rword_session` created by `rword_open()`.
#' @return Parsed command catalog from WordCraft.
#' @export
rword_list_commands <- function(session) {
  rword_cmd(session, "list_commands")
}

#' Inspect live structured document state without screenshots
#'
#' @param session An `rword_session` created by `rword_open()`.
#' @return Structured document summary returned by WordCraft.
#' @export
rword_inspect <- function(session) {
  rword_cmd(session, "inspect_document")
}

#' Parse a structured pulled-table JSON payload into an R `data.frame` or `tibble`
#'
#' @param parsed Decoded JSON list from `wordcraft_pull_table_json()` or `inspect_document`.
#' @param as_tibble Logical; if `TRUE`, coerce result via `tibble::as_tibble()`.
#' @param na_string Cell string to convert to `NA_character_` when non-empty.
#' @return A `data.frame` (or `tibble` when `as_tibble = TRUE`).
#' @keywords internal
.parse_pulled_table_payload <- function(parsed, as_tibble = FALSE, na_string = "") {
  root <- if (is.list(parsed) && !is.null(parsed$result)) parsed$result else parsed
  tbl <- if (is.list(root) && !is.null(root$table)) root$table else root

  cell_to_char <- function(val, apply_na = TRUE) {
    if (is.null(val) || length(val) == 0L) {
      return(if (apply_na) NA_character_ else "")
    }
    s <- as.character(val)[[1L]]
    if (is.na(s)) {
      return(if (apply_na) NA_character_ else "")
    }
    if (apply_na && nzchar(na_string) && identical(s, na_string)) {
      return(NA_character_)
    }
    s
  }

  raw_headers <- if (is.list(tbl) && !is.null(tbl$headers)) {
    tbl$headers
  } else if (is.list(root) && !is.null(root$headers)) {
    root$headers
  } else {
    NULL
  }

  raw_rows <- if (is.list(tbl) && !is.null(tbl$rows)) {
    tbl$rows
  } else if (is.list(root) && !is.null(root$rows)) {
    root$rows
  } else {
    list()
  }

  if (is.null(raw_headers)) {
    if (length(raw_rows) >= 1L) {
      headers <- vapply(as.list(raw_rows[[1L]]), cell_to_char, character(1L), apply_na = FALSE)
      raw_rows <- raw_rows[-1L]
    } else {
      headers <- character(0L)
    }
  } else if (length(raw_headers) == 0L) {
    headers <- character(0L)
  } else {
    headers <- vapply(as.list(raw_headers), cell_to_char, character(1L), apply_na = FALSE)
  }

  rows_list <- lapply(raw_rows, function(row) {
    if (length(row) == 0L) {
      return(character(0L))
    }
    vapply(as.list(row), cell_to_char, character(1L), apply_na = TRUE)
  })

  max_row_len <- if (length(rows_list) == 0L) 0L else max(vapply(rows_list, length, integer(1L)))
  n_cols <- max(length(headers), max_row_len)

  if (n_cols == 0L) {
    df <- data.frame(stringsAsFactors = FALSE)
  } else {
    if (length(headers) < n_cols) {
      extra_idx <- seq.int(length(headers) + 1L, n_cols)
      headers <- c(headers, paste0("V", extra_idx))
    }
    padded_rows <- lapply(rows_list, function(r) {
      if (length(r) < n_cols) c(r, rep(NA_character_, n_cols - length(r))) else r
    })
    cols <- lapply(seq_len(n_cols), function(j) {
      if (length(padded_rows) == 0L) {
        character(0L)
      } else {
        vapply(padded_rows, function(r) r[[j]], character(1L))
      }
    })
    names(cols) <- headers
    df <- as.data.frame(cols, stringsAsFactors = FALSE, check.names = FALSE)
  }

  if (isTRUE(as_tibble)) {
    if (!requireNamespace("tibble", quietly = TRUE)) {
      stop("Package 'tibble' is required when `as_tibble = TRUE`.", call. = FALSE)
    }
    return(tibble::as_tibble(df, .name_repair = "unique"))
  }

  df
}

#' Pull the currently highlighted table from WordCraft directly into an R `data.frame`
#'
#' @param session An `rword_session` created by `rword_open()`.
#' @param as_tibble Logical; if `TRUE`, return a `tibble` instead of a base `data.frame`.
#' @param na_string String value in table cells to convert to `NA_character_` (default `""` disables conversion).
#' @return A `data.frame` (or `tibble` when `as_tibble = TRUE`).
#' @export
rword_pull_table <- function(session, as_tibble = FALSE, na_string = "") {
  stopifnot(inherits(session, "rword_session"))
  raw <- wordcraft_pull_table_json(session$port, session$control_key)
  parsed <- jsonlite::fromJSON(raw, simplifyVector = FALSE)
  .parse_pulled_table_payload(parsed, as_tibble = as_tibble, na_string = na_string)
}

#' Export a document to PDF via the headless `wordcraft-cli` binary
#'
#' @param input_docx Path to the input `.docx` (or WordCraft-supported) document.
#' @param output_pdf Destination `.pdf` file path (defaults to replacing `.docx` with `.pdf`).
#' @param profile PDF conformance profile: `"standard"`, `"pdf-a"`, or `"pdf-ua"`.
#' @return Invisibly returns `output_pdf`.
#' @export
rword_export_pdf <- function(input_docx,
                             output_pdf = sub("\\.docx$", ".pdf", input_docx, ignore.case = TRUE),
                             profile = c("standard", "pdf-a", "pdf-ua")) {
  stopifnot(is.character(input_docx), length(input_docx) == 1L, !is.na(input_docx), nzchar(input_docx))
  if (!file.exists(input_docx)) {
    stop("Input file does not exist: ", input_docx, call. = FALSE)
  }
  stopifnot(is.character(output_pdf), length(output_pdf) == 1L, !is.na(output_pdf), nzchar(output_pdf))
  profile <- match.arg(profile)

  wordcraft_cli_export_pdf(
    normalizePath(input_docx, winslash = "/", mustWork = TRUE),
    normalizePath(output_pdf, winslash = "/", mustWork = FALSE),
    profile
  )
  invisible(output_pdf)
}

#' Save the currently open document inside the live WordCraft window
#'
#' @param session An `rword_session` created by `rword_open()`.
#' @param path Optional destination path (if omitted, saves in-place).
#' @return Parsed response from WordCraft.
#' @export
rword_save_live <- function(session, path = NULL) {
  params <- if (is.null(path)) list() else list(path = normalizePath(path, winslash = "/", mustWork = FALSE))
  rword_cmd(session, "save_document", params)
}

#' Close the running WordCraft sidecar window
#'
#' @param session An `rword_session` created by `rword_open()`.
#' @return Invisibly returns `TRUE`.
#' @export
rword_close <- function(session) {
  stopifnot(inherits(session, "rword_session"))
  if (session$process$is_alive()) {
    session$process$kill()
  }
  invisible(TRUE)
}

#' Print a concise summary of a live `rword_session`
#'
#' @param x An `rword_session` object.
#' @param ... Additional arguments (unused).
#' @return Invisibly returns `x`.
#' @export
print.rword_session <- function(x, ...) {
  status <- if (x$process$is_alive()) "running" else "stopped"
  backend_label <- if (!is.null(x$wgpu_backend) && nzchar(x$wgpu_backend)) x$wgpu_backend else "default"
  cat(
    sprintf(
      "<rword_session [%s] pid=%s control=127.0.0.1:%d wgpu_backend=%s>\n",
      status,
      x$process$get_pid(),
      x$port,
      backend_label
    )
  )
  invisible(x)
}
