#' R Markdown output format with surgical `<w:sdt>` auto-tagging and WordCraft hooks
#'
#' Wraps [rmarkdown::word_document()] with a post-processor that automatically
#' wraps top-level tables in live-linked `<w:sdt>` content controls
#' (`rword:binding:tbl_1`, ...), embeds `customXml/rword-sourcemap.xml` for
#' source traceability, optionally recalculates Word fields via `wordcraft-cli`,
#' exports PDF via [rword_export_pdf()], and opens the rendered document in the
#' live WordCraft GUI via [rword_open()].
#'
#' @param reference_docx Path to a reference `.docx` template or `"default"`.
#' @param auto_tag_sdt Logical; if `TRUE` (default), automatically wrap top-level
#'   `<w:tbl>` elements in `<w:sdt>` controls (`rword:binding:tbl_1`, ...).
#' @param embed_sourcemap Logical; if `TRUE` (default), embed
#'   `customXml/rword-sourcemap.xml` referencing the source input file.
#' @param update_fields Logical; if `TRUE` and `wordcraft-cli` is available on
#'   `PATH`, recalculate document fields after rendering.
#' @param export_pdf Logical; if `TRUE`, export a PDF alongside the `.docx` using
#'   [rword_export_pdf()].
#' @param pdf_profile PDF conformance profile passed to [rword_export_pdf()]:
#'   `"standard"` (default), `"pdf-a"`, or `"pdf-ua"`.
#' @param open_gui Logical; if `TRUE`, open the rendered `.docx` in the native
#'   WordCraft GUI via [rword_open()].
#' @param port Loopback TCP port passed to [rword_open()] when `open_gui = TRUE`
#'   (default `7981L`).
#' @param ... Additional arguments forwarded to [rmarkdown::word_document()].
#' @return An `rmarkdown_output_format` object for `rmarkdown::render()` or R
#'   Markdown YAML front matter.
#' @export
rword_document <- function(reference_docx = "default",
                           auto_tag_sdt = TRUE,
                           embed_sourcemap = TRUE,
                           update_fields = FALSE,
                           export_pdf = FALSE,
                           pdf_profile = c("standard", "pdf-a", "pdf-ua"),
                           open_gui = FALSE,
                           port = 7981L,
                           ...) {
  rlang::check_installed("rmarkdown", reason = "for rword_document().")

  pdf_profile <- rlang::arg_match(pdf_profile)
  port_int <- as.integer(port)[[1L]]
  base_fmt <- rmarkdown::word_document(reference_docx = reference_docx, ...)

  pp <- function(metadata, input_file, output_file, clean, verbose) {
    has_input <- !is.null(input_file) &&
      is.character(input_file) &&
      length(input_file) == 1L &&
      !is.na(input_file) &&
      nzchar(input_file) &&
      file.exists(input_file)

    src_norm <- if (isTRUE(embed_sourcemap) && has_input) {
      normalizePath(input_file, winslash = "/", mustWork = FALSE)
    } else {
      ""
    }

    if (isTRUE(auto_tag_sdt)) {
      rword_auto_tag_docx_file(output_file, output_file, src_norm)
    } else if (isTRUE(embed_sourcemap) && nzchar(src_norm)) {
      sm_json <- as.character(
        jsonlite::toJSON(list(source_path = src_norm), auto_unbox = TRUE)
      )
      rword_embed_sourcemap_docx(output_file, output_file, sm_json)
    }

    if (isTRUE(update_fields) && nzchar(Sys.which("wordcraft-cli"))) {
      wordcraft_cli_recalculate_fields(output_file, output_file)
    }

    if (isTRUE(export_pdf)) {
      rword_export_pdf(
        output_file,
        output_pdf = sub("\\.docx$", ".pdf", output_file, ignore.case = TRUE),
        profile = pdf_profile
      )
    }

    if (isTRUE(open_gui)) {
      rword_open(output_file, port = port_int)
    }

    output_file
  }

  rmarkdown::output_format(
    knitr = NULL,
    pandoc = NULL,
    keep_md = FALSE,
    clean_supporting = TRUE,
    post_processor = pp,
    base_format = base_fmt
  )
}

#' Install the bundled Quarto `rword` extension into a project directory
#'
#' Copies the bundled Quarto `_extensions/rword` files (`_extension.yml` and
#' `rword-sdt.lua`) into `file.path(dir, "_extensions", "rword")`.
#'
#' @param dir Target project directory where `_extensions/rword/` will be
#'   created (required; for example `tempdir()` or a project directory).
#' @param overwrite Logical; if `TRUE`, overwrite existing files in the target
#'   extension directory (default `FALSE`).
#' @return Invisibly returns the path to the installed `_extensions/rword`
#'   directory.
#' @export
rword_use_quarto_extension <- function(dir, overwrite = FALSE) {
  if (missing(dir) || !is.character(dir) || length(dir) != 1L || is.na(dir) || !nzchar(dir)) {
    cli::cli_abort("{.arg dir} must be a non-empty character path (for example, {.code tempdir()}).")
  }

  ext_src <- system.file("quarto", "_extensions", "rword", package = "rword")
  if (!nzchar(ext_src) || !dir.exists(ext_src)) {
    candidates <- c(
      file.path("inst", "quarto", "_extensions", "rword"),
      file.path("r-pkg", "inst", "quarto", "_extensions", "rword")
    )
    existing <- candidates[dir.exists(candidates)]
    if (length(existing) > 0L) {
      ext_src <- existing[[1L]]
    }
  }

  if (!nzchar(ext_src) || !dir.exists(ext_src)) {
    cli::cli_abort("Could not locate bundled {.pkg rword} Quarto extension files.")
  }

  target_dir <- file.path(dir, "_extensions", "rword")
  if (!dir.exists(target_dir)) {
    dir.create(target_dir, recursive = TRUE, showWarnings = FALSE)
  }

  rel_files <- list.files(ext_src, full.names = FALSE, recursive = TRUE, include.dirs = FALSE)
  if (length(rel_files) == 0L) {
    cli::cli_abort("Bundled {.pkg rword} Quarto extension directory is empty: {.path {ext_src}}.")
  }

  for (rel in rel_files) {
    src_file <- file.path(ext_src, rel)
    dst_file <- file.path(target_dir, rel)
    dst_parent <- dirname(dst_file)
    if (!dir.exists(dst_parent)) {
      dir.create(dst_parent, recursive = TRUE, showWarnings = FALSE)
    }
    if (!file.exists(dst_file) || isTRUE(overwrite)) {
      ok <- file.copy(src_file, dst_file, overwrite = TRUE)
      if (!isTRUE(ok)) {
        cli::cli_abort("Failed to copy Quarto extension file to {.path {dst_file}}.")
      }
    }
  }

  invisible(target_dir)
}
