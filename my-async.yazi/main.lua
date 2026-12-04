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
	local cwd = state.cwd
	local title = "Shell"
	-- Remote directories run the command where the files are: over `ssh` for `sftp://`, in the
	-- container for `docker://`. Other schemes have nowhere to run it.
	local scheme, domain
	if is_remote(cwd) then
		local url = Url(cwd)
		scheme, domain = tostring(url.spec.scheme), tostring(url.spec.domain)
		if scheme ~= "sftp" and scheme ~= "docker" then
			ya.notify({
				title = title,
				content = ("Shell commands are not supported in `%s://` directories"):format(scheme),
				level = "warn",
				timeout = 3,
			})
			return
		end
		title = title .. " (" .. domain .. ")"
		cwd = tostring(url.path)
	end
	local value, event = ya.input({
		realtime = false,
		title = title .. ":",
		pos = { "top-center", w = 50, x = 0, y = 2 },
		history = "yazi-oil",
	})
	if event == 1 then
		if #state.selected == 0 and state.hovered then
			state.selected = { state.hovered }
		end
		local child
		if scheme == "sftp" then
			child = Command("/usr/bin/ssh")
				:arg({ domain, "cd", cwd, ";" })
				:arg({ value, state.hovered and tostring(Url(state.hovered).path) or "" })
			for _, file in pairs(state.selected) do
				child:arg({ tostring(Url(file).path) })
			end
		elseif scheme == "docker" then
			-- Same arguments as the local shell: `$0` is the hovered file, `$@` the selection.
			child = Command("docker"):arg({
				"exec",
				"-w",
				cwd,
				domain,
				"sh",
				"-c",
				value,
				state.hovered and tostring(Url(state.hovered).path) or "sh",
			})
			for _, file in pairs(state.selected) do
				child:arg({ tostring(Url(file).path) })
			end
		else
			child = Command(os.getenv("SHELL") or "/bin/zsh")
				:arg({ "-lic", value, state.hovered })
				:arg(state.selected)
				:cwd(cwd)
		end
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
		realtime = false,
		title = "Shell: 󰞌",
		pos = { "top-center", w = 50, x = 0, y = 2 },
		history = "yazi-oil",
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

-- Gather the selection from every tab and the yanked files into the active tab, like `my-cmd`'s
-- `on_selection`, and return where the new folder goes: inside the hovered folder, next to the
-- hovered file, or in the cwd. Nil when nothing is selected or yanked.
local new_dir_state = ya.sync(function()
	local any = false
	for _, f in pairs(cx.yanked) do
		any = true
		ya.emit("toggle", { f, state = "on" })
	end
	for i = 1, #cx.tabs do
		for _, f in pairs(cx.tabs[i].selected) do
			any = true
			ya.emit("toggle", { f, state = "on" })
		end
	end
	if not any then
		return
	end
	ya.emit("unyank", {})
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
