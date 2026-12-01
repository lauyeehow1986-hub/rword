#' Convert inches to exact integer typographic EMUs (914,400 EMU per inch)
#'
#' @param inches Positive finite numeric scalar dimension in inches.
#' @return Numeric scalar representing exact rounded integer EMUs.
#' @noRd
.inches_to_emu <- function(inches) {
  if (!is.numeric(inches) || length(inches) != 1L || is.na(inches) || !is.finite(inches) || inches <= 0) {
    stop("Dimension in inches must be a single finite positive number.", call. = FALSE)
  }
  as.numeric(round(as.numeric(inches)[[1L]] * 914400))
}

.validate_binding_id <- function(binding_id) {
  if (!is.character(binding_id) || length(binding_id) != 1L || is.na(binding_id) || !nzchar(binding_id)) {
    stop("`binding_id` must be a single non-empty character string.", call. = FALSE)
  }
  binding_id[[1L]]
}

.validate_rword_doc <- function(doc) {
  if (!(inherits(doc, "rword_doc") || inherits(doc, "RwordDoc"))) {
    stop("`doc` must be an `RwordDoc` object.", call. = FALSE)
  }
  invisible(doc)
}

.open_png_device <- function(file, width_in, height_in, dpi) {
  if (requireNamespace("ragg", quietly = TRUE)) {
    ragg::agg_png(file, width = width_in, height = height_in, units = "in", res = dpi)
  } else {
    grDevices::png(file, width = width_in, height = height_in, units = "in", res = dpi)
  }
}

.open_svg_device <- function(file, width_in, height_in, font_family = "Liberation Sans") {
  if (!requireNamespace("svglite", quietly = TRUE)) {
    stop(
      "Package 'svglite' is required to render SVG graphics. ",
      "Install it with install.packages('svglite') or use format = 'png'.",
      call. = FALSE
    )
  }
  has_system_fonts <- "system_fonts" %in% names(formals(svglite::svglite))
  if (has_system_fonts && !is.null(font_family) && nzchar(font_family)) {
    open_with_font <- function() {
      svglite::svglite(
        file,
        width = width_in,
        height = height_in,
        system_fonts = list(sans = font_family)
      )
    }
    tryCatch(
      if (identical(font_family, "Liberation Sans")) {
        withCallingHandlers(
          open_with_font(),
          warning = function(w) {
            if (grepl("System font .* not found", conditionMessage(w))) {
              invokeRestart("muffleWarning")
            }
          }
        )
      } else {
        open_with_font()
      },
      error = function(e) {
        svglite::svglite(file, width = width_in, height = height_in)
      }
    )
  } else {
    svglite::svglite(file, width = width_in, height = height_in)
  }
}

