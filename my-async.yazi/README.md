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
- `copy_new_dir` / `move_new_dir`
    - Copy or move selected files (across all tabs, plus yanked files) into a new folder `Folder with selected items` in the hovered folder, or next to the hovered file
    - Uses Yazi's own `paste`, so it runs as a task and also works in remote directories
- `shell` / `shell_block`
    - Run an interactive shell command with a login shell
    - In remote directories, `shell` runs the command where the files are, over `ssh` for `sftp://` and with `docker exec` for `docker://`. `shell_block` is not available there.
- `exec`
    - Write a command over the selected files (across all tabs, plus yanked files) in `nvim`, where they are `$1`..`$n`, then run it in the terminal and wait for Enter before returning; `:cq` cancels
    - In remote directories, it runs where the files are, like `shell`; every file has to be on the same host or container as the current directory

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
