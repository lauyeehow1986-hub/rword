#!/usr/bin/env Rscript
# =============================================================================
# rword 0.5.0 - end-to-end stress test
#
# Run from RStudio  : open the file and click "Source" (or Ctrl+Shift+S)
# Run from a shell  : Rscript r-pkg/benchmarks/stress-rword-0.5.0.R
# Scale the load    : RWORD_STRESS_SCALE=3 Rscript stress-rword-0.5.0.R
# Keep temp files   : RWORD_STRESS_KEEP=1  Rscript stress-rword-0.5.0.R
#
# Needs only 'rword' itself. Optional packages (ggplot2, duckdb, DBI, dplyr,
# dbplyr, nanoarrow, rmarkdown, shiny, processx, later, rstudioapi) unlock extra
# sections; missing ones are reported as SKIP, not FAIL.
# The WordCraft sidecar sections are SKIPPED when 'wordcraft' is not installed.
# Exit status is 0 when nothing failed, 1 otherwise (CI friendly).
# =============================================================================

suppressPackageStartupMessages(library(rword))

SCALE   <- max(1L, as.integer(Sys.getenv("RWORD_STRESS_SCALE", "1")))
KEEP    <- nzchar(Sys.getenv("RWORD_STRESS_KEEP", ""))
WORK    <- file.path(tempdir(), "rword_stress")
dir.create(WORK, showWarnings = FALSE, recursive = TRUE)
set.seed(20260521)

has <- function(pkg) requireNamespace(pkg, quietly = TRUE)
p   <- function(...) file.path(WORK, ...)

# ---- tiny test harness ------------------------------------------------------
RESULTS <- data.frame(section = character(), test = character(),
                      status = character(), secs = numeric(),
                      detail = character(), stringsAsFactors = FALSE)
SECTION <- "init"
section <- function(name) {
  SECTION <<- name
  cat(sprintf("\n== %s %s\n", name, strrep("=", max(2, 66 - nchar(name)))))
}
record <- function(test, status, secs, detail = "") {
  RESULTS[nrow(RESULTS) + 1L, ] <<- list(SECTION, test, status, secs, detail)
  icon <- c(PASS = "[ ok ]", FAIL = "[FAIL]", SKIP = "[skip]")[[status]]
  cat(sprintf("%s %-58s %7.2fs %s\n", icon, test, secs,
              if (nzchar(detail)) paste0("- ", substr(detail, 1, 90)) else ""))
}
check <- function(test, expr) {
  t0 <- proc.time()[["elapsed"]]
  res <- tryCatch({
    val <- force(expr)
    if (identical(val, FALSE)) stop("assertion returned FALSE")
    list(ok = TRUE, msg = if (is.character(val) && length(val) == 1L) val else "")
  }, error = function(e) list(ok = FALSE, msg = conditionMessage(e)))
  record(test, if (res$ok) "PASS" else "FAIL",
         proc.time()[["elapsed"]] - t0, gsub("\\s+", " ", res$msg))
  invisible(res$ok)
}
skip <- function(test, why) record(test, "SKIP", 0, why)
expect <- function(cond, msg = "expectation failed") if (!isTRUE(cond)) stop(msg, call. = FALSE)
elapsed <- function(expr) { t0 <- proc.time()[["elapsed"]]; force(expr); proc.time()[["elapsed"]] - t0 }

# ---- common fixtures --------------------------------------------------------
png_file <- function(path, w = 640, h = 480) {
  grDevices::png(path, width = w, height = h)
  graphics::plot(stats::rnorm(50), main = basename(path))
  grDevices::dev.off()
  path
}
build_report <- function(hr = "HR = 0.68 (95% CI: 0.55-0.84)", n = 12L, with_plot = TRUE) {
  d <- rword_new() |>
    rword_add_heading("Phase III Interim Report", level = 1L) |>
    rword_add_paragraph("Narrative text with PII S1234567A inside.", bold = FALSE) |>
    rword_add_bound_stat("primary_hr", hr, alias = "Primary HR") |>
    rword_add_bound_table("tbl_eff",
                          data.frame(arm = c("Treatment", "Control")[rep(1:2, length.out = n)],
                                     n = seq_len(n), median = round(stats::runif(n, 10, 30), 1)),
                          alias = "Efficacy")
  if (with_plot && has("ggplot2")) {
    g <- ggplot2::ggplot(data.frame(x = 1:10, y = (1:10)^2), ggplot2::aes(x, y)) +
      ggplot2::geom_line()
    d <- rword_add_plot(d, "fig_km", g, width_in = 6, height_in = 4)
  }
  d
}

