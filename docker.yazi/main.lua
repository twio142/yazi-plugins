--- @since 26.09.01
--- @diagnostic disable: undefined-global

-- A VFS provider for the filesystems of running Docker containers. Read-only on 26.9.1; on nightly
-- it also creates, renames, removes and writes files (the latter covers pasting in and `upload`).
--
-- Yazi's custom VFS API changed between 26.9.1 and nightly, so both shapes are handled here:
--   * 26.9.1:  ops `Metadata`/`SymlinkMetadata`, `Cha` objects, `ReadDir` returns a list,
--              `Read` is stateless (`offset` + `len`) and returns bytes.
--   * nightly: ops `Stat`/`Lstat`, `Stat` objects, `ReadDir` and `Read` return `ya.co` streams,
--              `Open` returns a handle, capabilities are a table of op flags.
-- The global `Stat` constructor only exists on nightly, which is how the API is detected.

local M = {}

local NIGHTLY = Stat ~= nil

-- mode(hex) size mtime atime ctime uid gid nlink ino name
-- Supported by both GNU coreutils and BusyBox `stat`.
local FMT = "%f %s %Y %X %Z %u %g %h %i %n"

-- Prints lstat lines, a `//` separator, then followed-stat lines for every entry of a directory.
-- Unmatched globs stay literal and fail `stat` silently, so empty directories print nothing.
local LIST = [[
cd -- "$2" || exit 1
set -- "$1" * .[!.]* ..?*
fmt=$1; shift
stat -c "$fmt" -- "$@" 2>/dev/null
echo //
stat -L -c "$fmt" -- "$@" 2>/dev/null
exit 0
]]

local function fail(kind, message, ...)
	return Error.fs({ kind = kind, message = string.format(message, ...) })
end

-- For actions that are skipped rather than failed. Keep `content` free of per-file details: Yazi
-- drops a notification identical to one on screen, so a batch of files shows a single message.
local function notice(content)
	ya.notify({ title = "Docker", content = content, level = "warn", timeout = 5 })
end

local READ_ONLY = "Containers are read-only on Yazi 26.9.1, nothing was changed. Managing files needs Yazi nightly."

local function classify(stderr)
	stderr = (stderr or ""):gsub("%s+$", "")
	local kind = "Other"
	if stderr:find("File exists", 1, true) or stderr:find("cannot overwrite existing file", 1, true) then
		kind = "AlreadyExists" -- The latter is bash's `set -C` message
	elseif stderr:find("Directory not empty", 1, true) then
		kind = "DirectoryNotEmpty"
	elseif stderr:find("Read-only file system", 1, true) then
		kind = "ReadOnlyFilesystem"
	elseif stderr:find("No space left on device", 1, true) then
		kind = "StorageFull"
	elseif stderr:find("No such file or directory", 1, true) or stderr:find("No such container", 1, true) then
		kind = "NotFound"
	elseif stderr:find("Permission denied", 1, true) then
		kind = "PermissionDenied"
	elseif stderr:find("Not a directory", 1, true) then
		kind = "NotADirectory"
	elseif stderr:find("Is a directory", 1, true) then
		kind = "IsADirectory"
	end
	return fail(kind, "%s", stderr ~= "" and stderr or "docker exec failed")
end

local function container(url)
	local name = url.spec.domain
	if not name or name == "" or name == "*" then
		return nil, fail("InvalidInput", "Missing container name, use docker://<container>")
	end
	return tostring(name)
end

local function path_of(url)
	local p = tostring(url.path)
	return p == "" and "/" or p
end

local function docker(args)
	local output, err = Command("docker"):arg(args):stdout(Command.PIPED):stderr(Command.PIPED):output()
	if not output then
		return nil, fail("Other", "Failed to run docker: %s", err)
	elseif not output.status.success then
		return nil, classify(output.stderr)
	end
	return output.stdout
end

local function exec(url, ...)
	local ctr, err = container(url)
	if not ctr then
		return nil, err
	end
	return docker({ "exec", ctr, ... })
