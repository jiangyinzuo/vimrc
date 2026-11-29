-- Markdown 章节与围栏由 Tree-sitter 识别，仅细化 vllmclass 内的树线。
local M = {}
local cache = {}
local projections = {}

local function base_level(first)
	return tonumber(tostring(vim.treesitter.foldexpr(first)):match("%d+")) or 0
end

local function ranges(buf)
	local tick = vim.api.nvim_buf_get_changedtick(buf)
	if cache[buf] and cache[buf].tick == tick then
		return cache[buf].lines
	end
	local lines = {}
	local ok, parser = pcall(vim.treesitter.get_parser, buf, "markdown")
	if not ok then
		return lines
	end
	local trees = parser:parse()
	local function walk(node)
		if node:type() == "fenced_code_block" then
			local info
			-- Markdown grammar 的 info_string 不一定是 named field。
			for child in node:iter_children() do
				if child:type() == "info_string" then
					info = child
				end
			end
			if info and vim.treesitter.get_node_text(info, buf):match("^%s*vllmclass%s*$") then
				local first, _, last = node:range()
				local stack = {}
				local last_row = first + 1
				for row = first + 2, last do
					local text = vim.api.nvim_buf_get_lines(buf, row - 1, row, false)[1] or ""
					-- 只认树前缀，不把 Python 参数的空格缩进误当成调用深度。
					local prefix = text:match("^(.-)├─") or text:match("^(.-)└─")
					if prefix and prefix:gsub("│", ""):match("^%s*$") then
						local depth = math.floor(vim.fn.strdisplaywidth(prefix) / 2) + 1
						while #stack > 0 and stack[#stack].depth >= depth do
							table.remove(stack).last = last_row
						end
						local entry = { first = first + 1, depth = depth, row = row }
						stack[#stack + 1] = entry
						lines[row] = entry
						last_row = row
					elseif #stack > 0 and not text:match("^%s*[`~][`~][`~]") then
						local owner = stack[#stack]
						lines[row] = { first = first + 1, depth = owner.depth + 1, owner = owner }
						last_row = row
					end
				end
				for _, entry in ipairs(stack) do
					entry.last = last_row
				end
			end
			return
		end
		for child in node:iter_children() do
			walk(child)
		end
	end
	if trees[1] then
		walk(trees[1]:root())
	end
	cache[buf] = { tick = tick, lines = lines }
	return lines
end

local function configure_window(win, buf)
	local window = vim.wo[win]
	window.foldexpr = "v:lua.require'vllmclass.fold'.expr()"
	window.foldtext = ""
	window.foldmethod = "expr"
end

local function visible_folds(buf)
	local closed = {}
	local row, count = 1, vim.api.nvim_buf_line_count(buf)
	while row <= count do
		local last = vim.fn.foldclosedend(row)
		if last >= row then
			closed[row] = last
			row = last + 1
		else
			row = row + 1
		end
	end
	return closed
end

local function project(lines, first, required)
	local starts = vim.tbl_keys(required)
	table.sort(starts)
	local levels, stack = {}, {}
	local next_start = 1
	local capacity = 20 - base_level(first)
	local row = first + 1
	while lines[row] == nil and row < (starts[1] or first) do
		row = row + 1
	end
	while lines[row] and lines[row].first == first do
		while #stack > 0 and stack[#stack] < row do
			stack[#stack] = nil
		end
		local entry = lines[row]
		local selected = starts[next_start] == row
		if selected then
			next_start = next_start + 1
		end
		-- 不让未选中的祖先占用选中节点所需的折叠层级。
		local contains_selected = starts[next_start] and starts[next_start] <= (entry.last or row)
		if entry.last and entry.last > row and #stack < capacity and (selected or not contains_selected) then
			stack[#stack + 1] = entry.last
			levels[row] = -#stack
		else
			levels[row] = #stack
		end
		row = row + 1
	end
	return levels
end

local function restore_folds(win, closed)
	local window = vim.wo[win]
	local view = vim.fn.winsaveview()
	window.foldmethod = "manual"
	window.foldmethod = "expr"
	window.foldenable = true
	-- 先展开默认折叠，再按原来的可见边界关闭，不改变 foldlevel。
	vim.cmd("silent! %foldopen!")
	local starts = vim.tbl_keys(closed)
	table.sort(starts, function(a, b)
		return a > b
	end)
	for _, row in ipairs(starts) do
		local last = -1
		while last < closed[row] do
			vim.api.nvim_win_set_cursor(win, { row, 0 })
			vim.cmd("normal! zc")
			local next_last = vim.fn.foldclosedend(row)
			if next_last <= last then
				break
			end
			last = next_last
		end
	end
	vim.fn.winrestview(view)
end

function M.toggle()
	local buf, win = vim.api.nvim_get_current_buf(), vim.api.nvim_get_current_win()
	local row = vim.api.nvim_win_get_cursor(win)[1]
	local lines = ranges(buf)
	local entry = lines[row]
	if not entry then
		return vim.cmd("normal! za")
	end
	entry = entry.owner or entry
	row = entry.row
	if entry.last == row then
		return
	end
	local tick = vim.api.nvim_buf_get_changedtick(buf)
	local state = projections[win]
	if not state or state.buf ~= buf or state.tick ~= tick then
		state = { buf = buf, tick = tick, fences = {} }
		projections[win] = state
	end
	local closed = visible_folds(buf)
	local required = {}
	local previous = state.fences[entry.first]
	if previous then
		for start, last in pairs(previous.required) do
			if vim.fn.foldclosed(start) < start and vim.fn.foldclosed(start) ~= -1 then
				required[start] = last
			end
		end
	end
	for start, last in pairs(closed) do
		local node = lines[start]
		if node and node.first == entry.first then
			if node.last == last then
				required[start] = last
			end
			closed[start] = nil
		end
	end
	if required[row] then
		required[row] = nil
	else
		required[row] = entry.last
	end
	state.fences[entry.first] = next(required)
			and {
				required = required,
				levels = project(lines, entry.first, required),
			}
		or nil
	for start, last in pairs(required) do
		closed[start] = last
	end
	restore_folds(win, closed)
end

function M.expr(lnum)
	lnum = lnum or vim.v.lnum
	local buf = vim.api.nvim_get_current_buf()
	local lines = ranges(buf)
	local entry = lines[lnum]
	if not entry then
		return vim.treesitter.foldexpr(lnum)
	end
	local base = base_level(entry.first)
	local state = projections[vim.api.nvim_get_current_win()]
	local projected = state and state.buf == buf and state.tick == cache[buf].tick and state.fences[entry.first]
	local relative = projected and projected.levels[lnum]
	if relative then
		return relative < 0 and (">" .. (base - relative)) or base + relative
	end
	local level = base + math.min(entry.depth, 19)
	return entry.last and entry.last > lnum and (">" .. level) or level
end

function M.attach(buf)
	if not M.cleanup_registered then
		M.cleanup_registered = true
		vim.api.nvim_create_autocmd("WinClosed", {
			callback = function(event)
				projections[tonumber(event.match)] = nil
			end,
		})
		vim.api.nvim_create_autocmd({ "BufEnter", "FileType" }, {
			callback = function()
				if vim.bo.filetype ~= "markdown" and vim.wo.foldexpr == "v:lua.require'vllmclass.fold'.expr()" then
					vim.wo.foldexpr = "0"
				end
			end,
		})
	end
	vim.keymap.set("n", "za", M.toggle, { buffer = buf, desc = "Toggle vLLM call-tree fold" })
	vim.api.nvim_create_autocmd("BufWinLeave", {
		buffer = buf,
		callback = function()
			if vim.wo.foldexpr == "v:lua.require'vllmclass.fold'.expr()" then
				vim.wo.foldexpr = "0"
				vim.wo.foldmethod = "manual"
				vim.wo.foldtext = "foldtext()"
			end
		end,
	})
	vim.api.nvim_create_autocmd("BufWinEnter", {
		buffer = buf,
		callback = function()
			if vim.bo.filetype == "markdown" then
				-- 空 foldtext 原样显示首行及其高亮，不重新着色或拼接行数。
				configure_window(vim.api.nvim_get_current_win(), buf)
			end
		end,
	})
	vim.api.nvim_create_autocmd("BufWipeout", {
		buffer = buf,
		once = true,
		callback = function()
			cache[buf] = nil
			for win, state in pairs(projections) do
				if state.buf == buf then
					projections[win] = nil
				end
			end
		end,
	})
	-- after/ftplugin 的 Vimscript 仍会设置 MarkdownFold，等本轮 FileType 完成后覆盖。
	vim.schedule(function()
		for _, win in ipairs(vim.fn.win_findbuf(buf)) do
			if vim.bo[buf].filetype == "markdown" then
				configure_window(win, buf)
			end
		end
	end)
end

return M