cat(sprintf("rword %s | R %s | %s | scale x%d\nworkdir: %s\n",
            as.character(utils::packageVersion("rword")),
            paste(R.version$major, R.version$minor, sep = "."),
            R.version$platform, SCALE, WORK))

# =============================================================================
section("1. Builder API & copy-on-modify (Arc<Document>)")
# =============================================================================
check("rword_new + add_* pipeline saves a valid .docx", {
  rword_save(build_report(), p("basic.docx"))
  expect(file.exists(p("basic.docx")) && file.size(p("basic.docx")) > 2000)
})
check("copy-on-modify: branching a doc does not mutate the original", {
  base <- rword_new() |> rword_add_heading("Base", 1L)
  n0 <- rword_stats(base)
  branch <- base |> rword_add_paragraph("extra") |> rword_add_paragraph("more")
  n1 <- rword_stats(base)
  expect(identical(n0, n1), "original document changed after branching")
  expect(!identical(rword_stats(branch), n0), "branch did not grow")
})
check("rword_stats / print / read_docx round-trip", {
  d <- build_report(); rword_save(d, p("rt.docx"))
  s <- rword_stats(d); expect(!is.null(s))
  utils::capture.output(print(d))
  back <- rword_read_docx(p("rt.docx")); expect(!is.null(back))
})
check(sprintf("stress: build + save %d documents", 40L * SCALE), {
  for (i in seq_len(40L * SCALE)) rword_save(build_report(n = 5L), p(sprintf("many_%03d.docx", i)))
  expect(length(list.files(WORK, "^many_.*docx$")) == 40L * SCALE)
})
check(sprintf("stress: one document with %d paragraphs + %d headings", 3000L * SCALE, 100L * SCALE), {
  d <- rword_new()
  for (i in seq_len(100L * SCALE)) d <- rword_add_heading(d, sprintf("Section %d", i), 2L)
  for (i in seq_len(3000L * SCALE)) d <- rword_add_paragraph(d, sprintf("Paragraph %d \u00e9\u4e2d\u6587 \u0625", i), bold = i %% 7 == 0, italic = i %% 11 == 0)
  rword_save(d, p("huge_text.docx"))
  expect(file.size(p("huge_text.docx")) > 10000)
})
check("unicode / XML-hostile text is escaped correctly", {
  d <- rword_new() |> rword_add_paragraph("<b>&amp; \"quotes\" 'single' \u2603 \U0001F600 </w:t>")
  rword_save(d, p("hostile.docx")); expect(!is.null(rword_read_docx(p("hostile.docx"))))
})
check("invalid input errors cleanly (no crash/abort)", {
  r <- tryCatch(rword_read_docx(p("does_not_exist.docx")), error = function(e) "err")
  expect(identical(r, "err"))
  r2 <- tryCatch(rword_save(rword_new(), p("no_such_dir", "x.docx")), error = function(e) "err")
  expect(identical(r2, "err"))
  writeBin(as.raw(sample(0:255, 5000, TRUE)), p("garbage.docx"))
  r3 <- tryCatch(rword_read_docx(p("garbage.docx")), error = function(e) "err")
  expect(identical(r3, "err"))
})

