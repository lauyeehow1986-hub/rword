#!/usr/bin/env Rscript
# =============================================================================
# rword CRAN policy guardrail & autofix script
#
# Usage:
#   Rscript scripts/cran-autofix.R --check   # verify only (default, CI gate)
#   Rscript scripts/cran-autofix.R --fix     # normalize LF, roxygen2, cargo fmt, then verify
# =============================================================================

args <- commandArgs(trailingOnly = TRUE)
do_fix <- "--fix" %in% args

find_repo_root <- function() {
  cmd_args <- commandArgs(trailingOnly = FALSE)
  file_arg <- grep("^--file=", cmd_args, value = TRUE)
  if (length(file_arg) > 0L) {
    script_path <- normalizePath(sub("^--file=", "", file_arg[[1L]]), winslash = "/", mustWork = FALSE)
    return(normalizePath(file.path(dirname(script_path), ".."), winslash = "/", mustWork = TRUE))
  }
  normalizePath(".", winslash = "/", mustWork = TRUE)
}

root <- find_repo_root()
pkg_dir <- file.path(root, "r-pkg")
stopifnot(dir.exists(pkg_dir), file.exists(file.path(pkg_dir, "DESCRIPTION")))

failures <- character()
add_failure <- function(gate, msg) {
  failures <<- c(failures, sprintf("[%s] %s", gate, msg))
}

# ---- Autofix stage (--fix) --------------------------------------------------
lf_targets <- unique(c(
  list.files(file.path(pkg_dir, "R"), pattern = "\\.R$", full.names = TRUE),
  list.files(file.path(pkg_dir, "tests", "testthat"), pattern = "\\.R$", full.names = TRUE),
  list.files(file.path(pkg_dir, "vignettes"), pattern = "\\.Rmd$", full.names = TRUE),
  file.path(pkg_dir, "src", "Makevars"),
  file.path(pkg_dir, "src", "Makevars.win"),
  file.path(pkg_dir, "configure"),
  file.path(pkg_dir, "configure.win"),
  file.path(pkg_dir, "cleanup"),
  list.files(file.path(root, "scripts"), pattern = "\\.(R|sh)$", full.names = TRUE)
))
lf_targets <- lf_targets[file.exists(lf_targets)]

if (do_fix) {
  cat("==> [fix] Normalizing CRLF -> LF...\n")
  fixed_lf <- 0L
  for (p in lf_targets) {
    raw <- readBin(p, what = "raw", n = file.info(p)$size)
    if (any(raw == as.raw(13L))) {
      cleaned <- raw[raw != as.raw(13L)]
      writeBin(cleaned, p)
      fixed_lf <- fixed_lf + 1L
    }
  }
  cat(sprintf("    Normalized %d file(s).\n", fixed_lf))

  if (requireNamespace("roxygen2", quietly = TRUE)) {
    cat("==> [fix] Running roxygen2::roxygenise('r-pkg', load_code = roxygen2::load_source)...\n")
    old_wd <- setwd(root)
    on.exit(setwd(old_wd), add = TRUE)
    roxygen2::roxygenise(pkg_dir, load_code = roxygen2::load_source)
  } else {
    cat("==> [fix] Skipping roxygen2 (not installed).\n")
  }

  cargo_bin <- Sys.which("cargo")
  if (nzchar(cargo_bin)) {
    cat("==> [fix] Running cargo fmt --all...\n")
    old_wd <- setwd(root)
    on.exit(setwd(old_wd), add = TRUE)
    rc <- system2(cargo_bin, c("fmt", "--all"))
    if (!identical(as.integer(rc), 0L)) {
      add_failure("cargo-fmt", sprintf("cargo fmt --all exited with status %d", rc))
    }
  } else {
    cat("==> [fix] Skipping cargo fmt (cargo not on PATH).\n")
  }
}

