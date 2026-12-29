test_that(".wordcraft_platform_spec resolves macOS arm64/x64, Windows x64, and Linux x64 assets", {
  mac_arm <- rword:::.wordcraft_platform_spec(version = "0.19.1", sysname = "Darwin", machine = "arm64")
  mac_x64 <- rword:::.wordcraft_platform_spec(version = "0.19.1", sysname = "Darwin", machine = "x86_64")
  win_x64 <- rword:::.wordcraft_platform_spec(version = "0.19.1", sysname = "Windows", machine = "x86_64")
  lin_x64 <- rword:::.wordcraft_platform_spec(version = "0.19.1", sysname = "Linux", machine = "x86_64")

  expect_equal(mac_arm$asset, "wordcraft-0.19.1-macos-universal.dmg")
  expect_equal(mac_arm$bin_name, "wordcraft")
  expect_equal(mac_x64$asset, "wordcraft-0.19.1-macos-universal.dmg")
  expect_equal(mac_x64$bin_name, "wordcraft")

  expect_equal(win_x64$asset, "wordcraft-0.19.1-windows-x64-portable.zip")
  expect_equal(win_x64$bin_name, "wordcraft.exe")
  expect_equal(win_x64$cli_name, "wordcraft-cli.exe")

  expect_equal(lin_x64$asset, "wordcraft-0.19.1-linux-x86_64.tar.gz")
  expect_equal(lin_x64$bin_name, "wordcraft")
  expect_equal(lin_x64$cli_name, "wordcraft-cli")
  expect_match(lin_x64$url, "^https://github\\.com/storytold/wordcraft/releases/download/v0\\.19\\.1/")

  expect_error(
    rword:::.wordcraft_platform_spec(version = "0.19.1", sysname = "Plan9", machine = "x86_64"),
    "Unsupported operating system"
  )
})

test_that("rword_install_gui verifies SHA-256 checksums, installs offline mirrors, and cleans up on corruption", {
  spec <- rword:::.wordcraft_platform_spec(version = "0.19.1")
  mirror_dir <- tempfile("wc_mirror_")
  cache_good <- tempfile("wc_cache_good_")
  cache_bad <- tempfile("wc_cache_bad_")
  stage_dir <- tempfile("wc_stage_")
  on.exit(unlink(c(mirror_dir, cache_good, cache_bad, stage_dir), recursive = TRUE), add = TRUE)

  dir.create(mirror_dir, recursive = TRUE, showWarnings = FALSE)
  dir.create(stage_dir, recursive = TRUE, showWarnings = FALSE)

  # 1. Corrupted SHA-256 failure & cleanup (platform-independent: fails prior to extraction)
  bad_asset <- file.path(mirror_dir, spec$asset)
  writeBin(charToRaw("corrupted-wordcraft-payload"), bad_asset)
  writeLines(sprintf("%s  %s", paste(rep("0", 64L), collapse = ""), spec$asset), file.path(mirror_dir, "SHA256SUMS.txt"))

  expect_error(
    rword_install_gui(version = "0.19.1", dest_dir = cache_bad, mirror_dir = mirror_dir, force = TRUE),
    "SHA-256 mismatch"
  )
  expect_false(file.exists(file.path(cache_bad, spec$asset)))
  expect_false(file.exists(file.path(cache_bad, spec$bin_name)))

  # 1b. Missing dest_dir and missing output_pdf must error (no default home/getwd writes)
  expect_error(rword_install_gui(), "dest_dir")
  tmp_docx <- tempfile("wc_pdf_in_", fileext = ".docx")
  on.exit(unlink(tmp_docx), add = TRUE)
  rword_save(rword_new() |> rword_add_paragraph("PDF check"), tmp_docx)
  expect_error(rword_export_pdf(tmp_docx), "output_pdf")

  # 2. Valid local raw binary install via url + sha256 works across all OSes
  raw_bin <- file.path(stage_dir, spec$bin_name)
  raw_cli <- file.path(stage_dir, spec$cli_name)
  writeBin(charToRaw("synthetic-wordcraft-gui-binary"), raw_bin)
  writeBin(charToRaw("synthetic-wordcraft-cli-binary"), raw_cli)
  raw_sha <- rword:::rword_file_sha256(raw_bin)

  installed_raw <- rword_install_gui(
    version = "0.19.1",
    url = raw_bin,
    sha256 = raw_sha,
    dest_dir = cache_good,
    force = TRUE
  )
  expect_true(file.exists(installed_raw))
  expect_equal(rword:::rword_file_sha256(installed_raw), raw_sha)

  # 3. Full archive mirror_dir install on Windows (.zip) and Linux (.tar.gz)
  sysname <- tolower(Sys.info()[["sysname"]])
  if (sysname == "windows") {
    skip_if_not(nzchar(Sys.which("zip")), "zip utility required to build Windows mirror archive")
    cache_mirror <- tempfile("wc_cache_mirror_")
    on.exit(unlink(cache_mirror, recursive = TRUE), add = TRUE)
    zip_target <- file.path(mirror_dir, spec$asset)
    unlink(zip_target)
    old_wd <- setwd(stage_dir)
    on.exit(setwd(old_wd), add = TRUE, after = FALSE)
    utils::zip(zipfile = zip_target, files = c(spec$bin_name, spec$cli_name), flags = "-q")
    setwd(old_wd)

    zip_sha <- rword:::rword_file_sha256(zip_target)
    writeLines(sprintf("%s  %s", zip_sha, spec$asset), file.path(mirror_dir, "SHA256SUMS.txt"))

    installed_bin <- rword_install_gui(
      version = "0.19.1",
      dest_dir = cache_mirror,
      mirror_dir = mirror_dir,
      force = TRUE
    )
    expect_true(file.exists(installed_bin))
    expect_true(file.exists(file.path(cache_mirror, spec$cli_name)))
    expect_equal(rword:::rword_file_sha256(installed_bin), raw_sha)
  } else if (sysname == "linux") {
    cache_mirror <- tempfile("wc_cache_mirror_")
    on.exit(unlink(cache_mirror, recursive = TRUE), add = TRUE)
    tgz_target <- file.path(mirror_dir, spec$asset)
    unlink(tgz_target)
    old_wd <- setwd(stage_dir)
    on.exit(setwd(old_wd), add = TRUE, after = FALSE)
    utils::tar(tarfile = tgz_target, files = c(spec$bin_name, spec$cli_name), compression = "gzip")
    setwd(old_wd)

    tgz_sha <- rword:::rword_file_sha256(tgz_target)
    writeLines(sprintf("%s  %s", tgz_sha, spec$asset), file.path(mirror_dir, "SHA256SUMS.txt"))

    installed_bin <- rword_install_gui(
      version = "0.19.1",
      dest_dir = cache_mirror,
      mirror_dir = mirror_dir,
      force = TRUE
    )
    expect_true(file.exists(installed_bin))
    expect_true(file.exists(file.path(cache_mirror, spec$cli_name)))
    expect_equal(rword:::rword_file_sha256(installed_bin), raw_sha)
  }
})

