## Release

This is the `0.5.0` release of `rword`, adding copy-on-modify `Arc<Document>`
document handles, tidyverse API standardization (`cli`, `rlang`, `tidyselect`,
`tibble`, `fs`, `withr`), DuckDB / `dbplyr` / `duckplyr` SQL pushdown,
zero-copy `nanoarrow` corpus ingestion (`rword_corpus_db()`), out-of-core
streaming mail merge (`rword_mail_merge()`), and `rword Studio` 2.0.

## R CMD check results

Local standalone offline check (`R CMD check --as-cran --no-manual`,
`CARGO_NET_OFFLINE=true`, `CARGO_BUILD_JOBS=2`) on Windows 11 x64 (R 4.5.2,
Rtools45):

0 errors | 0 warnings | 2 notes

* `checking CRAN incoming feasibility ... NOTE`:
  `New submission`, `Size of tarball: 9122202 bytes` (verified prior to
  patching `serde 1.0.230` / `serde_json 1.0.157`; final rebuilt tarball size
  `9124990` bytes, includes offline vendored Rust crate archive
  `src/rust/vendor.tar.xz`).
* `checking for non-standard things in the check directory ... NOTE`:
  `Found the following files/directories: ''NULL''` (known Windows local check
  artifact).

## Test environments

* Local: Windows 11 x64 (build 26300), R 4.5.2 (Rtools45, GCC 14.3.0), offline
  tarball (`9,122,202` bytes), `0 errors | 0 warnings | 2 notes`.
* GitHub Actions multi-OS matrix (`r-lib/actions/check-r-package@v2`):
  - `ubuntu-latest` (R release, x86_64, `stable`)
  - `macos-latest` (R release, arm64, `stable`)
  - `windows-latest` (R release, Rtools x64, `stable`)
  - `ubuntu-latest` dedicated Rust MSRV `1.88.0` lane (`cargo test --workspace` + offline `R CMD check --as-cran`)
* Win-builder / macOS builder targets:
  `windows-x86_64-devel`, `macos-arm64-release` `[PENDING — populate after unsandboxed submission]`

## Vendored Rust dependencies & tarball size

To support fully offline CRAN builds (`CARGO_NET_OFFLINE=true` and
`CARGO_BUILD_JOBS=2`) targeting Rust MSRV `>= 1.88.0`, all Rust dependencies
required by `src/rust/Cargo.toml` and the five internal pure-Rust workspace
crates are vendored in `src/rust/vendor.tar.xz`, unpacked into `src/rust` and
configured under a local `src/.cargo/config.toml`
(`CARGO_HOME=$(CURDIR)/.cargo`) during `configure` / `configure.win`, and
removed after staticlib linking via `Makevars` / `Makevars.win` (`C_clean`)
and `cleanup`.

* Source tarball (`rword_0.5.0.tar.gz`) size: `9,124,990` bytes (`8.70 MiB`)
* Vendored Rust archive (`src/rust/vendor.tar.xz`) size: `8,462,012` bytes (`8.07 MiB`, includes patched `serde 1.0.230` & `serde_json 1.0.157`)
* Installed size (Windows x64): `24.9Mb` (`libs`: `23.7Mb`)

## Downstream dependencies

There are currently no downstream dependencies for this package.
