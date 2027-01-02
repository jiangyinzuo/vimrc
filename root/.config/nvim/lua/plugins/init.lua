require("live_diff")
vim.keymap.set("n", "<leader>ad", require("live_diff").toggle, { desc = "Toggle live diff" })

-- Declare a global function to retrieve the current directory
function _G.get_oil_winbar()
	local bufnr = vim.api.nvim_win_get_buf(vim.g.statusline_winid)
	local dir = require("oil").get_current_dir(bufnr)
	if dir then
		return vim.fn.fnamemodify(dir, ":~")
	else
		-- If there is no current directory (e.g. over ssh), just show the buffer name
		return vim.api.nvim_buf_get_name(0)
	end
end

return {
	-- Alternatives: https://github.com/Tsuzat/NeoSolarized.nvim
	{
		"ishan9299/nvim-solarized-lua",
		lazy = false, -- make sure we load this during startup if it is your main colorscheme
		priority = 2000,
		config = function()
			vim.cmd("colorscheme solarized")
			-- 大面积的删除线不好看
			vim.api.nvim_set_hl(0, "DiagnosticDeprecated", {})
		end,
	},
	-- nerdfont cheatsheet: https://www.nerdfonts.com/cheat-sheet
	{
		"2kabhishek/nerdy.nvim",
		cmd = "Nerdy",
		opts = {
			max_recents = 30, -- Configure recent icons limit
			add_default_keybindings = false, -- Add default keybindings
			copy_to_clipboard = false, -- Copy glyph to clipboard instead of inserting
		},
	},
	{
		"brianhuster/unnest.nvim",
		lazy = false,
		init = function()
			-- tmux can retain $NVIM after the parent editor has exited.
			local parent = vim.env.NVIM
			if not parent then
				return
			end
			local ok, chan = pcall(vim.fn.sockconnect, "pipe", parent, { rpc = true })
			if ok and chan > 0 then
				vim.fn.chanclose(chan)
			else
				-- unnest currently treats sockconnect's error string as a channel ID.
				vim.env.NVIM = nil
			end
		end,
	},
	{
		"windwp/nvim-autopairs",
		event = "InsertEnter",
		config = true,
		opts = {
			map_bs = false,
		},
	},
	-- :h commenting
	-- {
	-- 	"numToStr/Comment.nvim",
	-- 	opts = {},
	-- },
	{
		"folke/todo-comments.nvim",
		dependencies = { "nvim-lua/plenary.nvim" },
		opts = {
			highlight = {
				multiline = true,
				keyword = "bg",
				-- NOTE(jiangyinzuo): highlight this comment
				pattern = { [[\s(KEYWORDS)\(.+\):]], [[\s(KEYWORDS):]] }, -- pattern or table of patterns, used for highlightng (vim regex, \v\C)
			},
			search = {
				command = "rg",
				args = {
					"--color=never",
					"--no-heading",
					"--with-filename",
					"--line-number",
					"--column",
					"--max-columns=0",
				},
				-- regex that will be used to match keywords.
				-- don't replace the (KEYWORDS) placeholder:
				pattern = [[\b(KEYWORDS)(\(.+\))?:]], -- ripgrep regex
				-- pattern = [[\b(KEYWORDS)\b]], -- match without the extra colon. You'll likely get false positives
			},
		},
	},
	-- Alternatives:
	-- https://github.com/jedrzejboczar/possession.nvim
	{
		"rmagatti/auto-session",
		opts = {
			silent_restore = false,
			log_level = "error",
			args_allow_single_directory = false, -- boolean Follow normal sesion save/load logic if launched with a single directory as the only argument
			auto_session_enable_last_session = false,
			auto_session_root_dir = vim.fn.stdpath("data") .. "/sessions/",
			auto_session_enabled = true,
			auto_save_enabled = nil,
			auto_restore_enabled = nil,
			auto_session_suppress_dirs = { "~/", "~/Projects", "~/Downloads", "/", "~/.config", "~/.vim", "~/vimrc" },
			auto_session_use_git_branch = nil,
			-- the configs below are lua only
			bypass_session_save_file_types = nil,

			cwd_change_handling = nil, -- 不要监听文件夹切换事件: 不在cd后自动切换会话

			-- ⚠️ This will only work if Telescope.nvim is installed
			-- The following are already the default values, no need to provide them if these are already the settings you want.
			session_lens = {
				load_on_setup = false, -- Initialize on startup (requires Telescope)
				buftypes_to_ignore = {}, -- list of buffer types what should not be deleted from current session
				theme_conf = { border = true },
				previewer = false,
			},
		},
	},
	-- find and replace
	{ "nvim-pack/nvim-spectre", opts = {} },
	{
		"MeanderingProgrammer/render-markdown.nvim",
		config = function()
			require("render-markdown").setup({
				file_types = { "markdown", "Avante" },
				code = {
					enabled = true,
					sign = false,
					disable_background = true,
					border = "thin",
					-- Used above code blocks to fill remaining space around language.
					language_border = "─",
					-- Used above code blocks for thin border.
					above = "─",
					-- Used below code blocks for thin border.
					below = "─",
					width = "block",
					left_margin = 0,
					left_pad = 0,
					highlight_language = "RenderMarkdownCodeLanguage",
					highlight_border = "RenderMarkdownCodeBorder",
				},
				latex = {
					enabled = false,
				},
			})
			vim.cmd([[
				highlight RenderMarkdownCodeLanguage ctermfg=145 ctermbg=104 guifg=#002b36 guibg=#6c71c4 cterm=reverse gui=reverse
				highlight RenderMarkdownCodeBorder ctermbg=104 guibg=#6c71c4
    highlight RenderMarkdownH5Bg ctermfg=100 ctermbg=23 guifg=#238564 guibg=#073642 guisp=#859900
			]])
			-- https://www.starrytool.com/zh-cn/color-picker.html 在线取色器
			vim.api.nvim_set_hl(
				0,
				"@markup.raw.block.markdown",
				{ ctermfg = 135, ctermbg = 23, fg = "#7F9494", bg = "#002b36" }
			)
		end,
		ft = { "markdown", "Avante" },
		-- dependencies = { 'nvim-treesitter/nvim-treesitter', 'echasnovski/mini.nvim' }, -- if you use the mini.nvim suite
		-- dependencies = { 'nvim-treesitter/nvim-treesitter', 'echasnovski/mini.icons' }, -- if you use standalone mini plugins
		dependencies = { "nvim-treesitter/nvim-treesitter", "nvim-tree/nvim-web-devicons" }, -- if you prefer nvim-web-devicons
	},
	{
		"gregorias/coerce.nvim",
		event = "VeryLazy",
		config = function()
			local coerce = require("coerce")
			local split_keyword = require("coerce.case").split_keyword
			local cases = vim.deepcopy(coerce.default_cases)
			table.insert(cases, {
				keymap = "t",
				case = function(str)
					local parts = split_keyword(str)
					-- 不需要大写的单词列表
					local no_cap_words = {
						"a",
						"an",
						"the",
						"and",
						"or",
						"but",
						"for",
						"nor",
						"as",
						"at",
						"by",
						"in",
						"of",
						"on",
						"to",
						"with",
					}
					parts = vim.tbl_map(function(part)
						-- 全大写的单词（如 API、HTTP）保持不变
						if part:match("%a") and part == part:upper() then
							return part
						end
						-- 如果单词在no_cap_words列表中且不是第一个单词，保持小写
						if vim.tbl_contains(no_cap_words, part:lower()) and part ~= parts[1] then
							return part:lower()
						end
						return part:sub(1, 1):upper() .. part:sub(2):lower()
					end, parts)
					return table.concat(parts, " ")
				end,
				description = "Title Case",
			})
			local modes = vim.deepcopy(coerce.default_modes)
			modes.motion.keymap = "gcr"
			modes.visual.keymap = "gcr"
			coerce.setup({
				cases = cases,
				modes = modes,
			})
		end,
	},
	{
		"kevinhwang91/nvim-bqf",
		ft = "qf",
		opts = {
			preview = {
				auto_preview = false,
			},
		},
	},
	{
		"jonathanforhan/nvim-glyph",
		dependencies = {
			{ "nvim-telescope/telescope.nvim" },
		},
		lazy = true,
		opts = {},
		init = function()
			vim.keymap.set("i", "<C-k><C-k>", function()
				require("nvim-glyph").pick_glyph()
			end)
		end,
	},
	{
		"akinsho/toggleterm.nvim",
		version = "*",
		config = function()
			-- ToggleTerm REPL sender
			--
			-- 语义：
			--   <leader>sl       当前行 -> terminal 1
			--   2<leader>sl      当前行 -> terminal 2
			--
			--   <leader>s_       当前行 -> terminal 1
			--   2<leader>s_      当前行 -> terminal 2
			--
			--   <leader>sip      inner paragraph -> terminal 1
			--   3<leader>sip     inner paragraph -> terminal 3
			--
			--   visual <leader>s 精确发送 visual selection
			--   visual <leader>S 按整行发送 visual lines
			--
			-- 设计：
			--   1. normal mode 的 count 被解释为 terminal id。
			--   2. 不支持 Vim operator 的 count 重复语义。
			--   3. operatorfunc 里只发送，不打开 terminal，避免 E565。
			--   4. terminal 在进入 g@ operator 前打开。

			require("toggleterm").setup({
				direction = "vertical",
				size = 80,
				persist_size = false,
				shade_terminals = false,
				start_in_insert = false,
			})

			local toggleterm = require("toggleterm")
			local terminal = require("toggleterm.terminal")
			local Terminal = terminal.Terminal

			local trim_spaces = false

			-- pending_tid 在 keymap 阶段设置。
			-- operatorfunc 阶段不要再读 vim.v.count。
			local pending_tid = 1
			local pending_ready = false

			local function count_as_tid()
				return vim.v.count > 0 and vim.v.count or 1
			end

			local function term_is_open(term)
				if term == nil then
					return false
				end

				if type(term.is_open) == "function" then
					local ok, opened = pcall(function()
						return term:is_open()
					end)

					if ok then
						return opened
					end
				end

				return term.job_id ~= nil
			end

			local function ensure_repl_terminal(tid)
				local src_win = vim.api.nvim_get_current_win()

				local term = terminal.get(tid, true)

				local function repl_for_ft()
					local entry = require("config").repl_cmd_by_ft[vim.bo.filetype]
					if type(entry) == "table" then
						return unpack(entry)
					end
					return entry, nil
				end

				if term == nil then
					local cmd, syntax = repl_for_ft()
					term = Terminal:new({
						id = tid,
						cmd = cmd,
						direction = "vertical",
						hidden = true,
						close_on_exit = false,
						size = 80,
						on_create = function(terminal)
							vim.b[term.bufnr].toggleterm_custom_syntax = syntax
						end,
					})
				end

				if not term_is_open(term) then
					term:open()

					-- term:open() 可能切到 terminal 窗口。
					-- 切回源码窗口，保证后续 g@ motion 在源码 buffer 上执行。
					if vim.api.nvim_win_is_valid(src_win) then
						vim.api.nvim_set_current_win(src_win)
					end
				end

				return term
			end

			local function prepare_repl_for_tid(tid)
				pending_tid = tid
				pending_ready = false

				local ok, term_or_err = pcall(function()
					return ensure_repl_terminal(tid)
				end)

				if not ok then
					vim.notify(("Failed to open ToggleTerm terminal %d: %s"):format(tid, term_or_err), vim.log.levels.ERROR)
					return false
				end

				local term = term_or_err

				if term == nil or not term_is_open(term) then
					vim.notify(("Failed to open ToggleTerm terminal %d"):format(tid), vim.log.levels.ERROR)
					return false
				end

				pending_ready = true
				return true
			end

			-- 这个函数由 mapping RHS 里的 :lua 调用。
			-- 注意：这里允许打开 terminal，因为它发生在进入 g@ operator 之前。
			function _G.toggleterm_repl_prepare_operator()
				local tid = pending_tid

				if prepare_repl_for_tid(tid) then
					vim.go.operatorfunc = "v:lua.toggleterm_repl_operator"
				else
					-- 即使失败，也设置一个空 operator，避免报错。
					vim.go.operatorfunc = "v:lua.toggleterm_repl_operator"
				end
			end

			-- 这个函数由 g@ 在 motion 解析完成后调用。
			-- 注意：这里绝对不要 open/split/vsplit。
			function _G.toggleterm_repl_operator(motion_type)
				local tid = pending_tid

				if not pending_ready then
					return
				end

				local term = terminal.get(tid, true)

				if term == nil or not term_is_open(term) then
					vim.notify(("ToggleTerm terminal %d is not open; send aborted"):format(tid), vim.log.levels.WARN)
					return
				end

				toggleterm.send_lines_to_terminal(motion_type, trim_spaces, { args = tid })
			end

			local function send_to_terminal(selection_type, tid)
				tid = tid or count_as_tid()

				if not prepare_repl_for_tid(tid) then
					return
				end

				toggleterm.send_lines_to_terminal(selection_type, trim_spaces, { args = tid })
			end

			-- Normal mode: <leader>s{motion}
			--
			-- 关键点：
			--   expr=true 只负责先保存 count 到 pending_tid。
			--   RHS 使用 :<C-u> 清掉 Vim count/range。
			--   然后进入 g@ operator。
			--
			-- 这样：
			--   2<leader>sip
			-- 不会变成 2g@ip，而是：
			--   pending_tid = 2
			--   g@ip
			vim.keymap.set("n", "<leader>s", function()
				pending_tid = count_as_tid()
				return ":<C-u>lua toggleterm_repl_prepare_operator()<CR>g@"
			end, {
				expr = true,
				silent = true,
				desc = "REPL send motion to ToggleTerm",
			})

			-- Normal mode: <leader>sl
			--
			-- 不走 g@_，避免 2<leader>sl 发送 2 行。
			vim.keymap.set("n", "<leader>sl", function()
				send_to_terminal("single_line", count_as_tid())
			end, {
				desc = "REPL send current line to ToggleTerm",
			})

			-- 可选：显式 <leader>s_，等价于 operator + _。
			-- 这里也用 :<C-u> 清掉 count。
			vim.keymap.set("n", "<leader>s_", function()
				pending_tid = count_as_tid()
				return ":<C-u>lua toggleterm_repl_prepare_operator()<CR>g@_"
			end, {
				expr = true,
				silent = true,
				desc = "REPL send current line by motion to ToggleTerm",
			})

			-- Visual mode: 精确 visual selection
			vim.keymap.set("x", "<leader>s", function()
				send_to_terminal("visual_selection", count_as_tid())
			end, {
				desc = "REPL send visual selection to ToggleTerm",
			})

			-- Visual mode: 按整行发送 visual lines
			vim.keymap.set("x", "<leader>S", function()
				send_to_terminal("visual_lines", count_as_tid())
			end, {
				desc = "REPL send visual lines to ToggleTerm",
			})

			-- 手动打开当前 tid 的 terminal。
			vim.keymap.set("n", "<leader>so", function()
				prepare_repl_for_tid(count_as_tid())
			end, {
				desc = "REPL open ToggleTerm terminal",
			})
		end,
	},
	{
		dir = vim.fn.stdpath("config") .. "/local_plugins/vllmclass.nvim",
		name = "vllmclass.nvim",
		config = function()
			require("vllmclass").setup()
		end,
	},
	{
		"jiangyinzuo/ai-gen-calltree.nvim",
		lazy = false,
		config = function()
			require("ai_calltree").setup({
				keymap_prefix = "<leader>v",
			})
		end,
	},
}
