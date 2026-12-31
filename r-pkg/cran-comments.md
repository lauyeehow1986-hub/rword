## Resubmission

This `0.5.0` submission addresses all three review comments received from
Leonie Gamer on `0.4.0`:

1. **Explain all acronyms in `DESCRIPTION`**: Expanded `OOXML` ("Office Open
   Extensible Markup Language (OOXML)"), `JSON` ("JavaScript Object Notation
   (JSON)"), `GPU` ("graphics processing unit (GPU)"), `w:sdt` ("structured
   document tag ('w:sdt')"), and `SHA-256` ("Secure Hash Algorithm 256-bit
   (SHA-256)") on first use in `Description:`.
2. **Remove unsuppressible `print()` in `R/addins.R`**: Removed `print(rl)` from
   `rword_addin_pull_redlines()`. The function now emits suppressible
   `message()` diagnostics and returns the extracted redlines table visibly so
   interactive callers see the output via standard R auto-printing while
   programmatic callers (`suppressMessages()`) get zero console output.
3. **Omit default write paths in `R/sidecar.R` (and proactively in
   `R/rmarkdown-quarto.R`)**:
   - Removed the default `dest_dir = tools::R_user_dir("rword", "cache")` from
     `rword_install_gui()` and moved `fs::dir_create()` so no directory is ever
     created unless an installation is explicitly requested into a
     caller-supplied `dest_dir`.
   - Switched `rword_open()` to a strictly read-only `.find_wordcraft_bin()`
     lookup that never creates directories.
   - Removed the default `output_pdf` argument from `rword_export_pdf()`.
   - Removed the default `dir = "."` argument from
     `rword_use_quarto_extension()` in `R/rmarkdown-quarto.R` so it cannot
     write into `getwd()` by default, and updated `rword_document()` to pass
     `output_pdf` explicitly.

This release also includes copy-on-modify `Arc<Document>` document handles,
tidyverse API standardization (`cli`, `rlang`, `tidyselect`, `tibble`, `fs`,
`withr`), DuckDB / `dbplyr` / `duckplyr` SQL pushdown, zero-copy `nanoarrow`
corpus ingestion (`rword_corpus_db()`), out-of-core streaming mail merge
(`rword_mail_merge()`), and `rword Studio` 2.0.

## R CMD check results

* **GitHub Actions multi-OS CI** (run `52874497484`, commit `026d1f4`,
  `r-lib/actions/check-r-package@v2`): all **8/8** jobs green, including:
  - `R CMD check --as-cran` on `ubuntu-latest`, `macos-latest`, and
    `windows-latest` (Windows built with `rustc 1.101.0` + Rtools45 via
    Rust's bundled LLD safeguard in `configure.win`/`Makevars.win` for native
    TLS with GNU `ld < 2.44` / `binutils` bug 31092 / `rust-lang/rust#159021`),
  - dedicated Rust MSRV `1.88.0` offline check, and
  - Linux Valgrind, ASan/UBSan, Miri, coverage, and fuzz checks.
  Windows `R CMD check` verified `0 errors | 0 warnings | 0 NOTEs` and
  `testthat`: `FAIL 0 | WARN 0 | SKIP 1 | PASS 969` (run `52866165384` /
  `52874497484`).
* **Win-builder `R-devel`** (`r-devel-windows-x86_64`, GCC 14.3.0):
  - Pre-review `0.5.0` tarball returned `0 errors | 0 warnings | 1 NOTE`
    (`New submission`).
  - Fresh Win-builder `R-devel` check submitted for the final post-review
    `0.5.0` tarball.
* **Local checks**: `scripts/cran-autofix.R --check` (including `spelling`)
  and `urlchecker::url_check("r-pkg")` pass with 0 issues.

## Test environments

* Local: Windows 11 x64, R 4.5.2 (Rtools45, GCC 14.3.0)
* Win-builder: `windows-x86_64-devel` (R Under development r91115, GCC 14.3.0)
* GitHub Actions matrix:
  - `ubuntu-latest` (R release, x86_64, Rust `stable`)
  - `macos-latest` (R release, arm64, Rust `stable`)
  - `windows-latest` (R release, Rtools x64, Rust `stable`)
  - `ubuntu-latest` dedicated Rust MSRV `1.88.0` lane (`cargo test --workspace` + offline `R CMD check --as-cran`)

## Vendored Rust dependencies & tarball size

To support fully offline CRAN builds (`CARGO_NET_OFFLINE=true` and
`CARGO_BUILD_JOBS=2`) targeting Rust MSRV `>= 1.88.0`, all Rust dependencies
required by `src/rust/Cargo.toml` and the five internal pure-Rust workspace
crates are vendored in `src/rust/vendor.tar.xz`, unpacked into `src/rust` and
configured under a local `src/.cargo/config.toml`
(`CARGO_HOME=$(CURDIR)/.cargo`) during `configure` / `configure.win`, and
removed after staticlib linking via `Makevars` / `Makevars.win` (`C_clean`)
and `cleanup`.

* Source tarball (`rword_0.5.0.tar.gz`) size: ~`9.1 MB` (`8.70 MiB`, built
  from `src/rust/vendor.tar.xz` at `8,462,300` bytes / `8.07 MiB`, includes
  patched `serde 1.0.230` & `serde_json 1.0.157`).

## Downstream dependencies

There are currently no downstream dependencies for this package.
