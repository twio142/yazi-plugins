# docker.yazi

Browse and manage the filesystem of running Docker containers in Yazi, as a custom VFS provider.

Works with both Yazi 26.9.1 and nightly, whose custom VFS APIs differ. The plugin detects which one it is running under. File management is nightly only:

| | Nightly | 26.9.1 |
|---|---|---|
| Browse, spot (file info), copy files out | Yes | Yes |
| Open and preview (via *Download and open*) | Yes | No |
| Create files and directories, rename, move, delete permanently | Yes | No |
| Paste files in, edit files (uploaded back automatically) | Yes | No |
| Trash | No | No |

On 26.9.1, creating, renaming, deleting and trashing are skipped with a notification and leave the container unchanged. Pasting files into a container fails as a task.

## Requirements

- The `docker` CLI on your `PATH`, able to reach a daemon (Docker Desktop, OrbStack, Colima, etc.).
- Inside the container: `sh`, `stat`, `tail`, `head` and `readlink`, plus `cat`, `mkdir`, `rm`, `rmdir`, `mv` and `chmod` for file management. GNU coreutils and BusyBox both work. Minimal images without a shell (distroless, `scratch`) are not supported.

## Setup

Register the `docker` scheme in `vfs.toml`:

```toml
[docker."*"]
kind = "scope"
run  = "docker"
```

On nightly you can instead call `setup()` in `init.lua`, which registers the same scheme for you:

```lua
require("docker"):setup()
```

On 26.9.1, also route `docker://` files to Yazi's built-in remote MIME fetcher in `yazi.toml`. That version only applies it to SFTP files, and spot waits until a file has a MIME type:

```toml
[plugin]
prepend_fetchers = [
	{ url = "docker://*", run = "mime.remote", prio = "high", group = "mime" },
]
```

Files then show as `vfs/absent` in spot. Don't add this rule on nightly, which already handles `docker://` files this way.

## Usage

URLs take the form `docker://<container>//<path>`, where `<container>` is a container name or ID:

```sh
yazi docker://my-container        # the container's WORKDIR, like `docker exec`
yazi docker://my-container//etc   # an absolute path
```

A URL without an absolute path starts in the container's working directory (`WORKDIR` in its image, or `/` if unset), the same directory `docker exec` starts in. This is only tested on nightly; on 26.9.1, use an absolute path such as `docker://my-container//app`.

From a keymap:

```toml
[[mgr.prepend_keymap]]
on   = [ "g", "D" ]
run  = "cd docker://my-container//"
desc = "Go to my-container"
```

On nightly, the names of running containers are offered as completions for `docker://` URLs.

### Opening and editing (nightly)

Container files are treated as remote files: they are downloaded into Yazi's cache before they can be opened or previewed. Press <kbd>Enter</kbd> on a file to *Download and open* it.

Edits are made to the downloaded copy, and Yazi uploads them back to the container when the editor exits. The upload first checks that the file in the container hasn't changed since it was downloaded, then writes the new contents to a temporary `.yazitmp` file next to it and renames that over the original.

### Deleting

Containers have no trash. Moving files to the trash (<kbd>d</kbd> by default) leaves them in place and shows a notification. Delete permanently instead (<kbd>D</kbd> by default).

## Limitations

- Commands run as the container's default user, usually root, so file management can change anything in the container.
- Writes replace a file's contents as a whole; files cannot be appended to or edited in place.
- Setting attributes only changes permissions; timestamps are left as they are.
- On 26.9.1, file contents are fetched with one `docker exec` per read request, so copying large files is slow. Nightly streams each file in a single `docker exec`.
- File names containing a newline are not listed correctly.
- Symlink targets are not shown in listings, though following symlinks works.