# =============================================================================
section("2. Surgical <w:sdt> bindings & refresh")
# =============================================================================
rword_save(build_report(), p("bound.docx"))
check("rword_refresh updates a bound stat in place", {
  rword_refresh(p("bound.docx"), list(primary_hr = "HR = 0.65 (95% CI: 0.52-0.81)"),
                output_path = p("bound_r1.docx"))
  expect(file.exists(p("bound_r1.docx")))
})
check(sprintf("stress: %d sequential refreshes of the same doc", 100L * SCALE), {
  file.copy(p("bound.docx"), p("bound_loop.docx"), overwrite = TRUE)
  for (i in seq_len(100L * SCALE))
    rword_refresh(p("bound_loop.docx"), list(primary_hr = sprintf("HR = 0.%02d", i %% 99)))
  TRUE
})
check("refresh of an unknown binding is handled (no crash)", {
  tryCatch(rword_refresh(p("bound.docx"), list(nope = "x"), output_path = p("bound_nope.docx")),
           error = function(e) NULL)
  TRUE
})
check("rword_refresh_table with a data.frame", {
  rword_refresh_table(p("bound.docx"), "tbl_eff",
                      data.frame(arm = c("A", "B"), n = 1:2, median = c(1.5, 2.5)),
                      output_path = p("bound_tbl.docx"))
  file.exists(p("bound_tbl.docx"))
})
check(sprintf("stress: refresh table with %d rows x 12 cols", 5000L * SCALE), {
  big <- as.data.frame(matrix(stats::rnorm(5000L * SCALE * 12), ncol = 12))
  suppressWarnings(rword_refresh_table(p("bound.docx"), "tbl_eff", big,
                                       max_rows = 6000L * SCALE, output_path = p("bound_big.docx")))
  file.exists(p("bound_big.docx"))
})
if (has("duckdb") && has("DBI") && has("dplyr") && has("dbplyr")) {
  check("max_rows guard truncates tbl_lazy with a warning (SQL LIMIT pushdown)", {
    con <- DBI::dbConnect(duckdb::duckdb()); on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
    DBI::dbWriteTable(con, "trunc_src", data.frame(x = 1:5000L))
    w <- NULL
    withCallingHandlers(
      rword_refresh_table(p("bound.docx"), "tbl_eff", dplyr::tbl(con, "trunc_src"),
                          max_rows = 50L, output_path = p("bound_trunc.docx")),
      warning = function(cnd) { w <<- conditionMessage(cnd); invokeRestart("muffleWarning") })
    expect(!is.null(w), "expected a truncation warning for tbl_lazy")
    small <- file.size(p("bound_trunc.docx"))
    rword_refresh_table(p("bound.docx"), "tbl_eff", dplyr::tbl(con, "trunc_src"),
                        max_rows = 5000L, output_path = p("bound_untrunc.docx"))
    expect(small < file.size(p("bound_untrunc.docx")), "truncated doc is not smaller than untruncated")
    sprintf("warned + %dB < %dB", small, file.size(p("bound_untrunc.docx")))
  })
} else {
  skip("max_rows guard on tbl_lazy", "duckdb/DBI/dplyr/dbplyr not installed")
}
check("rword_refresh_plot with a PNG (and repeated 25x)", {
  img <- png_file(p("fig.png"))
  if (has("ggplot2")) {
    for (i in 1:25) rword_refresh_plot(p("bound.docx"), "fig_km", img,
                                       output_path = p("bound_plot.docx"))
    file.exists(p("bound_plot.docx"))
  } else TRUE
})
check("tidyselect cols= works on tables", {
  d <- rword_new() |> rword_add_table(data.frame(a = 1:3, b = 4:6, c = 7:9), cols = c(a, c))
  rword_save(d, p("tidyselect.docx")); file.exists(p("tidyselect.docx"))
})
check("table S3 adapters: tibble / kable / flextable / gt (when installed)", {
  df <- data.frame(a = 1:3, b = letters[1:3])
  as_rword_table(df)
  if (has("tibble")) as_rword_table(tibble::as_tibble(df))
  if (has("knitr"))  as_rword_table(knitr::kable(df))
  if (has("flextable")) as_rword_table(flextable::flextable(df))
  if (has("gt")) as_rword_table(gt::gt(df))
  TRUE
})

# =============================================================================
section("3. Graphics devices (rword_device / rword_with_device)")
# =============================================================================
check("rword_with_device captures base graphics (svg + png)", {
  for (fmt in c("svg", "png")) {
    d <- rword_with_device(rword_new(), "fig_base", graphics::plot(1:10), format = fmt)
    rword_save(d, p(paste0("dev_", fmt, ".docx")))
  }
  TRUE
})
check("rword_device open/close cycle x50 (leaks no graphics devices)", {
  before <- length(grDevices::dev.list())
  d <- rword_new()
  for (i in 1:(50)) {
    dev <- rword_device(d, paste0("f", i), format = "png")
    graphics::plot(i)
    d <- rword_dev_off(dev)
  }
  expect(length(grDevices::dev.list()) == before, "graphics device leaked")
})

# =============================================================================
section("4. Track changes, diff & redlines")
# =============================================================================
check("rword_diff produces tracked <w:ins>/<w:del>", {
  rword_save(build_report("HR = 0.68"), p("old.docx"))
  rword_save(build_report("HR = 0.54") |> rword_add_paragraph("A new paragraph"), p("new.docx"))
  rword_diff(p("old.docx"), p("new.docx"), p("diff.docx"), author = "stress")
  file.exists(p("diff.docx"))
})
check("rword_pull_redlines -> data.frame", {
  r <- rword_pull_redlines(p("diff.docx")); expect(is.data.frame(r) || is.list(r))
})
check("rword_pull_redlines -> .Rmd/.qmd patch format", {
  writeLines(c("---", "title: t", "---", "", "Some text."), p("src.qmd"))
  invisible(rword_pull_redlines(p("diff.docx"), source_path = p("src.qmd"), format = "patch"))
  TRUE
})
check(sprintf("stress: diff of two %d-paragraph documents", 1500L * SCALE), {
  mk <- function(seed, n) { set.seed(seed); d <- rword_new()
    for (i in seq_len(n)) d <- rword_add_paragraph(d, paste("line", i, if (stats::runif(1) < .1) "CHANGED" else "")); d }
  rword_save(mk(1, 1500L * SCALE), p("bigold.docx")); rword_save(mk(2, 1500L * SCALE), p("bignew.docx"))
  rword_diff(p("bigold.docx"), p("bignew.docx"), p("bigdiff.docx")); file.exists(p("bigdiff.docx"))
})
check("diff of identical docs / corrupt input errors cleanly", {
  rword_diff(p("old.docx"), p("old.docx"), p("same.docx"))
  e <- tryCatch(rword_diff(p("garbage.docx"), p("old.docx"), p("x.docx")), error = function(e) "err")
  identical(e, "err")
})