#' Render a plot object, plotting function, or existing image path to a file
#'
#' @param plot A `ggplot` object, plotting closure (`function()`), printable
#'   plot object, or path to an existing image file.
#' @param width_in Width in inches.
#' @param height_in Height in inches.
#' @param dpi Resolution in DPI (used for raster `"png"` output).
#' @param format Output format, either `"png"` or `"svg"`.
#' @param font_family Sans-serif font family passed to `svglite` when supported.
#' @return A list with `path` (character) and `temporary` (logical).
#' @noRd
.render_plot_to_file <- function(
  plot,
  width_in,
  height_in,
  dpi = 300,
  format = c("png", "svg"),
  font_family = "Liberation Sans"
) {
  format <- match.arg(format)
  .inches_to_emu(width_in)
  .inches_to_emu(height_in)
  if (!is.numeric(dpi) || length(dpi) != 1L || is.na(dpi) || !is.finite(dpi) || dpi <= 0) {
    stop("`dpi` must be a single finite positive number.", call. = FALSE)
  }

  if (is.character(plot) && length(plot) == 1L && !is.na(plot) && file.exists(plot)) {
    return(list(
      path = normalizePath(plot, winslash = "/", mustWork = TRUE),
      temporary = FALSE
    ))
  }
  if (is.character(plot)) {
    stop("Plot image path does not exist or is invalid.", call. = FALSE)
  }

  if (identical(format, "png")) {
    file <- tempfile(fileext = ".png")
    if ((inherits(plot, "ggplot") || inherits(plot, "gg")) && requireNamespace("ggplot2", quietly = TRUE)) {
      dev <- if (requireNamespace("ragg", quietly = TRUE)) ragg::agg_png else NULL
      ggplot2::ggsave(
        filename = file,
        plot = plot,
        width = width_in,
        height = height_in,
        dpi = dpi,
        device = dev
      )
    } else {
      .open_png_device(file, width_in = width_in, height_in = height_in, dpi = dpi)
      dev_num <- grDevices::dev.cur()
      on.exit({
        if (dev_num %in% grDevices::dev.list()) {
          grDevices::dev.off(dev_num)
        }
      }, add = TRUE)
      if (is.function(plot)) plot() else print(plot)
    }
    return(list(path = file, temporary = TRUE))
  }

  file <- tempfile(fileext = ".svg")
  .open_svg_device(file, width_in = width_in, height_in = height_in, font_family = font_family)
  dev_num <- grDevices::dev.cur()
  on.exit({
    if (dev_num %in% grDevices::dev.list()) {
      grDevices::dev.off(dev_num)
    }
  }, add = TRUE)
  if (inherits(plot, "ggplot") || inherits(plot, "gg") || !is.function(plot)) {
    print(plot)
  } else {
    plot()
  }
  list(path = file, temporary = TRUE)
}

#' Append a live-bound plot or image wrapped in a `<w:sdt>` Content Control
#'
#' Renders `plot` at print DPI (preferring `ragg::agg_png` for PNG and
#' `svglite::svglite` for SVG when installed), converts physical dimensions to
#' exact integer EMUs (`round(inches * 914400)`), and embeds the DrawingML image
#' inside a tagged Content Control (`rword:binding:<binding_id>`). When `plot`
#' is `NULL`, inserts a bound placeholder text caption for AST-only workflows.
#'
#' @param doc An `RwordDoc` object.
#' @param binding_id Unique binding identifier (e.g. `"fig_survival_km"`).
#' @param plot A `ggplot` object, zero-argument plotting function, existing image
#'   file path, or `NULL` to insert a placeholder caption only.
#' @param width_in Width in inches (converted to exact integer EMUs).
#' @param height_in Height in inches (converted to exact integer EMUs).
#' @param dpi Resolution in DPI (default `300`).
#' @param format Output image format (`"png"` or `"svg"`).
#' @param alias Human-readable label shown on the Content Control.
#' @param alt_text Alternative text description stored on the embedded image.
#' @return Invisibly returns `doc` for pipe chaining (`|>`).
#' @export
rword_add_plot <- function(
  doc,
  binding_id,
  plot = NULL,
  width_in = 6,
  height_in = 4,
  dpi = 300,
  format = c("png", "svg"),
  alias = binding_id,
  alt_text = alias
) {
  .validate_rword_doc(doc)
  binding_id <- .validate_binding_id(binding_id)
  format <- match.arg(format)
  width_emu <- .inches_to_emu(width_in)
  height_emu <- .inches_to_emu(height_in)

  if (is.null(alias)) alias <- binding_id
  if (is.null(alt_text)) alt_text <- alias

  if (is.null(plot)) {
    caption <- sprintf(
      "[Figure %s: %.2f x %.2f in @ %d dpi]",
      binding_id,
      as.numeric(width_in)[[1L]],
      as.numeric(height_in)[[1L]],
      as.integer(dpi)
    )
    doc$add_bound_stat(binding_id, caption, as.character(alias)[[1L]])
    return(invisible(doc))
  }

  rendered <- .render_plot_to_file(
    plot = plot,
    width_in = width_in,
    height_in = height_in,
    dpi = dpi,
    format = format
  )
  on.exit({
    if (isTRUE(rendered$temporary) && file.exists(rendered$path)) {
      unlink(rendered$path)
    }
  }, add = TRUE)

  doc$add_bound_image(
    binding_id,
    as.character(alias)[[1L]],
    rendered$path,
    width_emu,
    height_emu,
    as.character(alt_text)[[1L]]
  )
  invisible(doc)
}

