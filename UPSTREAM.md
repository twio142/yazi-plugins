# Upstream

Plugins in this repo that are forked from [yazi-rs/plugins](https://github.com/yazi-rs/plugins). Each was last synced with upstream at the base commit, the latest upstream commit touching that plugin when it was synced.

| Plugin                                                          | Upstream                                                                              | Base                                                                                                         |
| --------------------------------------------------------------- | ------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------ |
| [`git.yazi`](git.yazi)                                          | [`git.yazi`](https://github.com/yazi-rs/plugins/tree/main/git.yazi)                   | [`f703392`](https://github.com/yazi-rs/plugins/commit/f703392) (2026-09-18)                                  |
| [`toggle-pane.yazi`](toggle-pane.yazi)                          | [`toggle-pane.yazi`](https://github.com/yazi-rs/plugins/tree/main/toggle-pane.yazi)   | [`6af9bf2`](https://github.com/yazi-rs/plugins/commit/6af9bf2) (2026-08-18)                                  |
| [`smart-filter.yazi`](smart-filter.yazi)                        | [`smart-filter.yazi`](https://github.com/yazi-rs/plugins/tree/main/smart-filter.yazi) | [`5d461d8`](https://github.com/yazi-rs/plugins/commit/5d461d8) (2026-07-04)                                  |
| [`vcs-files.yazi`](vcs-files.yazi)                              | [`vcs-files.yazi`](https://github.com/yazi-rs/plugins/tree/main/vcs-files.yazi)       | [`f703392`](https://github.com/yazi-rs/plugins/commit/f703392) (2026-09-18)                                  |

To check for upstream changes since the base: `gh api "repos/yazi-rs/plugins/commits?path=<plugin>.yazi&since=<base date>"`.

## git.yazi

`main.lua` and `README.md` are upstream's, with two changes:

- **Status lookup uses the URL's path** (`url.path`) instead of the whole URL, and collapses `dir/../` segments before looking it up, so files reached through `..` or listed outside a regular directory still get their status.
- **Views work on nightly** (`vcs-files`, search results): `fetch` runs `git` on each URL's `physical` local path, and the linemode looks statuses up by it, while the folder is still keyed by the URL Yazi shows. 26.9.1 has no `physical`, so it keeps using the URL.

## toggle-pane.yazi

`main.lua` and `README.md` are upstream's, with one change:

- **`ratio-A,B,C` action**: toggles a custom ratio, e.g. `ratio-1,4,0`. Running it again with the same ratio restores the original one.

## smart-filter.yazi

`main.lua` and `README.md` are upstream's, with two changes:

- **<kbd>Enter</kbd> reveals the hovered file** and keeps the filter, instead of clearing it and entering the directory or opening the file.
- **The prompt opens next to the hovered file** (`pos = { "hovered", w = 50, x = 13, y = 1 }`) instead of at the top center.

## vcs-files.yazi

Split out of `advanced-search`'s former `git_changes` action. Like upstream, `main.lua` registers a `vcs` view through `vf` on nightly, and `old.lua` fills a search folder on 26.9.1. Changes:

- **Lists changes across the whole repository** with `git status --short -uall --no-renames`, relative to the current directory (`../other/file` for changes outside it). Upstream lists only changes under the current directory, with `git diff --name-only --relative HEAD` and `git ls-files --others --exclude-standard`.
- **Leaves out any status containing `D`**, and strips the quotes Git puts around unusual file names. Upstream leaves out files that no longer exist, and keeps the quotes.
- **Shows "No changed files"** instead of an empty view when nothing has changed, so `entry` runs asynchronously instead of with `@sync entry`.
- **`old.lua` is the plugin's original 26.9.1 code**, not upstream's, and also provides `get_changed_files` to `main.lua`.
