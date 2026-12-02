# Surgically refresh bound `<w:sdt>` statistical regions in an existing `.docx`

Updates ONLY matched Content Controls in `path` without modifying
surrounding prose, Track Changes, comments, themes, or media parts.

## Usage

``` r
rword_refresh(path, bindings, output_path = path, na_string = "")
```

## Arguments

- path:

  Path to an existing `.docx` file containing `rword` Content Controls.

- bindings:

  Named list mapping `binding_id` -\> updated formatted text.

- output_path:

  Destination `.docx` path (defaults to updating `path` in-place).

- na_string:

  String used to replace `NA` or empty values (default `""`).

## Value

Integer count of matched Content Controls refreshed.
