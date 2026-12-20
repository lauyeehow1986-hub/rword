# Launch native WordCraft desktop word processor attached to R

Spawns the pure-Rust `wordcraft` GUI out-of-process via `processx` with
its local JSON control channel enabled (`--control <port>`), keeping
RStudio, Positron, and R console sessions completely non-blocking and
main-thread safe.

## Usage

``` r
rword_open(
  path = NULL,
  port = 7981L,
  control_key = "",
  wordcraft_bin = NULL,
  wgpu_backend = getOption("rword.wgpu_backend", NULL)
)
```

## Arguments

- path:

  Optional `.docx` (or `.odt`/`.rtf`/`.md`/`.doc`) file path to open.

- port:

  Loopback TCP port for WordCraft's JSON control channel (default
  `7981L`).

- control_key:

  Optional control-channel authentication key.

- wordcraft_bin:

  Optional explicit path to the `wordcraft` executable.

- wgpu_backend:

  Optional GPU backend override (`"dx12"`, `"vulkan"`, `"gl"`,
  `"metal"`, `"dx11"`, or `"auto"`), passed as `WGPU_BACKEND` in the
  child process environment (defaults to
  `getOption("rword.wgpu_backend", NULL)`).

## Value

An S3 `rword_session` reference handle wrapping the live
[`processx::process`](http://processx.r-lib.org/reference/process.md).

## Details

Note: Unlike copy-on-modify `rword_doc` (`RwordDoc`) values, an
`rword_session` is an explicit reference-semantic handle to a live
external out-of-process OS process.
