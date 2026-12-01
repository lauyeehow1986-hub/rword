#!/usr/bin/env Rscript
# Comparative R Benchmarks: rword vs. officer & docxtractr
# Measures latency, throughput, speedup, and R heap allocation using bench::mark().

if (!requireNamespace("rword", quietly = TRUE)) {
  stop("Package 'rword' must be installed or loaded before running benches/r_benchmark.R.", call. = FALSE)
}
if (!requireNamespace("bench", quietly = TRUE)) {
  stop("Package 'bench' is required to run benches/r_benchmark.R.", call. = FALSE)
}
if (!requireNamespace("officer", quietly = TRUE)) {
  stop("Package 'officer' is required to run comparative benchmarks in benches/r_benchmark.R.", call. = FALSE)
}

has_docxtractr <- requireNamespace("docxtractr", quietly = TRUE)

suppressPackageStartupMessages({
  library(rword)
  library(bench)
  library(officer)
})

work_dir <- tempfile("rword_r_bench_")
dir.create(work_dir, recursive = TRUE, showWarnings = FALSE)
on.exit(unlink(work_dir, recursive = TRUE, force = TRUE), add = TRUE)

cat("=== Generating synthetic ~500-page .docx and 1,000-file .docx corpus ===\n")

# 1. Build a ~500-page .docx (~5,000 structured paragraphs + 25 SDT bindings + 50 tables)
# Seed from officer::read_docx() so standard word/settings.xml & styles.xml exist for all engines.
seed_docx <- file.path(work_dir, "seed.docx")
print(officer::read_docx(), target = seed_docx)

big_docx <- file.path(work_dir, "synthetic_500pp.docx")
doc_500 <- rword_read_docx(seed_docx) |>
  rword_add_heading("Synthetic 500-Page Clinical Study Report", level = 1L)

para_template <- paste(
  "Section %04d: Randomized Phase III clinical trial interim efficacy and safety narrative.",
  "Primary endpoint hazard ratio, confidence intervals, and longitudinal censoring assumptions",
  "are monitored alongside medical writer commentary and protocol deviation logs across centers."
)

sample_tbl <- data.frame(
  Endpoint = c("OS", "PFS", "ORR", "DoR"),
  Estimate = c("0.72", "0.68", "48.2%", "11.4 mo"),
  CI_95 = c("0.58-0.89", "0.54-0.85", "41.0-55.4%", "9.1-13.8 mo"),
  P_Value = c("0.0021", "0.0008", "0.0045", "0.0110"),
  stringsAsFactors = FALSE
)

n_sections <- 25L
paras_per_section <- 200L
for (s in seq_len(n_sections)) {
  rword_add_heading(doc_500, sprintf("Chapter %02d: Subgroup Analysis", s), level = 2L)
  rword_add_bound_stat(
    doc_500,
    binding_id = sprintf("stat_%02d", s),
    text = sprintf("HR = 0.%02d (p = 0.00%d)", 60L + (s %% 30L), (s %% 9L) + 1L),
    alias = sprintf("Subgroup %02d Stat", s)
  )
  for (p in seq_len(paras_per_section)) {
    rword_add_paragraph(doc_500, sprintf(para_template, (s - 1L) * paras_per_section + p))
  }
  rword_add_table(doc_500, sample_tbl)
  rword_add_bound_table(doc_500, binding_id = sprintf("tbl_%02d", s), df = sample_tbl)
}

rword_save(doc_500, big_docx)
big_stats <- rword_stats(doc_500)
cat(sprintf(
  "500-page fixture: %s (%.2f MB, paragraphs=%d, tables=%d, bindings=%d, est_pages=%d)\n",
  basename(big_docx),
  file.info(big_docx)$size / (1024 * 1024),
  big_stats$paragraphs,
  big_stats$tables,
  big_stats$bindings,
  big_stats$pages
))

