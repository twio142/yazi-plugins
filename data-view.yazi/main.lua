--- @since 26.8.15
-- A previewer for delimited text files (CSV, TSV, ...) and an `fx` launcher for structured data
---@diagnostic disable: undefined-global

local M = {}

-- Read at most this many bytes of a file when previewing it
local PEEK_BYTES = 4 * 1024 * 1024
-- Candidate delimiters, in order of preference on a tie
local DELIMITERS = { ",", ";", "|", "\t" }
local PALETTE = { "red", "green", "yellow", "blue", "magenta", "cyan" }
-- Extensions `fx` recognizes by itself (`internal/format/format.go` in fx 40); anything else it reads as JSON
local FX_EXTS = {
	json = true, yaml = true, yml = true, toml = true, edn = true, maml = true,
	xml = true, svg = true, html = true, htm = true,
}
-- The `fx` flag for a file with another extension, by a substring of its MIME subtype, in order
local FX_MIME_FLAGS = {
	{ "yaml", "--yaml" },
	{ "toml", "--toml" },
	{ "edn", "--edn" },
	{ "maml", "--maml" },
	{ "xml", "--xml" },
	{ "html", "--html" },
}

local function text_width(s)
	if not s:find("[\128-\255]") then
		return #s
	elseif ui and ui.width then
		return ui.width(s)
	end
	return utf8.len(s) or #s
end

--- Infer the delimiter from the first 50 non-blank lines of `s`.
--- A delimiter that occurs the same nonzero number of times on every line wins;
--- otherwise, the one that occurs most often in total.
function M.infer_delimiter(s)
	local total, first, bad, lines = {}, {}, {}, 0
	for i = 1, #DELIMITERS do
		total[i] = 0
	end
	for raw in s:gmatch("[^\r\n]+") do
		local line = raw:gsub('"[^"]*"', "")
		if line:find("%S") then
			lines = lines + 1
			for i, d in ipairs(DELIMITERS) do
				local _, k = line:gsub("%" .. d, "")
				total[i] = total[i] + k
				if lines == 1 then
					first[i] = k
				elseif k ~= first[i] then
					bad[i] = true
				end
			end
			if lines >= 50 then
				break
			end
		end
	end

	local best, best_score = 1, 0
	for i = 1, #DELIMITERS do
		local score = ((not bad[i] and (first[i] or 0) > 0) and 1e9 or 0) + total[i]
		if score > best_score then
			best, best_score = i, score
		end
	end
	return DELIMITERS[best]
end

