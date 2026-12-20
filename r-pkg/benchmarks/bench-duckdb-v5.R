#!/usr/bin/env Rscript
# Reproducible v0.5.0 Benchmarks:
#   Suite A: rword_corpus_db() zero-copy nanoarrow + DuckDB vs. rword_scan_corpus() + DBI::dbWriteTable()
#   Suite B: Out-of-core streaming rword_mail_merge() (tbl_lazy) vs. eager dplyr::collect()

required_pkgs <- c("rword", "bench", "DBI", "duckdb", "dplyr", "dbplyr", "nanoarrow")
missing_pkgs <- required_pkgs[!vapply(required_pkgs, requireNamespace, logical(1L), quietly = TRUE)]
if (length(missing_pkgs) > 0L) {
  stop(
    paste0(
      "Missing required package(s) for r-pkg/benchmarks/bench-duckdb-v5.R: ",
      paste(missing_pkgs, collapse = ", "),
      ".\nInstall CRAN dependencies with:\n",
      "  install.packages(c(\"bench\", \"DBI\", \"duckdb\", \"dplyr\", \"dbplyr\", \"nanoarrow\"))\n",
      "and install 'rword' via:\n",
      "  R CMD INSTALL --no-multiarch r-pkg"
    ),
    call. = FALSE
  )
}

suppressPackageStartupMessages({
  library(rword)
  library(bench)
  library(DBI)
  library(duckdb)
  library(dplyr)
  library(dbplyr)
  library(nanoarrow)
})

parse_positive_int_env <- function(var_name, default_val) {
  raw <- Sys.getenv(var_name, unset = "")
  if (!nzchar(raw)) {
    return(as.integer(default_val))
  }
  val <- suppressWarnings(as.integer(raw))
  if (length(val) != 1L || is.na(val) || val < 1L) {
    stop(
      sprintf("Environment variable %s must be a positive integer (>= 1), got '%s'.", var_name, raw),
      call. = FALSE
    )
  }
  val
}

read_docx_xml <- function(docx_path) {
  con <- unz(docx_path, "word/document.xml")
  on.exit(close(con), add = TRUE)
  paste(readLines(con, warn = FALSE), collapse = "\n")
}