test_that("rword_pull_table parses structured headers, ragged rows, NA strings, and tibbles", {
  payload <- list(
    result = list(
      table = list(
        headers = list("Arm", "N", "HR"),
        rows = list(
          list("Control", 42, "1.00"),
          list("Treated", 45, "--")
        )
      )
    )
  )

  df <- rword:::.parse_pulled_table_payload(payload, as_tibble = FALSE, na_string = "--")
  expect_s3_class(df, "data.frame")
  expect_equal(colnames(df), c("Arm", "N", "HR"))
  expect_equal(nrow(df), 2L)
  expect_equal(df$Arm, c("Control", "Treated"))
  expect_equal(df$N, c("42", "45"))
  expect_true(is.na(df$HR[[2L]]))

  headerless <- list(
    result = list(
      rows = list(
        list("Group", "Count"),
        list("A", "10"),
        list("B")
      )
    )
  )
  df2 <- rword:::.parse_pulled_table_payload(headerless)
  expect_equal(colnames(df2), c("Group", "Count"))
  expect_equal(df2$Group, c("A", "B"))
  expect_true(is.na(df2$Count[[2L]]))

  mock_session <- structure(list(port = 7981L, control_key = ""), class = "rword_session")
  local_mocked_bindings(
    wordcraft_pull_table_json = function(port, control_key) {
      jsonlite::toJSON(payload, auto_unbox = TRUE)
    },
    .package = "rword"
  )
  pulled <- rword_pull_table(mock_session, na_string = "--")
  expect_equal(pulled, df)

  if (requireNamespace("tibble", quietly = TRUE)) {
    pulled_tbl <- rword_pull_table(mock_session, as_tibble = TRUE, na_string = "--")
    expect_s3_class(pulled_tbl, "tbl_df")
  }
})

test_that("rword_open validates wgpu_backend and forwards WGPU_BACKEND option", {
  expect_error(
    rword_open(wgpu_backend = "software_invalid"),
    "Invalid `wgpu_backend`"
  )
  expect_error(
    rword_open(wgpu_backend = c("vulkan", "gl")),
    "NULL or a single string"
  )

  skip_on_cran()

  old_opt <- getOption("rword.wgpu_backend")
  on.exit(options(rword.wgpu_backend = old_opt), add = TRUE)
  options(rword.wgpu_backend = "vulkan")

  rscript_bin <- file.path(
    R.home("bin"),
    if (.Platform$OS.type == "windows") "Rscript.exe" else "Rscript"
  )
  skip_if_not(file.exists(rscript_bin), "Rscript binary required to verify processx env forwarding")

  sess <- rword_open(port = 7998L, wordcraft_bin = rscript_bin)
  on.exit(rword_close(sess), add = TRUE)

  expect_s3_class(sess, "rword_session")
  expect_equal(sess$wgpu_backend, "vulkan")
  expect_output(print(sess), "wgpu_backend=vulkan")
})
