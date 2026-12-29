.gui_or <- function(x, y) {
  if (is.null(x) || length(x) == 0L) y else x
}

.validate_gui_docx_input <- function(x, arg = "x", call = rlang::caller_env()) {
  if (inherits(x, "rword_doc") || inherits(x, "RwordDoc")) {
    .check_rword_doc(x, call = call)
    return(list(kind = "doc", doc = x))
  }
  if (!is.character(x) || length(x) != 1L || is.na(x) || !nzchar(x) || !fs::file_exists(x)) {
    cli::cli_abort(
      "{.arg {arg}} must be an {.cls rword_doc} object or an existing {.file .docx} file path.",
      call = call
    )
  }
  list(
    kind = "path",
    path = normalizePath(x, winslash = "/", mustWork = TRUE)
  )
}

.detect_wordcraft_binary <- function() {
  spec <- tryCatch(.wordcraft_platform_spec(), error = function(e) NULL)
  if (!is.null(spec)) {
    cached <- file.path(tools::R_user_dir("rword", "cache"), spec$bin_name)
    if (file.exists(cached)) {
      return(cached)
    }
    on_spec_path <- unname(Sys.which(spec$bin_name))
    if (nzchar(on_spec_path)) {
      return(on_spec_path)
    }
  }
  on_path <- unname(Sys.which("wordcraft"))
  if (nzchar(on_path)) {
    return(on_path)
  }
  ""
}

.create_starter_docx <- function(target_path) {
  rword_new() |>
    rword_add_heading("rword Studio Document", level = 1L) |>
    rword_add_paragraph(
      "Edit <w:sdt> bindings, append sections, inspect Track Changes, and seal GxP provenance without WordCraft."
    ) |>
    rword_add_bound_stat(
      "sample_stat",
      "n = 128 (p = 0.004)",
      alias = "Sample Statistic"
    ) |>
    rword_save(target_path)
  normalizePath(target_path, winslash = "/", mustWork = TRUE)
}

.normalize_gui_snapshot <- function(docx_path) {
  raw <- rword_gui_snapshot_json(docx_path)
  snap <- jsonlite::fromJSON(raw, simplifyVector = FALSE)

  stats_obj <- .gui_or(snap$stats, list())
  as_int <- function(val, default = 0L) {
    if (is.null(val) || length(val) == 0L) {
      return(as.integer(default))
    }
    if (is.list(val)) {
      return(as.integer(length(val)))
    }
    out <- suppressWarnings(as.integer(val[[1L]]))
    if (is.na(out)) as.integer(default) else out
  }

  media_val <- .gui_or(stats_obj$media, snap$media)
  paragraphs <- as_int(.gui_or(stats_obj$paragraphs, snap$paragraphs), 0L)
  editable_paragraphs <- if (is.list(snap$paragraphs)) snap$paragraphs else list()
  tables <- as_int(.gui_or(stats_obj$tables, snap$tables), 0L)
  bindings_list <- .gui_or(snap$bindings, list())
  bindings_count <- as_int(.gui_or(stats_obj$bindings, snap$bindings_count), length(bindings_list))
  media_count <- as_int(media_val, 0L)

  seal_obj <- snap$seal
  if (is.null(seal_obj)) {
    seal_obj <- tryCatch(rword_verify_seal(docx_path), error = function(e) list(intact = FALSE))
  }
  seal_intact <- isTRUE(seal_obj$intact)
  seal_present <- seal_intact || !is.null(seal_obj$seal) || isTRUE(seal_obj$present) || isTRUE(seal_obj$sealed)

  preflight_obj <- snap$preflight
  if (is.null(preflight_obj)) {
    preflight_obj <- tryCatch(rword_preflight(docx_path), error = function(e) list(ok = TRUE, issues = list()))
  }

  list(
    document_html = as.character(.gui_or(snap$document_html, ""))[[1L]],
    paragraphs = paragraphs,
    editable_paragraphs = editable_paragraphs,
    tables = tables,
    bindings_count = bindings_count,
    media = media_count,
    bindings = bindings_list,
    seal_present = seal_present,
    seal_intact = seal_intact,
    seal = seal_obj,
    preflight = preflight_obj
  )
}

.gui_notify_message <- function(msg, type = "message") {
  tryCatch(shiny::showNotification(msg, type = type), error = function(e) NULL)
}

.gui_notify_error <- function(err, notice_rv = NULL) {
  msg <- paste("Error:", conditionMessage(err))
  if (is.function(notice_rv)) {
    notice_rv(msg)
  }
  .gui_notify_message(msg, type = "error")
}

.stage_uploaded_image <- function(upload, call = rlang::caller_env()) {
  if (is.null(upload) || !(is.data.frame(upload) || is.list(upload)) || is.null(upload$datapath) || length(upload$datapath) < 1L) {
    cli::cli_abort("Choose an image file (.png, .jpg, .jpeg, .svg) before continuing.", call = call)
  }
  src <- as.character(upload$datapath[[1L]])
  if (is.na(src) || !nzchar(src) || !fs::file_exists(src)) {
    cli::cli_abort("Uploaded image file path is missing or does not exist.", call = call)
  }
  raw_name <- if (!is.null(upload$name) && length(upload$name) >= 1L) as.character(upload$name[[1L]]) else src
  ext <- tolower(tools::file_ext(raw_name))
  if (!ext %in% c("png", "jpg", "jpeg", "svg")) {
    cli::cli_abort("Unsupported image extension {.val {paste0('.', ext)}}. Use .png, .jpg, .jpeg, or .svg.", call = call)
  }
  staged <- as.character(fs::file_temp(pattern = "rword_upload_", ext = ext))
  fs::file_copy(src, staged, overwrite = TRUE)
  normalizePath(staged, winslash = "/", mustWork = TRUE)
}

.find_run_env_ggplot <- function(run_env, binding_id = "") {
  candidates <- character(0L)
  if (nzchar(binding_id)) {
    candidates <- c(candidates, binding_id, sub("^fig_", "p_", binding_id))
  }
  candidates <- unique(c(candidates, "p_km", ls(envir = run_env, all.names = FALSE)))
  for (nm in candidates) {
    if (nzchar(nm) && exists(nm, envir = run_env, inherits = FALSE)) {
      val <- get(nm, envir = run_env, inherits = FALSE)
      if (inherits(val, "ggplot") || inherits(val, "gg")) {
        return(val)
      }
    }
  }
  NULL
}

.list_env_ggplot_names <- function(envir = globalenv()) {
  if (!is.environment(envir)) {
    return(character(0L))
  }
  syms <- sort(ls(envir = envir, all.names = FALSE))
  if (length(syms) == 0L) {
    return(character(0L))
  }
  keep <- vapply(syms, function(nm) {
    tryCatch({
      if (bindingIsActive(nm, envir)) {
        return(FALSE)
      }
      val <- get(nm, envir = envir, inherits = FALSE)
      inherits(val, "ggplot") || inherits(val, "gg")
    }, error = function(e) FALSE)
  }, logical(1L))
  syms[keep]
}

.resolve_env_ggplot <- function(name, envir = globalenv(), call = rlang::caller_env()) {
  nm <- .check_scalar_chr(
    name,
    arg = "name",
    allow_empty = FALSE,
    allow_blank = FALSE,
    call = call
  )
  if (!is.environment(envir)) {
    cli::cli_abort("{.arg envir} must be an environment.", call = call)
  }
  if (!exists(nm, envir = envir, inherits = FALSE)) {
    cli::cli_abort(
      "Plot object {.val {nm}} was not found in the target environment.",
      call = call
    )
  }
  if (isTRUE(tryCatch(bindingIsActive(nm, envir), error = function(e) FALSE))) {
    cli::cli_abort(
      "Object {.val {nm}} is an active binding and cannot be resolved as a {.cls ggplot} object.",
      call = call
    )
  }
  val <- tryCatch(
    get(nm, envir = envir, inherits = FALSE),
    error = function(e) {
      cli::cli_abort(
        "Failed to retrieve object {.val {nm}} from the target environment.",
        parent = e,
        call = call
      )
    }
  )
  if (!inherits(val, "ggplot") && !inherits(val, "gg")) {
    cli::cli_abort(
      "Object {.val {nm}} must be a {.cls ggplot} object, not {.obj_type_friendly {val}}.",
      call = call
    )
  }
  val
}

