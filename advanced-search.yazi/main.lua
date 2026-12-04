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

function M.smart_filter()
	local input = prompt("Smart filter")

	while true do
		local value, event = input:recv()
		if event ~= 1 and event ~= 3 then
			ya.emit("escape", { filter = true })
			break
		end

		ya.emit("filter_do", { value, smart = true })

		local h = hovered()
		if h.unique and h.is_dir then
			ya.emit("escape", { filter = true })
			ya.emit("enter", {})
			input = prompt("Smart filter")
		elseif event == 1 then
			ya.emit("reveal", { h.url })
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

function M.git_changes()
	local cwd = get_ctx().cwd
	local changed_files = get_changed_files(cwd)
	if #changed_files > 0 then
		local id = ya.id("ft")
		cwd = cwd:into_search("Git changes")
		ya.emit("cd", { Url(cwd) })
		ya.emit("update_files", { op = fs.op("part", { id = id, url = Url(cwd), files = {} }) })
		-- nightly renamed `Cha` to `Stat`, and its `File` takes `stat` and an unfollowed `lstat`
		local function file(url, stat, lstat)
			if Stat then
				return File({ url = url, stat = stat, lstat = lstat })
			end
			return File({ url = url, cha = stat })
		end
		for i, url in ipairs(changed_files) do
			url = cwd:join(url)
			changed_files[i] = Stat and file(url, fs.stat(url), fs.lstat(url)) or file(url, fs.cha(url, true))
		end
		ya.emit("update_files", { op = fs.op("part", { id = id, url = Url(cwd), files = changed_files }) })
		local stat = (Stat or Cha)({ mode = tonumber("100644", 8) })
		ya.emit("update_files", { op = fs.op("done", { id = id, file = file(cwd, stat, stat) }) })
	else
		ya.notify({ title = "Git changes", content = "No changed files", timeout = 4 })
	end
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

return {
	entry = function(_, job)
		M[job.args[1]]()
	end,
}
