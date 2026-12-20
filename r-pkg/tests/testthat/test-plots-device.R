.read_zip_text <- function(zip_path, entry) {
  con <- unz(zip_path, entry)
  on.exit(close(con), add = TRUE)
  paste(readLines(con, warn = FALSE), collapse = "\n")
}

.read_zip_raw <- function(zip_path, entry, n_bytes) {
  con <- unz(zip_path, entry, open = "rb")
  on.exit(close(con), add = TRUE)
  readBin(con, what = "raw", n = n_bytes)
}

test_that("rword_add_plot embeds ggplot2 + ragg PNG with exact integer EMU dimensions", {
  skip_if_not_installed("ggplot2")
  skip_if_not_installed("ragg")

  out_docx <- tempfile(fileext = ".docx")
  on.exit(unlink(out_docx), add = TRUE)

  p <- ggplot2::ggplot(mtcars, ggplot2::aes(wt, mpg)) +
    ggplot2::geom_point() +
    ggplot2::labs(title = "Fuel Economy")

  doc <- rword_new() |>
    rword_add_heading("Figure Section", level = 1L) |>
    rword_add_plot(
      binding_id = "fig_mpg_png",
      plot = p,
      width_in = 6,
      height_in = 4,
      dpi = 150,
      format = "png",
      alias = "MPG Scatter",
      alt_text = "Scatter plot of wt vs mpg"
    )

  rword_save(doc, out_docx)
  expect_true(file.exists(out_docx))

  entries <- utils::unzip(out_docx, list = TRUE)$Name
  expect_true(any(grepl("^word/media/.*\\.png$", entries)))

  doc_xml <- .read_zip_text(out_docx, "word/document.xml")
  expect_match(doc_xml, 'rword:binding:fig_mpg_png')
  expect_match(doc_xml, 'cx="5486400"')
  expect_match(doc_xml, 'cy="3657600"')
  expect_match(doc_xml, 'Scatter plot of wt vs mpg')
})

test_that("rword_add_plot embeds ggplot2 + svglite SVG with exact integer EMU dimensions", {
  skip_if_not_installed("ggplot2")
  skip_if_not_installed("svglite")

  out_docx <- tempfile(fileext = ".docx")
  on.exit(unlink(out_docx), add = TRUE)

  p <- ggplot2::ggplot(mtcars, ggplot2::aes(wt, mpg)) +
    ggplot2::geom_point()

  doc <- rword_new() |>
    rword_add_plot(
      binding_id = "fig_mpg_svg",
      plot = p,
      width_in = 6,
      height_in = 4,
      format = "svg",
      alias = "MPG Vector",
      alt_text = "Vector scatter plot"
    )

  rword_save(doc, out_docx)
  expect_true(file.exists(out_docx))

  entries <- utils::unzip(out_docx, list = TRUE)$Name
  expect_true(any(grepl("^word/media/.*\\.svg$", entries)))

  doc_xml <- .read_zip_text(out_docx, "word/document.xml")
  expect_match(doc_xml, 'rword:binding:fig_mpg_svg')
  expect_match(doc_xml, 'cx="5486400"')
  expect_match(doc_xml, 'cy="3657600"')
})

test_that("rword_refresh_plot surgically swaps bound figure while preserving surrounding prose", {
  img1 <- tempfile(fileext = ".png")
  img2 <- tempfile(fileext = ".png")
  out_docx <- tempfile(fileext = ".docx")
  on.exit(unlink(c(img1, img2, out_docx)), add = TRUE)

  make_png <- function(path, col_val) {
    if (requireNamespace("ragg", quietly = TRUE)) {
      ragg::agg_png(path, width = 300, height = 200, res = 72)
    } else {
      grDevices::png(path, width = 300, height = 200)
    }
    on.exit(grDevices::dev.off(), add = TRUE)
    graphics::plot(1:10, (1:10) * col_val, main = paste("Series", col_val))
  }

  make_png(img1, 1)
  make_png(img2, 2)

  rword_new() |>
    rword_add_paragraph("Surrounding reviewer prose stays untouched.") |>
    rword_add_plot(
      binding_id = "fig_swap",
      plot = img1,
      width_in = 6,
      height_in = 4,
      format = "png",
      alt_text = "Initial figure"
    ) |>
    rword_add_paragraph("Trailing discussion paragraph stays intact.") |>
    rword_save(out_docx)

  matched <- rword_refresh_plot(
    path = out_docx,
    binding_id = "fig_swap",
    image_path = img2,
    width_in = 5,
    height_in = 3,
    alias = "Updated Figure",
    alt_text = "Refreshed figure"
  )
  expect_equal(matched, 1L)

  doc_xml <- .read_zip_text(out_docx, "word/document.xml")
  expect_match(doc_xml, "Surrounding reviewer prose stays untouched\\.")
  expect_match(doc_xml, "Trailing discussion paragraph stays intact\\.")
  expect_match(doc_xml, 'cx="4572000"')
  expect_match(doc_xml, 'cy="2743200"')
  expect_match(doc_xml, "Refreshed figure")

  entries <- utils::unzip(out_docx, list = TRUE)$Name
  media_entries <- entries[grepl("^word/media/", entries)]
  expect_true(length(media_entries) >= 1L)

  expected_bytes <- readBin(img2, what = "raw", n = file.info(img2)$size)
  matched_bytes <- vapply(media_entries, function(entry) {
    got <- .read_zip_raw(out_docx, entry, length(expected_bytes) + 1024L)
    identical(got, expected_bytes)
  }, logical(1L))
  expect_true(any(matched_bytes))
})

test_that("rword_device, rword_dev_off, and rword_with_device capture base and ggplot graphics", {
  out_docx <- tempfile(fileext = ".docx")
  on.exit(unlink(out_docx), add = TRUE)

  doc <- rword_new()

  dev <- rword_device(
    doc = doc,
    binding_id = "fig_base_png",
    width_in = 4,
    height_in = 3,
    dpi = 120,
    format = "png",
    alias = "Base PNG"
  )
  expect_s3_class(dev, "rword_device")
  expect_output(print(dev), "<rword_device \\[open\\]")
  graphics::plot(1:5, 1:5, main = "Base R Graphic")
  doc <- rword_dev_off(dev)
  expect_true(isTRUE(dev$closed))
  expect_output(print(dev), "<rword_device \\[closed\\]")
  expect_s3_class(doc, c("rword_doc", "RwordDoc"))

  doc <- rword_with_device(
    doc,
    "fig_base_with",
    {
      graphics::barplot(c(3, 5, 2), names.arg = c("A", "B", "C"))
    },
    width_in = 5,
    height_in = 3.5,
    dpi = 120,
    format = "png"
  )

  expected_bindings <- 2L
  if (requireNamespace("ggplot2", quietly = TRUE) && requireNamespace("svglite", quietly = TRUE)) {
    p <- ggplot2::ggplot(mtcars, ggplot2::aes(wt, mpg)) + ggplot2::geom_point()
    doc <- rword_with_device(
      doc,
      "fig_gg_svg",
      {
        print(p)
      },
      width_in = 6,
      height_in = 4,
      format = "svg"
    )
    expected_bindings <- 3L
  }

  st <- rword_stats(doc)
  expect_equal(st$bindings, expected_bindings)

  rword_save(doc, out_docx)
  entries <- utils::unzip(out_docx, list = TRUE)$Name
  expect_true(sum(grepl("^word/media/", entries)) >= expected_bindings)
})