.swap_plot_from_env <- function(
  docx_path,
  binding_id,
  plot_name,
  width_in = 6,
  height_in = 3.8,
  dpi = 300,
  format = "png",
  envir = globalenv(),
  call = rlang::caller_env()
) {
  bid <- .check_scalar_chr(
    binding_id,
    arg = "binding_id",
    allow_empty = FALSE,
    allow_blank = FALSE,
    call = call
  )
  plt <- .resolve_env_ggplot(plot_name, envir = envir, call = call)
  norm_pos <- function(val, default) {
    if (is.null(val) || length(val) == 0L) {
      return(default)
    }
    num <- suppressWarnings(as.numeric(val)[[1L]])
    if (is.na(num) || !is.finite(num) || num <= 0) default else num
  }
  w <- norm_pos(width_in, 6)
  h <- norm_pos(height_in, 3.8)
  d <- norm_pos(dpi, 300)
  matched <- rword_refresh_plot(
    docx_path,
    bid,
    plt,
    width_in = w,
    height_in = h,
    dpi = d,
    format = format
  )
  as.integer(matched)
}

.open_preview_html <- function(output_html) {
  has_rstudio_viewer <- rlang::is_installed("rstudioapi") &&
    rlang::is_true(tryCatch(rstudioapi::hasFun("viewer"), error = function(e) FALSE))
  if (has_rstudio_viewer) {
    rstudioapi::viewer(output_html)
  } else {
    utils::browseURL(output_html)
  }
  invisible(output_html)
}

.resolve_gui_viewer <- function(viewer) {
  switch(
    viewer,
    pane = shiny::paneViewer(),
    dialog = shiny::dialogViewer("rword Studio"),
    browser = TRUE
  )
}

.gui_status_pill <- function(label, value, tone = "neutral") {
  colors <- switch(
    tone,
    ok = "background:#e8f5e9;color:#1b5e20;border:1px solid #a5d6a7;",
    warn = "background:#fff8e1;color:#8d6e00;border:1px solid #ffe082;",
    danger = "background:#ffebee;color:#b71c1c;border:1px solid #ef9a9a;",
    "background:#f1f5f9;color:#334155;border:1px solid #cbd5e1;"
  )
  htmltools::tags$span(
    style = paste0(
      "display:inline-flex;align-items:center;gap:4px;padding:4px 10px;",
      "border-radius:999px;font-size:12px;font-weight:600;",
      colors
    ),
    htmltools::tags$span(style = "opacity:0.75;", paste0(label, ":")),
    htmltools::tags$span(as.character(value))
  )
}

.gui_df_to_html_table <- function(df, empty_message) {
  if (!is.data.frame(df) || nrow(df) == 0L) {
    return(htmltools::tags$p(style = "color:#64748b;font-size:13px;margin:8px 0;", empty_message))
  }
  cols <- colnames(df)
  header_cells <- lapply(cols, function(col_name) {
    htmltools::tags$th(
      style = "text-align:left;padding:6px 8px;border-bottom:2px solid #cbd5e1;font-size:12px;color:#334155;",
      col_name
    )
  })
  body_rows <- lapply(seq_len(nrow(df)), function(i) {
    cells <- lapply(cols, function(col_name) {
      val <- df[[col_name]][[i]]
      txt <- if (is.null(val) || length(val) == 0L || is.na(val)) "" else as.character(val)[[1L]]
      htmltools::tags$td(
        style = "padding:6px 8px;border-bottom:1px solid #e2e8f0;font-size:12px;vertical-align:top;",
        txt
      )
    })
    htmltools::tags$tr(cells)
  })
  htmltools::tags$div(
    style = "overflow-x:auto;",
    htmltools::tags$table(
      style = "width:100%;border-collapse:collapse;background:#ffffff;",
      htmltools::tags$thead(htmltools::tags$tr(header_cells)),
      htmltools::tags$tbody(body_rows)
    )
  )
}

#' Render a self-contained HTML5 visual preview of a `.docx` document
#'
#' Renders an `rword_doc` object or `.docx` file directly to standalone UTF-8
#' HTML5 using the embedded Rust OOXML engine (`rword_render_html()`), requiring
#' neither WordCraft, Shiny, nor an internet connection.
#'
#' @param x An `rword_doc` object or path to an existing `.docx` file.
#' @param output_html Optional destination `.html` file path. Defaults to a
#'   temporary `.html` file created via `tempfile()`.
#' @param open Logical; if `TRUE` (default in interactive sessions), opens the
#'   rendered HTML preview in the RStudio/Positron Viewer pane when available or
#'   the system web browser.
#' @param inspector Logical; if `TRUE` (default), includes interactive `<w:sdt>`
#'   binding and provenance inspector badges in the rendered HTML.
#' @return Invisibly returns the output `.html` file path.
#' @export
#' @examplesIf interactive()
#' doc <- rword_new() |>
#'   rword_add_heading("Clinical Summary", level = 1L) |>
#'   rword_add_bound_stat("primary_hr", "HR = 0.72 (p = 0.002)")
#' rword_preview(doc)
rword_preview <- function(x, output_html = NULL, open = interactive(), inspector = TRUE) {
  resolved <- .validate_gui_docx_input(x, arg = "x")
  docx_path <- if (identical(resolved$kind, "doc")) {
    tmp_docx <- as.character(fs::file_temp(pattern = "rword_preview_", ext = "docx"))
    withr::defer(if (fs::file_exists(tmp_docx)) fs::file_delete(tmp_docx))
    rword_save(resolved$doc, tmp_docx)
    normalizePath(tmp_docx, winslash = "/", mustWork = TRUE)
  } else {
    resolved$path
  }

  if (is.null(output_html)) {
    output_html <- as.character(fs::file_temp(pattern = "rword_preview_", ext = "html"))
  } else {
    .check_scalar_chr(output_html, allow_empty = FALSE, allow_blank = FALSE)
    fs::dir_create(fs::path_dir(output_html))
  }

  html <- rword_render_html(docx_path, rlang::is_true(inspector))
  if (!is.character(html) || length(html) != 1L || is.na(html)) {
    cli::cli_abort("{.fn rword_render_html} did not return a valid HTML string.")
  }
  writeBin(charToRaw(enc2utf8(html)), output_html)

  if (rlang::is_true(open)) {
    .open_preview_html(output_html)
  }
  invisible(output_html)
}

