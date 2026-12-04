# my-async.yazi

- `find`
    - Builtin find mode, but `close` will close and escape
- `filter`
    - Builtin filter mode, but `close` will close and escape
- `prev_change` & `next_change`
    - Jump to previous/next changed file in the current folder
- `prev_tag` & `next_tag`
    - Jump to previous/next tagged file in the current folder; requires [`tag`](https://github.com/jdberry/tag/).
- `prev_selected` & `next_selected`
    - Jump to previous/next selected file in the current tab
- `edit_symlink`
    - Edit the target of a symlink, with the input pre-filled with the current target

## Usage

Put this in your `keymap.toml`:

```toml
[manager]
prepend_keys = [
  { on = "/",        run = "plugin my-async find",         desc = "Find" },
  { on = "f",        run = "plugin my-async filter",       desc = "Filter" },
  { on = ["[", "c"], run = "plugin my-async prev_change",  desc = "Previous git change" },
  { on = ["]", "c"], run = "plugin my-async next_change",  desc = "Next git change" },
  { on = "R",        run = "plugin my-async edit_symlink", desc = "Edit symlink target" },
  # ...
]

[input]
prepend_keymap = [
  { on = "<esc>", run = "close", desc = "Cancel input" },
]
```

## License

This plugin is MIT-licensed. For more information check the [LICENSE](LICENSE) file.
