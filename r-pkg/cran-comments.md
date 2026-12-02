## Resubmission

This is a resubmission addressing all NOTEs reported by the CRAN incoming
pre-test (`rword_0.4.0_20261201_171058`):

1. **Flagged words in `DESCRIPTION`**: Revised `Title` and `Description` to
   replace technical shorthand (`AST`, `OOXML`, `debounced`, `docx`,
   `preflight`, `sanitization`) with plain English descriptions and added
   explicit `Depends: R (>= 4.1.0)`.
2. **Windows non-portable flag `-W`**: Replaced `pwd -W` in
   `src/Makevars.win` with `cygpath -m`, resolving the spurious `-W` flag
   detection during `00install.out` scanning (`* checking compilation flags
   used ... OK`).

## R CMD check results

Local standalone offline check (`R CMD check --as-cran --no-manual`,
`CARGO_NET_OFFLINE=true`, `CARGO_BUILD_JOBS=2`) on Windows 11 x64 (R 4.5.2,
Rtools45):

0 errors | 0 warnings | 2 notes

* checking CRAN incoming feasibility ... NOTE
  Maintainer: 'Yee How Lau <lauyeehow1986@gmail.com>'
  New submission
  Size of tarball: 8930029 bytes

  This is the initial CRAN submission of `rword` (`0.4.0`). The source tarball
  is 8.52 MiB (8,930,029 bytes) because `src/rust/vendor.tar.xz` (8.07 MiB /
  8,459,400 bytes) bundles all locked Rust crates (including `ooxmlsdk`,
  `tree-sitter-r`, `rayon`, and `extendr-api`) needed for 100% offline CRAN
  compilation (`CARGO_NET_OFFLINE=true`) without network access.

* checking for non-standard things in the check directory ... NOTE
  Temporary `'NULL'` output artifact under Windows `R CMD check`.

## Test environments

* Local: Windows 11 x64, R 4.5.2 (Rtools45, rustc 1.100.1), offline tarball
* GitHub Actions 3-OS matrix (`r-lib/actions/check-r-package@v2`):
  - `ubuntu-latest` (R release, x86_64)
  - `macos-latest` (R release, arm64)
  - `windows-latest` (R release, Rtools x64)
* R-hub v2 / Win-builder targets: `windows-x86_64-devel`,
  `ubuntu-gcc-release`, `macos-arm64-release`

## Vendored Rust dependencies & tarball size

To support fully offline CRAN builds (`CARGO_NET_OFFLINE=true` and
`CARGO_BUILD_JOBS=2`), all Rust dependencies required by `src/rust/Cargo.toml`
and the five internal pure-Rust workspace crates are vendored in
`src/rust/vendor.tar.xz`, unpacked into `src/rust` and configured under a
local `src/.cargo/config.toml` (`CARGO_HOME=$(CURDIR)/.cargo`) during
`configure` / `configure.win`, and removed after staticlib linking via
`Makevars` / `Makevars.win` (`C_clean`) and `cleanup`.

* Source tarball (`rword_0.4.0.tar.gz`) size: 8,930,029 bytes (8.52 MiB / 8.93 MB)
* Vendored Rust archive (`src/rust/vendor.tar.xz`) size: 8,459,400 bytes (8.07 MiB / 8.46 MB)
* Installed size (Windows x64): 24.5 Mb (`libs`: 23.6 Mb)

## Downstream dependencies

There are currently no downstream dependencies for this package.
