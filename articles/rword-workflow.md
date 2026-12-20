# End-to-End Reproducible Word Authoring with rword

`rword` provides a pure-Rust, Office-independent OOXML (`.docx`) engine
with surgical `<w:sdt>` statistical bindings, native Track Changes
diffing and reconciliation, tamper-evident SHA-256 provenance sealing,
and font-metric preflight auditing.

## 1. Workspace Setup

All generated artifacts are written inside an isolated temporary
directory so vignette execution remains completely self-contained.

[`library`](https://rdrr.io/r/base/library.html)`(`[`rword`](https://lauyeehow1986-hub.github.io/rword/)`)`` `` ``work_dir`` ``<-`` `[`tempfile`](https://rdrr.io/r/base/tempfile.html)`(``"rword_vignette_"``)`` `[`dir.create`](https://rdrr.io/r/base/files2.html)`(``work_dir``, recursive ``=`` ``TRUE``, showWarnings ``=`` ``FALSE``)`

## 2. Authoring a Bound Report with Tables and Figures

We construct a clean report containing medical-writer narrative
alongside tagged `<w:sdt>` regions for an inline statistic, a cohort
summary table (optionally previewed via `flextable` or `gt` when
installed), and a figure (rendered with `ggplot2` when available, or
base graphics otherwise).

`cohort_df`` ``<-`` `[`aggregate`](https://rdrr.io/r/stats/aggregate.html)`(``mpg`` ``~`` ``cyl``, data ``=`` ``mtcars``, FUN ``=`` ``function``(``x``)`` `[`round`](https://rdrr.io/r/base/Round.html)`(`[`mean`](https://rdrr.io/r/base/mean.html)`(``x``)``, ``2``)``)`` `[`names`](https://rdrr.io/r/base/names.html)`(``cohort_df``)`` ``<-`` `[`c`](https://rdrr.io/r/base/c.html)`(``"Cylinders"``, ``"Mean_MPG"``)`` `` ``if`` ``(`[`requireNamespace`](https://rdrr.io/r/base/ns-load.html)`(``"flextable"``, quietly ``=`` ``TRUE``)``)`` ``{`` `` ``ft_preview`` ``<-`` ``flextable``::`[`flextable`](https://davidgohel.github.io/flextable/reference/flextable.html)`(``cohort_df``)`` `` ``ft_preview`` ``<-`` ``flextable``::`[`autofit`](https://davidgohel.github.io/flextable/reference/autofit.html)`(``ft_preview``)`` ``}`` `` ``if`` ``(`[`requireNamespace`](https://rdrr.io/r/base/ns-load.html)`(``"gt"``, quietly ``=`` ``TRUE``)``)`` ``{`` `` ``gt_preview`` ``<-`` ``gt``::`[`gt`](https://gt.rstudio.com/reference/gt.html)`(``cohort_df``)`` ``}`` `` ``plot_obj`` ``<-`` ``if`` ``(`[`requireNamespace`](https://rdrr.io/r/base/ns-load.html)`(``"ggplot2"``, quietly ``=`` ``TRUE``)``)`` ``{`` `` ``ggplot2``::`[`ggplot`](https://ggplot2.tidyverse.org/reference/ggplot.html)`(``cohort_df``, ``ggplot2``::`[`aes`](https://ggplot2.tidyverse.org/reference/aes.html)`(``x ``=`` `[`factor`](https://rdrr.io/r/base/factor.html)`(``Cylinders``)``, y ``=`` ``Mean_MPG``)``)`` ``+`` `` ``ggplot2``::`[`geom_col`](https://ggplot2.tidyverse.org/reference/geom_bar.html)`(``fill ``=`` ``"#2C6E9B"``)`` ``+`` `` ``ggplot2``::`[`labs`](https://ggplot2.tidyverse.org/reference/labs.html)`(`` `` title ``=`` ``"Mean Fuel Efficiency by Cylinder Group"``,`` `` x ``=`` ``"Cylinders"``,`` `` y ``=`` ``"Mean MPG"`` `` ``)`` ``+`` `` ``ggplot2``::`[`theme_minimal`](https://ggplot2.tidyverse.org/reference/ggtheme.html)`(``)`` ``}`` ``else`` ``{`` `` ``function``(``)`` ``{`` `` ``graphics``::`[`barplot`](https://rdrr.io/r/graphics/barplot.html)`(`` `` ``cohort_df``$``Mean_MPG``,`` `` names.arg ``=`` ``cohort_df``$``Cylinders``,`` `` col ``=`` ``"#2C6E9B"``,`` `` main ``=`` ``"Mean Fuel Efficiency by Cylinder Group"``,`` `` xlab ``=`` ``"Cylinders"``,`` `` ylab ``=`` ``"Mean MPG"`` `` ``)`` `` ``}`` ``}`` `` ``doc`` ``<-`` `[`rword_new`](https://lauyeehow1986-hub.github.io/rword/reference/rword_new.md)`(``)`` ``|>`` `` `[`rword_add_heading`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_heading.md)`(``"Phase III Efficacy Summary"``, level ``=`` ``1L``)`` ``|>`` `` `[`rword_add_paragraph`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_paragraph.md)`(`` `` ``"Medical writer commentary remains untouched across statistical refreshes."`` `` ``)`` ``|>`` `` `[`rword_add_bound_stat`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_bound_stat.md)`(`` `` binding_id ``=`` ``"primary_hr"``,`` `` text ``=`` ``"HR = 0.72 (95% CI 0.58-0.89, p = 0.002)"``,`` `` alias ``=`` ``"Primary Hazard Ratio"`` `` ``)`` ``|>`` `` `[`rword_add_bound_table`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_bound_table.md)`(`` `` binding_id ``=`` ``"cohort_summary"``,`` `` df ``=`` ``cohort_df``,`` `` alias ``=`` ``"Cohort Summary"`` `` ``)`` ``|>`` `` `[`rword_add_plot`](https://lauyeehow1986-hub.github.io/rword/reference/rword_add_plot.md)`(`` `` binding_id ``=`` ``"fig_efficacy"``,`` `` plot ``=`` ``plot_obj``,`` `` width_in ``=`` ``5.5``,`` `` height_in ``=`` ``3.5``,`` `` dpi ``=`` ``150``,`` `` format ``=`` ``"png"``,`` `` alias ``=`` ``"Efficacy Bar Chart"``,`` `` alt_text ``=`` ``"Mean MPG grouped by cylinder count"`` `` ``)`` `` ``v1_docx`` ``<-`` `[`file.path`](https://rdrr.io/r/base/file.path.html)`(``work_dir``, ``"report_v1.docx"``)`` `[`rword_save`](https://lauyeehow1986-hub.github.io/rword/reference/rword_save.md)`(``doc``, ``v1_docx``)`` `[`file.exists`](https://rdrr.io/r/base/files.html)`(``v1_docx``)`` ``#> [1] TRUE`

## 3. Surgical `<w:sdt>` Refresh and Native `.docx` Diffing

When interim data arrive,
[`rword_refresh()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_refresh.md)
updates only the targeted `<w:sdt>` Content Control in `v1_docx` and
writes `v2_docx`, leaving surrounding prose and untouched OPC parts
intact.
[`rword_diff()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_diff.md)
then produces a redlined `.docx` comparing the two versions, and
[`rword_pull_redlines()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_pull_redlines.md)
extracts every `<w:ins>` and `<w:del>` record as a structured
`data.frame`.

`v2_docx`` ``<-`` `[`file.path`](https://rdrr.io/r/base/file.path.html)`(``work_dir``, ``"report_v2.docx"``)`` ``matched`` ``<-`` `[`rword_refresh`](https://lauyeehow1986-hub.github.io/rword/reference/rword_refresh.md)`(`` `` ``v1_docx``,`` `` bindings ``=`` `[`list`](https://rdrr.io/r/base/list.html)`(``primary_hr ``=`` ``"HR = 0.68 (95% CI 0.55-0.84, p = 0.0005)"``)``,`` `` output_path ``=`` ``v2_docx`` ``)`` ``matched`` ``#> [1] 1`` `` ``diff_docx`` ``<-`` `[`file.path`](https://rdrr.io/r/base/file.path.html)`(``work_dir``, ``"report_diff.docx"``)`` ``diff_summary`` ``<-`` `[`rword_diff`](https://lauyeehow1986-hub.github.io/rword/reference/rword_diff.md)`(``v1_docx``, ``v2_docx``, ``diff_docx``, author ``=`` ``"Biostatistician"``)`` ``diff_summary`` ``#> $insertions`` ``#> [1] 3`` ``#> `` ``#> $deletions`` ``#> [1] 3`` ``#> `` ``#> $unchanged_paragraphs`` ``#> [1] 11`` ``#> `` ``#> $modified_paragraphs`` ``#> [1] 1`` ``#> `` ``#> $output_path`` ``#> [1] "C:\\Users\\lauye\\AppData\\Local\\Temp\\RtmpYlIlOt\\rword_vignette_82ac59856c53/report_diff.docx"`` `` ``redlines`` ``<-`` `[`rword_pull_redlines`](https://lauyeehow1986-hub.github.io/rword/reference/rword_pull_redlines.md)`(``diff_docx``)`` ``redlines``[``, `[`c`](https://rdrr.io/r/base/c.html)`(``"kind"``, ``"author"``, ``"text"``)``]`` ``#> ``# A tibble: 6 × 3`` ``#> kind author text `` ``#> ``<chr>`` ``<chr>`` ``<chr>`` `` ``#> ``1`` deletion Biostatistician ``"``0.72 ``"`` `` ``#> ``2`` insertion Biostatistician ``"``0.68 ``"`` `` ``#> ``3`` deletion Biostatistician ``"``0.58-0.89, ``"`` ``#> ``4`` insertion Biostatistician ``"``0.55-0.84, ``"`` ``#> ``5`` deletion Biostatistician ``"``0.002)``"`` `` ``#> ``6`` insertion Biostatistician ``"``0.0005)``"`

## 4. GxP Provenance Sealing and Preflight Auditing

Finally, we embed a `schemaVersion = 2` SHA-256 provenance seal covering
all semantic OOXML parts, verify its integrity, and run font-metric /
readiness preflight checks.

`seal`` ``<-`` `[`rword_seal`](https://lauyeehow1986-hub.github.io/rword/reference/rword_seal.md)`(`` `` ``v2_docx``,`` `` source_note ``=`` ``"vignettes/rword-workflow.Rmd"``,`` `` include_session_info ``=`` ``TRUE`` ``)`` ``seal``$``schema_version`` ``#> [1] 2`` `` ``verification`` ``<-`` `[`rword_verify_seal`](https://lauyeehow1986-hub.github.io/rword/reference/rword_verify_seal.md)`(``v2_docx``)`` ``verification``$``intact`` ``#> [1] TRUE`` `` ``preflight`` ``<-`` `[`rword_preflight`](https://lauyeehow1986-hub.github.io/rword/reference/rword_preflight.md)`(``v2_docx``)`` ``preflight`` ``#> <rword_preflight [PASS] fonts=0 redlines=0 comments=0 broken_refs=0 missing_alt=0>`
