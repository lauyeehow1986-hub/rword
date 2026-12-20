# Start non-blocking automatic two-way sync between an R script and a live WordCraft viewer

Uses [`later::later()`](https://later.r-lib.org/reference/later.html) on
R's top-level event loop (keeping the console 100% responsive) with a
debounced Rust filesystem watcher (`RwordWatcher`) and a monotonic
`sync_epoch` + SHA-256 echo-guard:

1.  Forward Loop: drains `RwordWatcher` events (falling back to SHA-256
    polling if the OS watcher cannot be initialized), detects dirty AST
    bindings via `tree-sitter-r`, optionally updates a `targets`
    pipeline
    ([`targets::tar_make()`](https://docs.ropensci.org/targets/reference/tar_make.html)),
    re-runs the script/dirty bindings, and refreshes `docx_path` / live
    `session`.

2.  Reverse Loop: polls structured mutations from `session`
    (`poll_mutations`) and patches `script_path` via
    [`rword_apply_reverse_patch()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_apply_reverse_patch.md)
    while locking computed statistical expressions against silent
    hardcoding.

## Usage

``` r
rword_watch(
  script_path,
  docx_path,
  session = NULL,
  interval_sec = 0.5,
  debounce_ms = 150L,
  use_targets = FALSE,
  on_forward = NULL,
  poll_mutations_fn = NULL
)
```

## Arguments

- script_path:

  Path to the `.R` script generating the document.

- docx_path:

  Target `.docx` path displayed in WordCraft.

- session:

  Optional live `rword_session` from
  [`rword_open()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_open.md).

- interval_sec:

  Poll interval in seconds (default `0.5`).

- debounce_ms:

  Debounce interval in milliseconds for `RwordWatcher` (default `150L`).

- use_targets:

  Logical; when `TRUE`, `targets` is installed, and `_targets.R` exists,
  invokes
  [`targets::tar_make()`](https://docs.ropensci.org/targets/reference/tar_make.html)
  before sourcing dirty bindings so heavy models are skipped on cosmetic
  edits (default `FALSE`).

- on_forward:

  Optional callback function invoked on forward refresh with
  `(script_path, dirty_bindings, state)`. Defaults to sourcing
  `script_path` in a fresh environment.

- poll_mutations_fn:

  Optional callback function invoked on each tick to poll viewer
  mutations with `(session, since_epoch, state)`. Defaults to polling
  `rword_cmd(session, "poll_mutations", ...)` when a live
  `rword_session` is attached.

## Value

An `rword_watcher` reference-semantic environment handle; stop it with
[`rword_stop_watch()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_stop_watch.md).

## Details

Note: Unlike copy-on-modify `rword_doc` (`RwordDoc`) values, an
`rword_watcher` is an explicit reference-semantic handle to a running
background `later` event loop and native filesystem watcher.