end

local function parse(line)
	local mode, len, mtime, atime, ctime, uid, gid, nlink, ino, name =
		line:match("^(%x+) (%d+) (%d+) (%d+) (%d+) (%d+) (%d+) (%d+) (%d+) (.*)$")
	if not mode then
		return
	end
	return {
		mode = tonumber(mode, 16) & 0xffff,
		len = tonumber(len),
		mtime = tonumber(mtime),
		atime = tonumber(atime),
		ctime = tonumber(ctime),
		uid = tonumber(uid),
		gid = tonumber(gid),
		nlink = tonumber(nlink),
		ino = tonumber(ino),
		name = name,
	}
end

local S_IFMT, S_IFLNK = 0xf000, 0xa000

local function is_link(raw)
	return raw and (raw.mode & S_IFMT) == S_IFLNK
end

local function basename(path)
	return path:match("([^/]+)/*$") or ""
end

-- Builds a `Stat` (nightly) or `Cha` (26.9.1) from parsed `stat` output.
local function make(raw, name, follow)
	local t = {
		kind = (name:sub(1, 1) == "." and 2 or 0) | (follow and 1 or 0),
		mode = raw.mode,
		len = raw.len,
		mtime = raw.mtime,
		atime = raw.atime,
		ctime = raw.ctime,
		uid = raw.uid,
		gid = raw.gid,
		nlink = raw.nlink,
	}
	if NIGHTLY then
		t.ino = raw.ino
		return Stat(t)
	end
	return Cha(t)
end

-- Returns `stat`, `lstat` for an entry, given its unfollowed and (optional) followed raw stats.
local function pair(lraw, fraw, name)
	local lstat = make(lraw, name, false)
	if not is_link(lraw) then
		return lstat, lstat
	end
	return make(fraw or lraw, name, true), lstat
end

