# Release Checklist (`rword`)

This checklist covers CRAN incoming policy compliance, offline Rust vendoring, R-universe and R-multiverse distribution, and manual submission steps for `rword` (`r-pkg/`).

---

## 1. Pre-Release Automated Gates

Run these locally and confirm green CI in [ci.yml](file:///c:/Users/lauye/Downloads/rword-workspace-v4/rword/.github/workflows/ci.yml):

- [ ] **Rust workspace quality & security**:
  ```sh
  cargo fmt --all -- --check
  cargo clippy --workspace --all-targets -- -D warnings
  cargo test --workspace
  cargo deny check
  cargo build --release -p rword-dev-mcp
  ```
- [ ] **Offline CRAN Rust vendoring**:
  ```sh
  bash scripts/vendor-for-cran.sh
  test -f r-pkg/src/rust/vendor.tar.xz
  ```
- [ ] **CRAN-like `R CMD check` (offline, multi-OS)**:
  ```sh
  R CMD build --no-manual r-pkg
  CARGO_NET_OFFLINE=true CARGO_BUILD_JOBS=2 R CMD check --as-cran --no-manual rword_*.tar.gz
  ```
- [ ] **Linux sanitizers, Valgrind, Miri, coverage, and fuzzing**:
  ```sh
  bash scripts/run-valgrind-check.sh
  ```
- [ ] **R-hub v2 multi-platform matrix** (`.github/workflows/rhub.yaml`):
  Trigger `workflow_dispatch` on `R-hub v2` across `linux,macos-arm64,windows,gcc-asan,clang-asan,ubsan,valgrind`.

---

## 2. CRAN Incoming Policy Checks

Verify every item before building the final submission tarball:

- [ ] **`DESCRIPTION` metadata**:
  - `Version` bumped cleanly (no `-dev` / `.9000` suffix for CRAN releases).
  - `SystemRequirements: Cargo (Rust's package manager), rustc (>= 1.88.0), xz`.
  - `Authors@R` includes valid maintainer email (`role = c("aut", "cre")`) and copyright holders (`cph`).
  - `License: MIT + file LICENSE` matches `r-pkg/LICENSE` and `NOTICE` / `ATTRIBUTION.md`.
- [ ] **Offline build & Cargo job limits**:
  - `r-pkg/src/Makevars` and `r-pkg/src/Makevars.win` enforce `CARGO_NET_OFFLINE=true` and `CARGO_BUILD_JOBS=2` when `vendor.tar.xz` is present (respecting CRAN's 2-core compilation rule).
  - `r-pkg/configure` and `r-pkg/configure.win` extract `src/rust/vendor.tar.xz` without network access.
- [ ] **Line endings & packaging hygiene**:
  - `.gitattributes` enforces `eol=lf` on `r-pkg/configure`, `r-pkg/configure.win`, `r-pkg/cleanup`, `r-pkg/src/Makevars`, `r-pkg/src/Makevars.win`, and `*.sh`.
  - `r-pkg/cleanup` removes `src/rust/target`, `src/rust/vendor`, and compiled objects.
  - `r-pkg/.Rbuildignore` excludes `^src/rust/target$`, `^src/rust/vendor$`, `^src/rust/Cargo\.lock$`, and `^\.github$`.
- [ ] **CRAN runtime & filesystem rules**:
  - No writes to user home or installed package directories during examples/tests/vignettes (only `tempdir()` or explicit user paths, or `tools::R_user_dir()` on explicit user consent).
  - No network calls in examples or tests (`wordcraft` binary download functions are guarded and never invoked during `R CMD check`).
  - No `0 errors | 0 warnings | 0 notes` regressions; any unavoidable NOTE (such as initial submission or tarball size with vendored Rust crates) is explained in `r-pkg/cran-comments.md`.
- [ ] **Spelling & URL checks** (must fail on any error):
  ```r
  spelling::spell_check_package("r-pkg")
  urlchecker::url_check("r-pkg")
  ```
- [ ] **Documentation & news**:
  - `roxygen2::roxygenise("r-pkg")` is up to date with no uncommitted `man/` or `NAMESPACE` diffs.
  - `r-pkg/NEWS.md` and `r-pkg/cran-comments.md` reflect the current release version and test environments.

---

## 3. Win-Builder, Mac-Builder & Manual CRAN Submission

Run platform builders on the exact source state before submitting to CRAN:

1. **Windows R-devel check (Win-Builder)**:
   ```r
   devtools::check_win_devel("r-pkg")
   ```
   Wait for the confirmation email from `win-builder.r-project.org` and verify `0 errors, 0 warnings` (and documented NOTEs only).

2. **macOS ARM64/x86_64 check (Mac-Builder)**:
   Build the source tarball (`R CMD build r-pkg`) and upload `rword_*.tar.gz` via:
   - `https://mac.r-project.org/macbuilder/submit.html`

   Wait for the Mac-Builder results page/email and verify clean installation and check results.

3. **Tag GitHub Release** (`.github/workflows/release.yml`):
   ```sh
   git tag -a v0.4.0 -m "Release rword 0.4.0"
   git push origin v0.4.0
   ```
   Confirm `Release` workflow attaches `rword_*.tar.gz`, `r-pkg/src/rust/vendor.tar.xz`, and `SHA256SUMS.txt`.

4. **Submit to CRAN**:
   ```r
   devtools::submit_cran("r-pkg")
   ```
   Confirm the CRAN confirmation email link sent to the maintainer address in `r-pkg/DESCRIPTION`.

---

## 4. R-universe Registration

Root [packages.json](file:///c:/Users/lauye/Downloads/rword-workspace-v4/rword/packages.json) defines the R-universe manifest:

```json
[
  {
    "package": "rword",
    "url": "https://github.com/example/rword",
    "subdir": "r-pkg"
  }
]
```

- [ ] Ensure the GitHub organization/user `<org>.r-universe.dev` repository references `packages.json` (or includes the `rword` entry above with `"subdir": "r-pkg"`).
- [ ] Verify the R-universe dashboard builds `rword` cleanly across Linux, Windows, and macOS (including Rust toolchain + `vendor.tar.xz` or Cargo cache) and publishes vignettes/documentation.

---

## 5. R-multiverse Community PR Checklist

To publish `rword` to the R-multiverse Community repository (`r-multiverse/contributions`):

- [ ] **Release & versioning**:
  - Repository has an official GitHub Release tag (e.g., `v0.4.0`) matching `Version` in `r-pkg/DESCRIPTION`.
  - License is OSI-approved (`MIT` in `r-pkg/DESCRIPTION` + `r-pkg/LICENSE`).
- [ ] **Metadata & dependencies**:
  - `URL` and `BugReports` fields in `r-pkg/DESCRIPTION` point to valid public repository URLs.
  - All `Imports` and `Suggests` packages are hosted on CRAN, Bioconductor, or R-multiverse.
- [ ] **Open Pull Request to `r-multiverse/contributions`**:
  - Fork `https://github.com/r-multiverse/contributions`.
  - Add/update the `rword` entry under `packages/` with repository URL `https://github.com/example/rword` and subdirectory `r-pkg` (if applicable).
  - Verify automated R-multiverse staging CI checks pass (`R CMD check`, dependency resolution, and URL verification) before requesting review.
