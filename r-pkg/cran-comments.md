## R CMD check results

Local standalone offline check (`R CMD check --as-cran --no-manual`,
`CARGO_NET_OFFLINE=true`, `CARGO_BUILD_JOBS=2`) on Windows 11 x64 (R 4.5.2,
Rtools45):

0 errors | 0 warnings | 4 notes

* checking CRAN incoming feasibility ... NOTE
  Maintainer: 'Yee How Lau <lauyeehow1986@gmail.com>'
  New submission
  Size of tarball: 8873209 bytes

  This is the initial CRAN submission of `rword` (`0.4.0`). The source tarball
  is 8.46 MiB (8,873,209 bytes) because `src/rust/vendor.tar.xz` (8.06 MiB /
  8,450,364 bytes) bundles all 124 locked Rust crates (including `ooxmlsdk`,
  `tree-sitter-r`, `rayon`, and `extendr-api`) needed for 100% offline CRAN
  compilation (`CARGO_NET_OFFLINE=true`) without network access.

* checking for future file timestamps ... NOTE
  `unable to verify current time` (standard when running offline without
  external clock verification).

* checking compilation flags used ... NOTE
  Compilation used `-W` from host Rtools45 / crate C compiler defaults.

* checking for non-standard things in the check directory ... NOTE
  Temporary `'NULL'` output artifact under Windows `R CMD check`.

## Test environments

* Local: Windows 11 x64, R 4.5.2 (Rtools45, rustc >= 1.88.0), offline tarball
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

* Source tarball (`rword_0.4.0.tar.gz`) size: 8,873,209 bytes (8.46 MiB / 8.87 MB)
* Vendored Rust archive (`src/rust/vendor.tar.xz`) size: 8,450,364 bytes (8.06 MiB / 8.45 MB)
* Installed size (Windows x64): 23.8 Mb (`libs`: 23.0 Mb)

## Downstream dependencies

There are currently no downstream dependencies for this package.
