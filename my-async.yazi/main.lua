---@diagnostic disable: undefined-global
--- @since 26.08.11
local M = {}

local function prompt(title)
	return ya.input({
		title = title .. ":",
		pos = { "hovered", w = 50, x = 13, y = 1 },
		realtime = true,
		debounce = 0.1,
	})
end

function M.find()
	local input = prompt("Find next")

	while true do
		local value, event = input:recv()
		if event ~= 1 and event ~= 3 then
			ya.emit("escape", { find = true })
			break
		end

		ya.emit("find_do", { value, smart = true })

		if event == 1 then
			return
		end
	end
end

local hovered = ya.sync(function()
	local h = cx.active.current.hovered
	if not h then
		return {}
	end

	return {
		url = h.url,
		is_dir = h.cha.is_dir,
		unique = #cx.active.current.files == 1,
		link_to = h.link_to,
		selected = h:is_selected(),
	}
end)

function M.filter()
	local input = prompt("Filter")

	while true do
		local value, event = input:recv()
		if event ~= 1 and event ~= 3 then
			ya.emit("escape", { filter = true })
			break
		end

		ya.emit("filter_do", { value, smart = true })

		local h = hovered()
		if event == 1 then
			if h.url then
				ya.emit("reveal", { h.url })
			end
			return
		end
	end
end

local get_ctx = ya.sync(function()
	local current = cx.active.current
	local files = {}
	for _, f in ipairs(current.files) do
		table.insert(files, f.url)
	end
	local selected = {}
	for _, f in pairs(cx.active.selected) do
		table.insert(selected, f.url)
	end
	return {
		cwd = current.cwd,
		cursor = current.cursor,
		files = files,
		selected = selected,
	}
end)

local function get_changed_files(dir, map)
	local child = Command("git")
		:arg({ "--no-optional-locks", "-c", "status.branch=false", "status", "--short", "-uall", "--no-renames" })
		:cwd(tostring(dir))
		:stdout(Command.PIPED)
		:spawn()
	local files = {}
	while true do
		local line, event = child:read_line()
		if event ~= 0 then
			break
		end
		line = line:gsub("\n", "")
		local status = line:sub(1, 2)
		if not status:find("D") then
			local url = line:sub(4)
			url = url:gsub('^"(.+)"$', "%1")
			if map then
				url = dir:join(url:match("^([^/]+)"))
				files[tostring(url)] = true
			else
				table.insert(files, url)
			end
		end
	end
	return files
end

function M.prev_change()
	local ctx = get_ctx()
	local cursor = ctx.cursor
	local files = ctx.files
	local changed_files = get_changed_files(ctx.cwd, true)
	for i = cursor, 1, -1 do
		local f = files[i]
		if changed_files[tostring(f)] then
			ya.emit("reveal", { f })
			return
		end
	end
end

function M.next_change()
	local ctx = get_ctx()
	local cursor = ctx.cursor
	local files = ctx.files
	local changed_files = get_changed_files(ctx.cwd, true)
	for i = cursor + 2, #files, 1 do
		local f = files[i]
		if changed_files[tostring(f)] then
			ya.emit("reveal", { f })
			return
		end
	end
end

local function find_tag(prev)
	local ctx = get_ctx()
	local files = ctx.files
	local cursor = ctx.cursor
	local child = Command("tag"):arg({ "-f", "*", "." }):cwd(tostring(ctx.cwd)):stdout(Command.PIPED):spawn()
	local map = {}
	while true do
		local line, event = child:read_line()
		if event ~= 0 then
			break
		end
		line = line:gsub("\n", "")
		map[line] = true
	end
	if next(map) == nil then
		return
	end
	if prev then
		for i = cursor, 1, -1 do
			local f = files[i]
			if map[tostring(f)] then
				ya.emit("reveal", { f })
				return
			end
		end
	else
		for i = cursor + 2, #files, 1 do
			local f = files[i]
			if map[tostring(f)] then
				ya.emit("reveal", { f })
				return
			end
		end
	end
end

function M.prev_tag()
	find_tag(true)
end

function M.next_tag()
	find_tag(false)
end