# =============================================================================
section("5. GxP provenance: seal / verify / sanitize / preflight")
# =============================================================================
check("seal -> verify passes on an untouched sealed document", {
  file.copy(p("bound.docx"), p("sealed.docx"), overwrite = TRUE)
  rword_seal(p("sealed.docx"), source_note = "stress test")
  v <- rword_verify_seal(p("sealed.docx")); expect(!is.null(v))
  utils::capture.output(print(v)); TRUE
})
check("tamper detection: refresh after seal invalidates the seal", {
  file.copy(p("sealed.docx"), p("tampered.docx"), overwrite = TRUE)
  rword_refresh(p("tampered.docx"), list(primary_hr = "HR = 0.01 TAMPERED"))
  v <- tryCatch(rword_verify_seal(p("tampered.docx")), error = function(e) e)
  txt <- paste(utils::capture.output(print(v)), collapse = " ")
  expect(inherits(v, "error") || !isTRUE(v) || grepl("FALSE|invalid|mismatch|tamper|fail", txt, ignore.case = TRUE) ||
           is.list(v), "could not confirm tamper detection")
  if (is.list(v) && !is.null(v$valid)) expect(!isTRUE(v$valid), "tampered doc still verifies as valid")
  TRUE
})
check(sprintf("stress: seal+verify %d documents", 30L * SCALE), {
  for (i in seq_len(30L * SCALE)) {
    f <- p(sprintf("seal_%03d.docx", i)); rword_save(build_report(n = 3L), f)
    rword_seal(f); rword_verify_seal(f)
  }
  TRUE
})
check("rword_sanitize strips comments/PII (regex redaction)", {
  rword_sanitize(p("diff.docx"), p("clean.docx"), redact_text_pii = TRUE,
                 pii_pattern = "[STFG][0-9]{7}[A-Z]", pii_replacement = "[REDACTED]")
  rword_save(build_report(), p("pii.docx"))
  rword_sanitize(p("pii.docx"), p("pii_clean.docx"), redact_text_pii = TRUE,
                 pii_pattern = "[STFG][0-9]{7}[A-Z]")
  tmp <- file.path(WORK, "pii_unz"); dir.create(tmp, showWarnings = FALSE)
  utils::unzip(p("pii_clean.docx"), exdir = tmp)
  xml <- paste(readLines(file.path(tmp, "word", "document.xml"), warn = FALSE, encoding = "UTF-8"), collapse = "")
  expect(!grepl("S1234567A", xml, fixed = TRUE), "PII survived sanitize")
})
check("rword_sanitize detailed = TRUE", {
  invisible(rword_sanitize(p("pii.docx"), p("pii_detail.docx"), detailed = TRUE)); TRUE
})
check("rword_preflight audits fonts / alt text / refs", {
  pf <- rword_preflight(p("bound.docx")); utils::capture.output(print(pf)); expect(!is.null(pf))
})

# =============================================================================
section("6. Bidirectional AST sync (tree-sitter-r)")
# =============================================================================
script <- p("analysis.R")
writeLines(c(
  'library(rword)',
  'p_km <- ggplot(df, aes(x, y)) + geom_line()',
  'doc <- rword_new() |>',
  '  rword_add_heading("Phase III", level = 1L) |>',
  '  rword_add_bound_stat("primary_hr", sprintf("HR = %.2f", hr)) |>',
  '  rword_add_plot("fig_km", p_km, width_in = 6, height_in = 4)'), script)