#' Render an R plot and push it straight into the active WordCraft window
#'
#' @param session An `rword_session` created by `rword_open()`.
#' @param plot A `ggplot` object, zero-argument plotting function, or image path.
#' @param width_in Width in inches (default `6`).
#' @param height_in Height in inches (default `4`).
#' @param dpi Resolution in DPI (default `300`).
#' @param format Output image format (`"png"` or `"svg"`).
#' @return Parsed response list from WordCraft.
#' @export
rword_send_plot <- function(
  session,
  plot,
  width_in = 6,
  height_in = 4,
  dpi = 300,
  format = c("png", "svg")
) {
  if (!inherits(session, "rword_session")) {
    stop("`session` must be an `rword_session` created by `rword_open()`.", call. = FALSE)
  }
  format <- match.arg(format)
  width_emu <- .inches_to_emu(width_in)
  height_emu <- .inches_to_emu(height_in)

  rendered <- .render_plot_to_file(
    plot = plot,
    width_in = width_in,
    height_in = height_in,
    dpi = dpi,
    format = format
  )

  rword_cmd(
    session,
    "execute",
    list(
      command = "insert.image",
      args = list(
        path = rendered$path,
        width_emu = width_emu,
        height_emu = height_emu
      )
    )
  )
}

#' Open a prototype native vector/raster graphics device backed by `RwordDoc`
#'
#' Opens an SVG (`svglite`) or PNG (`ragg` / `grDevices`) graphics device bound
#' to `doc`. Draw base R or grid graphics onto the device, then close and embed
#' into `doc` with `rword_dev_off()`.
#'
#' @param doc An `RwordDoc` object.
#' @param binding_id Unique binding identifier for the `<w:sdt>` Content Control.
#' @param width_in Width in inches (default `6`).
#' @param height_in Height in inches (default `4`).
#' @param dpi Resolution in DPI for `"png"` format (default `300`).
#' @param format Graphics device format, either `"svg"` (default) or `"png"`.
#' @param font_family Sans-serif font family for `"svg"` output (default `"Liberation Sans"`).
#' @param alias Human-readable label shown on the Content Control.
#' @param alt_text Alternative text description stored on the embedded image.
#' @return An `rword_device` handle to be closed with `rword_dev_off()`.
#' @export
rword_device <- function(
  doc,
  binding_id,
  width_in = 6,
  height_in = 4,
  dpi = 300,
  format = c("svg", "png"),
  font_family = "Liberation Sans",
  alias = binding_id,
  alt_text = alias
) {
  .validate_rword_doc(doc)
  binding_id <- .validate_binding_id(binding_id)
  format <- match.arg(format)
  width_emu <- .inches_to_emu(width_in)
  height_emu <- .inches_to_emu(height_in)
  if (!is.numeric(dpi) || length(dpi) != 1L || is.na(dpi) || !is.finite(dpi) || dpi <= 0) {
    stop("`dpi` must be a single finite positive number.", call. = FALSE)
  }

  if (is.null(alias)) alias <- binding_id
  if (is.null(alt_text)) alt_text <- alias

  file <- tempfile(fileext = paste0(".", format))
  if (identical(format, "svg")) {
    .open_svg_device(file, width_in = width_in, height_in = height_in, font_family = font_family)
  } else {
    .open_png_device(file, width_in = width_in, height_in = height_in, dpi = dpi)
  }

  dev <- new.env(parent = emptyenv())
  dev$doc <- doc
  dev$binding_id <- binding_id
  dev$alias <- as.character(alias)[[1L]]
  dev$alt_text <- as.character(alt_text)[[1L]]
  dev$file <- file
  dev$format <- format
  dev$width_in <- as.numeric(width_in)[[1L]]
  dev$height_in <- as.numeric(height_in)[[1L]]
  dev$width_emu <- width_emu
  dev$height_emu <- height_emu
  dev$dpi <- as.numeric(dpi)[[1L]]
  dev$font_family <- as.character(font_family)[[1L]]
  dev$dev_num <- as.integer(grDevices::dev.cur())
  dev$closed <- FALSE
  class(dev) <- "rword_device"
  dev
}