main <- function() {
  N_CORPUS <- parse_positive_int_env("RWORD_BENCH_CORPUS", 1000L)
  N_MERGE <- parse_positive_int_env("RWORD_BENCH_MERGE_ROWS", 10000L)
  BATCH_SIZE <- parse_positive_int_env("RWORD_BENCH_BATCH_SIZE", 500L)

  work_dir <- tempfile("rword_v5_bench_")
  dir.create(work_dir, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(work_dir, recursive = TRUE, force = TRUE), add = TRUE)

  cat("=== rword v0.5.0 DuckDB, nanoarrow & Streaming Mail Merge Benchmarks ===\n")
  cat(sprintf(
    "Config: N_CORPUS=%d, N_MERGE=%d, BATCH_SIZE=%d | R=%s | OS=%s\n\n",
    N_CORPUS,
    N_MERGE,
    BATCH_SIZE,
    R.version.string,
    Sys.info()[["sysname"]]
  ))

  # -------------------------------------------------------------------------
  # Suite A: rword_corpus_db() zero-copy nanoarrow + DuckDB vs. dbWriteTable()
  # -------------------------------------------------------------------------
  cat(sprintf("=== Suite A: Generating %d-file .docx corpus across 10 templates ===\n", N_CORPUS))

  corpus_dir <- file.path(work_dir, "corpus")
  dir.create(corpus_dir, recursive = TRUE, showWarnings = FALSE)

  sample_tbl <- data.frame(
    Endpoint = c("OS", "PFS", "ORR", "DoR"),
    Estimate = c("0.72", "0.68", "48.2%", "11.4 mo"),
    CI_95 = c("0.58-0.89", "0.54-0.85", "41.0-55.4%", "9.1-13.8 mo"),
    P_Value = c("0.0021", "0.0008", "0.0045", "0.0110"),
    stringsAsFactors = FALSE
  )

  n_templates <- 10L
  template_files <- file.path(work_dir, sprintf("corpus_tpl_%02d.docx", seq_len(n_templates)))
  for (k in seq_len(n_templates)) {
    tdoc <- rword::rword_new() |>
      rword::rword_add_heading(sprintf("Cohort Study Report Template %02d", k), level = 1L) |>
      rword::rword_add_bound_stat(
        binding_id = "primary_hr",
        text = sprintf("HR = 0.%02d (95%% CI 0.55-0.88)", 65L + k),
        alias = "Primary HR"
      ) |>
      rword::rword_add_bound_table(
        binding_id = "efficacy_tbl",
        data = sample_tbl,
        alias = "Efficacy Summary"
      )
    rword::rword_save(tdoc, template_files[[k]])
  }

  corpus_files <- file.path(corpus_dir, sprintf("study_%04d.docx", seq_len(N_CORPUS)))
  for (i in seq_len(N_CORPUS)) {
    tpl_idx <- ((i - 1L) %% n_templates) + 1L
    ok <- file.copy(template_files[[tpl_idx]], corpus_files[[i]], overwrite = TRUE)
    if (!isTRUE(ok)) {
      stop(sprintf("Failed to populate synthetic corpus file: %s", corpus_files[[i]]), call. = FALSE)
    }
  }

  hr_pattern <- "HR = 0\\.[0-9]+"
  db_file <- file.path(work_dir, "corpus_persist.duckdb")

  run_corpus_arrow_mem <- function() {
    tbl <- rword::rword_corpus_db(
      paths = corpus_files,
      pattern = hr_pattern,
      dbdir = ":memory:",
      persist = FALSE
    )
    con <- dbplyr::remote_con(tbl)
    on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
    tbl |>
      dplyr::summarise(
        n_docs = dplyr::n(),
        total_hits = sum(regex_hits, na.rm = TRUE)
      ) |>
      dplyr::collect()
  }

  run_corpus_arrow_persist <- function() {
    unlink(c(db_file, paste0(db_file, ".wal")), force = TRUE)
    tbl <- rword::rword_corpus_db(
      paths = corpus_files,
      pattern = hr_pattern,
      dbdir = db_file,
      persist = TRUE
    )
    con <- dbplyr::remote_con(tbl)
    on.exit({
      DBI::dbDisconnect(con, shutdown = TRUE)
      unlink(c(db_file, paste0(db_file, ".wal")), force = TRUE)
    }, add = TRUE)
    tbl |>
      dplyr::summarise(
        n_docs = dplyr::n(),
        total_hits = sum(regex_hits, na.rm = TRUE)
      ) |>
      dplyr::collect()
  }

  run_corpus_baseline_dbwritetable <- function() {
    df <- rword:::.normalize_corpus_for_duckdb(
      rword::rword_scan_corpus(
        paths = corpus_files,
        pattern = hr_pattern,
        as_tibble = TRUE
      )
    )
    con <- DBI::dbConnect(duckdb::duckdb())
    on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
    DBI::dbWriteTable(con, "rword_corpus", df, overwrite = TRUE)
    DBI::dbGetQuery(
      con,
      "SELECT COUNT(*) AS n_docs, SUM(regex_hits) AS total_hits FROM rword_corpus"
    )
  }

  validate_corpus_summary <- function(res_df, label) {
    n_docs <- as.integer(res_df$n_docs[[1L]])
    total_hits <- as.integer(res_df$total_hits[[1L]])
    if (!identical(n_docs, N_CORPUS) || !identical(total_hits, N_CORPUS)) {
      stop(
        sprintf(
          "Suite A equivalence check failed for '%s': expected n_docs=%d, total_hits=%d; got n_docs=%d, total_hits=%d",
          label, N_CORPUS, N_CORPUS, n_docs, total_hits
        ),
        call. = FALSE
      )
    }
  }

  cat("Validating Suite A result equivalence...\n")
  validate_corpus_summary(run_corpus_arrow_mem(), "rword_corpus_db_arrow_mem")
  validate_corpus_summary(run_corpus_arrow_persist(), "rword_corpus_db_arrow_persist")
  validate_corpus_summary(run_corpus_baseline_dbwritetable(), "baseline_scan_dbWriteTable")
  cat(sprintf("Verified equivalence across all 3 Suite A modes: n_docs=%d, total_hits=%d\n\n", N_CORPUS, N_CORPUS))

  bm_suite_a <- bench::mark(
    rword_corpus_db_arrow_mem = run_corpus_arrow_mem(),
    rword_corpus_db_arrow_persist = run_corpus_arrow_persist(),
    baseline_scan_dbWriteTable = run_corpus_baseline_dbwritetable(),
    iterations = 3L,
    check = FALSE
  )

  format_suite_a_table <- function(bm) {
    df <- data.frame(
      benchmark = as.character(bm$expression),
      median_ms = as.numeric(bm$median) * 1000,
      ops_per_sec = as.numeric(bm$`itr/sec`),
      mem_alloc_kb = as.numeric(bm$mem_alloc) / 1024,
      stringsAsFactors = FALSE
    )
    base_idx <- which(df$benchmark == "baseline_scan_dbWriteTable")
    base_ms <- if (length(base_idx) == 1L) df$median_ms[[base_idx]] else NA_real_
    df$speedup_vs_dbWriteTable <- if (is.na(base_ms)) NA_real_ else round(base_ms / df$median_ms, 2)
    df$median_ms <- round(df$median_ms, 2)
    df$ops_per_sec <- round(df$ops_per_sec, 2)
    df$mem_alloc_kb <- round(df$mem_alloc_kb, 1)
    df[, c("benchmark", "median_ms", "ops_per_sec", "mem_alloc_kb", "speedup_vs_dbWriteTable")]
  }

  tbl_a <- format_suite_a_table(bm_suite_a)
  cat(sprintf("=== Suite A Results (%d .docx files, 3 iterations) ===\n", N_CORPUS))
  print(tbl_a, row.names = FALSE)
  cat("\n")

  # -------------------------------------------------------------------------
  # Suite B: Out-of-core streaming rword_mail_merge() (10,000 rows)
  # -------------------------------------------------------------------------
  cat(sprintf("=== Suite B: Out-of-core streaming rword_mail_merge() (%d rows, batch_size=%d) ===\n", N_MERGE, BATCH_SIZE))

  tpl_docx <- file.path(work_dir, "mail_merge_template.docx")
  rword::rword_new() |>
    rword::rword_add_heading("Clinical Site Enrollment & Efficacy Report", level = 1L) |>
    rword::rword_add_bound_stat("site_id", "SITE-00000", alias = "Site ID") |>
    rword::rword_add_bound_stat("enrolled_n", "0", alias = "Enrolled N") |>
    rword::rword_add_bound_stat("cohort_arm", "Control", alias = "Cohort Arm") |>
    rword::rword_add_bound_stat("primary_hr", "HR = 1.00", alias = "Primary HR") |>
    rword::rword_save(tpl_docx)

  merge_con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(merge_con, shutdown = TRUE), add = TRUE)

  arms <- c("Treatment_A", "Treatment_B", "Control")
  merge_df <- data.frame(
    site_id = sprintf("SITE-%05d", seq_len(N_MERGE)),
    enrolled_n = 20L + ((seq_len(N_MERGE) - 1L) %% 250L),
    cohort_arm = arms[((seq_len(N_MERGE) - 1L) %% length(arms)) + 1L],
    primary_hr = sprintf("HR = 0.%02d", 60L + ((seq_len(N_MERGE) - 1L) %% 30L)),
    notes = sprintf("Ignored narrative note row %d", seq_len(N_MERGE)),
    stringsAsFactors = FALSE
  )
  DBI::dbWriteTable(merge_con, "merge_10k", merge_df, overwrite = TRUE)
  lazy_tbl <- dplyr::tbl(merge_con, "merge_10k")

  out_dir_stream <- file.path(work_dir, "merge_out_stream")
  out_dir_eager <- file.path(work_dir, "merge_out_eager")

  verify_merge_output <- function(res, expected_rows, label) {
    actual_rows <- if (is.data.frame(res)) as.integer(nrow(res)) else -1L
    if (!is.data.frame(res) || !identical(actual_rows, as.integer(expected_rows))) {
      stop(
        sprintf("Suite B row count mismatch for '%s': expected %d, got %d", label, expected_rows, actual_rows),
        call. = FALSE
      )
    }
    if (!all(res$matched_bindings == 4L)) {
      stop(sprintf("Suite B expected matched_bindings == 4L for all rows in '%s'.", label), call. = FALSE)
    }
    spot_idx <- unique(c(1L, max(1L, expected_rows %/% 2L), expected_rows))
    for (idx in spot_idx) {
      out_file <- res$output_path[[idx]]
      if (!file.exists(out_file)) {
        stop(sprintf("Suite B missing generated .docx file: %s", out_file), call. = FALSE)
      }
      xml <- read_docx_xml(out_file)
      expected_site <- sprintf("SITE-%05d", idx)
      if (!grepl(expected_site, xml, fixed = TRUE)) {
        stop(
          sprintf("Suite B XML spot-check failed for %s: missing '%s'", out_file, expected_site),
          call. = FALSE
        )
      }
    }
    doc_check <- rword::rword_read_docx(res$output_path[[1L]])
    doc_stats <- rword::rword_stats(doc_check)
    if (!identical(as.integer(doc_stats$bindings), 4L)) {
      stop(
        sprintf("Suite B rword_read_docx() check failed for '%s': expected 4 bindings, got %d", label, doc_stats$bindings),
        call. = FALSE
      )
    }
  }

  unlink(out_dir_stream, recursive = TRUE, force = TRUE)
  stream_box <- new.env(parent = emptyenv())
  bm_stream <- bench::mark(
    streaming_tbl_lazy = {
      stream_box$res <- rword::rword_mail_merge(
        template_docx = tpl_docx,
        data_df = lazy_tbl,
        output_dir = out_dir_stream,
        prefix = "mm_",
        cols = c(site_id, enrolled_n, cohort_arm, primary_hr),
        batch_size = BATCH_SIZE
      )
    },
    iterations = 1L,
    check = FALSE
  )
  verify_merge_output(stream_box$res, expected_rows = N_MERGE, label = "streaming_tbl_lazy")
  unlink(out_dir_stream, recursive = TRUE, force = TRUE)

  unlink(out_dir_eager, recursive = TRUE, force = TRUE)
  eager_box <- new.env(parent = emptyenv())
  bm_eager <- bench::mark(
    eager_data_frame = {
      df_all <- dplyr::collect(lazy_tbl)
      eager_box$res <- rword::rword_mail_merge(
        template_docx = tpl_docx,
        data_df = df_all,
        output_dir = out_dir_eager,
        prefix = "mm_",
        cols = c(site_id, enrolled_n, cohort_arm, primary_hr)
      )
    },
    iterations = 1L,
    check = FALSE
  )
  verify_merge_output(eager_box$res, expected_rows = N_MERGE, label = "eager_data_frame")
  unlink(out_dir_eager, recursive = TRUE, force = TRUE)

  cat(sprintf("Verified Suite B integrity for both runs (%d rows, 4 bound SDTs each, XML + rword_read_docx()).\n\n", N_MERGE))

  format_suite_b_table <- function(bm_list) {
    rows <- lapply(bm_list, function(bm) {
      med_s <- as.numeric(bm$median)
      data.frame(
        benchmark = as.character(bm$expression),
        median_ms = med_s * 1000,
        median_s = med_s,
        rows_per_sec = N_MERGE / med_s,
        mem_alloc_mb = as.numeric(bm$mem_alloc) / (1024 * 1024),
        stringsAsFactors = FALSE
      )
    })
    df <- do.call(rbind, rows)
    eager_idx <- which(df$benchmark == "eager_data_frame")
    eager_ms <- if (length(eager_idx) == 1L) df$median_ms[[eager_idx]] else NA_real_
    df$speedup_vs_eager <- if (is.na(eager_ms)) NA_real_ else round(eager_ms / df$median_ms, 2)
    df$median_ms <- round(df$median_ms, 2)
    df$median_s <- round(df$median_s, 2)
    df$rows_per_sec <- round(df$rows_per_sec, 1)
    df$mem_alloc_mb <- round(df$mem_alloc_mb, 2)
    df[, c("benchmark", "median_ms", "median_s", "rows_per_sec", "mem_alloc_mb", "speedup_vs_eager")]
  }

  tbl_b <- format_suite_b_table(list(bm_stream, bm_eager))
  cat(sprintf("=== Suite B Results (%d rows, batch_size=%d, 1 iteration) ===\n", N_MERGE, BATCH_SIZE))
  print(tbl_b, row.names = FALSE)
  cat("\n")

  # -------------------------------------------------------------------------
  # Copy-pasteable Markdown Summary for README.md / r-pkg/README.md
  # -------------------------------------------------------------------------
  cat("=== Copy-Pasteable Markdown Summary (README.md / r-pkg/README.md) ===\n\n")

  cat(sprintf("#### Suite A: `rword_corpus_db()` Zero-Copy `nanoarrow` + DuckDB (%d `.docx` files)\n\n", N_CORPUS))
  cat("| Benchmark | Median (ms) | Ops/sec | R Heap Alloc (KB) | Speedup vs. `dbWriteTable()` |\n")
  cat("|---|---:|---:|---:|---:|\n")
  for (i in seq_len(nrow(tbl_a))) {
    cat(sprintf(
      "| `%s` | %.2f | %.2f | %.1f | %.2fx |\n",
      tbl_a$benchmark[[i]],
      tbl_a$median_ms[[i]],
      tbl_a$ops_per_sec[[i]],
      tbl_a$mem_alloc_kb[[i]],
      tbl_a$speedup_vs_dbWriteTable[[i]]
    ))
  }
  cat("\n")

  cat(sprintf("#### Suite B: Out-of-Core Streaming `rword_mail_merge()` (%d rows, `batch_size = %d`)\n\n", N_MERGE, BATCH_SIZE))
  cat("| Benchmark | Median (ms) | Median (s) | Rows/sec | R Heap Alloc (MB) | Speedup vs. Eager |\n")
  cat("|---|---:|---:|---:|---:|---:|\n")
  for (i in seq_len(nrow(tbl_b))) {
    cat(sprintf(
      "| `%s` | %.2f | %.2f | %.1f | %.2f | %.2fx |\n",
      tbl_b$benchmark[[i]],
      tbl_b$median_ms[[i]],
      tbl_b$median_s[[i]],
      tbl_b$rows_per_sec[[i]],
      tbl_b$mem_alloc_mb[[i]],
      tbl_b$speedup_vs_eager[[i]]
    ))
  }
  cat("\nAll v0.5.0 DuckDB, nanoarrow, and streaming mail merge benchmarks completed successfully.\n")
  invisible(list(suite_a = tbl_a, suite_b = tbl_b))
}

main()