--- Parse `s` as RFC 4180 records separated by `d`.
--- Quoted fields may contain delimiters, `""` escapes and line breaks. Blank lines are skipped.
--- When `truncated` is set, the last record is dropped as it may be incomplete.
function M.parse(s, d, truncated)
	local rows, row = {}, {}
	local i, n = 1, #s
	local d_byte = d:byte()
	local stop = "[%" .. d .. "\r\n]"
	if s:sub(1, 3) == "\239\187\191" then
		i = 4
	end

	while i <= n do
		local field
		if s:byte(i) == 34 then
			local buf, j = {}, i + 1
			while true do
				local q = s:find('"', j, true)
				if not q then
					buf[#buf + 1], i = s:sub(j), n + 1
					break
				end
				buf[#buf + 1] = s:sub(j, q - 1)
				if s:byte(q + 1) == 34 then
					buf[#buf + 1], j = '"', q + 2
				else
					i = q + 1
					break
				end
			end
			-- Keep anything between the closing quote and the next delimiter, as a lenient parser would
			local k = s:find(stop, i) or n + 1
			buf[#buf + 1] = s:sub(i, k - 1)
			field, i = table.concat(buf), k
		else
			local k = s:find(stop, i) or n + 1
			field, i = s:sub(i, k - 1), k
		end
		row[#row + 1] = field

		local c = s:byte(i)
		if c == d_byte then
			i = i + 1
			if i > n then
				row[#row + 1] = ""
				rows[#rows + 1] = row
			end
		else
			i = i + ((c == 13 and s:byte(i + 1) == 10) and 2 or 1)
			if #row > 1 or row[1] ~= "" then
				rows[#rows + 1] = row
			end
			row = {}
		end
	end

	if truncated and #rows > 1 then
		rows[#rows] = nil
	end
	return rows
end

--- The number of columns: the widest record decides, so ragged records lose nothing
local function column_count(rows)
	local cols = 0
	for _, row in ipairs(rows) do
		cols = math.max(cols, #row)
	end
	return cols
end

--- The text shown for a cell: `-` when empty, and header cells missing from a ragged file
--- are named after their position
local function cell(rows, r, c)
	local v = rows[r][c]
	if v == nil and r == 1 then
		return tostring(c)
	end
	if v == nil or v == "" then
		return "-"
	end
	return v:find("%c") and v:gsub("%c", " ") or v
end

--- Align records `from` to `to` into columns sized to fit every record.
--- Returns a list of lines, each a list of cell texts padded to their column's width.
function M.layout(rows, from, to)
	local cols = column_count(rows)
	local widths = {}
	for c = 1, cols do
		widths[c] = 0
	end
	for r = 1, #rows do
		for c = 1, cols do
			widths[c] = math.max(widths[c], text_width(cell(rows, r, c)))
		end
	end

	local lines = {}
	for r = from or 1, math.min(to or #rows, #rows) do
		local line = {}
		for c = 1, cols do
			local v = cell(rows, r, c)
			line[c] = c < cols and v .. string.rep(" ", widths[c] - text_width(v) + 1) or v
		end
		lines[#lines + 1] = line
	end
	return lines
end

local JSON_ESCAPES = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }

local function json_string(s)
	return '"'
		.. s:gsub('[%c"\\]', function(ch) return JSON_ESCAPES[ch] or string.format("\\u%04x", ch:byte()) end)
		.. '"'
end

local function is_json_number(s)
	local int, rest = s:match("^%-?(%d+)(.*)$")
	if not int or (#int > 1 and int:sub(1, 1) == "0") then
		return false
	end
	rest = rest:gsub("^%.%d+", "", 1)
	rest = rest:gsub("^[eE][+-]?%d+", "", 1)
	return rest == ""
end

--- Encode the records as a JSON array of objects keyed by the header, in column order.
--- Values that are valid JSON numbers are written as numbers.
function M.to_json(rows)
	if #rows == 0 then
		return "[]\n"
	end
	local keys, seen = {}, {}
	for c = 1, column_count(rows) do
		local k = rows[1][c]
		if k == nil or k == "" then
			k = tostring(c)
		end
		if seen[k] then
			seen[k] = seen[k] + 1
			k = k .. "_" .. seen[k]
		else
			seen[k] = 1
		end
		keys[c] = json_string(k)
	end

	local out = {}
	for r = 2, #rows do
		local fields = {}
		for c, v in ipairs(rows[r]) do
			fields[c] = keys[c] .. ": " .. (is_json_number(v) and v or json_string(v))
		end
		out[#out + 1] = "  {" .. table.concat(fields, ", ") .. "}"
	end
	return "[\n" .. table.concat(out, ",\n") .. "\n]\n"
end

local function read(path, limit)
	local f, err = io.open(path, "rb")
	if not f then
		return nil, err
	end
	local s = f:read(limit or "a") or ""
	local truncated = limit and f:read(0) ~= nil
	f:close()
	return s, nil, truncated
end

local function delimiter_of(s, mime)
	return mime == "text/csv" and "," or M.infer_delimiter(s)
end

function M:peek(job)
	local s, err, truncated = read(tostring(job.file.path), PEEK_BYTES)
	if not s then
		return ya.preview_widget(job, ui.Text(err):area(job.area):wrap(ui.Wrap.YES))
	end

	local rows = M.parse(s, delimiter_of(s, job.mime), truncated)
	if #rows == 0 then
		return require("code"):peek(job)
	end

	local limit = job.area.h
	if job.skip > 0 and job.skip + limit > #rows then
		return ya.emit("peek", { math.max(0, #rows - limit), only_if = job.file.url, upper_bound = true })
	end

	local lines = {}
	for i, cells in ipairs(M.layout(rows, job.skip + 1, job.skip + limit)) do
		local spans = {}
		for c, text in ipairs(cells) do
			local style = ui.Style():fg(PALETTE[(c - 1) % #PALETTE + 1])
			spans[c] = ui.Span(text):style(job.skip + i == 1 and style:bold() or style)
		end
		lines[i] = ui.Line(spans)
	end
	ya.preview_widget(job, ui.Text(lines):area(job.area))
end

function M:seek(job) require("code"):seek(job) end

--- The hovered file's URL and MIME type
local hovered = ya.sync(function()
	local h = cx.active.current.hovered
	if h then
		local ok, mime = pcall(h.mime, h)
		return tostring(h.url), ok and mime or nil
	end
end)

local function fail(content) ya.notify { title = "data-view", content = content, level = "error", timeout = 5 } end

local function run_fx(args)
	local permit = ui.hide()
	local status, err = Command("fx")
		:arg(args)
		:stdin(Command.INHERIT)
		:stdout(Command.INHERIT)
		:stderr(Command.INHERIT)
		:status()
	permit:drop()
	if not status then
		fail("Failed to run fx: " .. tostring(err))
	end
end

--- Convert `path` into something `fx` reads, and return the arguments for `fx`
local function prepare(path, mime, tmp)
	local ext = (path:match("%.([^./]+)$") or ""):lower()

	if ext == "plist" then
		local out = Command("plutil"):arg({ "-convert", "json", "-o", tmp, path }):stderr(Command.NULL):output()
		if out and out.status.success then
			return { tmp }
		end
		out = Command("plutil"):arg({ "-convert", "xml1", "-o", tmp, path }):output()
		if out and out.status.success then
			return { "--xml", tmp }
		end
		return nil, "plutil failed to convert " .. path
	end

	if ext == "csv" or ext == "tsv" or mime == "text/csv" then
		local s, err = read(path)
		if not s then
			return nil, err
		end
		local d = delimiter_of(s, mime)
		local f, err2 = io.open(tmp, "w")
		if not f then
			return nil, err2
		end
		f:write(M.to_json(M.parse(s, d)))
		f:close()
		return { tmp }
	end

	-- `fx` picks the format by extension and reads anything else as JSON, so go by the MIME type then
	if not FX_EXTS[ext] and mime then
		local sub = mime:match("/(.+)$") or ""
		for _, f in ipairs(FX_MIME_FLAGS) do
			if sub:find(f[1], 1, true) then
				return { f[2], path }
			end
		end
	end
	return { path }
end

function M:entry(job)
	local url, mime = hovered()
	local path = job.args[1] or url
	if not path then
		return
	end
	if path ~= url then
		mime = nil
	end

	local tmp = os.tmpname()
	local args, err = prepare(path, mime, tmp)
	if args then
		run_fx(args)
	else
		fail(err)
	end
	os.remove(tmp)
end

return M
