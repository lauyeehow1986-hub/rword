# Create a new empty Word document (copy-on-modify Rust engine)

Returns an immutable copy-on-write `rword_doc` (`RwordDoc`) handle
backed by Rust `Arc<Document>`. Branching a document
(`draft_b <- base |> ...`) leaves `base` unchanged, matching tidyverse /
R copy-on-modify semantics.

## Usage

``` r
rword_new()
```

## Value

An `rword_doc` (`RwordDoc`) external pointer backed by `rword-ooxml`.
