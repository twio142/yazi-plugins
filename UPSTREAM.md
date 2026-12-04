# Upstream

Plugins in this repo that are forked from [yazi-rs/plugins](https://github.com/yazi-rs/plugins). Each was last synced with upstream at the base commit, the latest upstream commit touching that plugin when it was synced.

| Plugin                                                          | Upstream                                                                              | Base                                                                                                         |
| --------------------------------------------------------------- | ------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------ |
| [`git.yazi`](git.yazi)                                          | [`git.yazi`](https://github.com/yazi-rs/plugins/tree/main/git.yazi)                   | [`f703392`](https://github.com/yazi-rs/plugins/commit/f703392) (2026-09-18)                                  |
| [`toggle-pane.yazi`](toggle-pane.yazi)                          | [`toggle-pane.yazi`](https://github.com/yazi-rs/plugins/tree/main/toggle-pane.yazi)   | [`6af9bf2`](https://github.com/yazi-rs/plugins/commit/6af9bf2) (2026-08-18)                                  |
| [`advanced-search.yazi`](advanced-search.yazi) (`smart_filter`) | [`smart-filter.yazi`](https://github.com/yazi-rs/plugins/tree/main/smart-filter.yazi) | [`5d461d8`](https://github.com/yazi-rs/plugins/commit/5d461d8) (2026-07-04)                                  |

To check for upstream changes since the base: `gh api "repos/yazi-rs/plugins/commits?path=<plugin>.yazi&since=<base date>"`.

## git.yazi

`main.lua` and `README.md` are upstream's, with one change:

- **Status lookup uses the URL's path** (`url.path`) instead of the whole URL, and collapses `dir/../` segments before looking it up, so files reached through `..` or listed outside a regular directory still get their status.

## toggle-pane.yazi

`main.lua` and `README.md` are upstream's, with one change:

- **`ratio-A,B,C` action**: toggles a custom ratio, e.g. `ratio-1,4,0`. Running it again with the same ratio restores the original one.

## advanced-search.yazi

`advanced-search` replaced the fork of `smart-filter.yazi` in `c917f6d`. Its `smart_filter` action is upstream's plugin, alongside the fork's own `find`, `filter`, `git_changes` and jump actions. It has all upstream changes except the prompt position.

Changes in `smart_filter`:

- **<kbd>Enter</kbd> reveals the hovered file** and keeps the filter, instead of clearing it and entering the directory or opening the file.
- **The prompt opens next to the hovered file** (`pos = { "hovered", w = 50, x = 13, y = 1 }`) instead of at the top center. The prompt is shared with `find` and `filter`.