# 2. Build a 1,000-file .docx corpus in tempdir()
corpus_dir <- file.path(work_dir, "corpus_1000")
dir.create(corpus_dir, recursive = TRUE, showWarnings = FALSE)
n_corpus <- 1000L
corpus_files <- file.path(corpus_dir, sprintf("study_%04d.docx", seq_len(n_corpus)))

n_templates <- 10L
template_files <- file.path(work_dir, sprintf("tpl_%02d.docx", seq_len(n_templates)))
for (k in seq_len(n_templates)) {
  tdoc <- rword_read_docx(seed_docx) |>
    rword_add_heading(sprintf("Cohort Study Report Template %02d", k), level = 1L) |>
    rword_add_paragraph(sprintf(
      "Interim efficacy readout for cohort %02d: primary endpoint HR = 0.%02d (95%% CI 0.55-0.88).",
      k, 65L + k
    )) |>
    rword_add_bound_stat(
      binding_id = "primary_hr",
      text = sprintf("HR = 0.%02d", 65L + k),
      alias = "Primary HR"
    ) |>
    rword_add_bound_table("efficacy_tbl", sample_tbl)
  rword_save(tdoc, template_files[[k]])
}

for (i in seq_len(n_corpus)) {
  tpl_idx <- ((i - 1L) %% n_templates) + 1L
  ok <- file.copy(template_files[[tpl_idx]], corpus_files[[i]], overwrite = TRUE)
  if (!isTRUE(ok)) {
    stop("Failed to populate synthetic corpus file: ", corpus_files[[i]], call. = FALSE)
  }
}
cat(sprintf("Corpus fixture: %d .docx files created in %s\n\n", length(corpus_files), corpus_dir))

# 3. Verify structural equivalence before timing
cat("=== Verifying structural equivalence ===\n")
rword_doc_check <- rword_read_docx(big_docx)
rword_check_stats <- rword_stats(rword_doc_check)
officer_doc_check <- officer::read_docx(big_docx)
officer_summary_check <- officer::docx_summary(officer_doc_check)
officer_tbl_count <- sum(
  officer_summary_check$content_type == "table cell" &
    !is.na(officer_summary_check$is_header) &
    officer_summary_check$is_header &
    officer_summary_check$cell_id == 1L
)

if (rword_check_stats$tables != officer_tbl_count) {
  stop(sprintf(
    "Table count mismatch: rword=%d vs officer=%d",
    rword_check_stats$tables,
    officer_tbl_count
  ), call. = FALSE)
}
if (has_docxtractr) {
  dx_doc_check <- docxtractr::read_docx(big_docx)
  dx_tbl_count <- docxtractr::docx_tbl_count(dx_doc_check)
  if (rword_check_stats$tables != dx_tbl_count) {
    stop(sprintf(
      "Table count mismatch: rword=%d vs docxtractr=%d",
      rword_check_stats$tables,
      dx_tbl_count
    ), call. = FALSE)
  }
}
cat(sprintf("Verified table count equivalence on 500-page doc: %d tables\n\n", rword_check_stats$tables))

# 4. Helper to format bench::mark results with speedup factor vs officer
format_bench_table <- function(bm, baseline_label) {
  df <- data.frame(
    benchmark = as.character(bm$expression),
    median_ms = as.numeric(bm$median) * 1000,
    ops_per_sec = as.numeric(bm$`itr/sec`),
    mem_alloc_bytes = as.numeric(bm$mem_alloc),
    stringsAsFactors = FALSE
  )
  base_idx <- which(df$benchmark == baseline_label)
  base_ms <- if (length(base_idx) == 1L) df$median_ms[[base_idx]] else NA_real_
  df$speedup_vs_officer <- if (is.na(base_ms)) NA_real_ else round(base_ms / df$median_ms, 2)
  df$median_ms <- round(df$median_ms, 2)
  df$ops_per_sec <- round(df$ops_per_sec, 2)
  df$mem_alloc_kb <- round(df$mem_alloc_bytes / 1024, 1)
  df[, c("benchmark", "median_ms", "ops_per_sec", "speedup_vs_officer", "mem_alloc_kb")]
}