# ---- Gate 1: DESCRIPTION Title & Acronyms -----------------------------------
cat("==> [1/6] Checking DESCRIPTION metadata and acronym explanations...\n")
dcf <- read.dcf(file.path(pkg_dir, "DESCRIPTION"))
title <- trimws(gsub("\\s+", " ", dcf[1L, "Title"]))
if (nchar(title) >= 65L) {
  add_failure("DESCRIPTION", sprintf("Title is %d chars (must be < 65): %s", nchar(title), title))
}
if (grepl("\\.$", title)) {
  add_failure("DESCRIPTION", "Title must not end with a period.")
}
desc <- gsub("\\s+", " ", dcf[1L, "Description"])
# Remove single-quoted tokens (e.g., 'ooxmlsdk', 'w:sdt', 'RStudio') and parenthesized expansions (e.g., (OOXML), (SHA-256))
desc_stripped <- gsub("'[^']*'", " ", desc)
desc_stripped <- gsub("\\([A-Z0-9-]+\\)", " ", desc_stripped)
matches <- gregexpr("\\b[A-Z]{2,}(?:-[0-9]+)?\\b", desc_stripped, perl = TRUE)
tokens <- unique(unlist(regmatches(desc_stripped, matches)))
tokens <- tokens[nzchar(tokens)]
if (length(tokens) > 0L) {
  add_failure("DESCRIPTION", sprintf("Unexplained acronym(s) in Description: %s", paste(tokens, collapse = ", ")))
}

