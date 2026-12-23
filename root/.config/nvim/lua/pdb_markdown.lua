local M = {}

local ns = vim.api.nvim_create_namespace("pdb-markdown")
local global_group = vim.api.nvim_create_augroup("PdbMarkdownGlobal", { clear = true })
local hl_priority = 105
local scratch_buf = nil

local function get_scratch_buf()
	if scratch_buf and vim.api.nvim_buf_is_valid(scratch_buf) then
		if vim.b[scratch_buf].current_syntax ~= "pdb" then
			vim.bo[scratch_buf].syntax = "pdb"
		end
		return scratch_buf
	end

	scratch_buf = vim.api.nvim_create_buf(false, true)
	vim.bo[scratch_buf].bufhidden = "hide"
	vim.bo[scratch_buf].buftype = "nofile"
	vim.bo[scratch_buf].swapfile = false
	vim.bo[scratch_buf].undolevels = -1
	vim.bo[scratch_buf].syntax = "pdb"

	if vim.b[scratch_buf].current_syntax ~= "pdb" then
		vim.api.nvim_buf_call(scratch_buf, function()
			vim.cmd("runtime! syntax/pdb.vim")
		end)
	end

	return scratch_buf
end

vim.api.nvim_create_autocmd("ColorScheme", {
	group = global_group,
	callback = function()
		if scratch_buf and vim.api.nvim_buf_is_valid(scratch_buf) then
			vim.b[scratch_buf].current_syntax = nil
			vim.bo[scratch_buf].syntax = "pdb"
		end
	end,
})

local function parse_blockquote_prefix(line)
	local depth = 0
	local pos = 1
	while true do
		local _, gt_end = line:find("^[ \t]*>", pos)
		if not gt_end then
			break
		end
		depth = depth + 1
		pos = gt_end + 1
		if line:sub(pos, pos) == " " then
			pos = pos + 1
		end
	end
	return depth, line:sub(pos), pos - 1
end

local function strip_blockquote(line, depth)
	if depth == 0 then
		return line, 0
	end
	local pos = 1
	for _ = 1, depth do
		local _, gt_end = line:find("^[ \t]*>", pos)
		if not gt_end then
			return nil, 0
		end
		pos = gt_end + 1
		if line:sub(pos, pos) == " " then
			pos = pos + 1
		end
	end
	return line:sub(pos), pos - 1
end

local function strip_indent(line, max_spaces)
	if max_spaces <= 0 then
		return line, 0
	end
	local spaces = #(line:match("^( *)") or "")
	local cut = math.min(spaces, max_spaces)
	return line:sub(cut + 1), cut
end

local function parse_opening_fence(rest)
	local spaces, fence, info = rest:match("^( *)([`~][`~][`~]+)(.*)$")
	if not fence then
		return nil
	end
	local char = fence:sub(1, 1)
	if not fence:match("^" .. char .. "+$") then
		return nil
	end
	-- CommonMark: backtick fence info strings cannot contain backticks.
	if char == "`" and info:find("`", 1, true) then
		return nil
	end
	local lang = info:match("^%s*([%w_+-]+)")
	return {
		char = char,
		len = #fence,
		indent = #spaces,
		is_pdb = lang ~= nil and lang:lower() == "pdb",
	}
end

local function is_closing_fence(rest, char, min_len)
	local fence = rest:match("^ *(" .. char .. "+)[ \t]*$")
	return fence ~= nil and #fence >= min_len
end