.build_gui_ui <- function(initial_docx, initial_script) {
  has_script <- !is.null(initial_script) && nzchar(initial_script)
  shiny::fluidPage(
    title = "rword Studio",
    htmltools::tags$head(
      htmltools::tags$meta(charset = "utf-8"),
      htmltools::tags$meta(name = "viewport", content = "width=device-width, initial-scale=1"),
      htmltools::tags$style(htmltools::HTML(paste0(
        "body{margin:0;background:#f8fafc;color:#0f172a;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;}",
        ".container-fluid{padding:0;}",
        ".rword-studio-header{display:flex;flex-wrap:wrap;justify-content:space-between;align-items:center;gap:12px;",
        "padding:12px 18px;background:#0f172a;color:#f8fafc;border-bottom:1px solid #1e293b;}",
        ".rword-studio-layout{display:grid;grid-template-columns:minmax(0,1.45fr) minmax(320px,1fr);gap:16px;padding:16px;align-items:start;}",
        "@media (max-width:960px){.rword-studio-layout{grid-template-columns:1fr;}}",
        ".rword-panel{background:#ffffff;border:1px solid #e2e8f0;border-radius:10px;box-shadow:0 1px 3px rgba(15,23,42,0.06);padding:14px;}",
        ".rword-pills{display:flex;flex-wrap:wrap;gap:8px;margin-bottom:12px;}",
        ".rword-canvas{border:1px solid #e2e8f0;border-radius:8px;background:#f1f5f9;padding:14px;max-height:78vh;overflow:auto;}",
        ".rword-canvas .rword-page{background:#ffffff;border:1px solid #e2e8f0;border-radius:6px;box-shadow:0 2px 10px rgba(15,23,42,0.06);padding:24px 28px;color:#0f172a;line-height:1.55;}",
        ".rword-canvas .rword-page h1,.rword-canvas .rword-page h2,.rword-canvas .rword-page h3,.rword-canvas .rword-page h4,.rword-canvas .rword-page h5,.rword-canvas .rword-page h6{margin:1.05em 0 0.45em;line-height:1.25;color:#0f172a;font-weight:700;}",
        ".rword-canvas .rword-page h1{font-size:1.65rem;border-bottom:1px solid #e2e8f0;padding-bottom:6px;margin-top:0;}",
        ".rword-canvas .rword-page h2{font-size:1.32rem;}",
        ".rword-canvas .rword-page h3{font-size:1.12rem;}",
        ".rword-canvas .rword-page p{margin:0 0 0.7em;}",
        ".rword-canvas .rword-page-break{border:0;border-top:2px dashed #cbd5e1;margin:20px 0;}",
        ".rword-canvas .rword-table-wrap{overflow-x:auto;margin:12px 0;}",
        ".rword-canvas .rword-table{width:100%;border-collapse:collapse;font-size:0.92rem;background:#ffffff;}",
        ".rword-canvas .rword-table th,.rword-canvas .rword-table td{border:1px solid #cbd5e1;padding:6px 10px;text-align:left;vertical-align:top;}",
        ".rword-canvas .rword-table thead th{background:#f8fafc;font-weight:600;color:#1e293b;}",
        ".rword-canvas .rword-table th p,.rword-canvas .rword-table td p{margin:0;}",
        ".rword-canvas .rword-image{max-width:100%;height:auto;display:block;margin:8px auto;border-radius:3px;}",
        ".rword-canvas .rword-missing-media{display:inline-block;padding:2px 8px;border:1px dashed #dc2626;color:#b91c1c;font-size:0.85rem;border-radius:4px;}",
        ".rword-canvas .rword-sdt{border:1px solid #bfdbfe;background:#f8fbff;border-left:4px solid #2563eb;border-radius:4px;padding:8px 12px;margin:10px 0;}",
        ".rword-canvas .rword-sdt-table{border-color:#bbf7d0;background:#f7fef9;border-left-color:#16a34a;}",
        ".rword-canvas .rword-sdt-plot{border-color:#ddd6fe;background:#faf8ff;border-left-color:#7c3aed;}",
        ".rword-canvas .rword-sdt-badge{display:flex;flex-wrap:wrap;align-items:center;gap:6px;margin-bottom:6px;font-size:0.78rem;}",
        ".rword-canvas .rword-sdt-kind{background:#dbeafe;color:#1e40af;padding:1px 7px;border-radius:999px;font-weight:600;}",
        ".rword-canvas .rword-sdt-table .rword-sdt-kind{background:#dcfce7;color:#166534;}",
        ".rword-canvas .rword-sdt-plot .rword-sdt-kind{background:#ede9fe;color:#5b21b6;}",
        ".rword-canvas .rword-sdt-id{background:rgba(15,23,42,0.06);padding:1px 6px;border-radius:4px;font-size:0.78rem;font-family:ui-monospace,SFMono-Regular,Menlo,monospace;}",
        ".rword-canvas .rword-sdt-alias{color:#64748b;}",
        ".rword-canvas ins,.rword-canvas .rword-ins{background:#dcfce7;color:#166534;text-decoration:underline;padding:0 2px;border-radius:2px;}",
        ".rword-canvas del,.rword-canvas .rword-del{background:#fee2e2;color:#b91c1c;text-decoration:line-through;padding:0 2px;border-radius:2px;}",
        ".rword-card{border:1px solid #e2e8f0;border-radius:8px;padding:10px 12px;margin-bottom:10px;background:#f8fafc;}",
        ".rword-readonly-box{background:#ffffff;border:1px dashed #cbd5e1;border-radius:6px;padding:7px 10px;font-size:12px;color:#334155;word-break:break-word;}",
        ".rword-readonly-note{margin:6px 0 0;font-size:11px;color:#64748b;}",
        ".rword-badge{display:inline-block;padding:2px 8px;border-radius:999px;font-size:11px;font-weight:600;background:#e2e8f0;color:#1e293b;}",
        ".rword-badge-locked{background:#fef3c7;color:#92400e;border:1px solid #fcd34d;}"
      )))
    ),
    htmltools::tags$div(
      class = "rword-studio-header",
      htmltools::tags$div(
        htmltools::tags$strong(style = "font-size:16px;", "rword Studio"),
        htmltools::tags$span(
          style = "margin-left:10px;font-size:12px;color:#94a3b8;",
          basename(initial_docx)
        )
      ),
      htmltools::tags$div(
        style = "display:flex;align-items:center;gap:12px;font-size:12px;color:#cbd5e1;",
        htmltools::tags$span(
          if (has_script) paste("Linked script:", basename(initial_script)) else "Standalone OOXML Mode"
        ),
        shiny::downloadButton("download_docx", "Download .docx", class = "btn-sm btn-default")
      )
    ),
    htmltools::tags$div(
      class = "rword-studio-layout",
      htmltools::tags$div(
        class = "rword-panel",
        shiny::uiOutput("summary_pills"),
        htmltools::tags$div(
          class = "rword-canvas",
          shiny::uiOutput("document_canvas")
        )
      ),
      htmltools::tags$div(
        class = "rword-panel",
        shiny::tabsetPanel(
          id = "studio_tabs",
          shiny::tabPanel(
            title = "Bindings (<w:sdt>)",
            htmltools::tags$div(
              style = "padding-top:12px;",
              shiny::uiOutput("bindings_editor"),
              shiny::actionButton("refresh_bindings", "Refresh Bindings", class = "btn-primary"),
              shiny::uiOutput("plot_manager")
            )
          ),
          shiny::tabPanel(
            title = "Author",
            htmltools::tags$div(
              style = "padding-top:12px;",
              htmltools::tags$div(
                class = "rword-card",
                htmltools::tags$strong("Append Heading"),
                shiny::textInput("heading_text", "Heading text", placeholder = "Section title", width = "100%"),
                shiny::numericInput("heading_level", "Level (1-9)", value = 2L, min = 1L, max = 9L, step = 1L, width = "100%"),
                shiny::actionButton("add_heading_btn", "Append Heading")
              ),
              htmltools::tags$div(
                class = "rword-card",
                htmltools::tags$strong("Append Paragraph"),
                shiny::textAreaInput("para_text", "Paragraph text", rows = 3L, placeholder = "Narrative prose...", width = "100%"),
                htmltools::tags$div(
                  style = "display:flex;gap:14px;",
                  shiny::checkboxInput("para_bold", "Bold", value = FALSE),
                  shiny::checkboxInput("para_italic", "Italic", value = FALSE)
                ),
                shiny::actionButton("add_para_btn", "Append Paragraph")
              ),
              htmltools::tags$div(
                class = "rword-card",
                htmltools::tags$strong("Append Bound Stat (<w:sdt>)"),
                shiny::textInput("stat_binding_id", "Binding ID", placeholder = "e.g. primary_hr", width = "100%"),
                shiny::textInput("stat_alias", "Alias (optional)", placeholder = "Primary HR", width = "100%"),
                shiny::textInput("stat_text", "Initial text", placeholder = "HR = 0.72 (p = 0.002)", width = "100%"),
                shiny::actionButton("add_stat_btn", "Append Bound Stat")
              ),
              htmltools::tags$div(
                class = "rword-card",
                htmltools::tags$strong("Upload & Append Chart (<w:sdt>)"),
                shiny::textInput("new_plot_binding_id", "Chart binding ID", placeholder = "e.g. fig_km_extra", width = "100%"),
                shiny::textInput("new_plot_alias", "Alias (optional)", placeholder = "KM Survival Plot", width = "100%"),
                shiny::fileInput("new_plot_upload", "Upload chart image (.png, .jpg, .svg)", accept = c(".png", ".jpg", ".jpeg", ".svg"), width = "100%"),
                htmltools::tags$div(
                  style = "display:grid;grid-template-columns:1fr 1fr;gap:8px;",
                  shiny::numericInput("new_plot_width", "Width (in)", value = 6, min = 0.5, max = 12, step = 0.25, width = "100%"),
                  shiny::numericInput("new_plot_height", "Height (in)", value = 3.8, min = 0.5, max = 12, step = 0.25, width = "100%")
                ),
                shiny::actionButton("add_plot_btn", "Append Chart")
              ),
              htmltools::tags$div(
                class = "rword-card",
                htmltools::tags$strong("Edit / Delete Paragraphs"),
                shiny::uiOutput("paragraph_editor")
              )
            )
          ),
          shiny::tabPanel(
            title = "Redlines & Audit",
            htmltools::tags$div(
              style = "padding-top:12px;",
              htmltools::tags$div(
                class = "rword-card",
                shiny::checkboxInput(
                  "sanitize_redact_pii",
                  "Redact body-text PII (SG NRIC/FIN, email, phone, SSN)",
                  value = TRUE
                ),
                shiny::textInput(
                  "sanitize_pii_pattern",
                  "Optional custom PII regex",
                  placeholder = "e.g. PAT-[0-9]{6}",
                  width = "100%"
                )
              ),
              htmltools::tags$div(
                style = "display:flex;flex-wrap:wrap;gap:8px;margin-bottom:12px;",
                shiny::actionButton("seal_btn", "Seal (GxP SHA-256)", class = "btn-success"),
                shiny::actionButton("verify_seal_btn", "Verify Seal"),
                shiny::actionButton("sanitize_btn", "Sanitize PII", class = "btn-warning")
              ),
              shiny::uiOutput("audit_status_msg"),
              htmltools::tags$h4(style = "font-size:14px;margin-top:12px;", "Track Changes & Comments"),
              shiny::uiOutput("redlines_table"),
              htmltools::tags$h4(style = "font-size:14px;margin-top:12px;", "Preflight Audit"),
              shiny::uiOutput("preflight_table")
            )
          ),
          shiny::tabPanel(
            title = "Code Sync (AST)",
            htmltools::tags$div(
              style = "padding-top:12px;",
              shiny::uiOutput("codesync_panel")
            )
          ),
          shiny::tabPanel(
            title = "WordCraft Sidecar",
            htmltools::tags$div(
              style = "padding-top:12px;",
              shiny::uiOutput("sidecar_panel")
            )
          ),
          shiny::tabPanel(
            title = "Corpus Explorer",
            htmltools::tags$div(
              style = "padding-top:12px;",
              shiny::uiOutput("corpus_explorer_panel")
            )
          )
        )
      )
    )
  )
}

