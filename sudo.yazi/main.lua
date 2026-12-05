--- @since 26.08.11
--- @diagnostic disable: undefined-global

local M = {}

local get_state = ya.sync(function()
	local h = cx.active.current.hovered
	local selected = {}
	local seen = {}
	local push = function(file)
		local s = tostring(file.url)
		if not seen[s] then
			seen[s] = true
			table.insert(selected, s)
		end
	end
	for _, file in pairs(cx.active.selected) do
		push(file)
	end
	for _, file in pairs(cx.yanked) do
		push(file)
	end
	for i = 1, #cx.tabs do
		for _, file in pairs(cx.tabs[i].selected) do
			push(file)
		end
	end
	return {
		cwd = tostring(cx.active.current.cwd),
		hovered = h and tostring(h.url) or nil,
		hovered_name = h and h.url.name or nil,
		hovered_is_dir = h and h.cha.is_dir or false,
		hovered_parent = h and tostring(h.url.parent) or nil,
		selected = selected,
	}
end)

-- Let sudo authenticate on its own first (Touch ID via pam_tid, or a cached
-- timestamp). stdin is null, so if that fails sudo hits EOF instead of
-- waiting for a password, and we fall back to asking for one.
local function try_auth()
	local output = Command("sudo"):arg({ "-S", "-p", "", "-v" }):stdin(Command.NULL):stderr(Command.NULL):output()
	return output and output.status.success
end

local function get_password()
	if try_auth() then
		return ""
	end
	local value, event = ya.input({
		title = "Password:",
		pos = { "top-center", w = 40 },
		obscure = true,
	})
	if event ~= 1 then
		return nil
	end
	return value
end

local function sudo_run(password, args)
	local child, err =
		Command("sudo"):arg({ "-S" }):arg(args):stdin(Command.PIPED):stdout(Command.PIPED):stderr(Command.PIPED):spawn()
	if not child then
		ya.notify({ title = "Sudo", content = tostring(err), timeout = 2, level = "error" })
		return nil
	end
	child:write_all(password .. "\n")
	child:flush()
	local output = child:wait_with_output()
	-- Drop the cached credentials so later sudo calls must authenticate again.
	Command("sudo"):arg({ "-k" }):stdin(Command.NULL):stdout(Command.NULL):stderr(Command.NULL):status()
	if not output or not output.status.success then
		local msg = output and output.stderr ~= "" and output.stderr:gsub("\n$", "") or "Command failed"
		ya.notify({ title = "Sudo", content = msg, timeout = 5, level = "error" })
		return nil
	end
	return output.stdout
end

function M.copy(force)
	local state = get_state()
	if #state.selected == 0 then
		ya.notify({ title = "Sudo", content = "No files selected", timeout = 2 })
		return
	end
	local password = get_password()
	if not password then
		return
	end
	local args = { "cp", "-r", force and "-f" or "-n" }
	for _, f in ipairs(state.selected) do
		table.insert(args, f)
	end
	table.insert(args, state.cwd)
	if sudo_run(password, args) then
		ya.emit("reload", {})
	end
end

function M.move(force)
	local state = get_state()
	if #state.selected == 0 then
		ya.notify({ title = "Sudo", content = "No files selected", timeout = 2 })
		return
	end
	local password = get_password()
	if not password then
		return
	end
	local args = { "mv", force and "-f" or "-n" }
	for _, f in ipairs(state.selected) do
		table.insert(args, f)
	end
	table.insert(args, state.cwd)
	if sudo_run(password, args) then
		ya.emit("reload", {})
	end
end

function M.remove()
	local state = get_state()
	if #state.selected == 0 then
		ya.notify({ title = "Sudo", content = "No files selected", timeout = 2 })
		return
	end
	local password = get_password()
	if not password then
		return
	end
	local args = { "rm", "-rf" }
	for _, f in ipairs(state.selected) do
		table.insert(args, f)
	end
	if sudo_run(password, args) then
		ya.emit("reload", {})
	end
end

function M.symlink()
	local state = get_state()
	if #state.selected == 0 then
		ya.notify({ title = "Sudo", content = "No files selected", timeout = 2 })
		return
	end
	local password = get_password()
	if not password then
		return
	end
	local args = { "ln", "-s" }
	for _, f in ipairs(state.selected) do
		table.insert(args, f)
	end
	table.insert(args, state.cwd)
	if sudo_run(password, args) then
		ya.emit("reload", {})
	end
end

function M.hardlink()
	local state = get_state()
	if #state.selected == 0 then
		ya.notify({ title = "Sudo", content = "No files selected", timeout = 2 })
		return
	end
	local password = get_password()
	if not password then
		return
	end
	local args = { "ln" }
	for _, f in ipairs(state.selected) do
		table.insert(args, f)
	end
	table.insert(args, state.cwd)
	if sudo_run(password, args) then
		ya.emit("reload", {})
	end
end

function M.rename()
	local state = get_state()
	if not state.hovered then
		return
	end
	local new_name, event = ya.input({
		name = state.hovered_is_dir and "rename-dir" or "rename-file",
		title = "Rename:",
		value = state.hovered_name,
		pos = { "hovered", w = 50, x = 13, y = 1 },
	})
	if event ~= 1 or new_name == "" or new_name == state.hovered_name then
		return
	end
	local password = get_password()
	if not password then
		return
	end
	local dest = state.hovered_parent .. "/" .. new_name
	if sudo_run(password, { "mv", state.hovered, dest }) then
		ya.emit("reload", {})
	end
end

function M.shell()
	local state = get_state()
	local value, event = ya.input({
		name = "shell",
		realtime = false,
		title = "Sudo Shell:",
		pos = { "top-center", w = 50, x = 0, y = 2 },
		history = "yazi-sudo",
	})
	if event ~= 1 then
		return
	end
	local password = get_password()
	if not password then
		return
	end
	if #state.selected == 0 and state.hovered then
		state.selected = { state.hovered }
	end
	local shell_path = os.getenv("SHELL") or "/bin/zsh"
	local args = { shell_path, "-c", value }
	if state.hovered then
		table.insert(args, state.hovered)
	end
	for _, f in ipairs(state.selected) do
		table.insert(args, f)
	end
	local stdout = sudo_run(password, args)
	if stdout ~= nil then
		local out = stdout:gsub("\n$", "")
		if out ~= "" then
			ya.notify({ title = "Sudo Shell", content = out, timeout = 2 })
		end
		ya.emit("reload", {})
	end
end

return {
	entry = function(_, job)
		local mode = job.args[1]
		if mode == "copy-force" then
			M.copy(true)
		elseif mode == "copy" then
			M.copy(false)
		elseif mode == "move-force" then
			M.move(true)
		elseif mode == "move" then
			M.move(false)
		else
			local func = M[mode]
			if func then
				func()
			end
		end
	end,
}