local function stat_raw(url, follow)
	local args = { "stat" }
	if follow then
		args[#args + 1] = "-L"
	end
	for _, a in ipairs({ "-c", FMT, "--", path_of(url) }) do
		args[#args + 1] = a
	end

	local out, err = exec(url, table.unpack(args))
	if not out then
		return nil, err
	end
	local raw = parse(out:match("^[^\n]*"))
	if not raw then
		return nil, fail("InvalidData", "Unexpected stat output: %s", out)
	end
	return raw
end

local function stat(url, follow)
	local lraw, err = stat_raw(url, false)
	if not lraw then
		return nil, err
	end

	local name = basename(path_of(url))
	if not follow or not is_link(lraw) then
		return make(lraw, name, false)
	end
	local fraw, err = stat_raw(url, true)
	if not fraw then
		return nil, err -- Dangling symlink
	end
	return make(fraw, name, true)
end

local function file(url)
	local lraw, err = stat_raw(url, false)
	if not lraw then
		return nil, err
	end

	local name = basename(path_of(url))
	local fraw = is_link(lraw) and stat_raw(url, true) or nil
	local st, lst = pair(lraw, fraw, name)
	if NIGHTLY then
		return File({ url = url, stat = st, lstat = lst })
	end
	return File({ url = url, cha = st })
end

local function list(url)
	local out, err = exec(url, "sh", "-c", LIST, "sh", FMT, path_of(url))
	if not out then
		return nil, err
	end

	local lstats, follows, order, second = {}, {}, {}, false
	for line in out:gmatch("[^\n]+") do
		if line == "//" then
			second = true
		else
			local raw = parse(line)
			if raw and raw.name ~= "." and raw.name ~= ".." then
				if second then
					follows[raw.name] = raw
				elseif not lstats[raw.name] then
					lstats[raw.name] = raw
					order[#order + 1] = raw.name
				end
			end
		end
	end

	local entries = {}
	for _, name in ipairs(order) do
		local st, lst = pair(lstats[name], follows[name], name)
		local child = url:join(name)
		if NIGHTLY then
			entries[#entries + 1] = File({ url = child, stat = st, lstat = lst })
		else
			entries[#entries + 1] = { file = File({ url = child, cha = st }), cha = lst }
		end
	end
	return entries
end

-- Relative URLs, including a bare `docker://<container>`, resolve against the container's
-- working directory, the same directory `docker exec` starts in.
local function absolute(url)
	if url.is_absolute then
		return fs.clean_url(url)
	end

	local ctr, err = container(url)
	if not ctr then
		return nil, err
	end
	local out, err = docker({ "inspect", "--type", "container", "--format", "{{.Config.WorkingDir}}", ctr })
	if not out then
		return nil, err
	end

	local wd = out:gsub("%s+$", "")
	local abs = url:join(wd == "" and "/" or wd)
	local rel = tostring(url.path)
	if rel ~= "" then
		abs = abs:join(rel)
	end
	return fs.clean_url(abs)
end

local function offset_of(job)
	return tonumber(tostring(job.offset)) or 0
end

local function read_only(demand)
	if demand.write or demand.append or demand.create or demand.create_new or demand.truncate then
		return fail("PermissionDenied", "docker VFS is read-only")
	end
end

-- Stable: read `len` bytes at `offset` in one exec, since each call is a fresh, stateless request.
local function read_range(job)
	local script = 'tail -c +"$1" -- "$2" | head -c "$3"'
	return exec(job.url, "sh", "-c", script, "sh", tostring(offset_of(job) + 1), path_of(job.url), tostring(job.len))
end

-- Nightly: stream the file from `offset` to EOF.
local function read_stream(job)
	return ya.co(function()
		local ctr, err = container(job.url)
		if not ctr then
			return nil, err
		end

		local child, err = Command("docker")
			:arg({ "exec", ctr, "tail", "-c", "+" .. (offset_of(job) + 1), "--", path_of(job.url) })
			:stdout(Command.PIPED)
			:stderr(Command.PIPED)
			:spawn()
		if not child then
			return nil, fail("Other", "Failed to run docker: %s", err)
		end

		local stderr = ""
		while true do
			local data, event, err = child:read(65536)
			if err then
				return nil, err
			elseif event == 0 then
				coroutine.yield(data)
			elseif event == 1 then
				stderr = stderr .. data
			else
				break
			end
		end

		local status, err = child:wait()
		if not status then
			return nil, err
		elseif not status.success then
			return nil, classify(stderr)
		end
	end)
end

-- Writes (nightly only) ------------------------------------------------------------------------

local function num(id)
	return tonumber(tostring(id))
end

-- `docker exec` may run with umask 000 (it did in testing), which would make everything created
-- world-writable. Use the usual login-shell default instead: files 644, directories 755.
local UMASK = "umask 022; "

local function sh(url, script, ...)
	return exec(url, "sh", "-c", UMASK .. script, "sh", ...)
end

local function handle()
	-- Not random-access: reads and writes each stream through one `docker exec`.
	return { id = ya.id("ft"), random = "none" }
end

local function chmod(url, attrs)
	local mode = attrs and attrs.mode
	if not mode then
		return true
	end
	-- `--` before the mode: BSD-style `chmod` stops parsing options at the mode.
	local out, err = exec(url, "chmod", "--", string.format("%o", mode & 0xfff), path_of(url))
	return out ~= nil, err
end

-- `create_new` fails if anything exists at the path (`set -C`); otherwise create or truncate,
-- requiring an existing file unless `create` is set.
local function create(url, demand)
	local script
	if demand.create_new then
		script = 'set -C; : > "$1"'
	elseif demand.create then
		script = ': > "$1"'
	else
		script = '[ -e "$1" ] || { echo "$1: No such file or directory" >&2; exit 1; }; : > "$1"'
	end
	return sh(url, script, path_of(url))
end

local function open_write(job)
	local d = job.demand
	if d.append or d.read then
		return nil, fail("Unsupported", "docker VFS only supports write-only, truncating writes")
	elseif not (d.create_new or d.truncate) then
		return nil, fail("Unsupported", "docker VFS writes require truncate or create_new")
	end

	local out, err = create(job.url, d)
	if not out then
		return nil, err
	end
	chmod(job.url, job.attrs) -- Best effort, like the local filesystem's creation mode
	return handle()
end

-- Streams every chunk into `cat` in the container. Chunks must be sequential; the first chunk's
-- offset picks truncating (`>`, offset 0) or appending (`>>`, a continued stream).
local function write_stream(job)
	return ya.co(function()
		local ctr, err = container(job.url)
		if not ctr then
			return nil, err
		end

		local chunk, ok = job.stream()
		if not ok then
			return -- Nothing to write
		end

		local pos = num(chunk.from)
		local script = UMASK .. (pos == 0 and 'cat > "$1"' or 'cat >> "$1"')
		local child, err = Command("docker")
			:arg({ "exec", "-i", ctr, "sh", "-c", script, "sh", path_of(job.url) })
			:stdin(Command.PIPED)
			:stdout(Command.NULL)
			:stderr(Command.PIPED)
			:spawn()
		if not child then
			return nil, fail("Other", "Failed to run docker: %s", err)
		end

		local werr
		while ok do
			if num(chunk.from) ~= pos then
				werr = fail("Unsupported", "docker VFS only supports sequential writes")
				break
			end
			local written, e = child:write_all(chunk.bytes)
			if not written then
				werr = e
				break
			end
			pos = num(chunk.to)
			coroutine.yield(chunk.to)
			chunk, ok = job.stream()
		end

		child:flush()
		ya.drop(child:take_stdin())
		if werr then
			child:start_kill()
		end

		local status, e = child:wait()
		local stderr = ""
		while true do
			local data, event = child:read(4096)
			if event == 1 then
				stderr = stderr .. data
			elseif event ~= 0 then
				break
			end
		end

		if werr then
			return nil, stderr ~= "" and classify(stderr) or werr
		elseif not status then
			return nil, e
		elseif not status.success then
			return nil, classify(stderr)
		end
	end)
end

local ops = {}

function ops.Capabilities()
	if not NIGHTLY then
		return { symlink = false, hard_link = false, trash = false, copy_progressive = false }
	end
	return {
		absolute = 1,
		canonicalize = 1,
		casefold = 1,
		domains = 1,
		file = 1,
		lstat = 1,
		open = 1,
		read_dir = 1,
		read_link = 1,
		reroute = 1, -- 0b01: reroute relative URLs only
		revalidate = 1,
		stat = 1,
		-- Writes. No `trash`: containers have none, so deleting must be an explicit permanent delete.
		create_dir = 1,
		create_dir_all = 1,
		create_file = 1,
		create_file_new = 1,
		remove_dir = 1,
		remove_dir_all = 1,
		remove_file = 1,
		rename = 1,
		set_attrs = 1,
	}
end

function ops.Absolute(job)
	return absolute(job.url)
end

function ops.Canonicalize(job)
	return absolute(job.url)
end

function ops.Casefold(job)
	return job.url
end

function ops.Stat(job)
	return stat(job.url, true)
end

function ops.Lstat(job)
	return stat(job.url, false)
end

ops.Metadata, ops.SymlinkMetadata = ops.Stat, ops.Lstat

function ops.File(job)
	return file(job.url)
end

-- Nightly resolves relative URLs, e.g. a bare `docker://<container>`, through `Reroute` rather
-- than `Absolute`. Without it the URL stays relative and Yazi mislists the directory.
function ops.Reroute(job)
	local url, err = absolute(job.url)
	if not url then
		return nil, err
	end
	return file(url)
end

function ops.ReadDir(job)
	if not NIGHTLY then
		return list(job.url)
	end
	return ya.co(function()
		local entries, err = list(job.url)
		if not entries then
			return nil, err
		end
		for _, f in ipairs(entries) do
			coroutine.yield(f)
		end
	end)
end

function ops.Revalidate(job)
	local new, err = file(job.file.url)
	if not new then
		return nil, err
	end

	local a, b
	if NIGHTLY then
		a, b = job.file.stat, new.stat
	else
		a, b = job.file.cha, new.cha
	end
	if a.mtime ~= b.mtime or a.len ~= b.len or a.mode ~= b.mode then
		return new
	end
end

function ops.ReadLink(job)
	local out, err = exec(job.url, "readlink", "--", path_of(job.url))
	if not out then
		return nil, err
	end
	return Path.os(out:gsub("\n$", ""))
end

function ops.Domains()
	local out, err = docker({ "ps", "--format", "{{.Names}}" })
	if not out then
		return nil, err
	end
	local names = {}
	for name in out:gmatch("[^\n]+") do
		names[#names + 1] = name
	end
	return names
end

function ops.Open(job)
	local d = job.demand
	if NIGHTLY and (d.write or d.append or d.create or d.create_new or d.truncate) then
		return open_write(job)
	end

	local err = read_only(d)
	if err then
		-- 26.9.1: creating a file drops this error silently, so notify too. Pasting into a container
		-- still fails as a task, since skipping it would report a copy that never happened.
		notice(READ_ONLY)
		return nil, err
	end

	local st, err = stat(job.url, true)
	if not st then
		return nil, err
	elseif st.is_dir then
		return nil, fail("IsADirectory", "Is a directory: %s", path_of(job.url))
	end

	if NIGHTLY then
		-- Not random-access: each `Read` streams from its offset to EOF through one `docker exec`,
		-- so a single sequential stream beats Yazi's 4 concurrent chunked reads.
		return { id = ya.id("ft"), random = "none" }
	end
	return 0
end

function ops.Read(job)
	if NIGHTLY then
		return read_stream(job)
	end
	return read_range(job)
end

function ops.Close()
	return true
end

-- Write ops are nightly only. On 26.9.1 they stay unregistered, so they fall through to the
-- "Unsupported" error in `M:provide`.
if NIGHTLY then
	local function ok(out, err)
		return out ~= nil, err
	end

	function ops.CreateDir(job)
		return ok(sh(job.url, 'mkdir -- "$1"', path_of(job.url)))
	end

	function ops.CreateDirAll(job)
		return ok(sh(job.url, 'mkdir -p -- "$1"', path_of(job.url)))
	end

	function ops.CreateFile(job)
		local out, err = create(job.url, { create = true, truncate = true })
		return out and handle(), err
	end

	function ops.CreateFileNew(job)
		local out, err = create(job.url, { create_new = true })
		return out and handle(), err
	end

	function ops.RemoveFile(job)
		return ok(exec(job.url, "rm", "--", path_of(job.url)))
	end

	function ops.RemoveDir(job)
		return ok(exec(job.url, "rmdir", "--", path_of(job.url)))
	end

	function ops.RemoveDirAll(job)
		return ya.co(function()
			local path = path_of(job.url)
			if path:match("^/*$") then
				return nil, fail("InvalidInput", "Refusing to remove the container's root directory")
			end
			local out, err = exec(job.url, "rm", "-rf", "--", path)
			if not out then
				return nil, err
			end
		end)
	end

	-- Overwrites an existing file at the target, like rename(2), which `upload` relies on. Unlike
	-- plain `mv`, never moves the source *into* an existing directory.
	local RENAME = [[
if [ -d "$2" ] && [ ! -L "$2" ]; then echo "mv: $2: Is a directory" >&2; exit 1; fi
exec mv -f -- "$1" "$2"
]]

	function ops.Rename(job)
		local from, to = job.from, job.to
		if to.spec.scheme ~= from.spec.scheme or tostring(to.spec.domain) ~= tostring(from.spec.domain) then
			return nil, fail("CrossesDevices", "Cannot rename across containers")
		end
		local out, err = sh(from, RENAME, path_of(from), path_of(to))
		return out and to, err
	end

	function ops.SetAttrs(job)
		return chmod(job.url, job.attrs) -- Timestamps are not set
	end

	-- Containers have no trash. `remove` creates the task without checking capabilities, so an
	-- error here would show up as a failed task: notify instead, and leave the file in place.
	function ops.Trash()
		notice("Containers have no trash, nothing was moved. Delete permanently instead (`D` by default).")
		return true
	end

	function ops.Write(job)
		return write_stream(job)
	end
end

-- MIME fetcher, for 26.9.1. It only resolves MIME types for local and SFTP files, and spot and
-- preview wait until a file has one. Many images ship without `file`, so read the first bytes of
-- every file in one `docker exec` (hex-encoded, so they survive line splitting) and run the local
-- `file` on them. Unreadable files print `-`.
local HEAD = [[
for f; do
	if [ -r "$f" ]; then head -c 4096 -- "$f" | od -An -v -tx1 | tr -d ' \n'; echo; else echo -; fi
done
]]

local function unhex(s)
	return (s:gsub("%x%x", function(h)
		return string.char(tonumber(h, 16))
	end))
end

local function sniff(bytes)
	if bytes == "" then
		return "inode/x-empty"
	end

	local child = Command(os.getenv("YAZI_FILE_ONE") or "file")
		:arg({ "-b", "--mime-type", "-" })
		:stdin(Command.PIPED)
		:stdout(Command.PIPED)
		:stderr(Command.NULL)
		:spawn()
	if not child then
		return nil
	end

	child:write_all(bytes)
	child:flush()
	ya.drop(child:take_stdin())
	local line = child:read_line()
	child:wait()
	return line and require("mime.local").match_mimetype(line)
end

function M:fetch(job)
	return ya.co(function()
		local groups, order = {}, {}
		for _, f in ipairs(job.files) do
			local ctr, err = container(f.url)
			if not ctr then
				coroutine.yield(f, { error = err })
			else
				if not groups[ctr] then
					groups[ctr], order[#order + 1] = {}, ctr
				end
				table.insert(groups[ctr], f)
			end
		end

		local updates = {}
		for _, ctr in ipairs(order) do
			local files, args = groups[ctr], { "exec", ctr, "sh", "-c", HEAD, "sh" }
			for _, f in ipairs(files) do
				args[#args + 1] = path_of(f.url)
			end

			local out, err = docker(args)
			local lines = {}
			for line in (out or ""):gmatch("([^\n]*)\n") do
				lines[#lines + 1] = line
			end

			for i, f in ipairs(files) do
				local mime = lines[i] and lines[i] ~= "-" and sniff(unhex(lines[i]))
				if not mime then
					local e = err or fail("Other", "Failed to determine MIME type for `%s`", f.url)
					coroutine.yield(f, { error = e, retry = err ~= nil })
				elseif coroutine.yield(f, { mime }) then
					updates[f.url] = mime
				end
			end
		end

		if next(updates) then
			ya.emit("update_mimes", { updates = updates })
		end
	end)
end

-- Nightly only: 26.9.1 has no `vf` global, so register the scheme in `vfs.toml` there instead.
function M:setup()
	if vf == nil then
		return
	end
	local service = { kind = "scope", run = "docker" }
	if vf.docker then
		vf.docker["*"] = service
	else
		vf.docker = { ["*"] = service }
	end
end

-- 26.9.1 ops that change the container, skipped with a notification. Create and rename drop
-- provider errors silently there, and delete calls `RemoveFile` per file, so failing isn't useful.
local STABLE_SKIPPED = {
	CreateDir = true,
	HardLink = true,
	RemoveDir = true,
	RemoveDirAll = true,
	RemoveFile = true,
	Rename = true,
	SetAttrs = true,
	SetLen = true,
	Symlink = true,
	Trash = true,
}

function M:provide(job)
	local op = ops[job.op]
	if op then
		return op(job)
	elseif not NIGHTLY and STABLE_SKIPPED[job.op] then
		notice(READ_ONLY)
		return true
	end
	if NIGHTLY then
		return false, fail("Unsupported", "docker VFS does not support %s", job.op)
	end
	return false, fail("Unsupported", "docker VFS does not support %s (read-only on 26.9.1)", job.op)
end

return M
