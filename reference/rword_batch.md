# Execute a batch of WordCraft commands atomically

Execute a batch of WordCraft commands atomically

## Usage

``` r
rword_batch(session, commands)
```

## Arguments

- session:

  An `rword_session` created by
  [`rword_open()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_open.md).

- commands:

  List of command lists forwarded to WordCraft's `batch` endpoint.

## Value

Parsed R list returned by WordCraft.
