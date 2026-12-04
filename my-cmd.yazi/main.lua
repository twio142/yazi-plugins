--- @since 26.08.11
--- @sync entry
--- @diagnostic disable: undefined-global
_G.ya = _G.ya or {}
_G.cx = _G.cx or {}

local M = {}

-- shell test: is yazi running in a modal tmux pane (one of the tmux float launchers)
local MODAL = [=[[ -n "$TMUX_PANE" ] && [ "$(tmux display -p -t "$TMUX_PANE" "#{pane_modal_flag}" 2>/dev/null)" = 1 ]]=]

-- quit yazi after `cmd` when in a tmux float; nvr commands already close yazi via `-cc quit`
local function quit_if_modal(cmd)
	if cmd:match("^nvr ") then
		return cmd
	end
	return cmd .. "; if " .. MODAL .. "; then ya emit quit; fi"
end

-- shell: the float keeps focus, so the new pane $n can't be selected while it is open;
-- select it once the float exits, via a one-shot hook on the pane the float was opened from
local FOCUS_NEW = [=[[ -n "$n" ] && tmux set-hook -w -t "$(tmux display -p -t "$(tmux display -p -t "$TMUX_PANE" "#{window_id}").{last}" "#{pane_id}")" "pane-exited[99]" "selectp -t $n ; set-hook -uw -t $n 'pane-exited[99]'"]=]

-- like quit_if_modal, for a `cmd` that opens a pane and prints its id
local function focus_and_quit_if_modal(cmd)
	if cmd:match("^nvr ") then
		return cmd
	end
	return "n=$(" .. cmd .. "); if " .. MODAL .. "; then " .. FOCUS_NEW .. "; ya emit quit; fi"
end

local function is_remote(url)
	local spec = url.spec
	local ok, is_local = pcall(function()
		return spec.is_local
	end)
	if ok then
		return not is_local
	end
	return not (spec.is_regular or spec.is_search)
end

local function reject(content)
	ya.notify({ title = "my-cmd", content = content, timeout = 2, level = "warn" })
end

local LOCAL_ONLY = "Only supported in local directories"

-- start a login shell in the container, at a path relative to its WORKDIR unless absolute
local DOCKER_SHELL = [=[cd -- "${1:-.}" && { command -v bash >/dev/null && exec bash -l; exec sh -l; }]=]

-- open a shell in remote directory `url`, or reject schemes without one
local function remote_shell(url)
	local domain, path = url.spec.domain, tostring(url.path)
	local scheme = tostring(url):match("^(%w+)://")
	local cmd
	if scheme == "sftp" then
		cmd = ([[ssh %s -t "cd %s && \$SHELL -l"]]):format(ya.quote(domain), ya.quote(path))
	elseif scheme == "docker" then
		cmd = ("docker exec -it %s sh -c %s sh %s"):format(ya.quote(domain), ya.quote(DOCKER_SHELL), ya.quote(path))
	else
		return reject("Shells are only supported in local, sftp:// and docker:// directories")
	end
	ya.emit("shell", { cmd, block = true })
end

-- whether the cwd, or any yanked or selected file in any tab, is remote
local function involves_remote()
	if is_remote(cx.active.current.cwd) then
		return true
	end
	for _, f in pairs(cx.yanked) do
		if is_remote(f.url) then
			return true
		end
	end
	for i = 1, #cx.tabs do
		for _, f in pairs(cx.tabs[i].selected) do
			if is_remote(f.url) then
				return true
			end
		end
	end
	return false
end

-- actions allowed on remote files; all but `diff` and `edit` go through Yazi's own commands
local REMOTE_OK = {
	copy = true,
	["copy-force"] = true,
	move = true,
	["move-force"] = true,
	symlink = true,
	["relative-symlink"] = true,
	["symlink-force"] = true,
	["relative-symlink-force"] = true,
	hardlink = true,
	["relative-hardlink"] = true,
	["hardlink-force"] = true,
	["relative-hardlink-force"] = true,
	delete = true,
	rename = true,
	edit = true,
	diff = true,
}

M.on_selection = function(action)
	local remote = involves_remote()
	if remote and not REMOTE_OK[action] then
		return reject(LOCAL_ONLY)
	end
	local h = cx.active.current.hovered
	local is_dir = h and h.cha.is_dir
	local first
	for _, f in pairs(cx.active.selected) do
		first = f.name
		break
	end
	for _, f in pairs(cx.yanked) do
		first = first or f.name
		ya.emit("toggle", { f, state = "on" })
	end
	ya.emit("unyank", {})
	for i = 1, #cx.tabs do
		for _, f in pairs(cx.tabs[i].selected) do
			first = first or f.name
			ya.emit("toggle", { f, state = "on" })
		end
	end
	if not first then
		return
	end
	if action == "copy" or action == "copy-force" then
		if is_dir then
			ya.emit("enter", {})
		end
		ya.emit("yank", {})
		ya.emit("paste", { force = action:match("force") and true or false })
		ya.emit("unyank", {})
		ya.emit("escape", {})
	elseif action == "move" or action == "move-force" then
		if is_dir then
			ya.emit("enter", {})
		end
		ya.emit("yank", { cut = true })
		ya.emit("paste", { force = action:match("force") and true or false })
		ya.emit("unyank", {})
		ya.emit("escape", {})
	elseif action:match("link") then
		if is_dir then
			ya.emit("enter", {})
		end
		ya.emit("yank", {})
		ya.emit(action:match("symlink") and "link" or "hardlink", {
			force = action:match("force") and true or false,
			relative = action:match("relative") and true or false,
			follow = true,
		})
	elseif action == "delete" then
		ya.emit("remove", {})
	elseif action == "edit" then
		if remote then
			-- Yazi's `edit` opener; %s are the downloaded copies, which Yazi uploads once changed
			ya.emit("shell", { "${EDITOR:-vi} %s", block = true })
		elseif os.getenv("NVIM") then
			ya.emit("shell", { "nvr -cc quit %s" })
		else
			ya.emit("shell", { "if " .. MODAL .. "; then tmux-edit %s; ya emit quit; else ya emit open; fi" })
		end
	elseif action == "rename" then
		ya.emit("rename", {})
		ya.emit("escape", {})
	elseif action == "diff" then
		local bg = "$(~/.local/bin/background)"
		local light = rt.term.light()
		if light ~= nil then
			bg = light and "light" or "dark"
		end
		ya.emit("shell", {
			([=[
				set -- %%s;
				[ "$#" -eq 2 ] || exit 0
				bg=%s
				w=$(tput cols)
				delta --$bg --navigate --tabs=2 -n -s --paging=always -w=$w "$@" | less -R
			]=]):format(bg),
			block = true,
		})
	elseif action == "exec" then
		ya.emit("shell", {
			[=[
			cache=/tmp/yazi_map_selection;
			cmd="\n"
			printf '' > $cache;
			set -- %s;
			[ "$#" -eq 0 ] && set -- %h
			for x in "$@"; do
				(( i++ ))
				echo "# $i -> $x" >> $cache
				cmd="$cmd \$$i"
			done;
			echo $cmd >> $cache
			nvim $cache +$ && eval "$(cat $cache)" || true
		]=],
			block = true,
		})
	elseif action == "enter" then
		-- the same files `%s` would expand to once the toggles above land, minus directories;
		-- `cx` still holds the yanked files here, as the emitted `unyank` hasn't run yet
		local files, seen = {}, {}
		local function add(f)
			local s = tostring(f.url)
			if not f.cha.is_dir and not seen[s] then
				seen[s] = true
				-- `shell` still expands `%` placeholders, so escape any in the name
				files[#files + 1] = (ya.quote(s):gsub("%%", "%%%%"))
			end
		end
		for _, f in pairs(cx.yanked) do
			add(f)
		end
		for i = 1, #cx.tabs do
			for _, f in pairs(cx.tabs[i].selected) do
				add(f)
			end
		end
		if #files == 0 then
			return reject("No files to edit, only directories are selected")
		end
		local args = table.concat(files, " ")
		if os.getenv("NVIM") then
			ya.emit("shell", { "nvr -cc quit " .. args })
		else
			ya.emit("shell", {
				("if %s; then tmux-edit %s; ya emit quit; else nvim %s; fi"):format(MODAL, args, args),
				block = true,
			})
		end
	end
end

M.smart = function(action)
	local h = cx.active.current.hovered
	local function is_editable(file)
		local mime = file:mime()
		return mime and (mime:match("^text/") or mime:match("^application/json"))
	end
	if action == "enter" then
		-- enter dir or edit file
		local cmd
		local block = false
		if h.cha.is_dir then
			if is_remote(h.url) then
				return remote_shell(h.url)
			else
				cmd = "cd %h"
				if os.getenv("TMUX") then
					cmd = "tmux-run " .. cmd
				else
					cmd = cmd .. " && $SHELL -l"
				end
			end
			block = not os.getenv("TMUX")
		elseif is_remote(h.url) then
			-- falls through to `open`, which downloads remote files first
		elseif is_editable(h) then
			if os.getenv("NVIM") then
				cmd = "nvr -cc quit %h"
			elseif os.getenv("TMUX") then
				cmd = "tmux-edit %h"
			end
		end
		if cmd then
			ya.emit("shell", { quit_if_modal(cmd), block = block })
		else
			ya.emit("open", { hovered = true })
		end
	elseif action == "open-neww" then
		-- enter dir or edit file in new window
		if not os.getenv("TMUX") then
			return
		elseif is_remote(h.url) then
			return reject(LOCAL_ONLY)
		end
		local cmd
		if h.cha.is_dir then
			cmd = "NEWW=1 tmux-run cd %h"
		elseif is_editable(h) then
			cmd = "NEWW=1 tmux-edit %h"
		end
		if cmd then
			ya.emit("shell", { quit_if_modal(cmd) })
		end
	elseif action == "split" then
		-- enter dir or edit file in horizontal split
		if not os.getenv("TMUX") then
			return
		elseif is_remote(h.url) then
			return reject(LOCAL_ONLY)
		end
		local cmd
		if h.cha.is_dir then
			cmd = "SPLIT=bottom tmux-run cd %h"
		elseif is_editable(h) then
			if os.getenv("NVIM") then
				cmd = "nvr -cc quit -cc split %h"
			else
				cmd = "SPLIT=bottom tmux-edit %h"
			end
		end
		if cmd then
			ya.emit("shell", { focus_and_quit_if_modal(cmd) })
		end
	elseif action == "vsplit" then
		-- enter dir or edit file in vertical split
		if not os.getenv("TMUX") then
			return
		elseif is_remote(h.url) then
			return reject(LOCAL_ONLY)
		end
		local cmd
		if h.cha.is_dir then
			cmd = "SPLIT=right tmux-run cd %h"
		elseif is_editable(h) then
			if os.getenv("NVIM") then
				cmd = "nvr -cc quit -cc vsplit %h"
			else
				cmd = "SPLIT=right tmux-edit %h"
			end
		end
		if cmd then
			ya.emit("shell", { focus_and_quit_if_modal(cmd) })
		end
	elseif action == "cd" then
		-- cd to current working directory
		local cwd = cx.active.current.cwd
		local cmd
		if is_remote(cwd) then
			return remote_shell(cwd)
		else
			cmd = 'cd "$(pwd)"'
			if os.getenv("TMUX") then
				cmd = "tmux-run " .. cmd
			else
				cmd = "$SHELL -l"
			end
		end
		if cmd then
			ya.emit("shell", { quit_if_modal(cmd), block = not os.getenv("TMUX") })
		end
	elseif action == "esc" then
		-- unyank if yanked, otherwise escape
		if #cx.yanked > 0 then
			ya.emit("unyank", {})
		else
			ya.emit("escape", {})
		end
	elseif action == "parent-up" then
		-- go to parent directory's previous sibling directory
		local parent = cx.active.parent
		if not parent then
			return
		end
		local target = parent.files[parent.cursor]
		if target and target.cha.is_dir then
			ya.emit("cd", { target.url })
		end
	elseif action == "parent-down" then
		-- go to parent directory's next sibling directory
		local parent = cx.active.parent
		if not parent then
			return
		end
		local target = parent.files[parent.cursor + 2]
		if target and target.cha.is_dir then
			ya.emit("cd", { target.url })
		end
	elseif action == "next-tab" then
		-- switch to next tab, create new tab if only one tab exists
		if #cx.tabs == 1 then
			ya.emit("tab_create", h and h.cha.is_dir and { h.url } or { current = true })
		else
			ya.emit("tab_switch", { 1, relative = true })
		end
	elseif action == "copy-path" then
		-- copy path of hovered file
		local path = tostring(cx.active.current.hovered.url.path)
		os.execute("printf " .. ya.quote(path) .. " | " .. (os.getenv("TMUX") and "tmux loadb -" or "pbcopy"))
	elseif action == "copy-cwd" then
		-- copy path of current working directory
		local path = tostring(cx.active.current.cwd.path)
		os.execute("printf " .. ya.quote(path) .. " | " .. (os.getenv("TMUX") and "tmux loadb -" or "pbcopy"))
	end
end

M.git = function(action)
	if #cx.active.selected == 0 and not cx.active.current.hovered then
		return
	elseif is_remote(cx.active.current.cwd) then
		return reject(LOCAL_ONLY)
	end
	local map = {
		add = "git add %s",
		unstage = "git reset -- %s",
		revert = "git checkout HEAD -- %s",
	}
	if not map[action] then
		return
	end
	ya.emit("shell", { map[action], block = true })
	ui.render()
	ya.emit("toggle_all", { state = "off" })
end

return {
	entry = function(_, job)
		local args = job.args
		local func = M[args[1]]
		if func ~= nil then
			table.remove(args, 1)
			return func(table.unpack(args))
		end
	end,
}
