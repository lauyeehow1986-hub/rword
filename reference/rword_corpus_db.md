# Scan a `.docx` corpus in parallel (Rust `rayon`) and expose it in DuckDB

Runs
[`rword_scan_corpus()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_scan_corpus.md)
across CPU cores, then loads the scanned table into DuckDB via zero-copy
Arrow C Stream transfer
([`nanoarrow::as_nanoarrow_array_stream()`](https://arrow.apache.org/nanoarrow/latest/r/reference/as_nanoarrow_array_stream.html) +
[`DBI::dbWriteTableArrow()`](https://dbi.r-dbi.org/reference/dbWriteTableArrow.html))
when `nanoarrow` is installed, falling back to
[`DBI::dbWriteTable()`](https://dbi.r-dbi.org/reference/dbWriteTable.html)
(when `persist = TRUE`) or
[`duckdb::duckdb_register()`](https://r.duckdb.org/reference/duckdb_register.html)
(for in-memory views).

## Usage

``` r
rword_corpus_db(
  paths,
  pattern = "",
  dbdir = ":memory:",
  table = "rword_corpus",
  con = NULL,
  persist = !identical(dbdir, ":memory:")
)
```

## Arguments

- paths:

  Character vector of `.docx` paths (or a single directory path scanned
  recursively for `*.docx` files via
  [`fs::dir_ls()`](https://fs.r-lib.org/reference/dir_ls.html)).

- pattern:

  Optional regular expression pattern to count across documents.

- dbdir:

  DuckDB database path (defaults to `":memory:"`). Ignored when `con` is
  supplied.

- table:

  Target table name inside DuckDB (default `"rword_corpus"`).

- con:

  Optional existing `duckdb_connection`.

- persist:

  If `TRUE` (the default when `dbdir != ":memory:"`), writes a
  persistent DuckDB table; if `FALSE`, targets an in-memory DuckDB table
  or virtual registered view.

## Value

A lazy `dplyr::tbl(con, table)` (when `dplyr` and `dbplyr` are
installed) or a named list with `con`, `table`, and `rows`.

## Details

When `con = NULL`, `rword_corpus_db()` opens a new `duckdb` connection
(either in-memory or backed by `dbdir`). Callers own the resulting
connection and should close it when finished via
`DBI::dbDisconnect(dbplyr::remote_con(tbl), shutdown = TRUE)` (or
`DBI::dbDisconnect(res$con, shutdown = TRUE)` if `dplyr`/`dbplyr` are
not installed).