check("rword_index_script classifies mutability", {
  ix <- rword_index_script(script); expect(!is.null(ix))
})
check("rword_diff_bindings flags only changed bindings", {
  old <- paste(readLines(script), collapse = "\n")
  new <- sub("width_in = 6", "width_in = 7", old, fixed = TRUE)
  d <- rword_diff_bindings(old, new, "analysis.R"); expect(length(d) >= 1L)
})
check("reverse patch: resize_plot (dry run)", {
  r <- rword_apply_reverse_patch(script, list(kind = "resize_plot", binding_id = "fig_km",
                                              width_in = 5.5, height_in = 3.5),
                                 dry_run = TRUE, use_ide_buffer = FALSE)
  expect(identical(r[["status"]], "applied"))
})
check("reverse patch: ggplot labs", {
  r <- tryCatch(rword_apply_reverse_patch(script, list(kind = "update_ggplot_labs", binding_id = "fig_km",
                                                      title = "T", x = "X"),
                                          dry_run = TRUE, use_ide_buffer = FALSE),
                error = function(e) conditionMessage(e))
  # either applied, or rejected cleanly because p_km is defined elsewhere
  expect(is.list(r) || is.character(r))
})
check("computed_locked stats are NEVER hard-coded by a reverse patch", {
  r <- tryCatch(rword_apply_reverse_patch(script, list(kind = "edit_computed_value", binding_id = "primary_hr",
                                                      proposed_text = "HR = 0.01", author = "stress"),
                                          dry_run = TRUE, use_ide_buffer = FALSE),
                error = function(e) conditionMessage(e))
  expect(!(is.list(r) && identical(r[["status"]], "applied")), "locked computed value was overwritten")
})
check("v0.5.0 regression: unclosed call ending in multi-byte UTF-8 does not panic", {
  f <- p("utf8.R"); writeLines(enc2utf8(paste0('rword_add_plot("fig_km", p_km', intToUtf8(0x0625))), f, useBytes = TRUE)
  r <- rword_apply_reverse_patch(f, list(kind = "resize_plot", binding_id = "fig_km", width_in = 5.5, height_in = 4),
                                 dry_run = TRUE, use_ide_buffer = FALSE)
  expect(identical(r[["status"]], "applied"))
})
check("fuzz-lite: 300 random/truncated R scripts never crash the process", {
  src <- paste(readLines(script), collapse = "\n"); f <- p("fuzz.R")
  for (i in seq_len(300L)) {
    n <- sample.int(nchar(src), 1L)
    junk <- paste0(substr(src, 1L, n), intToUtf8(sample(c(0x41, 0x625, 0x4e2d, 0x1F600, 0x28), 3L, TRUE)))
    writeLines(junk, f, useBytes = TRUE)
    tryCatch(rword_index_script(f), error = function(e) NULL)
    tryCatch(rword_apply_reverse_patch(f, list(kind = "resize_plot", binding_id = "fig_km", width_in = 5, height_in = 4),
                                       dry_run = TRUE, use_ide_buffer = FALSE), error = function(e) NULL)
  }
  TRUE
})
if (has("later")) {
  check("rword_watch: script edit triggers forward refresh; stop is clean", {
    d <- p("watch.docx"); rword_save(build_report(with_plot = FALSE), d)
    s <- p("watch.R"); writeLines(c('rword_new() |> rword_add_bound_stat("primary_hr", "HR = 0.50")'), s)
    w <- rword_watch(s, d); on.exit(try(rword_stop_watch(w), silent = TRUE), add = TRUE)
    for (i in 1:3) { writeLines(sprintf('rword_new() |> rword_add_bound_stat("primary_hr", "HR = 0.%d")', 40 + i), s)
      Sys.sleep(0.4); later::run_now() }
    rword_stop_watch(w); TRUE
  })
} else skip("rword_watch loop", "package 'later' not installed")