local function find_selected(prev)
	local ctx = get_ctx()
	local selected = ctx.selected
	if #selected == 0 then
		return
	end

	local map = {}
	for _, url in ipairs(selected) do
		map[tostring(url)] = true
	end

	-- Prefer the nearest selected file in the current directory.
	local files, cursor = ctx.files, ctx.cursor
	local from, to, step = cursor + 2, #files, 1
	if prev then
		from, to, step = cursor, 1, -1
	end
	for i = from, to, step do
		local f = files[i]
		if map[tostring(f)] then
			ya.emit("reveal", { f })
			return
		end
	end

	-- Otherwise wrap around to the selection in the other directories. Note that
	-- `ya.emit()` consumes the `Url`s passed to it, so resolve everything first.
	local h = files[cursor + 1]
	h = h and tostring(h)
	local at
	if h and map[h] then
		for i, url in ipairs(selected) do
			if tostring(url) == h then
				at = i
				break
			end
		end
	end

	local target
	if not at then
		target = prev and selected[#selected] or selected[1]
	elseif prev then
		target = at > 1 and selected[at - 1] or selected[#selected]
	else
		target = at < #selected and selected[at + 1] or selected[1]
	end
	ya.emit("reveal", { target })
end

function M.prev_selected()
	find_selected(true)
end

function M.next_selected()
	find_selected(false)
end

function M.edit_symlink()
	local h = hovered()
	if not h.url then
		return
	end
	if not h.link_to then
		ya.notify({ title = "Edit symlink", content = "Not a symlink", timeout = 2 })
		return
	end

	local value, event = ya.input({
		title = "Symlink target:",
		value = tostring(h.link_to),
		pos = { "hovered", w = 50, x = 13, y = 1 },
	})

	if event ~= 1 or value == "" or value == tostring(h.link_to) then
		return
	end

	local child, err = Command("ln"):arg({ "-sf", value, tostring(h.url) }):spawn()
	if not child then
		ya.notify({ title = "Edit symlink", content = tostring(err), timeout = 5 })
		return
	end
	local status = child:wait()
	if not status or not status.success then
		ya.notify({ title = "Edit symlink", content = "Failed to update symlink", timeout = 5 })
		return
	end
	ya.emit("reload", {})
end

-- Whether `url` lives outside the local filesystem (`sftp://`, `docker://`, other VFS providers,
-- `trash://`). Nightly has `spec.is_local`, which also counts search results over local files as
-- local; 26.9.1 lacks it, and an unknown userdata field raises an error, hence the `pcall`.
local function is_remote(url)
	local spec = Url(url).spec
	local ok, is_local = pcall(function()
		return spec.is_local
	end)
	if ok then
		return not is_local
	end
	return not (spec.is_regular or spec.is_search)
end

local function warn(title, content)
	ya.notify({ title = title, content = content, level = "warn", timeout = 3 })
end

-- Where a command run from directory `cwd` goes: locally, over `ssh` for `sftp://`, or in the
-- container for `docker://`. Other schemes have nowhere to run it, so warn and return nil.
local function target_of(cwd, title)
	if not is_remote(cwd) then
		return { cwd = cwd }
	end
	local url = Url(cwd)
	local scheme = tostring(url.spec.scheme)
	if scheme ~= "sftp" and scheme ~= "docker" then
		return warn(title, ("Shell commands are not supported in `%s://` directories"):format(scheme))
	end
	return { scheme = scheme, domain = tostring(url.spec.domain), cwd = tostring(url.path) }
end

-- The path of `file` as `target` sees it, or nil when the file lives somewhere else
local function path_on(target, file)
	if not target.scheme then
		return not is_remote(file) and file or nil
	end
	local url = Url(file)
	if
		is_remote(file)
		and tostring(url.spec.scheme) == target.scheme
		and tostring(url.spec.domain) == target.domain
	then
		return tostring(url.path)
	end
end

-- A `Command` running `script` with `$0` and `$@` set to `argv0` and `args` on `target`, in its
-- cwd: through the login shell locally, through `sh` remotely. `tty` gives remote commands a
-- terminal, for running in the foreground.
local function command_on(target, script, argv0, args, tty)
	if target.scheme == "sftp" then
		-- `ssh` joins its arguments into one string for the remote shell, so quote each word
		local words = { "cd", ya.quote(target.cwd), "&&", "sh", "-c", ya.quote(script), ya.quote(argv0) }
		for _, a in ipairs(args) do
			words[#words + 1] = ya.quote(a)
		end
		return Command("ssh"):arg(tty and { "-t" } or {}):arg({ target.domain, table.concat(words, " ") })
	elseif target.scheme == "docker" then
		return Command("docker")
			:arg({ "exec", tty and "-it" or "-i", "-w", target.cwd, target.domain, "sh", "-c", script, argv0 })
			:arg(args)
	end
	return Command(os.getenv("SHELL") or "/bin/sh"):arg({ "-lic", script, argv0 }):arg(args):cwd(target.cwd)
end

-- Toggle every tab's selection and the yanked files on in the active tab, like `my-cmd`'s
-- `on_selection`, and unyank. Returns their URLs, or nil when there are none. Sync context only.
local function gather_selection()
	local urls, seen = {}, {}
	local function add(f)
		-- read `f` before `ya.emit` takes ownership of it
		local s = tostring(f.url)
		if not seen[s] then
			seen[s] = true
			urls[#urls + 1] = s
		end
		ya.emit("toggle", { f, state = "on" })
	end
	for _, f in pairs(cx.yanked) do
		add(f)
	end
	for i = 1, #cx.tabs do
		for _, f in pairs(cx.tabs[i].selected) do
			add(f)
		end
	end
	if #urls == 0 then
		return
	end
	ya.emit("unyank", {})
	return urls
end

local shell_state = ya.sync(function()
	local selected = {}
	for _, file in pairs(cx.active.selected) do
		table.insert(selected, tostring(file.url))
	end
	return {
		cwd = tostring(cx.active.current.cwd),
		hovered = cx.active.current.hovered and tostring(cx.active.current.hovered.url) or nil,
		selected = selected,
	}
end)

function M.shell()
	ya.emit("escape", { visual = true })
	local state = shell_state()
	local title = "Shell"
	-- Remote directories run the command where the files are
	local target = target_of(state.cwd, title)
	if not target then
		return
	end
	if target.scheme then
		title = title .. " (" .. target.domain .. ")"
	end
	local value, event = ya.input({
		name = "shell",
		realtime = false,
		title = title .. ":",
		pos = { "top-center", w = 50, x = 0, y = 2 },
		history = "yazi-shell",
	})
	if event == 1 then
		if #state.selected == 0 and state.hovered then
			state.selected = { state.hovered }
		end
		-- `$0` is the hovered file, `$@` the selection
		local function path(file)
			return target.scheme and tostring(Url(file).path) or file
		end
		local args = {}
		for _, file in ipairs(state.selected) do
			args[#args + 1] = path(file)
		end
		local child = command_on(target, value, state.hovered and path(state.hovered) or "sh", args)
		child:stdout(Command.PIPED):stderr(Command.PIPED)
		local output, err = child:output()
		if output then
			local stdout = output.stdout:gsub("\n$", "")
			local stderr = output.stderr:gsub("\n$", "")
			local status = output.status.code
			if status ~= 0 and stderr ~= "" then
				ya.notify({ title = title .. " Error", content = stderr, timeout = 2, level = "error" })
			elseif stdout ~= "" then
				ya.notify({ title = title, content = stdout, timeout = 2 })
			end
		else
			ya.notify({
				title = title .. " Error",
				content = "Failed to run: " .. tostring(err),
				timeout = 3,
				level = "error",
			})
		end
	end
end

function M.shell_block()
	ya.emit("escape", { visual = true })
	local state = shell_state()
	-- The script runs locally, so it can't reach files in a remote directory.
	if is_remote(state.cwd) then
		ya.notify({
			title = "Shell",
			content = "Blocking shell commands are not supported in remote directories",
			level = "warn",
			timeout = 3,
		})
		return
	end
	local value, event = ya.input({
		name = "shell",
		realtime = false,
		title = "Shell: 󰞌",
		pos = { "top-center", w = 50, x = 0, y = 2 },
		history = "yazi-shell",
	})
	if event == 1 then
		local script = "/tmp/yazi_shell.sh"
		local f = io.open(script, "w")
		if not f then
			return
		end
		f:write(value)
		f:close()
		ya.emit("shell", { ("$SHELL -li %s %%s"):format(script), block = true })
	end
end

local exec_state = ya.sync(function()
	local files = gather_selection()
	return files and { cwd = tostring(cx.active.current.cwd), files = files }
end)

-- Run `cmd` in the foreground, on the terminal Yazi hid
local function foreground(cmd)
	return cmd:stdin(Command.INHERIT):stdout(Command.INHERIT):stderr(Command.INHERIT):status()
end

-- Whether `script` has a line other than blanks and comments
local function has_command(script)
	for line in script:gmatch("[^\n]+") do
		if line:find("^%s*[^#%s]") then
			return true
		end
	end
	return false
end

-- Write a command over the selected files in nvim, then run it in the terminal where the files
-- are: locally, over `ssh` for `sftp://`, or in the container for `docker://`. The files are
-- `$1`..`$n`, and the last line starts out as all of them.
function M.exec()
	local title = "Exec"
	local state = exec_state()
	if not state then
		return
	end
	local target = target_of(state.cwd, title)
	if not target then
		return
	end
	local paths, lines, refs = {}, {}, {}
	for i, file in ipairs(state.files) do
		local path = path_on(target, file)
		if not path then
			return warn(title, "Every selected file has to be where the current directory is")
		end
		paths[i] = path
		lines[i] = ("# $%d -> %s"):format(i, path)
		refs[i] = "$" .. i
	end
	lines[#lines + 1] = table.concat(refs, " ")

	local tmp = os.tmpname()
	local f = io.open(tmp, "w")
	if not f then
		return warn(title, "Cannot write " .. tmp)
	end
	f:write(table.concat(lines, "\n"), "\n")
	f:close()

	local permit = ui.hide()
	local status = foreground(Command("nvim"):arg({ tmp, "+$" }))
	f = io.open(tmp)
	local script = f and f:read("*a") or ""
	if f then
		f:close()
	end
	os.remove(tmp)
	-- `:cq` aborts, as does leaving nothing but comments
	if not (status and status.success and has_command(script)) then
		return permit:drop()
	end

	local result, err = foreground(command_on(target, script, "sh", paths, true))
	local outcome = result and ("exit " .. tostring(result.code)) or ("failed to run: " .. tostring(err))
	foreground(Command("sh"):arg({
		"-c",
		[[printf '\n\033[2m[%s] Press Enter to return\033[0m' "$1"; read -r _]],
		"sh",
		outcome,
	}))
	permit:drop()
end

-- Gather the selection into the active tab, and return where the new folder goes: inside the
-- hovered folder, next to the hovered file, or in the cwd. Nil when nothing is selected or yanked.
local new_dir_state = ya.sync(function()
	if not gather_selection() then
		return
	end
	local h = cx.active.current.hovered
	local base = cx.active.current.cwd
	if h then
		base = h.cha.is_dir and h.url or h.url.parent
	end
	return tostring(base:join("Folder with selected items"))
end)

-- `fs.create_dir_all` on nightly; 26.9.1 only has `fs.create("dir_all", url)`, and `nil` for the former
local function create_dir_all(url)
	if fs.create_dir_all then
		return fs.create_dir_all(url)
	end
	return fs.create("dir_all", url)
end

-- Copy or move the selection into a new folder through Yazi's own `paste`, so it runs as a task
-- and works in remote directories too. The folder has to exist before `cd`, hence the async entry.
local function new_dir(cut)
	local dir = new_dir_state()
	if not dir then
		return
	end
	local url = Url(dir)
	local ok, err = create_dir_all(url)
	if not ok then
		ya.notify({
			title = "New folder",
			content = "Cannot create " .. dir .. ": " .. tostring(err),
			timeout = 3,
			level = "error",
		})
		return
	end
	-- `ya.emit` takes ownership of a `Url` argument, so each call gets its own
	ya.emit("cd", { Url(dir) })
	ya.emit("yank", { cut = cut })
	ya.emit("paste", {})
	ya.emit("unyank", {})
	ya.emit("escape", {})
	ya.emit("reveal", { Url(dir) })
end

function M.copy_new_dir()
	new_dir(false)
end

function M.move_new_dir()
	new_dir(true)
end

return {
	entry = function(_, job)
		M[job.args[1]]()
	end,
}
