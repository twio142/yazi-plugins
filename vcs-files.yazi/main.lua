--- @since 26.08.11

-- Changed files across the whole repository, relative to the cwd, from `git status`
local get_changed_files = require(".old").get_changed_files

local cwd = ya.sync(function()
	return cx.active.current.cwd
end)

local function file(url)
	local file, err = fs.file(url.physical)
	return file and File({ url = url, stat = file.stat, lstat = file.lstat, link_to = file.link_to }), err
end

local function read_dir(job)
	for _, path in ipairs(get_changed_files(job.url.physical)) do
		local file = file(job.url:join(path))
		if file then
			coroutine.yield(file)
		end
	end
end

local function entry()
	if not vf then
		return require(".old").entry() -- Yazi 26.9.1
	end

	local cwd = cwd()
	if #get_changed_files(cwd) == 0 then
		return ya.notify({ title = "Git changes", content = "No changed files", timeout = 4 })
	end

	vf.vcs = {
		default = { kind = "view", run = "vcs-files" },
	}

	ya.emit("cd", {
		Url({
			cwd,
			scheme = "vcs",
			domain = "default",
			data = { "Git changes" },
		}),
		raw = true,
	})
end

local function provide(_, job)
	local op = job.op
	if op == "Capabilities" then
		return { file = 1, read_dir = 1, revalidate = 1 }
	elseif op == "File" then
		return file(job.url)
	elseif op == "Revalidate" then
		return file(job.file.url)
	elseif op == "ReadDir" then
		return ya.co(function()
			return read_dir(job)
		end)
	else
		return false, Err("Unsupported VCS operation: %s", op)
	end
end

return { entry = entry, provide = provide }