# Benchmark A: Read ~500-page .docx
cat("=== Benchmark A: Read ~500-page .docx ===\n")
bm_read <- if (has_docxtractr) {
  bench::mark(
    rword_read_docx = {
      d <- rword::rword_read_docx(big_docx)
      rword::rword_stats(d)
    },
    officer_read_summary = {
      d <- officer::read_docx(big_docx)
      officer::docx_summary(d)
    },
    docxtractr_read_tbls = {
      d <- docxtractr::read_docx(big_docx)
      docxtractr::docx_extract_all_tbls(d)
    },
    iterations = 3L,
    check = FALSE
  )
} else {
  bench::mark(
    rword_read_docx = {
      d <- rword::rword_read_docx(big_docx)
      rword::rword_stats(d)
    },
    officer_read_summary = {
      d <- officer::read_docx(big_docx)
      officer::docx_summary(d)
    },
    iterations = 3L,
    check = FALSE
  )
}
print(format_bench_table(bm_read, "officer_read_summary"), row.names = FALSE)
cat("\n")

# Benchmark B: Surgical <w:sdt> refresh vs officer full read-replace-write on ~500-page .docx
cat("=== Benchmark B: Surgical <w:sdt> refresh vs. officer round-trip (~500-page .docx) ===\n")
refresh_updates <- as.list(sprintf("HR = 0.%02d (updated)", 50L + seq_len(n_sections)))
names(refresh_updates) <- sprintf("stat_%02d", seq_len(n_sections))
out_rword <- file.path(work_dir, "refreshed_rword.docx")
out_officer <- file.path(work_dir, "refreshed_officer.docx")

matched_check <- rword::rword_refresh(big_docx, bindings = refresh_updates, output_path = out_rword)
if (!identical(as.integer(matched_check), n_sections)) {
  stop(sprintf("Expected %d refreshed SDTs, got %d", n_sections, matched_check), call. = FALSE)
}

bm_refresh <- bench::mark(
  rword_refresh = rword::rword_refresh(big_docx, bindings = refresh_updates, output_path = out_rword),
  officer_replace_write = {
    od <- officer::read_docx(big_docx)
    od <- officer::body_replace_all_text(od, "HR = 0.61", "HR = 0.51 (updated)", only_at_cursor = FALSE)
    print(od, target = out_officer)
  },
  iterations = 3L,
  check = FALSE
)
print(format_bench_table(bm_refresh, "officer_replace_write"), row.names = FALSE)
cat("\n")

# Benchmark C: 1,000-file .docx corpus scan
cat("=== Benchmark C: 1,000-file .docx corpus scan ===\n")
rword_corpus_res <- rword::rword_scan_corpus(corpus_files, pattern = "HR = 0\\.[0-9]+", details = TRUE)
if (nrow(rword_corpus_res$rows) != n_corpus || !all(rword_corpus_res$rows$ok)) {
  stop("rword_scan_corpus() did not cleanly scan all 1,000 files.", call. = FALSE)
}

bm_corpus <- if (has_docxtractr) {
  bench::mark(
    rword_scan_corpus = rword::rword_scan_corpus(corpus_files, pattern = "HR = 0\\.[0-9]+", details = TRUE),
    officer_seq_scan = lapply(corpus_files, function(f) officer::docx_summary(officer::read_docx(f))),
    docxtractr_seq_scan = lapply(corpus_files, function(f) docxtractr::docx_extract_all_tbls(docxtractr::read_docx(f))),
    iterations = 2L,
    check = FALSE
  )
} else {
  bench::mark(
    rword_scan_corpus = rword::rword_scan_corpus(corpus_files, pattern = "HR = 0\\.[0-9]+", details = TRUE),
    officer_seq_scan = lapply(corpus_files, function(f) officer::docx_summary(officer::read_docx(f))),
    iterations = 2L,
    check = FALSE
  )
}
print(format_bench_table(bm_corpus, "officer_seq_scan"), row.names = FALSE)
cat("\nAll benchmarks and structural equivalence checks completed successfully.\n")