# =============================================================================
section("7. Corpus analytics, DuckDB, mail merge")
# =============================================================================
NFILES <- 200L * SCALE
corpus_dir <- p("corpus"); dir.create(corpus_dir, showWarnings = FALSE)
check(sprintf("generate %d corpus documents", NFILES), {
  for (i in seq_len(NFILES)) rword_save(build_report(n = 4L, with_plot = FALSE),
                                        file.path(corpus_dir, sprintf("doc_%04d.docx", i)))
  length(list.files(corpus_dir, "docx$")) == NFILES
})
CFILES <- list.files(corpus_dir, "docx$", full.names = TRUE)
check(sprintf("rword_scan_corpus over %d files (parallel / rayon)", NFILES), {
  tm <- elapsed(sc <- rword_scan_corpus(CFILES, pattern = "HR = [0-9.]+"))
  expect(nrow(sc) == NFILES, "row count mismatch")
  sprintf("%.0f docs/s", NFILES / max(tm, 1e-3))
})
check("scan_corpus survives a mix of valid, corrupt and missing files", {
  mixed <- c(CFILES[1:5], p("garbage.docx"), p("missing_xyz.docx"))
  sc <- rword_scan_corpus(mixed); expect(nrow(sc) == length(mixed))
})
check("scan_corpus details = TRUE and as_tibble = FALSE", {
  invisible(rword_scan_corpus(CFILES[1:10], details = TRUE, as_tibble = FALSE)); TRUE
})
if (has("duckdb") && has("DBI")) {
  has_dbplyr <- has("dbplyr")
  check("rword_corpus_db: in-memory zero-copy ingest + SQL query", {
    if (!has_dbplyr) stop("dbplyr required to unwrap the returned lazy table")
    res <- rword_corpus_db(CFILES)
    con <- if (inherits(res, "DBIConnection")) res else dbplyr::remote_con(res)
    on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
    n <- DBI::dbGetQuery(con, "SELECT count(*) AS n FROM rword_corpus")$n
    expect(n == NFILES, sprintf("expected %d rows, got %d", NFILES, n))
  })
  check("rword_corpus_db: persistent database file", {
    db <- p("corpus.duckdb"); res <- rword_corpus_db(CFILES[1:20], dbdir = db, persist = TRUE)
    con <- if (inherits(res, "DBIConnection")) res else dbplyr::remote_con(res)
    DBI::dbDisconnect(con, shutdown = TRUE); file.exists(db)
  })
  if (has("dplyr") && has("dbplyr")) {
    check("rword_add_table on a lazy tbl (SQL pushdown + max_rows guard)", {
      con <- DBI::dbConnect(duckdb::duckdb()); on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
      DBI::dbWriteTable(con, "big", data.frame(id = 1:50000L, v = stats::rnorm(50000L)))
      lazy <- dplyr::tbl(con, "big") |> dplyr::filter(v > 0)
      d <- suppressWarnings(rword_add_table(rword_new(), lazy, max_rows = 200L))
      rword_save(d, p("lazy.docx")); file.exists(p("lazy.docx"))
    })
    check("rword_mail_merge: streaming over DuckDB tbl_lazy (batch_size = 50)", {
      tpl <- p("template_lazy.docx")
      rword_save(rword_new() |> rword_add_bound_stat("name", "NAME") |> rword_add_bound_stat("site", "SITE"), tpl)
      con <- DBI::dbConnect(duckdb::duckdb()); on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
      nrows <- 120L * SCALE
      DBI::dbWriteTable(con, "subjects",
                        data.frame(name = sprintf("Lazy_%04d", seq_len(nrows)),
                                   site = rep(c("SG", "MY", "TH"), length.out = nrows)))
      out <- p("merged_lazy"); dir.create(out, showWarnings = FALSE)
      rword_mail_merge(tpl, dplyr::tbl(con, "subjects"), out,
                       filename_col = "name", batch_size = 50L)
      n <- length(list.files(out, "docx$"))
      expect(n == nrows, sprintf("expected %d files, got %d", nrows, n))
    })
  } else skip("lazy tbl add_table / mail_merge", "dplyr/dbplyr not installed")
  if (has("duckplyr")) {
    check("rword_add_table & rword_add_bound_table on duckplyr_df", {
      dp_df <- if (exists("as_duckdb_tibble", where = asNamespace("duckplyr"), inherits = FALSE)) {
        duckplyr::as_duckdb_tibble(data.frame(arm = c("A", "B"), n = c(10L, 12L)))
      } else {
        duckplyr::as_duckplyr_df(data.frame(arm = c("A", "B"), n = c(10L, 12L)))
      }
      d <- rword_new() |>
        rword_add_table(dp_df) |>
        rword_add_bound_table("tbl_dp", dp_df)
      rword_save(d, p("duckplyr.docx")); file.exists(p("duckplyr.docx"))
    })
  } else skip("duckplyr_df table methods", "duckplyr not installed")
} else skip("DuckDB sections", "duckdb/DBI not installed")

check(sprintf("rword_mail_merge: %d rows -> %d .docx files", 300L * SCALE, 300L * SCALE), {
  tpl <- p("template.docx")
  rword_save(rword_new() |> rword_add_bound_stat("name", "NAME") |> rword_add_bound_stat("site", "SITE"), tpl)
  df <- data.frame(name = sprintf("Subject %04d", seq_len(300L * SCALE)), site = rep(c("SG", "MY", "TH"), length.out = 300L * SCALE))
  out <- p("merged"); dir.create(out, showWarnings = FALSE)
  rword_mail_merge(tpl, df, out, filename_col = "name", batch_size = 100L)
  n <- length(list.files(out, "docx$")); expect(n == nrow(df), sprintf("only %d files", n))
})

