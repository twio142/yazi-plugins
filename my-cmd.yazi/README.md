# my-cmd.yazi

## Features

- `smart`: smart actions
    - `enter`: open shell in directory / open file in editor
    - `open-neww`: open in new tmux window
    - `cd`: open shell in cwd
    - `esc`: unyank / escape
    - `up` / `down`: rotate when hitting top / bottom
    - `parent-up` / `parent-down`: Go up / down in the parent directory
    - `next-tab`: go to next tab, create if not exists
    - `split`: open hovered file in a split
    - `vsplit`: open hovered file in a vertical split
    - `copy-path`: copy hovered file's path
    - `copy-cwd`: copy cwd path
- `on_selection`
    - Act on selected files across all tabs
    - `copy` / `copy-force`: copy selected files to the hovered path
    - `move` / `move-force`: move selected files to the hovered path
    - `symlink` / `relative-symlink` / `symlink-force` / `relative-symlink-force`: create symlinks to selected files in the hovered path
    - `hardlink` / `relative-hardlink` / `hardlink-force` / `relative-hardlink-force`: create hardlinks to selected files in the hovered path
    - `delete`: delete selected files
    - `diff`: compare two selected files
    - `edit`: open selected files in editor
    - `enter`: open selected files, skipping directories, in the parent Neovim (via `nvr`), a tmux float (via `tmux-edit`), or `nvim`
    - `rename`: rename selected files
    - `exec`: edit a command with selected files and execute.
- `git`
    - `add`: git add selected files
    - `unstage`: git reset selected files
    - `revert`: revert selected files to last commit

## Remote directories

In remote directories (`sftp://`, `docker://` and other VFS providers):

- `smart enter` on a directory and `smart cd` open a shell there in Yazi itself, over `ssh` for `sftp://` and with `docker exec` for `docker://`. Other schemes are rejected.
- `smart enter` on a file uses Yazi's `open`, which downloads the file first.
- `on_selection edit` runs `${EDITOR:-vi}` like Yazi's `edit` opener, on the downloaded copies. Yazi uploads the edits back.
- `on_selection` `copy`, `move`, `delete`, `rename` and the `symlink` and `hardlink` variants use Yazi's own commands, and `diff` compares the downloaded copies.
- Everything else shows a warning and does nothing.

## Usage

Put this in your `keymap.toml`:

```toml
[manager]
prepend_keys = [
  { on = "enter", run = "plugin my-cmd 'smart enter'", desc = "Open shell / edit file" },
  { on = ["<C-l>", "c"], run = "plugin my-cmd 'on_selection copy'", desc = "Copy selected files here" },
  # ...
]
```
