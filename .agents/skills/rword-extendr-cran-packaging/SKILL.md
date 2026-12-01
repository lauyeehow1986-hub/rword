---
name: rword-extendr-cran-packaging
description: Build, wrap, test, vendor, and certify the CRAN-compliant R package in r-pkg/ using extendr-api (or savvy), processx, Makevars, configure scripts, roxygen2, testthat, and offline cargo vendor packaging. Use whenever editing R functions, Rust FFI exports, DESCRIPTION, NAMESPACE, Makevars, or CRAN checks.
---

# rword `extendr` & CRAN Packaging Skill

## When to Use
- Adding or modifying `#[extendr]` functions in `r-pkg/src/rust/src/lib.rs`.
- Updating R wrappers in `r-pkg/R/`, `DESCRIPTION`, `NAMESPACE`, or `testthat` tests.
- Running offline vendoring (`scripts/vendor-for-cran.sh`) and `R CMD check --as-cran`.

## Workflow
1. Keep `r-pkg/src/rust/Cargo.toml` isolated with `[workspace]` so `R CMD INSTALL` stays self-contained.
2. Map all Rust `Result::Err` values into `extendr_api::Error::Other(...)` — never panic across FFI.
3. Enforce `CARGO_BUILD_JOBS=2` in `Makevars` / `Makevars.win` and offline `--offline` builds when `vendor.tar.xz` is present.
4. Keep `testthat` tests writing exclusively under `tempdir()` and guard live GUI tests with `skip_on_cran()`.
5. Validate via `rword-dev-mcp::run_r_cmd_check`.

## Gotchas
- Track `vendor.tar.xz` size closely when enabling `ooxmlsdk` features; document sizes > 5 MB clearly in `cran-comments.md`.
- Generate `r-pkg/inst/AUTHORS` listing vendored Rust crate authors before CRAN submission.
