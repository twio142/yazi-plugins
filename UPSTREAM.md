# Upstream

Plugins in this repo that are forked from [yazi-rs/plugins](https://github.com/yazi-rs/plugins). The base is the upstream commit whose `main.lua` is closest to the fork's.

| Plugin | Upstream | Base | Upstream since |
|---|---|---|---|
| [`git.yazi`](git.yazi) | [`git.yazi`](https://github.com/yazi-rs/plugins/tree/main/git.yazi) | [`3f2b882`](https://github.com/yazi-rs/plugins/commit/3f2b8822aa77f8699d70803ef1407ef7a2a77b0d) (2026-08-12) | 3 commits |
| [`toggle-pane.yazi`](toggle-pane.yazi) | [`toggle-pane.yazi`](https://github.com/yazi-rs/plugins/tree/main/toggle-pane.yazi) | [`86d28e4`](https://github.com/yazi-rs/plugins/commit/86d28e4fb4f25f36cc501b8cb0badb37a6b14263) (2025-06-18) | 3 commits |
| [`advanced-search.yazi`](advanced-search.yazi) (`smart_filter`) | [`smart-filter.yazi`](https://github.com/yazi-rs/plugins/tree/main/smart-filter.yazi) | [`0725851`](https://github.com/yazi-rs/plugins/commit/07258518f3bffe28d87977bc3e8a88e4b825291b) (2025-02-07) | 9 commits |

## git.yazi

Changes in the fork:

- **Staged changes show as added.** Status `M` or `T` in the worktree column (`.[MT]`) is `modified`; `A`, `C` or `M` in the index column (`[ACM].`) is `added`. Upstream at the base matched `[MT]` and `[AC]` anywhere in the status.
- **Status lookup uses the URL's path** (`url.path`) instead of the whole URL, and collapses `dir/../` segments before looking it up, so files reached through `..` or listed outside a regular directory still get their status.
- `ui.Line({ ... })` is written with parentheses (formatting only).

Upstream since the base:

- [`6f26ae0`](https://github.com/yazi-rs/plugins/commit/6f26ae0) simplifies the plugin with the new fetcher API: `fetch` returns `require("noop"):fetch(job)` or a `retry` coroutine instead of `true`/`false`, and logs spawn errors with `ya.err`. The fork still has the older `fetch_compact` wrapper for this.
- [`efa4d79`](https://github.com/yazi-rs/plugins/commit/efa4d79) separates staged and unstaged modifications into `staged` and `unstaged` states, with their own `staged`/`unstaged` styles and `staged_sign`/`unstaged_sign` signs, replacing `modified`. This overlaps with the fork's own staged-as-added change.
- [`f703392`](https://github.com/yazi-rs/plugins/commit/f703392) renames `cha` to `stat` for Yazi's new `stat`/`lstat` API.

## toggle-pane.yazi

Changes in the fork:

- **`ratio-A,B,C` action**: toggles a custom ratio, e.g. `ratio-1,4,0`. Running it again with the same ratio restores the configured one.
- **Nightly `rt.mgr.ratio`**: reads the ratio as an array (`ratio[1]`, `ratio[2]`, `ratio[3]`), as nightly returns it, instead of by field name.

The fork still resizes panes by overriding `Tab.layout`, as upstream did at the base.

Upstream since the base:

- [`4ffa48f`](https://github.com/yazi-rs/plugins/commit/4ffa48f) and [`39aaf6d`](https://github.com/yazi-rs/plugins/commit/39aaf6d) stop overriding `Tab.layout` and set `rt.mgr.ratio` directly, using Yazi's dynamic layout API. Maximized panes use `9999` instead of `65535`.
- [`6af9bf2`](https://github.com/yazi-rs/plugins/commit/6af9bf2) bumps the minimum version to 26.8.15.

## advanced-search.yazi

`advanced-search` replaced the fork of `smart-filter.yazi` in `c917f6d`. Its `smart_filter` action is upstream's plugin, alongside the fork's own `find`, `filter`, `git_changes` and jump actions.

Changes in `smart_filter`:

- **<kbd>Enter</kbd> reveals the hovered file** and keeps the filter, instead of clearing it and entering the directory or opening the file.
- **The prompt opens next to the hovered file** (`pos = { "hovered", w = 50, x = 13, y = 1 }`) instead of at the top center. The prompt is shared with `find` and `filter`.
- After entering a directory, the new prompt is titled `Smart filter::`, with a doubled colon.

Upstream since the base:

- [`de53d90`](https://github.com/yazi-rs/plugins/commit/de53d90) fixes a running microtask.
- [`c699d1b`](https://github.com/yazi-rs/plugins/commit/c699d1b), [`cf2c6d8`](https://github.com/yazi-rs/plugins/commit/cf2c6d8) and [`5d461d8`](https://github.com/yazi-rs/plugins/commit/5d461d8) move the prompt to the top center.
- The rest are version bumps and compatibility updates ([`3d0c7c6`](https://github.com/yazi-rs/plugins/commit/3d0c7c6), [`d642bfb`](https://github.com/yazi-rs/plugins/commit/d642bfb), [`86d28e4`](https://github.com/yazi-rs/plugins/commit/86d28e4), [`7c174cc`](https://github.com/yazi-rs/plugins/commit/7c174cc), [`517619a`](https://github.com/yazi-rs/plugins/commit/517619a)).
