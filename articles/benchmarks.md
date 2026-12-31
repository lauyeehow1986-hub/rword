# Performance Benchmarks: rword vs. officer and docxtractr

`rword` compiles its OOXML (`rword-ooxml`), parallel corpus analytics
(`rword-analytics`), and incremental R AST sync (`rword-sync`) engines
to native Rust machine code via `extendr`. This vignette summarizes how
the Rust benchmark suite (`criterion`) and the R comparison suite
([`bench::mark`](https://bench.r-lib.org/reference/mark.html)) are
structured and runs a lightweight, CRAN-safe demonstration inside
[`tempdir()`](https://rdrr.io/r/base/tempfile.html).

## 1. Benchmark Architecture

The repository includes two complementary benchmark layers:

1.  **Rust `criterion` micro- and throughput benchmarks**
    (`cargo bench`):
    - `crates/rword-ooxml/benches/ooxml_bench.rs`: `read_docx()`,
      `parse_document_xml()`, surgical `<w:sdt>` text/table binding
      refresh, Track Changes / comment extraction
      (`extract_redlines()`), and SHA-256 provenance sealing
      (`seal_package()`, `verify_package_seal()`).
    - `crates/rword-analytics/benches/analytics_bench.rs`: parallel
      `rayon` corpus scanning (`scan_corpus_parallel()` and
      `scan_corpus_columnar()`) over 100-file and 1,000-file `.docx`
      corpora.
    - `crates/rword-sync/benches/sync_bench.rs`: `tree-sitter-r` AST
      indexing (`index_r_script()`), incremental dirty-binding diffing
      (`diff_dirty_bindings()`), and reverse
      [`ggplot2::labs()`](https://ggplot2.tidyverse.org/reference/labs.html)
      / plot-resize AST patching (`apply_viewer_mutation()`).
2.  **R end-to-end comparative harness** (`benches/r_benchmark.R`):
    - Compares
      [`rword_read_docx()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_read_docx.md),
      [`rword_refresh()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_refresh.md),
      and
      [`rword_scan_corpus()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_scan_corpus.md)
      against `officer` and `docxtractr` on a synthetic ~500-page
      `.docx` and a 1,000-file `.docx` corpus using
      [`bench::mark()`](https://bench.r-lib.org/reference/mark.html).

## 2. Lightweight In-Vignette Smoke Timing

To keep `R CMD check` fast (\< 5 seconds) and completely self-contained,
this vignette generates a small 20-document corpus inside
[`tempdir()`](https://rdrr.io/r/base/tempfile.html), measures surgical
`<w:sdt>` refresh and parallel corpus scanning, and cleans up
immediately afterward.

[`library`](https://rdrr.io/r/base/library.html)`(`[`rword`](https://lauyeehow1986-hub.github.io/rword/)`)`` `` ``bench_dir`` ``<-`` `[`tempfile`](https://rdrr.io/r/base/tempfile.html)`(``"rword_vig_bench_"``)`` `[`dir.create`](https://rdrr.io/r/base/files2.html)`(``bench_dir``, recursive ``=`` ``TRUE``, showWarnings ``=`` ``FALSE``)`` `` ``tbl`` ``<-`` `[`data.frame`](https://rdrr.io/r/base/data.frame.html)`(`` `` Endpoint ``=`` `[`c`](https://rdrr.io/r/base/c.html)`(``"OS"``, ``"PFS"``)``,`` `` HR ``=`` `[`c`](https://rdrr.io/r/base/c.html)`(``"0.72"``, ``"0.68"``)``,`` `` stringsAsFactors ``=`` ``FALSE`` ``)`` `` ``tpl_docx`` ``<-`` `[`file.path`](https://rdrr.io/r/base/file.path.html)`(``bench_dir``, ``"template.docx"``)`` ``doc`` ``<-`` `[`rword_new`](https://lauyeehow1986-hub.github.io/rword/reference/rword_new.md)`(``)`` ``|>`` `` `[`rword_add_heading`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_heading.md)`(``"Benchmark Fixture"``, level ``=`` ``1L``)`` ``|>`` `` `[`rword_add_paragraph`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_paragraph.md)`(``"Medical writer prose stays intact across refreshes."``)`` ``|>`` `` `[`rword_add_bound_stat`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_bound_stat.md)`(``"primary_hr"``, ``"HR = 0.72"``, alias ``=`` ``"Primary HR"``)`` ``|>`` `` `[`rword_add_bound_table`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_bound_table.md)`(``"efficacy_tbl"``, ``tbl``)`` `[`rword_save`](https://lauyeehow1986-hub.github.io/rword/reference/rword_save.md)`(``doc``, ``tpl_docx``)`` `` ``refreshed_docx`` ``<-`` `[`file.path`](https://rdrr.io/r/base/file.path.html)`(``bench_dir``, ``"refreshed.docx"``)`` ``refresh_time`` ``<-`` `[`system.time`](https://rdrr.io/r/base/system.time.html)`(``{`` `` ``matched`` ``<-`` `[`rword_refresh`](https://lauyeehow1986-hub.github.io/rword/reference/rword_refresh.md)`(`` `` ``tpl_docx``,`` `` bindings ``=`` `[`list`](https://rdrr.io/r/base/list.html)`(``primary_hr ``=`` ``"HR = 0.68 (p = 0.0005)"``)``,`` `` output_path ``=`` ``refreshed_docx`` `` ``)`` ``}``)`` ``matched`` ``#> [1] 1`` ``refresh_time``[[``"elapsed"``]``]`` ``#> [1] 0.01`` `` ``corpus_dir`` ``<-`` `[`file.path`](https://rdrr.io/r/base/file.path.html)`(``bench_dir``, ``"corpus_20"``)`` `[`dir.create`](https://rdrr.io/r/base/files2.html)`(``corpus_dir``, recursive ``=`` ``TRUE``, showWarnings ``=`` ``FALSE``)`` ``corpus_paths`` ``<-`` `[`file.path`](https://rdrr.io/r/base/file.path.html)`(``corpus_dir``, `[`sprintf`](https://rdrr.io/r/base/sprintf.html)`(``"doc_%02d.docx"``, `[`seq_len`](https://rdrr.io/r/base/seq.html)`(``20L``)``)``)`` `[`invisible`](https://rdrr.io/r/base/invisible.html)`(`[`vapply`](https://rdrr.io/r/base/lapply.html)`(``corpus_paths``, ``function``(``p``)`` `[`file.copy`](https://rdrr.io/r/base/files.html)`(``refreshed_docx``, ``p``, overwrite ``=`` ``TRUE``)``, `[`logical`](https://rdrr.io/r/base/logical.html)`(``1L``)``)``)`` `` ``scan_time`` ``<-`` `[`system.time`](https://rdrr.io/r/base/system.time.html)`(``{`` `` ``scan_df`` ``<-`` `[`rword_scan_corpus`](https://lauyeehow1986-hub.github.io/rword/reference/rword_scan_corpus.md)`(``corpus_paths``, pattern ``=`` ``"HR = 0\\.[0-9]+"``)`` ``}``)`` `[`nrow`](https://rdrr.io/r/base/nrow.html)`(``scan_df``)`` ``#> [1] 20`` `[`all`](https://rdrr.io/r/base/all.html)`(``scan_df``$``ok``)`` ``#> [1] TRUE`` ``scan_time``[[``"elapsed"``]``]`` ``#> [1] 0`

## 3. Optional Comparative Timing with `bench` and `officer`

When `bench` and `officer` are installed locally, we can compare
[`rword_read_docx()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_read_docx.md)
and
[`rword_scan_corpus()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_scan_corpus.md)
directly on the temporary fixture. During headless checks where optional
benchmark dependencies are not installed, this chunk is skipped cleanly.

`has_compare_pkgs`` ``<-`` `[`requireNamespace`](https://rdrr.io/r/base/ns-load.html)`(``"bench"``, quietly ``=`` ``TRUE``)`` ``&&`` `` `[`requireNamespace`](https://rdrr.io/r/base/ns-load.html)`(``"officer"``, quietly ``=`` ``TRUE``)`` `` ``if`` ``(``has_compare_pkgs``)`` ``{`` `` `[`tryCatch`](https://rdrr.io/r/base/conditions.html)`(``{`` `` ``cmp_seed`` ``<-`` `[`file.path`](https://rdrr.io/r/base/file.path.html)`(``bench_dir``, ``"cmp_seed.docx"``)`` `` `[`print`](https://rdrr.io/r/base/print.html)`(``officer``::`[`read_docx`](https://davidgohel.github.io/officer/reference/read_docx.html)`(``)``, target ``=`` ``cmp_seed``)`` `` ``cmp_docx`` ``<-`` `[`file.path`](https://rdrr.io/r/base/file.path.html)`(``bench_dir``, ``"cmp_fixture.docx"``)`` `` `[`rword_read_docx`](https://lauyeehow1986-hub.github.io/rword/reference/rword_read_docx.md)`(``cmp_seed``)`` ``|>`` `` `[`rword_add_heading`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_heading.md)`(``"Benchmark Fixture"``, level ``=`` ``1L``)`` ``|>`` `` `[`rword_add_bound_stat`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_bound_stat.md)`(``"primary_hr"``, ``"HR = 0.68"``, alias ``=`` ``"Primary HR"``)`` ``|>`` `` `[`rword_add_bound_table`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_bound_table.md)`(``"efficacy_tbl"``, ``tbl``)`` ``|>`` `` `[`rword_save`](https://lauyeehow1986-hub.github.io/rword/reference/rword_save.md)`(``cmp_docx``)`` `` ``cmp_paths`` ``<-`` `[`file.path`](https://rdrr.io/r/base/file.path.html)`(``bench_dir``, `[`sprintf`](https://rdrr.io/r/base/sprintf.html)`(``"cmp_%02d.docx"``, `[`seq_len`](https://rdrr.io/r/base/seq.html)`(``20L``)``)``)`` `` `[`invisible`](https://rdrr.io/r/base/invisible.html)`(`[`vapply`](https://rdrr.io/r/base/lapply.html)`(``cmp_paths``, ``function``(``p``)`` `[`file.copy`](https://rdrr.io/r/base/files.html)`(``cmp_docx``, ``p``, overwrite ``=`` ``TRUE``)``, `[`logical`](https://rdrr.io/r/base/logical.html)`(``1L``)``)``)`` `` `` ``cmp`` ``<-`` ``bench``::`[`mark`](https://bench.r-lib.org/reference/mark.html)`(`` `` rword_read ``=`` ``{`` `` ``d`` ``<-`` `[`rword_read_docx`](https://lauyeehow1986-hub.github.io/rword/reference/rword_read_docx.md)`(``cmp_docx``)`` `` `[`rword_stats`](https://lauyeehow1986-hub.github.io/rword/reference/rword_stats.md)`(``d``)`` `` ``}``,`` `` officer_read ``=`` ``{`` `` ``d`` ``<-`` ``officer``::`[`read_docx`](https://davidgohel.github.io/officer/reference/read_docx.html)`(``cmp_docx``)`` `` ``officer``::`[`docx_summary`](https://davidgohel.github.io/officer/reference/docx_summary.html)`(``d``)`` `` ``}``,`` `` rword_corpus_20 ``=`` `[`rword_scan_corpus`](https://lauyeehow1986-hub.github.io/rword/reference/rword_scan_corpus.md)`(``cmp_paths``, pattern ``=`` ``"HR = 0\\.[0-9]+"``)``,`` `` officer_corpus_20 ``=`` `[`lapply`](https://rdrr.io/r/base/lapply.html)`(``cmp_paths``, ``function``(``p``)`` ``{`` `` ``officer``::`[`docx_summary`](https://davidgohel.github.io/officer/reference/docx_summary.html)`(``officer``::`[`read_docx`](https://davidgohel.github.io/officer/reference/read_docx.html)`(``p``)``)`` `` ``}``)``,`` `` iterations ``=`` ``3L``,`` `` check ``=`` ``FALSE``,`` `` memory ``=`` ``FALSE`` `` ``)`` `` ``cmp``[``, `[`c`](https://rdrr.io/r/base/c.html)`(``"expression"``, ``"median"``, ``"itr/sec"``)``]`` `` ``}``, error ``=`` ``function``(``e``)`` ``{`` `` `[`message`](https://rdrr.io/r/base/message.html)`(``"Optional comparative benchmark skipped: "``, `[`conditionMessage`](https://rdrr.io/r/base/conditions.html)`(``e``)``)`` `` ``}``)`` ``}`` ``else`` ``{`` `` `[`message`](https://rdrr.io/r/base/message.html)`(``"Install 'bench' and 'officer' (and optionally 'docxtractr') to run full comparative timings via benches/r_benchmark.R."``)`` ``}`` ``#> Warning: Some expressions had a GC in every iteration; so filtering is`` ``#> disabled.`` ``#> ``# A tibble: 4 × 3`` ``` #> expression median `itr/sec` ``` ``#> ``<bch:expr>`` ``<bch:tm>`` ``<dbl>`` ``#> ``1`` rword_read 1.41ms 648. `` ``#> ``2`` officer_read 92.63ms 10.7 `` ``#> ``3`` rword_corpus_20 5.97ms 156. `` ``#> ``4`` officer_corpus_20 1.8s 0.545`
