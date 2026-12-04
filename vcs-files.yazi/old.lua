--- @since 26.08.11
--- Yazi 26.9.1, which has no VFS view API: fills a search folder with the changed files.

local cwd = ya.sync(function()
	return cx.active.current.cwd
end)

local function get_changed_files(dir)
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
			table.insert(files, url)
		end
	end
	return files
end

local function entry()
	local cwd = cwd()
	local changed_files = get_changed_files(cwd)
	if #changed_files > 0 then
		local id = ya.id("ft")
		cwd = cwd:into_search("Git changes")
		ya.emit("cd", { Url(cwd) })
		ya.emit("update_files", { op = fs.op("part", { id = id, url = Url(cwd), files = {} }) })
		for i, url in ipairs(changed_files) do
			url = cwd:join(url)
			changed_files[i] = File({ url = url, cha = fs.cha(url, true) })
		end
		ya.emit("update_files", { op = fs.op("part", { id = id, url = Url(cwd), files = changed_files }) })
		ya.emit(
			"update_files",
			{ op = fs.op("done", { id = id, file = File({ url = cwd, cha = Cha({ mode = tonumber("100644", 8) }) }) }) }
		)
	else
		ya.notify({ title = "Git changes", content = "No changed files", timeout = 4 })
	end
end

return { entry = entry, get_changed_files = get_changed_files }