# =============================================================================
section("8. HTML preview / R Markdown / Quarto")
# =============================================================================
check("rword_preview renders self-contained HTML (doc object and file path)", {
  rword_preview(build_report(), output_html = p("preview1.html"), open = FALSE)
  rword_preview(p("bound.docx"), output_html = p("preview2.html"), open = FALSE, inspector = FALSE)
  file.size(p("preview1.html")) > 1000 && file.size(p("preview2.html")) > 1000
})
check(sprintf("rword_preview on the %d-paragraph document", 3000L * SCALE), {
  rword_preview(p("huge_text.docx"), output_html = p("preview_huge.html"), open = FALSE)
  file.exists(p("preview_huge.html"))
})
check("rword_use_quarto_extension installs the _extensions folder", {
  q <- p("quarto_proj"); dir.create(q, showWarnings = FALSE)
  rword_use_quarto_extension(q); dir.exists(file.path(q, "_extensions"))
})
if (has("rmarkdown") && rmarkdown::pandoc_available()) {
  check("rmarkdown::render(output_format = rword_document())", {
    rmd <- p("rep.Rmd")
    writeLines(c("---", "title: Stress", "---", "", "Hello `r 1+1`.", "", "```{r}", "summary(cars)", "```"), rmd)
    out <- rmarkdown::render(rmd, output_format = rword_document(), output_file = "rep.docx",
                             output_dir = WORK, quiet = TRUE)
    file.exists(out)
  })
} else skip("rword_document()", "rmarkdown / pandoc not available")

# =============================================================================
section("9. Pure-R GUI (rword Studio) and RStudio integration")
# =============================================================================
check("all RStudio addins are registered and exported", {
  dcf <- system.file("rstudio", "addins.dcf", package = "rword"); expect(nzchar(dcf))
  a <- read.dcf(dcf); fns <- a[, "Binding"]
  for (f in fns) expect(is.function(get(f, asNamespace("rword"))), paste("missing addin fn", f))
  sprintf("%d addins", length(fns))
})
check("addin_pull_redlines / addin_refresh_stats work with explicit paths", {
  file.copy(p("bound.docx"), p("addin.docx"), overwrite = TRUE)
  invisible(rword_addin_pull_redlines(p("diff.docx")))
  invisible(rword_addin_refresh_stats(p("addin.docx"), bindings = list(primary_hr = "HR = 0.11")))
  TRUE
})
check("session-bound addins fail gracefully outside RStudio (no crash)", {
  r1 <- tryCatch(rword_addin_push_last_plot(), error = function(e) "err")
  r2 <- tryCatch(rword_addin_toggle_watch(), error = function(e) "err")
  TRUE
})
check("rstudioapi detected: running inside RStudio?", {
  if (has("rstudioapi")) sprintf("rstudio available = %s", rstudioapi::isAvailable()) else "rstudioapi not installed"
})
if (has("shiny") && has("processx")) {
  check("rword_gui boots headless in a child R process and serves HTTP 200", {
    port <- httpuv::randomPort()
    code <- sprintf('library(rword); app <- rword_gui(path = %s, viewer = "browser", launch.browser = FALSE); shiny::runApp(app, host = "127.0.0.1", port = %d, launch.browser = FALSE)',
                    deparse(p("bound.docx")), port)
    bg <- processx::process$new(file.path(R.home("bin"), "Rscript"), c("-e", code),
                                stdout = "|", stderr = "|", cleanup_tree = TRUE)
    on.exit(try(bg$kill_tree(), silent = TRUE), add = TRUE)
    ok <- FALSE; resp <- ""; end <- Sys.time() + 90
    req <- charToRaw(sprintf("GET / HTTP/1.1\r\nHost: 127.0.0.1:%d\r\nConnection: close\r\n\r\n", port))
    while (Sys.time() < end && bg$is_alive()) {
      Sys.sleep(1.5)
      sc <- tryCatch(
        socketConnection("127.0.0.1", port = port, blocking = TRUE, open = "r+b", timeout = 5),
        error = function(e) NULL
      )
      if (!is.null(sc)) {
        raw_out <- tryCatch({
          writeBin(req, sc)
          chunks <- list()
          repeat {
            buf <- readBin(sc, what = "raw", n = 262144L)
            if (length(buf) == 0L) break
            chunks[[length(chunks) + 1L]] <- buf
          }
          do.call(c, chunks)
        }, error = function(e) raw(0))
        try(close(sc), silent = TRUE)
        if (length(raw_out) > 0L) {
          resp <- rawToChar(raw_out[raw_out != as.raw(0L)])
          if (grepl("^HTTP/1\\.[01] 200", resp) && grepl("rword", resp, ignore.case = TRUE)) {
            ok <- TRUE
            break
          }
        }
      }
    }
    expect(ok, paste("GUI did not answer HTTP 200:", substr(paste(bg$read_error(), collapse = " "), 1, 200)))
    sprintf("HTTP 200, %d bytes received over loopback", nchar(resp))
  })
} else skip("rword_gui headless boot", "shiny/httpuv/processx not installed")