local function find_pdb_blocks(lines)
	local blocks = {}
	local active = nil
	local current_block = nil

	for i, line in ipairs(lines) do
		if active then
			local rest, bq_offset = strip_blockquote(line, active.bq_depth)
			if not rest then
				active = nil
				current_block = nil
			elseif is_closing_fence(rest, active.char, active.len) then
				active = nil
				current_block = nil
				goto continue
			elseif current_block then
				local text, indent_offset = strip_indent(rest, active.indent)
				current_block[#current_block + 1] = {
					row = i - 1,
					col_offset = bq_offset + indent_offset,
					text = text,
				}
				goto continue
			else
				goto continue
			end
		end

		if line:find("```", 1, true) or line:find("~~~", 1, true) then
			local bq_depth, rest = parse_blockquote_prefix(line)
			local fence = parse_opening_fence(rest)
			if fence then
				fence.bq_depth = bq_depth
				active = fence
				if fence.is_pdb then
					current_block = {}
					blocks[#blocks + 1] = current_block
				else
					current_block = nil
				end
			end
		end

		::continue::
	end

	return blocks
end

function M.refresh(buf)
	if not vim.api.nvim_buf_is_valid(buf) or not vim.api.nvim_buf_is_loaded(buf) then
		return
	end

	local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	local blocks = find_pdb_blocks(lines)

	vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)

	local scratch_lines = {}
	local line_meta = {}
	for _, block in ipairs(blocks) do
		if #block > 0 then
			if #scratch_lines > 0 then
				scratch_lines[#scratch_lines + 1] = ""
			end
			for _, item in ipairs(block) do
				scratch_lines[#scratch_lines + 1] = item.text
				line_meta[#scratch_lines] = item
			end
		end
	end

	if #scratch_lines == 0 then
		return
	end

	local scratch = get_scratch_buf()
	vim.api.nvim_buf_set_lines(scratch, 0, -1, false, scratch_lines)

	local spans = {}
	vim.api.nvim_buf_call(scratch, function()
		local synID = vim.fn.synID
		local synIDattr = vim.fn.synIDattr
		local id_to_name = {}

		for lnum = 1, #scratch_lines do
			local meta = line_meta[lnum]
			if meta then
				local text = meta.text
				local len = #text
				if len > 0 then
					local prev_id = 0
					local span_start = 1

					for col = 1, len do
						local id = synID(lnum, col, 1)
						if id ~= prev_id then
							if prev_id ~= 0 then
								local name = id_to_name[prev_id]
								if name == nil then
									name = synIDattr(prev_id, "name")
									id_to_name[prev_id] = name
								end
								if name ~= "" then
									spans[#spans + 1] = {
										row = meta.row,
										start_col = meta.col_offset + span_start - 1,
										end_col = meta.col_offset + col - 1,
										hl_group = name,
									}
								end
							end
							prev_id = id
							span_start = col
						end
					end

					if prev_id ~= 0 then
						local name = id_to_name[prev_id]
						if name == nil then
							name = synIDattr(prev_id, "name")
							id_to_name[prev_id] = name
						end
						if name ~= "" then
							spans[#spans + 1] = {
								row = meta.row,
								start_col = meta.col_offset + span_start - 1,
								end_col = meta.col_offset + len,
								hl_group = name,
							}
						end
					end
				end
			end
		end
	end)

	for _, span in ipairs(spans) do
		vim.api.nvim_buf_set_extmark(buf, ns, span.row, span.start_col, {
			end_row = span.row,
			end_col = span.end_col,
			hl_group = span.hl_group,
			priority = hl_priority,
		})
	end
end

local function augroup_name(buf)
	return "PdbMarkdown_" .. buf
end

function M.detach(buf)
	if vim.api.nvim_buf_is_valid(buf) then
		vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
	end
	pcall(vim.api.nvim_del_augroup_by_name, augroup_name(buf))
end

function M.attach(buf)
	if not vim.api.nvim_buf_is_valid(buf) then
		return
	end

	local group = vim.api.nvim_create_augroup(augroup_name(buf), { clear = true })

	vim.api.nvim_create_autocmd({ "BufReadPost", "TextChanged", "TextChangedI", "TextChangedP" }, {
		group = group,
		buffer = buf,
		callback = function()
			M.refresh(buf)
		end,
	})

	vim.api.nvim_create_autocmd("FileType", {
		group = group,
		buffer = buf,
		callback = function()
			if vim.bo[buf].filetype ~= "markdown" then
				M.detach(buf)
			end
		end,
	})

	vim.api.nvim_create_autocmd("BufWipeout", {
		group = group,
		buffer = buf,
		callback = function()
			M.detach(buf)
		end,
	})

	M.refresh(buf)
end

return M