.build_gui_server <- function(docx_path, script_path, plot_env = globalenv()) {
  function(input, output, session) {
    doc_rev <- shiny::reactiveVal(0L)
    script_rev <- shiny::reactiveVal(0L)
    plot_env_rev <- shiny::reactiveVal(0L)
    audit_notice <- shiny::reactiveVal(NULL)
    sync_notice <- shiny::reactiveVal(NULL)
    sidecar_notice <- shiny::reactiveVal(NULL)

    snapshot <- shiny::reactive({
      doc_rev()
      .normalize_gui_snapshot(docx_path)
    })

    output$download_docx <- shiny::downloadHandler(
      filename = function() basename(docx_path),
      content = function(file) {
        file.copy(docx_path, file, overwrite = TRUE)
      },
      contentType = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
    )

    output$summary_pills <- shiny::renderUI({
      snap <- snapshot()
      pf_ok <- isTRUE(snap$preflight$ok)
      pf_issues <- snap$preflight$issues
      n_issues <- if (is.data.frame(pf_issues)) nrow(pf_issues) else length(.gui_or(pf_issues, list()))
      seal_label <- if (isTRUE(snap$seal_intact)) {
        "SHA-256 Verified"
      } else if (isTRUE(snap$seal_present)) {
        "Tampered"
      } else {
        "Unsealed"
      }
      seal_tone <- if (isTRUE(snap$seal_intact)) "ok" else if (isTRUE(snap$seal_present)) "danger" else "warn"

      htmltools::tags$div(
        class = "rword-pills",
        .gui_status_pill("Paragraphs", snap$paragraphs),
        .gui_status_pill("Tables", snap$tables),
        .gui_status_pill("Bindings", snap$bindings_count),
        .gui_status_pill("Media", snap$media),
        .gui_status_pill("GxP Seal", seal_label, tone = seal_tone),
        .gui_status_pill(
          "Preflight",
          if (pf_ok) "PASS" else sprintf("WARN (%d)", n_issues),
          tone = if (pf_ok) "ok" else "warn"
        )
      )
    })

    output$document_canvas <- shiny::renderUI({
      snap <- snapshot()
      htmltools::HTML(snap$document_html)
    })

    output$bindings_editor <- shiny::renderUI({
      snap <- snapshot()
      bindings <- snap$bindings
      if (length(bindings) == 0L) {
        return(htmltools::tags$p(
          style = "color:#64748b;font-size:13px;",
          "No <w:sdt> Content Controls found in this document. Add one from the Author tab."
        ))
      }
      cards <- lapply(seq_along(bindings), function(i) {
        b <- bindings[[i]]
        bid <- as.character(.gui_or(b$binding_id, paste0("binding_", i)))[[1L]]
        alias <- as.character(.gui_or(b$alias, bid))[[1L]]
        kind <- as.character(.gui_or(b$kind, "inline_stat"))[[1L]]
        kind_lower <- tolower(kind)
        cur_val <- as.character(.gui_or(b$text, .gui_or(b$preview_text, .gui_or(b$value, ""))))[[1L]]
        body_control <- if (identical(kind_lower, "table")) {
          preview <- if (nzchar(trimws(cur_val))) cur_val else "[Table Content Control]"
          htmltools::tagList(
            htmltools::tags$div(class = "rword-readonly-box", preview),
            htmltools::tags$p(
              class = "rword-readonly-note",
              "Read-only in GUI \u2014 update programmatically via ",
              htmltools::tags$code("rword_refresh_table()"),
              "."
            )
          )
        } else if (identical(kind_lower, "plot")) {
          preview <- if (nzchar(trimws(cur_val))) cur_val else "[DrawingML Plot]"
          htmltools::tagList(
            htmltools::tags$div(class = "rword-readonly-box", preview),
            htmltools::tags$p(
              class = "rword-readonly-note",
              "Read-only in GUI \u2014 update programmatically via ",
              htmltools::tags$code("rword_refresh_plot()"),
              "."
            )
          )
        } else {
          input_id <- paste0("rword_bind_", i)
          shiny::textInput(input_id, label = NULL, value = cur_val, width = "100%")
        }
        htmltools::tags$div(
          class = "rword-card",
          htmltools::tags$div(
            style = "display:flex;justify-content:space-between;align-items:center;margin-bottom:6px;",
            htmltools::tags$strong(alias),
            htmltools::tags$span(class = "rword-badge", paste0(bid, " | ", kind))
          ),
          body_control
        )
      })
      htmltools::tagList(cards)
    })

    output$plot_manager <- shiny::renderUI({
      snap <- snapshot()
      plot_env_rev()
      bindings <- snap$bindings
      if (length(bindings) == 0L) {
        return(NULL)
      }
      is_plot <- vapply(bindings, function(b) identical(tolower(.scalar_chr(b$kind, na_string = "")), "plot"), logical(1L))
      plot_bindings <- bindings[is_plot]
      if (length(plot_bindings) == 0L) {
        return(NULL)
      }
      choice_vals <- vapply(plot_bindings, function(b) .scalar_chr(b$binding_id, na_string = ""), character(1L))
      choice_names <- vapply(plot_bindings, function(b) {
        bid <- .scalar_chr(b$binding_id, na_string = "")
        al <- .scalar_chr(b$alias, na_string = bid)
        if (nzchar(al) && !identical(al, bid)) sprintf("%s (%s)", al, bid) else bid
      }, character(1L))
      choices <- stats::setNames(choice_vals, choice_names)
      cur_sel <- shiny::isolate(.scalar_chr(input$plot_mgr_binding_id, na_string = ""))
      selected <- if (nzchar(cur_sel) && (cur_sel %in% choice_vals)) cur_sel else choice_vals[[1L]]

      gg_names <- .list_env_ggplot_names(plot_env)
      cur_env_sel <- shiny::isolate(.scalar_chr(input$plot_mgr_env_obj, na_string = ""))
      env_selected <- if (nzchar(cur_env_sel) && (cur_env_sel %in% gg_names)) {
        cur_env_sel
      } else if (length(gg_names) > 0L) {
        gg_names[[1L]]
      } else {
        ""
      }
      env_choices <- if (length(gg_names) > 0L) {
        stats::setNames(gg_names, gg_names)
      } else {
        c("(No ggplot objects in GlobalEnv)" = "")
      }

      htmltools::tags$div(
        class = "rword-card",
        style = "margin-top:12px;",
        htmltools::tags$strong("Chart Image Manager (Upload / Replace / Remove)"),
        shiny::selectInput("plot_mgr_binding_id", "Target chart binding", choices = choices, selected = selected, width = "100%"),
        htmltools::tags$div(
          style = "display:grid;grid-template-columns:1fr 1fr;gap:8px;",
          shiny::numericInput("plot_mgr_width", "Width (in)", value = 6, min = 0.5, max = 12, step = 0.25, width = "100%"),
          shiny::numericInput("plot_mgr_height", "Height (in)", value = 3.8, min = 0.5, max = 12, step = 0.25, width = "100%")
        ),
        htmltools::tags$div(
          style = "border-top:1px solid #e2e8f0;margin:8px 0;padding-top:8px;",
          shiny::selectInput(
            "plot_mgr_env_obj",
            "Global Environment ggplot",
            choices = env_choices,
            selected = env_selected,
            width = "100%"
          ),
          htmltools::tags$div(
            style = "display:flex;gap:8px;flex-wrap:wrap;margin-bottom:8px;",
            shiny::actionButton("refresh_env_plots_btn", "Scan GlobalEnv"),
            shiny::actionButton("swap_env_plot_btn", "Swap from GlobalEnv", class = "btn-primary")
          )
        ),
        htmltools::tags$div(
          style = "border-top:1px solid #e2e8f0;margin:8px 0 0 0;padding-top:8px;",
          shiny::fileInput("plot_mgr_upload", "Upload replacement image (.png, .jpg, .svg)", accept = c(".png", ".jpg", ".jpeg", ".svg"), width = "100%"),
          htmltools::tags$div(
            style = "display:flex;gap:8px;flex-wrap:wrap;",
            shiny::actionButton("replace_plot_btn", "Replace Chart Image", class = "btn-primary"),
            shiny::actionButton("remove_plot_btn", "Remove Chart", class = "btn-danger")
          )
        )
      )
    })

    shiny::observeEvent(input$refresh_env_plots_btn, {
      tryCatch({
        plot_env_rev(plot_env_rev() + 1L)
      }, error = function(e) .gui_notify_error(e))
    })

    shiny::observeEvent(input$swap_env_plot_btn, {
      tryCatch({
        bid <- trimws(.scalar_chr(input$plot_mgr_binding_id, na_string = ""))
        if (!nzchar(bid)) {
          .gui_notify_message("Select a target chart binding.", type = "warning")
          return()
        }
        obj_nm <- trimws(.scalar_chr(input$plot_mgr_env_obj, na_string = ""))
        if (!nzchar(obj_nm)) {
          .gui_notify_message("Select a ggplot object from GlobalEnv.", type = "warning")
          return()
        }
        matched <- .swap_plot_from_env(
          docx_path,
          bid,
          obj_nm,
          width_in = input$plot_mgr_width,
          height_in = input$plot_mgr_height,
          envir = plot_env
        )
        doc_rev(doc_rev() + 1L)
        .gui_notify_message(
          sprintf("Swapped chart '%s' from GlobalEnv object '%s' (%d matched).", bid, obj_nm, as.integer(matched)),
          type = "message"
        )
      }, error = function(e) .gui_notify_error(e))
    })

    shiny::observeEvent(input$replace_plot_btn, {
      tryCatch({
        bid <- trimws(.scalar_chr(input$plot_mgr_binding_id, na_string = ""))
        if (!nzchar(bid)) {
          .gui_notify_message("Select a target chart binding.", type = "warning")
          return()
        }
        staged <- .stage_uploaded_image(input$plot_mgr_upload)
        on.exit(unlink(staged, force = TRUE), add = TRUE)
        w <- suppressWarnings(as.numeric(input$plot_mgr_width)[[1L]])
        h <- suppressWarnings(as.numeric(input$plot_mgr_height)[[1L]])
        if (is.na(w) || !is.finite(w) || w <= 0) w <- 6
        if (is.na(h) || !is.finite(h) || h <= 0) h <- 3.8
        matched <- rword_refresh_plot(docx_path, bid, staged, width_in = w, height_in = h)
        doc_rev(doc_rev() + 1L)
        .gui_notify_message(sprintf("Replaced chart image for '%s' (%d matched).", bid, as.integer(matched)), type = "message")
      }, error = function(e) .gui_notify_error(e))
    })

    shiny::observeEvent(input$remove_plot_btn, {
      tryCatch({
        bid <- trimws(.scalar_chr(input$plot_mgr_binding_id, na_string = ""))
        if (!nzchar(bid)) {
          .gui_notify_message("Select a chart binding to remove.", type = "warning")
          return()
        }
        removed <- isTRUE(rword_remove_binding_docx(docx_path, bid))
        doc_rev(doc_rev() + 1L)
        if (removed) {
          .gui_notify_message(sprintf("Removed chart '%s'.", bid), type = "message")
        } else {
          .gui_notify_message(sprintf("Chart binding '%s' was not found.", bid), type = "warning")
        }
      }, error = function(e) .gui_notify_error(e))
    })

    shiny::observeEvent(input$add_plot_btn, {
      tryCatch({
        bid <- trimws(.scalar_chr(input$new_plot_binding_id, na_string = ""))
        if (!nzchar(bid)) {
          .gui_notify_message("Enter a non-empty Chart binding ID.", type = "warning")
          return()
        }
        staged <- .stage_uploaded_image(input$new_plot_upload)
        on.exit(unlink(staged, force = TRUE), add = TRUE)
        alias <- trimws(.scalar_chr(input$new_plot_alias, na_string = ""))
        if (!nzchar(alias)) alias <- bid
        w <- suppressWarnings(as.numeric(input$new_plot_width)[[1L]])
        h <- suppressWarnings(as.numeric(input$new_plot_height)[[1L]])
        if (is.na(w) || !is.finite(w) || w <= 0) w <- 6
        if (is.na(h) || !is.finite(h) || h <= 0) h <- 3.8
        doc <- rword_read_docx(docx_path)
        doc <- rword_add_plot(doc, binding_id = bid, plot = staged, width_in = w, height_in = h, alias = alias)
        rword_save(doc, docx_path)
        doc_rev(doc_rev() + 1L)
        shiny::updateTextInput(session, "new_plot_binding_id", value = "")
        shiny::updateTextInput(session, "new_plot_alias", value = "")
        .gui_notify_message(sprintf("Appended chart '%s'.", bid), type = "message")
      }, error = function(e) .gui_notify_error(e))
    })

    shiny::observeEvent(input$refresh_bindings, {
      tryCatch({
        snap <- snapshot()
        bindings <- snap$bindings
        if (length(bindings) == 0L) {
          .gui_notify_message("No bindings available to refresh.", type = "warning")
          return()
        }
        updates <- list()
        for (i in seq_along(bindings)) {
          b <- bindings[[i]]
          bid <- as.character(.gui_or(b$binding_id, ""))[[1L]]
          kind <- tolower(as.character(.gui_or(b$kind, "inline_stat"))[[1L]])
          if (!nzchar(bid) || kind %in% c("table", "plot")) {
            next
          }
          val <- input[[paste0("rword_bind_", i)]]
          if (!is.null(val)) {
            updates[[bid]] <- as.character(val)[[1L]]
          }
        }
        if (length(updates) == 0L) {
          .gui_notify_message("No editable text <w:sdt> bindings matched.", type = "warning")
          return()
        }
        matched <- rword_refresh(docx_path, updates)
        doc_rev(doc_rev() + 1L)
        .gui_notify_message(sprintf("Refreshed %d binding(s).", as.integer(matched)), type = "message")
      }, error = function(e) .gui_notify_error(e))
    })

    shiny::observeEvent(input$add_heading_btn, {
      tryCatch({
        txt <- .scalar_chr(input$heading_text, na_string = "")
        if (!nzchar(trimws(txt))) {
          .gui_notify_message("Enter heading text before appending.", type = "warning")
          return()
        }
        lvl <- suppressWarnings(as.integer(input$heading_level)[[1L]])
        if (is.na(lvl) || lvl < 1L || lvl > 9L) lvl <- 1L
        doc <- rword_read_docx(docx_path)
        doc <- rword_add_heading(doc, txt, level = lvl)
        rword_save(doc, docx_path)
        doc_rev(doc_rev() + 1L)
        shiny::updateTextInput(session, "heading_text", value = "")
      }, error = function(e) .gui_notify_error(e))
    })

    shiny::observeEvent(input$add_para_btn, {
      tryCatch({
        txt <- .scalar_chr(input$para_text, na_string = "")
        if (!nzchar(trimws(txt))) {
          .gui_notify_message("Enter paragraph text before appending.", type = "warning")
          return()
        }
        doc <- rword_read_docx(docx_path)
        doc <- rword_add_paragraph(doc, txt, bold = isTRUE(input$para_bold), italic = isTRUE(input$para_italic))
        rword_save(doc, docx_path)
        doc_rev(doc_rev() + 1L)
        shiny::updateTextAreaInput(session, "para_text", value = "")
      }, error = function(e) .gui_notify_error(e))
    })

    shiny::observeEvent(input$add_stat_btn, {
      tryCatch({
        bid <- trimws(.scalar_chr(input$stat_binding_id, na_string = ""))
        if (!nzchar(bid)) {
          .gui_notify_message("Enter a non-empty Binding ID.", type = "warning")
          return()
        }
        alias <- trimws(.scalar_chr(input$stat_alias, na_string = ""))
        if (!nzchar(alias)) alias <- bid
        txt <- .scalar_chr(input$stat_text, na_string = "")
        doc <- rword_read_docx(docx_path)
        doc <- rword_add_bound_stat(doc, binding_id = bid, text = txt, alias = alias)
        rword_save(doc, docx_path)
        doc_rev(doc_rev() + 1L)
        shiny::updateTextInput(session, "stat_binding_id", value = "")
        shiny::updateTextInput(session, "stat_alias", value = "")
        shiny::updateTextInput(session, "stat_text", value = "")
      }, error = function(e) .gui_notify_error(e))
    })

    output$paragraph_editor <- shiny::renderUI({
      snap <- snapshot()
      paras <- snap$editable_paragraphs
      if (length(paras) == 0L) {
        return(htmltools::tags$p(
          class = "rword-readonly-note",
          "No top-level editable paragraphs in this document yet."
        ))
      }
      choice_vals <- vapply(paras, function(p) as.character(p$block_index[[1L]]), character(1L))
      choice_names <- vapply(paras, function(p) {
        idx <- as.integer(p$block_index[[1L]])
        lvl_tag <- if (!is.null(p$heading_level) && length(p$heading_level) > 0L) {
          sprintf(" H%d", as.integer(p$heading_level[[1L]]))
        } else {
          ""
        }
        raw_txt <- trimws(.scalar_chr(p$text, na_string = ""))
        preview <- if (nchar(raw_txt) > 48L) paste0(substr(raw_txt, 1L, 45L), "...") else if (nzchar(raw_txt)) raw_txt else "(empty)"
        sprintf("[%d%s] %s", idx + 1L, lvl_tag, preview)
      }, character(1L))
      choices <- stats::setNames(choice_vals, choice_names)
      cur_sel <- shiny::isolate(.scalar_chr(input$edit_para_idx, na_string = ""))
      selected <- if (nzchar(cur_sel) && (cur_sel %in% choice_vals)) cur_sel else choice_vals[[length(choice_vals)]]
      cur_para <- paras[[match(selected, choice_vals)]]

      htmltools::tagList(
        shiny::selectInput("edit_para_idx", "Select paragraph", choices = choices, selected = selected, width = "100%"),
        shiny::textAreaInput("edit_para_text", "Updated text", value = .scalar_chr(cur_para$text, na_string = ""), rows = 3L, width = "100%"),
        htmltools::tags$div(
          style = "display:flex;gap:14px;",
          shiny::checkboxInput("edit_para_bold", "Bold", value = isTRUE(cur_para$bold)),
          shiny::checkboxInput("edit_para_italic", "Italic", value = isTRUE(cur_para$italic))
        ),
        htmltools::tags$div(
          style = "display:flex;gap:8px;flex-wrap:wrap;",
          shiny::actionButton("update_para_btn", "Update Paragraph", class = "btn-primary"),
          shiny::actionButton("delete_para_btn", "Delete Paragraph", class = "btn-danger")
        )
      )
    })

    shiny::observeEvent(input$edit_para_idx, {
      sel <- .scalar_chr(input$edit_para_idx, na_string = "")
      if (!nzchar(sel)) return()
      paras <- snapshot()$editable_paragraphs
      if (length(paras) == 0L) return()
      vals <- vapply(paras, function(p) as.character(p$block_index[[1L]]), character(1L))
      hit <- match(sel, vals)
      if (is.na(hit)) return()
      cur_para <- paras[[hit]]
      tryCatch({
        shiny::updateTextAreaInput(session, "edit_para_text", value = .scalar_chr(cur_para$text, na_string = ""))
        shiny::updateCheckboxInput(session, "edit_para_bold", value = isTRUE(cur_para$bold))
        shiny::updateCheckboxInput(session, "edit_para_italic", value = isTRUE(cur_para$italic))
      }, error = function(e) NULL)
    }, ignoreInit = TRUE)

    shiny::observeEvent(input$update_para_btn, {
      tryCatch({
        idx <- suppressWarnings(as.integer(.scalar_chr(input$edit_para_idx, na_string = "")))
        if (is.na(idx) || idx < 0L) {
          .gui_notify_message("Select a paragraph to update.", type = "warning")
          return()
        }
        rword_update_paragraph_docx(
          docx_path,
          idx,
          .scalar_chr(input$edit_para_text, na_string = ""),
          isTRUE(input$edit_para_bold),
          isTRUE(input$edit_para_italic)
        )
        doc_rev(doc_rev() + 1L)
        .gui_notify_message("Updated paragraph.", type = "message")
      }, error = function(e) .gui_notify_error(e))
    })

    shiny::observeEvent(input$delete_para_btn, {
      tryCatch({
        idx <- suppressWarnings(as.integer(.scalar_chr(input$edit_para_idx, na_string = "")))
        if (is.na(idx) || idx < 0L) {
          .gui_notify_message("Select a paragraph to delete.", type = "warning")
          return()
        }
        rword_delete_paragraph_docx(docx_path, idx)
        doc_rev(doc_rev() + 1L)
        .gui_notify_message("Deleted paragraph.", type = "message")
      }, error = function(e) .gui_notify_error(e))
    })

    shiny::observeEvent(input$seal_btn, {
      tryCatch({
        seal <- rword_seal(docx_path, source_note = "rword_gui")
        doc_rev(doc_rev() + 1L)
        audit_notice(sprintf("Sealed document at %s (SHA-256: %s...)", seal$sealed_at_utc, substr(seal$document_xml_sha256, 1L, 12L)))
      }, error = function(e) .gui_notify_error(e, audit_notice))
    })

    shiny::observeEvent(input$verify_seal_btn, {
      tryCatch({
        ver <- rword_verify_seal(docx_path)
        msg <- if (isTRUE(ver$intact)) {
          "GxP SHA-256 seal is INTACT."
        } else {
          "GxP SHA-256 seal is MISSING or TAMPERED."
        }
        audit_notice(msg)
        .gui_notify_message(msg, type = if (isTRUE(ver$intact)) "message" else "error")
      }, error = function(e) .gui_notify_error(e, audit_notice))
    })

    shiny::observeEvent(input$sanitize_btn, {
      tryCatch({
        rep <- rword_sanitize(
          docx_path,
          docx_path,
          redact_text_pii = isTRUE(input$sanitize_redact_pii),
          pii_pattern = .scalar_chr(input$sanitize_pii_pattern, na_string = ""),
          detailed = TRUE
        )
        doc_rev(doc_rev() + 1L)
        total_cnt <- as.integer(.gui_or(rep$total_removed, 0L))
        pii_cnt <- as.integer(.gui_or(rep$text_redactions, 0L))
        meta_cnt <- max(0L, total_cnt - pii_cnt)
        audit_notice(sprintf(
          "Sanitized document (%d total item(s): %d text PII redaction(s), %d metadata/revision item(s)).",
          total_cnt, pii_cnt, meta_cnt
        ))
      }, error = function(e) .gui_notify_error(e, audit_notice))
    })

    output$audit_status_msg <- shiny::renderUI({
      msg <- audit_notice()
      if (is.null(msg)) return(NULL)
      htmltools::tags$div(
        class = "rword-card",
        style = "background:#eff6ff;border-color:#bfdbfe;color:#1e3a8a;font-size:12px;",
        msg
      )
    })

    output$redlines_table <- shiny::renderUI({
      doc_rev()
      rl <- tryCatch(rword_pull_redlines(docx_path), error = function(e) data.frame())
      if (is.data.frame(rl) && nrow(rl) > 0L) {
        keep_cols <- intersect(c("kind", "author", "text", "date"), colnames(rl))
        if (length(keep_cols) > 0L) rl <- rl[, keep_cols, drop = FALSE]
      }
      .gui_df_to_html_table(rl, "No Track Changes or margin comments detected.")
    })

    output$preflight_table <- shiny::renderUI({
      doc_rev()
      pf <- tryCatch(rword_preflight(docx_path), error = function(e) list(issues = data.frame()))
      .gui_df_to_html_table(pf$issues, "All font-metric and review-readiness preflight checks passed.")
    })

    output$codesync_panel <- shiny::renderUI({
      script_rev()
      if (is.null(script_path) || !nzchar(script_path) || !file.exists(script_path)) {
        return(htmltools::tags$p(
          style = "color:#64748b;font-size:13px;",
          "No companion .R script attached. Pass `script_path` to `rword_gui()` to inspect `tree-sitter-r` AST lenses and apply reverse `UpdateGgplotLabs` patches."
        ))
      }

      sm <- tryCatch(rword_index_script(script_path), error = function(e) NULL)
      entries <- if (!is.null(sm) && is.data.frame(sm$entries)) sm$entries else data.frame()

      entry_cards <- if (nrow(entries) == 0L) {
        htmltools::tags$p(style = "color:#64748b;font-size:13px;", "No syncable `rword_*` AST calls indexed.")
      } else {
        lapply(seq_len(nrow(entries)), function(i) {
          bid <- as.character(entries$binding_id[[i]])
          call_nm <- as.character(entries$call_name[[i]])
          mut <- as.character(entries$mutability[[i]])
          is_locked <- identical(mut, "computed_locked")
          htmltools::tags$div(
            class = "rword-card",
            htmltools::tags$div(
              style = "display:flex;justify-content:space-between;align-items:center;",
              htmltools::tags$strong(bid),
              htmltools::tags$span(
                class = if (is_locked) "rword-badge rword-badge-locked" else "rword-badge",
                if (is_locked) paste0(mut, " (shielded)") else mut
              )
            ),
            htmltools::tags$div(
              style = "font-size:12px;color:#475569;margin-top:4px;",
              sprintf("Call: %s()", call_nm),
              if (is_locked) " - Protected against silent hardcoding." else ""
            )
          )
        })
      }

      plot_choices <- if (nrow(entries) > 0L) {
        pres <- entries[entries$mutability == "presentation_only", , drop = FALSE]
        if (nrow(pres) > 0L) pres$binding_id else entries$binding_id
      } else {
        character(0L)
      }

      notice <- sync_notice()

      htmltools::tagList(
        htmltools::tags$p(style = "font-size:12px;color:#475569;", paste("Script:", script_path)),
        entry_cards,
        htmltools::tags$div(
          class = "rword-card",
          htmltools::tags$strong("Reverse AST Patch: UpdateGgplotLabs"),
          shiny::selectInput("ast_binding_id", "Target binding ID", choices = plot_choices, width = "100%"),
          shiny::textInput("ast_lab_title", "Plot title", width = "100%"),
          shiny::textInput("ast_lab_subtitle", "Plot subtitle", width = "100%"),
          shiny::textInput("ast_lab_caption", "Plot caption", width = "100%"),
          shiny::textInput("ast_lab_x", "X-axis label", width = "100%"),
          shiny::textInput("ast_lab_y", "Y-axis label", width = "100%"),
          htmltools::tags$div(
            style = "display:flex;gap:8px;flex-wrap:wrap;",
            shiny::actionButton("apply_labs_btn", "Apply Reverse AST Patch", class = "btn-primary"),
            shiny::actionButton("run_script_btn", "Run Script & Refresh Preview", class = "btn-success")
          )
        ),
        if (!is.null(notice)) {
          htmltools::tags$div(
            class = "rword-card",
            style = "background:#eff6ff;border-color:#bfdbfe;color:#1e3a8a;font-size:12px;",
            notice
          )
        }
      )
    })

    shiny::observeEvent(input$apply_labs_btn, {
      tryCatch({
        if (is.null(script_path) || !nzchar(script_path) || !file.exists(script_path)) {
          return()
        }
        bid <- .scalar_chr(input$ast_binding_id, na_string = "")
        if (!nzchar(bid)) {
          .gui_notify_message("Select a target binding ID.", type = "warning")
          return()
        }
        opt_str <- function(val) {
          s <- trimws(.scalar_chr(val, na_string = ""))
          if (nzchar(s)) s else NULL
        }
        mutation <- list(
          kind = "update_ggplot_labs",
          binding_id = bid,
          title = opt_str(input$ast_lab_title),
          subtitle = opt_str(input$ast_lab_subtitle),
          caption = opt_str(input$ast_lab_caption),
          x = opt_str(input$ast_lab_x),
          y = opt_str(input$ast_lab_y)
        )
        mutation <- mutation[!vapply(mutation, is.null, logical(1L))]
        outcome <- rword_apply_reverse_patch(script_path, mutation, use_ide_buffer = FALSE)
        script_rev(script_rev() + 1L)
        if (identical(outcome$status, "applied")) {
          sync_notice(sprintf("Applied UpdateGgplotLabs AST patch to '%s'.", bid))
        } else if (identical(outcome$status, "locked_review_note")) {
          sync_notice(sprintf("Shielded '%s' (computed_locked): %s", bid, .gui_or(outcome$suggested_comment, "Refused silent overwrite.")))
        } else {
          sync_notice(sprintf("Reverse patch status for '%s': %s", bid, .gui_or(outcome$status, "unknown")))
        }
      }, error = function(e) .gui_notify_error(e, sync_notice))
    })

    shiny::observeEvent(input$run_script_btn, {
      tryCatch({
        if (is.null(script_path) || !nzchar(script_path) || !file.exists(script_path)) {
          .gui_notify_message("No companion R script attached.", type = "warning")
          return()
        }
        before_sha <- rword_file_sha256(docx_path)
        run_env <- new.env(parent = globalenv())
        run_env$rword_docx_path <- docx_path
        source(script_path, local = run_env)
        after_sha <- rword_file_sha256(docx_path)

        bid <- .scalar_chr(input$ast_binding_id, na_string = "")
        refreshed_via_plot <- FALSE
        if (identical(before_sha, after_sha)) {
          plot_obj <- .find_run_env_ggplot(run_env, bid)
          snap <- snapshot()
          plot_ids <- vapply(
            snap$bindings[vapply(snap$bindings, function(b) identical(tolower(.scalar_chr(b$kind, "")), "plot"), logical(1L))],
            function(b) .scalar_chr(b$binding_id, ""),
            character(1L)
          )
          target_bid <- if (nzchar(bid) && (bid %in% plot_ids)) bid else if (length(plot_ids) > 0L) plot_ids[[1L]] else ""
          if (!is.null(plot_obj) && nzchar(target_bid)) {
            rword_refresh_plot(docx_path, target_bid, plot_obj, width_in = 6, height_in = 3.8)
            refreshed_via_plot <- TRUE
            bid <- target_bid
          }
        }

        doc_rev(doc_rev() + 1L)
        script_rev(script_rev() + 1L)
        if (refreshed_via_plot) {
          sync_notice(sprintf("Executed '%s' and refreshed chart '%s' in document.", basename(script_path), bid))
        } else if (!identical(before_sha, after_sha)) {
          sync_notice(sprintf("Executed '%s' and refreshed document preview.", basename(script_path)))
        } else {
          sync_notice(sprintf("Executed '%s' (no direct changes detected on '%s').", basename(script_path), basename(docx_path)))
        }
      }, error = function(e) .gui_notify_error(e, sync_notice))
    })

    output$sidecar_panel <- shiny::renderUI({
      wc_bin <- .detect_wordcraft_binary()
      notice <- sidecar_notice()
      if (nzchar(wc_bin)) {
        htmltools::tagList(
          htmltools::tags$div(
            class = "rword-card",
            style = "background:#ecfdf5;border-color:#a7f3d0;",
            htmltools::tags$strong("WordCraft Sidecar Detected"),
            htmltools::tags$p(style = "font-size:12px;margin:6px 0;", wc_bin),
            htmltools::tags$div(
              style = "display:flex;gap:8px;flex-wrap:wrap;",
              shiny::actionButton("open_wordcraft_btn", "Open in WordCraft GPU", class = "btn-primary"),
              shiny::actionButton("export_pdf_btn", "Export PDF")
            )
          ),
          if (!is.null(notice)) {
            htmltools::tags$div(class = "rword-card", style = "font-size:12px;", notice)
          }
        )
      } else {
        htmltools::tags$div(
          class = "rword-card",
          style = "background:#f8fafc;border-color:#cbd5e1;",
          htmltools::tags$span(class = "rword-badge", "Standalone Mode Active"),
          htmltools::tags$p(
            style = "font-size:13px;margin:8px 0 0 0;color:#334155;",
            "The self-contained rword Studio GUI runs without WordCraft or internet access. ",
            "Optional high-fidelity GPU rendering and PDF export can be added later with ",
            htmltools::tags$code("rword_install_gui(dest_dir = ...)"),
            "."
          )
        )
      }
    })

    shiny::observeEvent(input$open_wordcraft_btn, {
      res <- tryCatch(
        {
          rword_open(docx_path)
          "Launched WordCraft GPU sidecar."
        },
        error = function(e) paste("Failed to launch WordCraft:", conditionMessage(e))
      )
      sidecar_notice(res)
    })

    shiny::observeEvent(input$export_pdf_btn, {
      pdf_path <- sub("\\.docx$", ".pdf", docx_path, ignore.case = TRUE)
      res <- tryCatch(
        {
          rword_export_pdf(docx_path, output_pdf = pdf_path)
          paste("Exported PDF to", pdf_path)
        },
        error = function(e) paste("PDF export failed:", conditionMessage(e))
      )
      sidecar_notice(res)
    })

    .register_corpus_explorer_server(input, output, session, docx_path)
  }
}

