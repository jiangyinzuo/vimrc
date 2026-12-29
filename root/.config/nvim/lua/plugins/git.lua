return {
	{
		"kdheepak/lazygit.nvim",
		lazy = true,
		cmd = {
			"LazyGit",
			"LazyGitConfig",
			"LazyGitCurrentFile",
			"LazyGitFilter",
			"LazyGitFilterCurrentFile",
		},
		-- optional for floating window border decoration
		dependencies = {
			"nvim-lua/plenary.nvim",
		},
	},
	{
		"jiangyinzuo/conflict-marker.nvim",
		opts = {
			on_attach = function(conflict)
				local buf = conflict.bufnr
				local ns = vim.api.nvim_create_namespace("conflict-marker-keymaps")
				local leader = vim.fn.keytrans(vim.g.mapleader or "\\")
				local hints = {}
				local actions = {
					{ "co", "ours", "Keep upper" },
					{ "ct", "theirs", "Keep lower" },
					{ "cb", "both", "Keep both" },
					{ "cn", "none", "Discard both" },
				}
				for _, action in ipairs(actions) do
					vim.keymap.set("n", "<leader>" .. action[1], "<cmd>Conflict " .. action[2] .. "<cr>", {
						buffer = buf,
						silent = true,
						desc = "Conflict: " .. action[3],
					})
					hints[action[2]] = { "  [" .. leader .. action[1] .. "] " .. action[3], "Special" }
				end

				local markers = require("conflict-marker").config.markers
				local start_pattern = vim.regex(markers.start)
				local mid_pattern = vim.regex(markers.mid)
				local end_pattern = vim.regex(markers.ending)
				local function annotate(row, ...)
					vim.api.nvim_buf_set_extmark(buf, ns, row, 0, {
						virt_text = { ... },
						virt_text_pos = "eol",
						hl_mode = "combine",
					})
				end
				local function refresh_hints()
					if not vim.api.nvim_buf_is_loaded(buf) then
						return
					end
					vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
					local start, mid
					for i, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
						if start_pattern:match_str(line) then
							start, mid = i - 1, nil
						elseif start and mid_pattern:match_str(line) then
							mid = i - 1
						elseif start and mid and end_pattern:match_str(line) then
							annotate(start, hints.ours)
							annotate(mid, hints.both, hints.none)
							annotate(i - 1, hints.theirs)
							start, mid = nil, nil
						end
					end
				end
				vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "TextChangedP", "BufEnter" }, {
					group = vim.api.nvim_create_augroup("ConflictMarkerKeymaps" .. buf, { clear = true }),
					buffer = buf,
					callback = refresh_hints,
				})
				refresh_hints()
			end,
		},
	},
	{
		"aaronhallaert/advanced-git-search.nvim",
		dependencies = {
			"dlyongemallo/diffview-plus.nvim",
		},
	},
	{
		"georgeguimaraes/review.nvim",
		version = "*",
		dependencies = {
			"esmuellert/codediff.nvim",
			"MunifTanjim/nui.nvim",
		},
		event = "VeryLazy",
		keys = {
			{ "<leader>rr", "<cmd>Review<cr>", desc = "Review working tree" },
			{ "<leader>rc", "<cmd>Review commits<cr>", desc = "Review commits" },
			{ "<leader>rb", "<cmd>Review branch<cr>", desc = "Review branch" },
			{ "<leader>rn", ":Review note<cr>", mode = { "n", "v" }, desc = "Review: note here" },
			{ "<leader>re", "<cmd>Review edit<cr>", desc = "Review: edit comment" },
			{ "<leader>rd", "<cmd>Review delete<cr>", desc = "Review: delete comment" },
			{ "<leader>rx", "<cmd>Review export<cr>", desc = "Review: export" },
		},
		opts = {},
	},
	{
		"dlyongemallo/diffview-plus.nvim",
		version = "*",
		opts = {
			enhanced_diff_hl = true,
			diffopt = { algorithm = "histogram" },
			view = {
				merge_tool = {
					layout = "diff4_mixed",
					disable_diagnostics = true,
					winbar_info = true,
				},
				cycle_layouts = {
					merge_tool = { "diff4_mixed", "diff3_mixed", "diff3_horizontal", "diff1_plain" },
				},
			},
			hooks = {
				view_post_layout = function(view)
					if not (view and view.winopts) then
						return
					end
					if view.winopts.diff2 then
						view.winopts.diff2.a.winhl = {
							"DiffAdd:DiffviewCodeDiffLineDelete",
							"DiffChange:DiffviewCodeDiffLineDelete",
							"DiffText:DiffviewCodeDiffCharDelete",
							"DiffTextAdd:DiffviewCodeDiffCharDelete",
							"DiffDelete:DiffviewCodeDiffFiller",
						}
						view.winopts.diff2.b.winhl = {
							"DiffAdd:DiffviewCodeDiffLineInsert",
							"DiffChange:DiffviewCodeDiffLineInsert",
							"DiffText:DiffviewCodeDiffCharInsert",
							"DiffTextAdd:DiffviewCodeDiffCharInsert",
							"DiffDelete:DiffviewCodeDiffFiller",
						}
					end
					local merge_winhl = {
						"DiffAdd:DiffviewCodeDiffLineInsert",
						"DiffChange:DiffviewCodeDiffMergeChange",
						"DiffText:DiffviewCodeDiffMergeText",
						"DiffTextAdd:DiffviewCodeDiffMergeText",
						"DiffDelete:DiffviewCodeDiffFiller",
					}
					if view.winopts.diff3 then
						for _, sym in ipairs({ "a", "b", "c" }) do
							view.winopts.diff3[sym].winhl = merge_winhl
						end
					end
					if view.winopts.diff4 then
						for _, sym in ipairs({ "a", "b", "c", "d" }) do
							view.winopts.diff4[sym].winhl = merge_winhl
						end
					end
				end,
			},
		},
		config = function(_, opts)
			local function adjust_brightness(color, factor)
				if not color then
					return nil
				end
				local r = math.min(255, math.floor((math.floor(color / 65536) % 256) * factor))
				local g = math.min(255, math.floor((math.floor(color / 256) % 256) * factor))
				local b = math.min(255, math.floor((color % 256) * factor))
				return r * 65536 + g * 256 + b
			end

			local function effective_bg(name)
				local hl = vim.api.nvim_get_hl(0, { name = name, link = false })
				if not hl then
					return nil
				end
				return (hl.reverse and hl.fg) or hl.bg
			end

			local function apply_codediff_highlights()
				local is_light = vim.o.background == "light"
				local add_bg = effective_bg("DiffAdd")
				local del_bg = effective_bg("DiffDelete")

				local line_insert_bg, char_insert_bg
				local line_delete_bg, char_delete_bg
				local merge_change_bg, merge_text_bg
				local filler_fg

				-- Solarized 等主题的 DiffAdd / DiffDelete 共用同一个 bg（如 #073642），仅靠 fg 区分。
				-- 这里仅设背景色不覆写 fg，保留 Treesitter 语法高亮，并采用类似 codediff.nvim 的双层红/绿配色。
				if add_bg and del_bg and add_bg ~= del_bg then
					local brightness = is_light and 0.92 or 1.4
					line_insert_bg = add_bg
					char_insert_bg = adjust_brightness(add_bg, brightness)
					line_delete_bg = del_bg
					char_delete_bg = adjust_brightness(del_bg, brightness)
					local change_bg = effective_bg("DiffChange")
					merge_change_bg = change_bg or (is_light and 0xdbe9f4 or 0x0f3547)
					merge_text_bg = adjust_brightness(merge_change_bg, brightness)
					filler_fg = is_light and "#93a1a1" or "#485e64"
				elseif is_light then
					line_insert_bg = "#dcecd4"
					char_insert_bg = "#b8dba8"
					line_delete_bg = "#f3d8d6"
					char_delete_bg = "#e5b2ae"
					merge_change_bg = "#dbe9f4"
					merge_text_bg = "#b7d4ea"
					filler_fg = "#93a1a1"
				else
					line_insert_bg = "#163b2a"
					char_insert_bg = "#23573c"
					line_delete_bg = "#3a1f28"
					char_delete_bg = "#5e2937"
					merge_change_bg = "#0f3547"
					merge_text_bg = "#1c4d66"
					filler_fg = "#485e64"
				end

				local cterm_line_add = is_light and 194 or 22
				local cterm_char_add = is_light and 151 or 28
				local cterm_line_del = is_light and 224 or 52
				local cterm_char_del = is_light and 217 or 88
				local cterm_merge_chg = is_light and 195 or 24
				local cterm_merge_txt = is_light and 153 or 31
				local cterm_filler = is_light and 248 or 240

				vim.api.nvim_set_hl(0, "DiffviewCodeDiffLineInsert", { bg = line_insert_bg, ctermbg = cterm_line_add })
				vim.api.nvim_set_hl(0, "DiffviewCodeDiffCharInsert", { bg = char_insert_bg, ctermbg = cterm_char_add })
				vim.api.nvim_set_hl(0, "DiffviewCodeDiffLineDelete", { bg = line_delete_bg, ctermbg = cterm_line_del })
				vim.api.nvim_set_hl(0, "DiffviewCodeDiffCharDelete", { bg = char_delete_bg, ctermbg = cterm_char_del })
				vim.api.nvim_set_hl(0, "DiffviewCodeDiffMergeChange", { bg = merge_change_bg, ctermbg = cterm_merge_chg })
				vim.api.nvim_set_hl(0, "DiffviewCodeDiffMergeText", { bg = merge_text_bg, ctermbg = cterm_merge_txt })
				vim.api.nvim_set_hl(0, "DiffviewCodeDiffFiller", { fg = filler_fg, ctermfg = cterm_filler })

				-- 同步更新 diff1_inline 等内置高亮组
				vim.api.nvim_set_hl(0, "DiffviewDiffAdd", { bg = line_insert_bg, ctermbg = cterm_line_add })
				vim.api.nvim_set_hl(0, "DiffviewDiffAddAsDelete", { bg = line_delete_bg, ctermbg = cterm_line_del })
				vim.api.nvim_set_hl(0, "DiffviewDiffDelete", { bg = line_delete_bg, ctermbg = cterm_line_del })
				vim.api.nvim_set_hl(0, "DiffviewDiffDeleteDim", { fg = filler_fg, ctermfg = cterm_filler })
				vim.api.nvim_set_hl(0, "DiffviewDiffChange", { bg = line_insert_bg, ctermbg = cterm_line_add })
				vim.api.nvim_set_hl(0, "DiffviewDiffText", { bg = char_insert_bg, ctermbg = cterm_char_add })
				vim.api.nvim_set_hl(0, "DiffviewDiffAddInline", { bg = char_insert_bg, ctermbg = cterm_char_add })
				vim.api.nvim_set_hl(0, "DiffviewDiffTextInline", { bg = char_insert_bg, ctermbg = cterm_char_add })
				vim.api.nvim_set_hl(0, "DiffviewDiffDeleteInline", {
					bg = line_delete_bg,
					strikethrough = true,
					ctermbg = cterm_line_del,
				})
			end

			require("diffview").setup(opts)
			apply_codediff_highlights()

			vim.api.nvim_create_autocmd("ColorScheme", {
				group = vim.api.nvim_create_augroup("DiffviewCodeDiffHighlights", { clear = true }),
				callback = apply_codediff_highlights,
			})
		end,
		-- optional: lazy-load on command
		-- cmd = {
		--     "DiffviewOpen",
		--     "DiffviewToggle",
		--     "DiffviewFileHistory",
		--     "DiffviewDiffFiles",
		--     "DiffviewLog",
		-- },
	},
	-- take place of 'airblade/vim-gitgutter',
	{
		"lewis6991/gitsigns.nvim",
		opts = {
			-- 比默认priority低1级, bookmarkspriority为10
			sign_priority = 9,
			on_attach = function(bufnr)
				local gitsigns = require("gitsigns")

				local function map(mode, l, r, opts)
					opts = opts or {}
					opts.buffer = bufnr
					vim.keymap.set(mode, l, r, opts)
				end

				-- Unstaged hunk navigation
				map("n", "]c", function()
					if vim.wo.diff then
						vim.cmd.normal({ "]c", bang = true })
					else
						gitsigns.nav_hunk("next")
					end
				end)

				map("n", "[c", function()
					if vim.wo.diff then
						vim.cmd.normal({ "[c", bang = true })
					else
						gitsigns.nav_hunk("prev")
					end
				end)

				-- Staged hunk navigation
				map("n", "]sc", function()
					gitsigns.nav_hunk("next", { target = "staged" })
				end)
				map("n", "[sc", function()
					gitsigns.nav_hunk("prev", { target = "staged" })
				end)

				-- Text object
				map({ "o", "x" }, "ih", ":<C-U>Gitsigns select_hunk<CR>")
			end,
			base = vim.g.gitsign_default_base,
			current_line_blame_opts = {
				delay = 100,
			},
		},
	},
	"tpope/vim-fugitive",
	"jiangyinzuo/open-gitdiff.vim",
}
