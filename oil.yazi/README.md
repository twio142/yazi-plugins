# oil.yazi

`delete`, `yank`, `put`, and `add` files with ease.

`shell` / `shell_block`: run interactive shell command with a login shell.

In remote directories (`sftp://`, `docker://` and other VFS providers), `delete`, `add` and `put` fall back to Yazi's own `remove`, `create` and `paste`. `shell` runs the command where the files are, over `ssh` for `sftp://` and with `docker exec` for `docker://`. `shell_block` is not available there.