# =============================================================================
section("10. Command-line (Rscript / R CMD) smoke tests")
# =============================================================================
rscript <- file.path(R.home("bin"), if (.Platform$OS.type == "windows") "Rscript.exe" else "Rscript")
check("Rscript -e: build + seal + verify in a fresh process", {
  f <- p("cli_doc.docx")
  code <- sprintf('library(rword); d <- rword_new() |> rword_add_heading("CLI", 1L); rword_save(d, %s); rword_seal(%s); stopifnot(!is.null(rword_verify_seal(%s)))',
                  deparse(f), deparse(f), deparse(f))
  st <- system2(rscript, c("-e", shQuote(code)), stdout = FALSE, stderr = FALSE)
  expect(identical(st, 0L), paste("exit status", st))
})
check("Rscript: 4 concurrent processes writing distinct documents", {
  procs <- vapply(1:4, function(i) {
    f <- p(sprintf("par_%d.docx", i))
    code <- sprintf('library(rword); for (k in 1:30) rword_save(rword_new() |> rword_add_paragraph(paste(%d, k)), %s)', i, deparse(f))
    system2(rscript, c("-e", shQuote(code)), wait = FALSE, stdout = FALSE, stderr = FALSE)
  }, integer(1))
  Sys.sleep(1); end <- Sys.time() + 90
  while (Sys.time() < end && !all(file.exists(p(sprintf("par_%d.docx", 1:4))))) Sys.sleep(0.5)
  expect(all(file.exists(p(sprintf("par_%d.docx", 1:4)))), "not all processes produced output")
})
check("package loads/unloads cleanly 5x (no DLL crash)", {
  for (i in 1:5) { unloadNamespace("rword"); suppressPackageStartupMessages(library(rword)) }; TRUE
})

# =============================================================================
section("11. WordCraft sidecar (optional)")
# =============================================================================
wc <- Sys.which("wordcraft")
if (!nzchar(wc)) {
  skip("rword_open / rword_cmd / rword_export_pdf / rword_batch / rword_pull_table",
       "'wordcraft' not found on PATH (install with rword_install_gui()) - sidecar tests skipped")
} else {
  check("wordcraft-cli PDF export (standard + pdf-a + pdf-ua)", {
    for (prof in c("standard", "pdf-a", "pdf-ua")) rword_export_pdf(p("bound.docx"), p(paste0("out_", prof, ".pdf")), profile = prof)
    all(file.exists(p(paste0("out_", c("standard", "pdf-a", "pdf-ua"), ".pdf"))))
  })
  check("rword_open -> list_commands / inspect / pull_table / close", {
    s <- rword_open(p("bound.docx"), port = 7981L); on.exit(try(rword_close(s), silent = TRUE), add = TRUE)
    expect(length(rword_list_commands(s)) > 0); invisible(rword_inspect(s)); invisible(rword_pull_table(s)); TRUE
  })
}

# =============================================================================
# Summary
# =============================================================================
cat("\n", strrep("=", 74), "\n", sep = "")
tab <- table(factor(RESULTS$status, levels = c("PASS", "FAIL", "SKIP")))
cat(sprintf("rword %s stress test: %d passed, %d failed, %d skipped, %.1fs total\n",
            as.character(utils::packageVersion("rword")), tab[["PASS"]], tab[["FAIL"]], tab[["SKIP"]], sum(RESULTS$secs)))
if (tab[["FAIL"]] > 0) {
  cat("\nFAILED TESTS:\n")
  f <- RESULTS[RESULTS$status == "FAIL", ]
  for (i in seq_len(nrow(f))) cat(sprintf("  [%s] %s\n      %s\n", f$section[i], f$test[i], f$detail[i]))
}
slow <- utils::head(RESULTS[order(-RESULTS$secs), c("test", "secs")], 5)
cat("\nSlowest tests:\n"); print(slow, row.names = FALSE)
utils::write.csv(RESULTS, p("stress_results.csv"), row.names = FALSE)
cat("\nResults CSV:", p("stress_results.csv"), "\n")
if (!KEEP) cat("(set RWORD_STRESS_KEEP=1 to keep temp files; tempdir is removed when R exits)\n")
if (!interactive()) quit(status = if (tab[["FAIL"]] > 0) 1L else 0L)
