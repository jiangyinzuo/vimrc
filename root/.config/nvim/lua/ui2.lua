local M = {}

local notify_seq = 0

local level_hl = {
	[vim.log.levels.WARN] = "WarningMsg",
	[vim.log.levels.DEBUG] = "Comment",
	[vim.log.levels.TRACE] = "Comment",
}

local function normalize_id(id)
	if type(id) == "string" and id ~= "" then
		return vim.startswith(id, "notify.") and id or ("notify." .. id)
	end
	notify_seq = notify_seq + 1
	return "notify." .. notify_seq
end

--- 在 ui2 右下角浮窗显示通知（无 UI 时退回到普通输出）。
---@param message string
---@param level? integer vim.log.levels.*
---@param opts? { id?: string, title?: string, history?: boolean }
---@return integer|string
function M.notify(message, level, opts)
	opts = opts or {}
	local id = normalize_id(opts.id)
	local hl = level and level_hl[level] or nil
	local chunks = {}
	if opts.title and opts.title ~= "" then
		chunks[#chunks + 1] = { opts.title .. ": ", "Title" }
	end
	chunks[#chunks + 1] = { tostring(message), hl }

	local history = opts.history ~= false
	local echo_opts = {
		id = id,
		err = level == vim.log.levels.ERROR,
	}
	if vim.in_fast_event() then
		vim.schedule(function()
			vim.api.nvim_echo(chunks, history, echo_opts)
		end)
		return id
	end
	return vim.api.nvim_echo(chunks, history, echo_opts)
end

--- 在 ui2 右下角浮窗显示进度消息（同时触发 Progress 事件与终端进度条）。
---@param message string
---@param opts { id: string, title?: string, source?: string, status?: 'running'|'success'|'failed'|'cancel', percent?: integer, history?: boolean }
---@return integer|string
function M.progress(message, opts)
	opts = opts or {}
	local chunks = { { tostring(message) } }
	local history = opts.history == true
	local echo_opts = {
		id = opts.id,
		kind = "progress",
		source = opts.source or "user",
		title = opts.title,
		status = opts.status or "running",
		percent = opts.percent,
	}
	if vim.in_fast_event() then
		vim.schedule(function()
			vim.api.nvim_echo(chunks, history, echo_opts)
		end)
		return opts.id
	end
	return vim.api.nvim_echo(chunks, history, echo_opts)
end

function M.setup()
	vim.api.nvim_create_autocmd("FileType", {
		group = vim.api.nvim_create_augroup("UserUi2Msg", { clear = true }),
		pattern = "msg",
		callback = function(ev)
			local win = vim.api.nvim_get_current_win()
			if not vim.api.nvim_win_is_valid(win) or vim.api.nvim_win_get_buf(win) ~= ev.buf then
				return
			end
			vim.api.nvim_win_set_config(win, { border = "rounded" })
			vim.wo[win].winblend = 0
		end,
	})

	require("vim._core.ui2").enable({
		enable = true,
		msg = {
			targets = {
				default = "cmd",
				progress = "msg",
				["^notify%."] = "msg",
			},
			msg = {
				height = 0.5,
			},
		},
	})
end

return M
