# data-view.yazi

A previewer for delimited text files, and a launcher that opens structured data in [`fx`](https://fx.wtf).

## Previewer

Shows CSV, TSV and other delimited files as aligned columns, with neighboring columns in different colors, a bold header, and `-` in empty cells. It needs no external tools.

- The delimiter is inferred from the first 50 lines: one of `,`, `;`, `|` or tab. A file whose MIME type is `text/csv` always uses `,`.
- Quoted fields can hold delimiters, `""` escapes and line breaks.
- Ragged rows are kept: extra columns are named after their position.
- Only the first 4 MiB of a file are previewed.

```toml
# yazi.toml
[plugin]
prepend_previewers = [
  { mime = "text/csv", run = "data-view" },
  { url = "*.{csv,tsv}", run = "data-view" },
]
```

## Viewing in `fx`

`plugin data-view [path]` opens a file in `fx`: the given path, or the hovered file when none is given.

- CSV and TSV files are converted to a JSON array of objects, with the delimiter inferred as above. Values that are valid JSON numbers become numbers.
- Property lists are converted with `plutil`, to JSON when possible and to XML otherwise.
- Any other file is opened in `fx` as is. `fx` reads JSON, and picks YAML (`.yaml`, `.yml`), TOML (`.toml`), EDN (`.edn`), MAML (`.maml`), XML (`.xml`, `.svg`) and HTML (`.html`, `.htm`) by file extension. For a file with any other extension, the plugin picks the format from its MIME type instead, when the hovered file is opened.

Use it as an opener:

```toml
# yazi.toml
[opener]
fx = [{ run = "ya emit plugin data-view", desc = "View data structure" }]

[open]
prepend_rules = [
  { mime = "application/{json,ndjson}", use = ["edit", "fx", "reveal"] },
  { url = "*.{yaml,yml,toml,xml}", use = ["edit", "fx", "reveal"] },
  { mime = "text/csv", use = ["edit", "fx", "reveal"] },
  { url = "*.{csv,tsv}", use = ["edit", "fx", "reveal"] },
  { url = "*.plist", use = ["open", "fx", "reveal"] },
]
```