# ---- Gate 2: AST check for cat() / print() outside S3 print/format/summary --
cat("==> [2/6] Checking R/*.R AST for unsuppressible cat()/print() calls...\n")
has_direct_console_call <- function(expr, fname, file_base) {
  hits <- character()
  walk <- function(node) {
    if (missing(node) || is.null(node)) return()
    if (is.call(node)) {
      head_expr <- node[[1L]]
      fn_name <- if (is.symbol(head_expr)) as.character(head_expr) else ""
      if (fn_name == "cat") {
        hits <<- c(hits, "cat()")
      } else if (fn_name == "print") {
        # Allow print(plot) in R/plots.R where print() draws ggplot2/grid objects to a graphics device.
        is_plot_render <- (file_base == "plots.R") &&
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

r_files <- list.files(file.path(pkg_dir, "R"), pattern = "\\.R$", full.names = TRUE)
for (rf in r_files) {
  exprs <- parse(rf, keep.source = FALSE)
  fb <- basename(rf)
  for (ex in exprs) {
    if (is.call(ex) && as.character(ex[[1L]]) %in% c("<-", "=") && length(ex) == 3L) {
      lhs <- ex[[2L]]
      rhs <- ex[[3L]]
      if (is.symbol(lhs) && is.call(rhs) && identical(as.character(rhs[[1L]]), "function")) {
        fname <- as.character(lhs)
        if (grepl("^(print|format|summary)\\.", fname)) next
        hits <- has_direct_console_call(rhs[[3L]], fname, fb)
        if (length(hits) > 0L) {
          add_failure("console-io", sprintf("%s (%s) uses %s outside print/format/summary method", fb, fname, paste(hits, collapse = ", ")))
        }
      }
    }
  }
}

# ---- Gate 3: Exported function default write paths --------------------------
cat("==> [3/6] Checking exported functions for default home/getwd write paths...\n")
ns_lines <- readLines(file.path(pkg_dir, "NAMESPACE"), warn = FALSE)
exported <- sub("^export\\(([^)]+)\\)$", "\\1", grep("^export\\(", ns_lines, value = TRUE))
exported <- gsub("['\"]", "", exported)

bad_default_reason <- function(arg_expr) {
  if (missing(arg_expr) || identical(arg_expr, quote(expr = )) || is.symbol(arg_expr)) {
    return(NULL)
  }
  txt <- paste(deparse(arg_expr), collapse = " ")
  if (grepl("R_user_dir|getwd\\s*\\(", txt)) {
    return(sprintf("unsafe default expression '%s'", txt))
  }
  if (is.character(arg_expr) && length(arg_expr) == 1L && arg_expr %in% c(".", "~")) {
    return(sprintf("unsafe default path '%s'", arg_expr))
  }
  NULL
}

for (rf in r_files) {
  exprs <- parse(rf, keep.source = FALSE)
  fb <- basename(rf)
  for (ex in exprs) {
    if (is.call(ex) && as.character(ex[[1L]]) %in% c("<-", "=") && length(ex) == 3L) {
      lhs <- ex[[2L]]
      rhs <- ex[[3L]]
      if (is.symbol(lhs) && is.call(rhs) && identical(as.character(rhs[[1L]]), "function")) {
        fname <- as.character(lhs)
        if (!(fname %in% exported)) next
        fmls <- rhs[[2L]]
        if (is.null(fmls)) next
        for (nm in names(fmls)) {
          # Skip literal sentinel/display args that are not file paths
          val <- fmls[[nm]]
          if (nm %in% c("dir", "dest_dir", "path", "output_path", "output_dir", "output_pdf", "output_html", "script_path", "dbdir", "mirror_dir")) {
            reason <- bad_default_reason(val)
            if (!is.null(reason)) {
              add_failure("default-path", sprintf("%s (%s$%s) has %s", fb, fname, nm, reason))
            }
          } else {
            txt <- tryCatch(paste(deparse(val), collapse = " "), error = function(e) "")
            if (grepl("R_user_dir|getwd\\s*\\(", txt)) {
              add_failure("default-path", sprintf("%s (%s$%s) references home/getwd default: %s", fb, fname, nm, txt))
            }
          }
        }
      }
    }
  }
}

# ---- Gate 4: r-pkg/README.md relative file URIs -----------------------------
cat("==> [4/6] Checking r-pkg/README.md for invalid or build-ignored relative URIs...\n")
readme_path <- file.path(pkg_dir, "README.md")
buildignore_path <- file.path(pkg_dir, ".Rbuildignore")
if (file.exists(readme_path)) {
  rm_text <- paste(readLines(readme_path, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  bi_patterns <- if (file.exists(buildignore_path)) {
    bi <- readLines(buildignore_path, warn = FALSE)
    bi[nzchar(trimws(bi))]
  } else character()
  m <- gregexpr("\\]\\(([^)\\s]+)\\)", rm_text, perl = TRUE)
  links <- regmatches(rm_text, m)[[1L]]
  for (lnk in links) {
    target <- sub("^\\]\\(([^)\\s]+)\\)$", "\\1", lnk, perl = TRUE)
    if (grepl("^(https?://|mailto:|#)", target, ignore.case = TRUE)) next
    target_clean <- sub("#.*$", "", target)
    full_target <- file.path(pkg_dir, target_clean)
    if (!file.exists(full_target)) {
      add_failure("README-URI", sprintf("Relative link does not exist under r-pkg/: %s", target))
    } else if (any(vapply(bi_patterns, function(pat) grepl(pat, target_clean, ignore.case = TRUE), logical(1L)))) {
      add_failure("README-URI", sprintf("Relative link is excluded by r-pkg/.Rbuildignore: %s", target))
    }
  }
}

# ---- Gate 5: LF line endings ------------------------------------------------
cat("==> [5/6] Checking LF line endings...\n")
for (p in lf_targets) {
  raw <- readBin(p, what = "raw", n = file.info(p)$size)
  if (any(raw == as.raw(13L))) {
    rel <- sub(paste0("^", gsub("\\\\", "/", root), "/"), "", gsub("\\\\", "/", p))
    add_failure("line-endings", sprintf("CRLF detected in %s (run with --fix)", rel))
  }
}

# ---- Gate 6: Spelling check (if installed) ----------------------------------
cat("==> [6/6] Checking spelling...\n")
if (requireNamespace("spelling", quietly = TRUE)) {
  spell_res <- spelling::spell_check_package(pkg_dir)
  if (nrow(spell_res) > 0L) {
    add_failure("spelling", sprintf("%d unknown word(s): %s", nrow(spell_res), paste(spell_res$word, collapse = ", ")))
  }
} else {
  cat("    Skipping spelling check (package 'spelling' not installed).\n")
}

if (length(failures) > 0L) {
  cat("\nCRAN POLICY CHECK FAILED:\n", file = stderr())
  for (f in failures) cat("  - ", f, "\n", sep = "", file = stderr())
  quit(status = 1L)
}

cat("\nALL CRAN POLICY CHECKS PASSED\n")
quit(status = 0L)
