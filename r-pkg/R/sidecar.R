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
  .check_scalar_chr(version, allow_empty = FALSE, allow_blank = FALSE)
  version <- as.character(version)[[1L]]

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
      cli::cli_abort("Unsupported Windows architecture for WordCraft: {.val {machine}}.")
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
      cli::cli_abort("Unsupported Linux architecture for WordCraft: {.val {machine}}.")
    }
    bin_name <- "wordcraft"
    cli_name <- "wordcraft-cli"
  } else {
    cli::cli_abort("Unsupported operating system for WordCraft: {.val {sysname}}.")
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
  if (!fs::file_exists(sums_path)) {
    return(NULL)
  }
  lines <- readLines(sums_path, warn = FALSE)
  for (ln in lines) {
    m <- regexec("^\\s*([0-9a-fA-F]{64})\\s+\\*?(.+?)\\s*$", ln)
    parts <- regmatches(ln, m)[[1L]]
    if (length(parts) == 3L) {
      entry <- parts[[3L]]
      if (identical(entry, asset_name) || identical(as.character(fs::path_file(entry)), asset_name)) {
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
  all_files <- as.character(fs::dir_ls(stage_dir, recurse = TRUE, type = "file"))
  base_names <- as.character(fs::path_file(all_files))

  bin_matches <- all_files[base_names == bin_name]
  if (length(bin_matches) == 0L) {
    cli::cli_abort("Extracted WordCraft archive did not contain {.file {bin_name}}.")
  }

  cached_bin <- as.character(fs::path_norm(fs::path(dest_dir, bin_name)))
  fs::file_copy(bin_matches[[1L]], cached_bin, overwrite = TRUE)

  cli_matches <- all_files[base_names == cli_name]
  if (length(cli_matches) > 0L) {
    cached_cli <- as.character(fs::path_norm(fs::path(dest_dir, cli_name)))
    fs::file_copy(cli_matches[[1L]], cached_cli, overwrite = TRUE)
  }

  cached_bin
}

#' Read-only lookup for an installed WordCraft executable
#'
#' Checks `dest_dir` (if provided), `tools::R_user_dir("rword", "cache")`, and
#' `PATH` without creating any directories or writing files.
#'
#' @param version WordCraft release version string (default `"0.19.1"`).
#' @param dest_dir Optional directory to inspect first (read-only).
#' @return Character path to the executable if found, otherwise `NULL`.
#' @keywords internal
.find_wordcraft_bin <- function(version = "0.19.1", dest_dir = NULL) {
  spec <- .wordcraft_platform_spec(version = version)
  if (!is.null(dest_dir)) {
    .check_scalar_chr(dest_dir, allow_empty = FALSE, allow_blank = FALSE)
    candidate <- as.character(fs::path_norm(fs::path(dest_dir, spec$bin_name)))
    if (fs::file_exists(candidate)) {
      return(candidate)
    }
  }
  cached_bin <- as.character(
    fs::path_norm(fs::path(tools::R_user_dir("rword", "cache"), spec$bin_name))
  )
  if (fs::file_exists(cached_bin)) {
    return(cached_bin)
  }
  on_path <- unname(Sys.which(spec$bin_name))
  if (nzchar(on_path)) {
    return(on_path)
  }
  NULL
}

#' Locate or install the verified native WordCraft desktop GUI sidecar
#'
#' Resolves `wordcraft` from `dest_dir` or `PATH` (read-only), or installs a
#' SHA-256 verified binary archive from a local mirror directory, local
#' archive/binary path, or release URL into the caller-supplied `dest_dir`.
#' To comply with CRAN policies, `dest_dir` has no default value and no
#' directories are created unless an installation is actually performed.
#'
#' @param version WordCraft release version string (default `"0.19.1"`).
#' @param url Optional release archive URL, `file://` URI, or local file path to install.
#' @param sha256 Expected lowercase hex SHA-256 checksum for mandatory archive verification.
#' @param dest_dir Target directory where the verified binary should be installed
#'   or looked up (required; for example `tempdir()` or
#'   `tools::R_user_dir("rword", "cache")`).
#' @param mirror_dir Optional local offline mirror directory containing the platform
#'   release asset and optional `SHA256SUMS.txt` (defaults to `getOption("rword.mirror_dir", NULL)`).
#' @param force Logical; if `TRUE`, bypass existing binaries in `dest_dir`/`PATH` and reinstall.
#' @return Character path to the resolved or installed `wordcraft` executable.
#' @export
rword_install_gui <- function(version = "0.19.1",
                              url = NULL,
                              sha256 = NULL,
                              dest_dir,
                              mirror_dir = getOption("rword.mirror_dir", NULL),
                              force = FALSE) {
  if (missing(dest_dir) || is.null(dest_dir)) {
    cli::cli_abort(c(
      "{.arg dest_dir} must be supplied explicitly (no default write path is set).",
      "i" = "Pass e.g. {.code dest_dir = tempdir()} or {.code dest_dir = tools::R_user_dir(\"rword\", \"cache\")}."
    ))
  }
  .check_scalar_chr(dest_dir, allow_empty = FALSE, allow_blank = FALSE)
  dest_dir_norm <- as.character(fs::path_norm(dest_dir))
  spec <- .wordcraft_platform_spec(version = version)
  cached_bin <- as.character(fs::path_norm(fs::path(dest_dir_norm, spec$bin_name)))
  cached_cli <- as.character(fs::path_norm(fs::path(dest_dir_norm, spec$cli_name)))

  if (is.null(url) && is.null(mirror_dir) && !rlang::is_true(force)) {
    if (fs::file_exists(cached_bin)) {
      return(cached_bin)
    }
    on_path <- unname(Sys.which(spec$bin_name))
    if (nzchar(on_path)) {
      return(on_path)
    }
    cli::cli_abort(c(
      "WordCraft GUI binary ({.file {spec$bin_name}}) not found in {.path {dest_dir_norm}} or {.envvar PATH}.",
      "i" = "Supply {.arg url} + {.arg sha256} (e.g. {.url {spec$url}}) or {.arg mirror_dir} containing {.file {spec$asset}}."
    ))
  }

  if (is.null(url) && !is.null(mirror_dir)) {
    .check_scalar_chr(mirror_dir, allow_empty = FALSE, allow_blank = FALSE)
    mirror_dir_norm <- as.character(fs::path_norm(mirror_dir))
    mirror_asset <- as.character(fs::path_norm(fs::path(mirror_dir_norm, spec$asset)))
    if (!fs::file_exists(mirror_asset)) {
      cli::cli_abort(
        "WordCraft asset {.file {spec$asset}} not found in {.arg mirror_dir} ({.path {mirror_dir_norm}})."
      )
    }
    if (!rlang::is_string(sha256) || !nzchar(sha256)) {
      sha256 <- .lookup_sha256sum(
        as.character(fs::path(mirror_dir_norm, "SHA256SUMS.txt")),
        spec$asset
      )
    }
    source_loc <- mirror_asset
  } else if (!is.null(url)) {
    .check_scalar_chr(url, allow_empty = FALSE, allow_blank = FALSE)
    source_loc <- as.character(url)[[1L]]
  } else {
    if (!rlang::is_string(sha256) || !nzchar(sha256)) {
      cli::cli_abort(
        "Cannot force-install WordCraft without {.arg sha256} (and {.arg url} or {.arg mirror_dir})."
      )
    }
    source_loc <- spec$url
  }

  fs::dir_create(dest_dir_norm)

  clean_src <- sub("[?#].*$", "", source_loc)
  archive <- as.character(fs::path_norm(fs::path(dest_dir_norm, basename(clean_src))))

  local_src <- NULL
  if (!grepl("^[A-Za-z]+://", source_loc) && fs::file_exists(source_loc)) {
    local_src <- as.character(fs::path_norm(source_loc))
  } else if (grepl("^file://", source_loc, ignore.case = TRUE)) {
    candidate <- sub("^file://", "", source_loc, ignore.case = TRUE)
    if (.Platform$OS.type == "windows" && grepl("^/[A-Za-z]:", candidate)) {
      candidate <- substring(candidate, 2L)
    }
    if (fs::file_exists(candidate)) {
      local_src <- as.character(fs::path_norm(candidate))
    }
  }

  copied_to_archive <- TRUE
  if (!is.null(local_src)) {
    same_path <- identical(
      as.character(fs::path_norm(fs::path_abs(local_src))),
      as.character(fs::path_norm(fs::path_abs(archive)))
    )
    if (same_path) {
      copied_to_archive <- FALSE
    } else {
      fs::file_copy(local_src, archive, overwrite = TRUE)
    }
  } else {
    utils::download.file(source_loc, destfile = archive, mode = "wb", quiet = FALSE)
  }

  if (!rlang::is_string(sha256) || !nzchar(sha256)) {
    if (copied_to_archive && fs::file_exists(archive)) fs::file_delete(archive)
    cli::cli_abort(
      "SHA-256 checksum is required to install WordCraft; refusing unverified artifact."
    )
  }

  actual <- rword_file_sha256(archive)
  if (!identical(tolower(actual), tolower(sha256))) {
    if (copied_to_archive && fs::file_exists(archive)) fs::file_delete(archive)
    cli::cli_abort(
      "SHA-256 mismatch for WordCraft binary archive (expected {.val {sha256}}, got {.val {actual}})."
    )
  }

  if (grepl("\\.zip$", archive, ignore.case = TRUE)) {
    stage_dir <- as.character(fs::file_temp("wordcraft_unzip_"))
    withr::defer(if (fs::dir_exists(stage_dir)) fs::dir_delete(stage_dir))
    fs::dir_create(stage_dir)
    utils::unzip(archive, exdir = stage_dir)
    .install_from_staged_dir(stage_dir, dest_dir_norm, spec$bin_name, spec$cli_name)
  } else if (grepl("\\.(tar\\.gz|tgz)$", archive, ignore.case = TRUE)) {
    stage_dir <- as.character(fs::file_temp("wordcraft_untar_"))
    withr::defer(if (fs::dir_exists(stage_dir)) fs::dir_delete(stage_dir))
    fs::dir_create(stage_dir)
    rc <- utils::untar(archive, exdir = stage_dir)
    if (!identical(as.integer(rc), 0L)) {
      cli::cli_abort("Failed to extract tar archive: {.path {archive}}.")
    }
    .install_from_staged_dir(stage_dir, dest_dir_norm, spec$bin_name, spec$cli_name)
  } else if (grepl("\\.dmg$", archive, ignore.case = TRUE)) {
    if (!identical(tolower(Sys.info()[["sysname"]]), "darwin")) {
      cli::cli_abort("Cannot extract macOS .dmg archive on non-macOS host: {.path {archive}}.")
    }
    mnt_dir <- as.character(fs::file_temp("wordcraft_dmg_"))
    withr::defer({
      system2("hdiutil", c("detach", shQuote(mnt_dir), "-quiet"), stdout = FALSE, stderr = FALSE)
      if (fs::dir_exists(mnt_dir)) fs::dir_delete(mnt_dir)
    })
    fs::dir_create(mnt_dir)
    rc <- system2("hdiutil", c("attach", shQuote(archive), "-nobrowse", "-readonly", "-mountpoint", shQuote(mnt_dir)))
    if (!identical(as.integer(rc), 0L)) {
      cli::cli_abort("Failed to mount macOS disk image: {.path {archive}}.")
    }
    .install_from_staged_dir(mnt_dir, dest_dir_norm, spec$bin_name, spec$cli_name)
  } else {
    same_bin <- identical(
      as.character(fs::path_norm(fs::path_abs(archive))),
      as.character(fs::path_norm(fs::path_abs(cached_bin)))
    )
    if (!same_bin) {
      fs::file_copy(archive, cached_bin, overwrite = TRUE)
    }
  }

  if (.Platform$OS.type != "windows") {
    fs::file_chmod(cached_bin, mode = "0755")
    if (fs::file_exists(cached_cli)) {
      fs::file_chmod(cached_cli, mode = "0755")
    }
  }

  if (!fs::file_exists(cached_bin)) {
    cli::cli_abort("WordCraft binary was not found after installation at {.path {cached_bin}}.")
  }

  cached_bin
}

#' Launch native WordCraft desktop word processor attached to R
#'
#' Spawns the pure-Rust `wordcraft` GUI out-of-process via `processx` with its
#' local JSON control channel enabled (`--control <port>`), keeping RStudio,
#' Positron, and R console sessions completely non-blocking and main-thread safe.
#'
#' Note: Unlike copy-on-modify `rword_doc` (`RwordDoc`) values, an
#' `rword_session` is an explicit reference-semantic handle to a live external
#' out-of-process OS process.
#'
#' @param path Optional `.docx` (or `.odt`/`.rtf`/`.md`/`.doc`) file path to open.
#' @param port Loopback TCP port for WordCraft's JSON control channel (default `7981L`).
#' @param control_key Optional control-channel authentication key.
#' @param wordcraft_bin Optional explicit path to the `wordcraft` executable.
#' @param wgpu_backend Optional GPU backend override (`"dx12"`, `"vulkan"`, `"gl"`,
#'   `"metal"`, `"dx11"`, or `"auto"`), passed as `WGPU_BACKEND` in the child
#'   process environment (defaults to `getOption("rword.wgpu_backend", NULL)`).
#' @return An S3 `rword_session` reference handle wrapping the live `processx::process`.
#' @export
rword_open <- function(path = NULL,
                       port = 7981L,
                       control_key = "",
                       wordcraft_bin = NULL,
                       wgpu_backend = getOption("rword.wgpu_backend", NULL)) {
  if (is.null(port) || length(port) != 1L || !rlang::is_scalar_integerish(port)) {
    cli::cli_abort("{.arg port} must be a positive integer TCP port.")
  }
  port <- vctrs::vec_cast(port, integer())[[1L]]
  if (is.na(port) || port <= 0L) {
    cli::cli_abort("{.arg port} must be a positive integer TCP port.")
  }
  valid_backends <- c("dx12", "vulkan", "gl", "metal", "dx11", "auto")
  if (!is.null(wgpu_backend)) {
    if (!rlang::is_string(wgpu_backend)) {
      cli::cli_abort("`wgpu_backend` must be NULL or a single string.")
    }
    wgpu_backend <- tolower(wgpu_backend)
    if (!wgpu_backend %in% valid_backends) {
      cli::cli_abort(
        "Invalid `wgpu_backend` ({.val {wgpu_backend}}). Must be one of: {.val {valid_backends}}."
      )
    }
  }

  .check_scalar_chr(control_key, allow_empty = TRUE, allow_blank = TRUE)

  if (is.null(wordcraft_bin)) {
    wordcraft_bin <- .find_wordcraft_bin()
    if (is.null(wordcraft_bin)) {
      spec <- .wordcraft_platform_spec()
      cli::cli_abort(c(
        "WordCraft GUI binary ({.file {spec$bin_name}}) not found in user cache or {.envvar PATH}.",
        "i" = "Pass {.arg wordcraft_bin} explicitly or install via {.code rword_install_gui(dest_dir = ..., url = ..., sha256 = ...)}."
      ))
    }
  } else {
    .check_scalar_chr(wordcraft_bin, allow_empty = FALSE, allow_blank = FALSE)
  }

  args <- c("--control", as.character(port))
  if (!is.null(path)) {
    .check_scalar_chr(path, allow_empty = FALSE, allow_blank = FALSE)
    args <- c(args, as.character(fs::path_norm(path)))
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
      control_key = .scalar_chr(control_key, na_string = ""),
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
  if (!inherits(session, "rword_session")) {
    cli::cli_abort("{.arg session} must be an {.cls rword_session} created by {.fn rword_open}.")
  }
  .check_scalar_chr(method, allow_empty = FALSE, allow_blank = FALSE)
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

  if (rlang::is_true(as_tibble)) {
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
  if (!inherits(session, "rword_session")) {
    cli::cli_abort("{.arg session} must be an {.cls rword_session} created by {.fn rword_open}.")
  }
  raw <- wordcraft_pull_table_json(session$port, session$control_key)
  parsed <- jsonlite::fromJSON(raw, simplifyVector = FALSE)
  .parse_pulled_table_payload(parsed, as_tibble = as_tibble, na_string = na_string)
}

#' Export a document to PDF via the headless `wordcraft-cli` binary
#'
#' @param input_docx Path to the input `.docx` (or WordCraft-supported) document.
#' @param output_pdf Destination `.pdf` file path (required; no default write path is set).
#' @param profile PDF conformance profile: `"standard"`, `"pdf-a"`, or `"pdf-ua"`.
#' @return Invisibly returns `output_pdf`.
#' @export
rword_export_pdf <- function(input_docx,
                             output_pdf,
                             profile = c("standard", "pdf-a", "pdf-ua")) {
  norm_in <- .check_existing_file(input_docx)
  if (missing(output_pdf)) {
    cli::cli_abort("{.arg output_pdf} must be supplied explicitly.")
  }
  .check_scalar_chr(output_pdf, allow_empty = FALSE, allow_blank = FALSE)
  profile <- rlang::arg_match(profile)

  wordcraft_cli_export_pdf(
    as.character(fs::path_norm(norm_in)),
    as.character(fs::path_norm(output_pdf)),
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
  if (!is.null(path)) {
    .check_scalar_chr(path, allow_empty = FALSE, allow_blank = FALSE)
    params <- list(path = as.character(fs::path_norm(path)))
  } else {
    params <- list()
  }
  rword_cmd(session, "save_document", params)
}

#' Close the running WordCraft sidecar window
#'
#' @param session An `rword_session` created by `rword_open()`.
#' @return Invisibly returns `TRUE`.
#' @export
rword_close <- function(session) {
  if (!inherits(session, "rword_session")) {
    cli::cli_abort("{.arg session} must be an {.cls rword_session} created by {.fn rword_open}.")
  }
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
