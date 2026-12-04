# vcs-files.yazi

Show the files changed in the current Git repository (untracked, modified, staged, etc.), including changes outside the current directory. Deleted files are left out.

Works with Yazi 26.9.1 and nightly.

## Usage

```toml
# keymap.toml
[[mgr.prepend_keymap]]
on   = [ "g", "/" ]
run  = "plugin vcs-files"
desc = "Git changes"
```

## License

This plugin is MIT-licensed. For more information check the [LICENSE](LICENSE) file.
