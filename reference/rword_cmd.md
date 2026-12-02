# Send any WordCraft JSON control command from R

Send any WordCraft JSON control command from R

## Usage

``` r
rword_cmd(session, method, params = list())
```

## Arguments

- session:

  An `rword_session` created by
  [`rword_open()`](https://lauyeehow1986-hub.github.io/rword/reference/rword_open.md).

- method:

  Control method (`"execute"`, `"type_text"`, `"select_text"`,
  `"inspect_document"`, `"list_commands"`, `"render_page"`,
  `"save_document"`).

- params:

  Named list of parameters serialized to JSON.

## Value

Parsed R list returned by WordCraft.