#' Launch the self-contained rword Studio interactive GUI
#'
#' Launches a responsive, zero-WordCraft `shiny` studio inside the RStudio/Positron
#' Viewer pane, modal dialog, or system web browser. Provides live HTML5 `.docx`
#' document inspection, `<w:sdt>` binding editing and refresh, document authoring,
#' Track Changes/preflight/GxP SHA-256 sealing, `tree-sitter-r` AST code sync,
#' and optional WordCraft sidecar handoff when installed.
#'
#' @param path Optional path to an existing `.docx` file (or an `rword_doc` object).
#'   When `NULL` (default), creates a starter `.docx` in `tempdir()`.
#' @param script_path Optional path to a companion `.R` script for the Code Sync
#'   (`tree-sitter-r` AST) tab.
#' @param viewer Target display surface: `"pane"` (default), `"browser"`, or `"dialog"`.
#' @param port Optional loopback TCP port passed to `shiny::runApp()`.
#' @param launch.browser Logical; when `TRUE` (default in interactive sessions),
#'   runs the app immediately. When `FALSE`, returns the `shiny.appobj` without
#'   blocking.
#' @return A `shiny.appobj` (invisibly if `launch.browser = TRUE` and `runApp()`
#'   returns).
#' @export
#' @examplesIf interactive() && requireNamespace("shiny", quietly = TRUE) && requireNamespace("htmltools", quietly = TRUE)
#' rword_gui()
rword_gui <- function(
  path = NULL,
  script_path = NULL,
  viewer = c("pane", "browser", "dialog"),
  port = NULL,
  launch.browser = interactive()
) {
  rlang::check_installed("shiny", reason = "for rword_gui().")
  rlang::check_installed("htmltools", reason = "for rword_gui().")
  viewer <- rlang::arg_match(viewer)

  if (!is.null(port)) {
    port_num <- suppressWarnings(as.integer(port)[[1L]])
    if (length(port) != 1L || is.na(port_num) || port_num <= 0L) {
      cli::cli_abort("{.arg port} must be NULL or a positive integer.")
    }
    port <- port_num
  }

  target_docx <- if (is.null(path)) {
    starter <- tempfile("rword_studio_", tmpdir = tempdir(), fileext = ".docx")
    .create_starter_docx(starter)
  } else if (inherits(path, "rword_doc") || inherits(path, "RwordDoc")) {
    .check_rword_doc(path)
    tmp_doc <- tempfile("rword_studio_", tmpdir = tempdir(), fileext = ".docx")
    rword_save(path, tmp_doc)
    normalizePath(tmp_doc, winslash = "/", mustWork = TRUE)
  } else {
    .validate_gui_docx_input(path, arg = "path")$path
  }

  resolved_script <- NULL
  if (!is.null(script_path)) {
    .check_scalar_chr(script_path, allow_empty = TRUE, allow_blank = TRUE)
    if (nzchar(script_path)) {
      resolved_script <- normalizePath(script_path, winslash = "/", mustWork = FALSE)
    }
  }

  app <- shiny::shinyApp(
    ui = .build_gui_ui(target_docx, resolved_script),
    server = .build_gui_server(target_docx, resolved_script, plot_env = globalenv())
  )

  if (!rlang::is_true(launch.browser)) {
    return(app)
  }

  viewer_target <- .resolve_gui_viewer(viewer)
  if (is.null(port)) {
    shiny::runApp(app, launch.browser = viewer_target)
  } else {
    shiny::runApp(app, port = port, launch.browser = viewer_target)
  }
}
