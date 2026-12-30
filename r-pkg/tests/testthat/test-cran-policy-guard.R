test_that("DESCRIPTION has short period-free Title and explains all acronyms", {
  desc_path <- system.file("DESCRIPTION", package = "rword")
  if (!nzchar(desc_path) || !file.exists(desc_path)) {
    desc_path <- testthat::test_path("..", "..", "DESCRIPTION")
  }
  expect_true(file.exists(desc_path))

  dcf <- read.dcf(desc_path)
  title <- trimws(gsub("\\s+", " ", dcf[1L, "Title"]))
  expect_lt(nchar(title), 65L)
  expect_false(grepl("\\.$", title))

  desc <- gsub("\\s+", " ", dcf[1L, "Description"])
  desc_stripped <- gsub("'[^']*'", " ", desc)
  desc_stripped <- gsub("\\([A-Z0-9-]+\\)", " ", desc_stripped)
  m <- gregexpr("\\b[A-Z]{2,}(?:-[0-9]+)?\\b", desc_stripped, perl = TRUE)
  tokens <- unique(unlist(regmatches(desc_stripped, m)))
  tokens <- tokens[nzchar(tokens)]
  expect_length(tokens, 0L)
})

test_that("exported functions have no default home/getwd write paths", {
  ns <- asNamespace("rword")
  path_args <- c(
    "dir", "dest_dir", "path", "output_path", "output_dir",
    "output_pdf", "output_html", "script_path", "dbdir", "mirror_dir"
  )
  offenders <- character()
  for (fn_name in getNamespaceExports("rword")) {
    fn <- get(fn_name, envir = ns, inherits = FALSE)
    if (!is.function(fn)) next
    fmls <- formals(fn)
    if (is.null(fmls)) next
    for (nm in names(fmls)) {
      val <- fmls[[nm]]
      if (missing(val) || identical(val, quote(expr = )) || is.symbol(val)) next
      txt <- tryCatch(paste(deparse(val), collapse = " "), error = function(e) "")
      if (grepl("R_user_dir|getwd\\s*\\(", txt)) {
        offenders <- c(offenders, sprintf("%s$%s = %s", fn_name, nm, txt))
      } else if (nm %in% path_args && is.character(val) && length(val) == 1L && val %in% c(".", "~")) {
        offenders <- c(offenders, sprintf("%s$%s = '%s'", fn_name, nm, val))
      }
    }
  }
  expect_length(offenders, 0L)
})

test_that("exported non-print/format/summary functions do not emit unsuppressible cat()/print()", {
  ns <- asNamespace("rword")
  find_console_calls <- function(expr, fn_name) {
    hits <- character()
    walk <- function(node) {
      if (missing(node) || is.null(node)) return()
      if (is.call(node)) {
        head_expr <- node[[1L]]
        nm <- if (is.symbol(head_expr)) as.character(head_expr) else ""
        if (nm == "cat") {
          hits <<- c(hits, "cat()")
        } else if (nm == "print") {
          is_plot_render <- (fn_name %in% c("rword_add_plot", "rword_send_plot")) &&
            length(node) >= 2L &&
            is.symbol(node[[2L]]) &&
            identical(as.character(node[[2L]]), "plot")
          if (!is_plot_render) {
            hits <<- c(hits, "print()")
          }
        }
        for (i in seq_along(node)) {
          el <- node[[i]]
          if (!missing(el)) walk(el)
        }
      } else if (is.pairlist(node)) {
        for (i in seq_along(node)) {
          el <- node[[i]]
          if (!missing(el)) walk(el)
        }
      }
    }
    walk(expr)
    unique(hits)
  }

  offenders <- character()
  for (fn_name in getNamespaceExports("rword")) {
    if (grepl("^(print|format|summary)\\.", fn_name)) next
    fn <- get(fn_name, envir = ns, inherits = FALSE)
    if (!is.function(fn)) next
    hits <- find_console_calls(body(fn), fn_name)
    if (length(hits) > 0L) {
      offenders <- c(offenders, sprintf("%s: %s", fn_name, paste(hits, collapse = ", ")))
    }
  }
  expect_length(offenders, 0L)
})
