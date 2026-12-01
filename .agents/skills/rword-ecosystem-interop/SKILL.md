---
name: rword-ecosystem-interop
description: Build idiomatic R ecosystem adapters connecting rword with ggplot2, flextable, gt, tibble, ragg, svglite, rmarkdown, knitr, Quarto, and RStudio/Positron Addins. Use whenever implementing R data/plot/Quarto adapters.
---

# rword R Ecosystem Interop Skill

## When to Use
- Implementing S3 table adapters (`data.frame`, `tibble`, `gt_tbl`, `flextable`, `knitr_kable`) and plot adapters (`ggplot2` via `ragg`/`svglite`).
- Building `rword_document()` Quarto/R Markdown output hooks with automatic `<w:sdt>` binding generation.
- Registering RStudio/Positron Addins (`inst/rstudio/addins.dcf`).

## Workflow
1. Keep optional ecosystem packages (`ggplot2`, `flextable`, `gt`, `ragg`, `svglite`, `rmarkdown`) in `Suggests` and guard with `requireNamespace(..., quietly = TRUE)`.
2. Convert physical dimensions (`width_in`, `height_in`) to exact integer `Emu` (`inches * 914400`).
3. Replace `NA` cells explicitly via `na_string` before crossing into Rust strings.
4. Return `invisible(doc)` / `invisible(session)` for clean native pipe (`|>`) chains.