#' Close an `rword_device` and embed its rendered figure into the bound `RwordDoc`
#'
#' @param dev An `rword_device` handle created by `rword_device()`.
#' @return Invisibly returns the bound `RwordDoc` object.
#' @export
rword_dev_off <- function(dev) {
  if (!inherits(dev, "rword_device")) {
    stop("`dev` must be an `rword_device` object.", call. = FALSE)
  }
  if (isTRUE(dev$closed)) {
    return(invisible(dev$doc))
  }

  on.exit({
    if (!is.null(dev$file) && file.exists(dev$file)) {
      unlink(dev$file)
    }
    dev$closed <- TRUE
  }, add = TRUE)

  if (dev$dev_num %in% grDevices::dev.list()) {
    grDevices::dev.off(dev$dev_num)
  }

  if (!file.exists(dev$file)) {
    stop("Rendered graphics device output file does not exist: ", dev$file, call. = FALSE)
  }

  dev$doc$add_bound_image(
    dev$binding_id,
    dev$alias,
    dev$file,
    dev$width_emu,
    dev$height_emu,
    dev$alt_text
  )
  invisible(dev$doc)
}

#' Evaluate plotting expressions on a temporary `rword_device` and embed into `doc`
#'
#' Opens an `rword_device()`, guarantees closure and embedding via `on.exit()`,
#' evaluates `expr`, and returns `doc` invisibly for pipe chaining.
#'
#' @param doc An `RwordDoc` object.
#' @param binding_id Unique binding identifier for the `<w:sdt>` Content Control.
#' @param expr R plotting expression(s) to evaluate while the device is active.
#' @param width_in Width in inches (default `6`).
#' @param height_in Height in inches (default `4`).
#' @param dpi Resolution in DPI for `"png"` format (default `300`).
#' @param format Graphics device format, either `"svg"` (default) or `"png"`.
#' @param font_family Sans-serif font family for `"svg"` output (default `"Liberation Sans"`).
#' @param alias Human-readable label shown on the Content Control.
#' @param alt_text Alternative text description stored on the embedded image.
#' @return Invisibly returns `doc` for pipe chaining (`|>`).
#' @export
rword_with_device <- function(
  doc,
  binding_id,
  expr,
  width_in = 6,
  height_in = 4,
  dpi = 300,
  format = c("svg", "png"),
  font_family = "Liberation Sans",
  alias = binding_id,
  alt_text = alias
) {
  format <- match.arg(format)
  dev <- rword_device(
    doc = doc,
    binding_id = binding_id,
    width_in = width_in,
    height_in = height_in,
    dpi = dpi,
    format = format,
    font_family = font_family,
    alias = alias,
    alt_text = alt_text
  )
  on.exit(rword_dev_off(dev), add = TRUE)
  force(expr)
  invisible(doc)
}

#' Print summary of an `rword_device` handle
#'
#' @param x An `rword_device` object.
#' @param ... Additional arguments (unused).
#' @return Invisibly returns `x`.
#' @export
print.rword_device <- function(x, ...) {
  status <- if (isTRUE(x$closed)) "closed" else "open"
  cat(sprintf(
    "<rword_device [%s] binding='%s' format=%s %.2fx%.2f in (%.0f x %.0f EMU) dev=%d>\n",
    status,
    x$binding_id,
    x$format,
    x$width_in,
    x$height_in,
    x$width_emu,
    x$height_emu,
    x$dev_num
  ))
  invisible(x)
}
