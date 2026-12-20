# MCP Tool Contracts & Phase Verification Gates (v5)

## Dual MCP Configuration (`.agents/mcp_config.json`)

1. `rword-dev-mcp` (Rust `rmcp` stdio server, 11 tools):
   - `parse_task_progress`: Track phase completion counts from `task.md`.
   - `inspect_docx_xml`: List OPC ZIP parts or dump a specific XML part.
   - `verify_ooxml_roundtrip`: Verify lossless parse -> serialize -> re-parse invariants.
   - `extract_redlines_report`: Extract `<w:ins>`, `<w:del>`/`<w:delText>`, comments, and font preflight diagnostics.
   - `scan_corpus_benchmark`: Benchmark parallel `rayon` + `regex` + `sha2` multi-document scanning.
   - `inspect_sourcemap`: Parse `.R` bindings via `tree-sitter-r` or inspect `customXml/rword-sourcemap.xml`.
   - `verify_bidirectional_sync`: Dry-run forward diff, reverse presentation patch, `computed_locked` guardrail, and `SyncEpochGuard`.
   - `probe_wordcraft_sidecar`: Check `wordcraft` / `wordcraft-cli` versions and ping `--control <PORT>` (`document.inspect`).
   - `run_cargo_gate`: Run `fmt`, `clippy`, `test`, and `deny`.
   - `run_r_cmd_check`: Execute `R CMD check` (optionally `--as-cran`) on `r-pkg/`.
   - `diff_docx_layout`: Compare document metrics and PDF visual oracles (`wordcraft-cli` / `soffice`).

2. `wordcraft-live` (`wordcraft-cli mcp --connect 127.0.0.1:7981`):
   - Drives and inspects live native WordCraft editor windows via its JSON control protocol (`engine.commands`, `engine.execute`, `engine.batch`, `document.inspect`, `ui.text`) and MCP toolset.

## 6-Phase Gate Checklist

- **Phase 0**: `run_cargo_gate(["fmt", "clippy", "test"])` on both `stable` and CRAN MSRV `1.88.0` + `probe_wordcraft_sidecar()`.
- **Phase 1**: Default `ooxmlsdk` backend + `<w:sdt>` surgical refresh + redlines + provenance seal + font preflight.
- **Phase 2**: `rword-analytics` parallel corpus engine + lean synchronous `WordCraftSession` (`engine.execute` / `document.inspect`) + `rword-sync` bidirectional `tree-sitter-r` lenses.
- **Phase 3**: Tidyverse copy-on-modify `r-pkg` API (`Arc::make_mut`, `cli`, `rlang`, `tidyselect`, `tibble`) + DuckDB/`duckplyr`/`nanoarrow` (`rword_corpus_db`, `rword_mail_merge`) + `rword_install_gui()` SHA-256 installer + `rword_watch()`.
- **Phase 4**: S3 adapters (`gt_tbl`, `flextable`, `knitr_kable`), Quarto/R Markdown `rword_document()`, RStudio/Positron Addins (`inst/rstudio/addins.dcf`), `rword_diff()`.
- **Phase 5 & 6**: `criterion` + `bench::mark()` vs `officer`, `cargo-fuzz`, `cargo deny check`, Valgrind/ASan FFI check, CRAN offline `vendor.tar.xz` + `inst/AUTHORS`, 3-OS `R CMD check --as-cran` with 0 errors/warnings/notes, and R-universe/R-multiverse binary publishing.
