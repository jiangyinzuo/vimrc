-- Pull in the wezterm API
local wezterm = require("wezterm")
local act = wezterm.action

-- This table will hold the configuration.
local config = {}

-- In newer versions of wezterm, use the config_builder which will
-- help provide clearer error messages
if wezterm.config_builder then
	config = wezterm.config_builder()
end

-- This is where you actually apply your config choices

-- config.color_scheme = 'Solarized Light (Gogh)'
-- config.color_scheme = 'Solarized (light) (terminal.sexy)'
-- config.color_scheme = 'Solarized Dark (Gogh)'
config.color_scheme = "Solarized (dark) (terminal.sexy)"

config.font_size = 14.0
config.initial_rows = 27
config.initial_cols = 90
config.enable_kitty_graphics = true

if wezterm.target_triple == "x86_64-pc-windows-msvc" then
	local wslenv = os.getenv("WSLENV") or ""
	if not wslenv:find("WEZTERM_PANE", 1, true) then
		config.set_environment_variables = {
			WSLENV = (wslenv ~= "" and (wslenv .. ":") or "") .. "WEZTERM_PANE",
		}
	end
	config.default_prog = { "wsl.exe", "--cd", "~" }
	config.launch_menu = {
		{
			label = "New Tab: cmd.exe",
			args = { "cmd.exe" },
		},
		{
			label = "New Tab: powershell.exe",
			args = { "powershell.exe", "-NoLogo" },
		},
	}
end

config.font = wezterm.font_with_fallback({
	-- <built-in>, BuiltIn
	"JetBrains Mono",

	-- <built-in>, BuiltIn
	-- Assumed to have Emoji Presentation
	-- Pixel sizes: [128]
	"Noto Color Emoji",

	-- <built-in>, BuiltIn
	"Symbols Nerd Font Mono",

	"Microsoft YaHei",
	-- https://fonts.google.com/noto/specimen/Noto+Sans+SC?noto.query=SC
	-- "Noto Sans SC",

	-- https://fonts.google.com/noto/use#faq
	-- https://github.com/notofonts/noto-cjk/tree/main/Sans/Mono
	"Noto Sans Mono CJK SC",
	-- https://fonts.google.com/noto/specimen/Noto+Sans+Math
	"Noto Sans Math",
})

wezterm.on("augment-command-palette", function(window, pane)
	return {
		{
			brief = "Rename tab",
			icon = "md_rename_box",

			action = act.PromptInputLine({
				description = "Enter new name for tab",
				initial_value = "My Tab Name",
				action = wezterm.action_callback(function(window, pane, line)
					if line then
						window:active_tab():set_title(line)
					end
				end),
			}),
		},
		{
			brief = "cmake -DCMAKE_EXPORT_COMPILE_COMMANDS=ON .. 【cmake生成compile_commands.json】",
			icon = "cod_terminal_bash",
			action = wezterm.action.SendString("cmake -DCMAKE_EXPORT_COMPILE_COMMANDS=ON .."),
		},
		{
			brief = "split -l 100 -d sift1b_10m.csv sift1b_10m.csv.part 【split分割文件，每个文件100行，数字命名后缀】",
			icon = "cod_terminal_bash",
			action = wezterm.action.SendString("split -l 100 -d sift1b_10m.csv sift1b_10m.csv.part"),
		},
		{
			brief = "git diff --shortstat 【git统计代码行数，汇总统计】",
			icon = "cod_terminal_bash",
			action = wezterm.action.SendString("git diff --shortstat"),
		},
		{
			brief = "git diff --numstat --shortstat 【git统计代码行数，细分每个文件+汇总统计】",
			icon = "cod_terminal_bash",
			action = wezterm.action.SendString("git diff --numstat --shortstat"),
		},
		{
			brief = "git add -u 【git只add git正在跟踪的文件】",
			icon = "cod_terminal_bash",
			action = wezterm.action.SendString("git add -u"),
		},
		{
			brief = "GaussDB rsync停机冷备（根据mtime和文件大小判断文件是否一致）",
			icon = "cod_terminal_bash",
			action = wezterm.action.SendString([[
rsync -aHAX --numeric-ids --delete --info=progress2 \
  --exclude='postmaster.pid' \
  --exclude='postmaster.opts' \
  --exclude='pg_ctl.lock' \
  --exclude='pg_log/*' \
  --exclude='pg_stat_tmp/*' \
  --exclude='pgsql_tmp/*' \
  <datanode目录> <目标目录>]]),
		},
		{
			brief = "GaussDB cm_ctl query -Cvidp",
			icon = "cod_terminal_bash",
			action = wezterm.action.SendString("cm_ctl query -Cvidp")
		},
		{
			brief = "patch -F3 patch允许3行上下文不匹配",
			icon = "cod_terminal_bash",
			action = wezterm.action.SendString("patch -F3")
		}
	}
end)

config.notification_handling = "AlwaysShow"
config.keys = {
		{ key = "u", mods = "ALT", action = act.ScrollByPage(-0.5) },
		{ key = "d", mods = "ALT", action = act.ScrollByPage(0.5) },
}
config.scrollback_lines = 50000

-- 保留默认 URL 识别规则，额外识别带行号的相对/绝对路径（如 path/to/file.py:123 或 /abs/a.ts:10:4）
config.hyperlink_rules = wezterm.default_hyperlink_rules()
table.insert(config.hyperlink_rules, {
	regex = [[(?:^|[\s"'(\[<`])(((?:~?/|(?:\.\.?/)|(?:[A-Za-z0-9_.-]+/))+[A-Za-z0-9_.-]+\.[A-Za-z0-9_+-]+):(\d+)(?::(\d+)|-\d+)?)]],
	format = "nvim-open://$2#L$3:$4",
	highlight = 1,
})

-- Ctrl+左键直接打开超链接（在 agy 等开启鼠标捕获的 TUI 里同样生效）
config.mouse_bindings = {
	{
		event = { Up = { streak = 1, button = "Left" } },
		mods = "CTRL",
		action = act.OpenLinkAtMouseCursor,
	},
	{
		event = { Up = { streak = 1, button = "Left" } },
		mods = "CTRL",
		mouse_reporting = true,
		action = act.OpenLinkAtMouseCursor,
	},
	{
		event = { Down = { streak = 1, button = "Left" } },
		mods = "CTRL",
		action = act.Nop,
	},
	{
		event = { Down = { streak = 1, button = "Left" } },
		mods = "CTRL",
		mouse_reporting = true,
		action = act.Nop,
	},
}

local function activate_nvim_tab(window, current_pane_id, target_pane_id, target_sock, nvim_cwd)
	local mux_win = window:mux_window()
	if not mux_win then
		return
	end
	if target_pane_id then
		for _, tab in ipairs(mux_win:tabs()) do
			for _, p in ipairs(tab:panes()) do
				if p:pane_id() == target_pane_id then
					tab:activate()
					p:activate()
					return
				end
			end
		end
	end
	-- 通过 Neovim 发送的 OSC 1337 SetUserVar (nvim_sock) 精确匹配任意已打开的 Neovim tab
	if target_sock and target_sock ~= "" then
		for _, tab in ipairs(mux_win:tabs()) do
			for _, p in ipairs(tab:panes()) do
				local vars = p:get_user_vars()
				if vars and vars.nvim_sock == target_sock then
					tab:activate()
					p:activate()
					return
				end
			end
		end
	end
	-- 最后回退：按标题里的 nvim 关键字或目录名匹配
	local cwd_leaf = nvim_cwd and nvim_cwd:match("([^/]+)$") or nil
	local fallback_tab, fallback_pane = nil, nil
	for _, tab in ipairs(mux_win:tabs()) do
		for _, p in ipairs(tab:panes()) do
			if p:pane_id() ~= current_pane_id then
				local title = (p:get_title() or ""):lower()
				if title:find("nvim", 1, true) then
					tab:activate()
					p:activate()
					return
				end
				if cwd_leaf and not fallback_tab and title:find(cwd_leaf:lower(), 1, true) then
					fallback_tab, fallback_pane = tab, p
				end
			end
		end
	end
	if fallback_tab then
		fallback_tab:activate()
		fallback_pane:activate()
	end
end

wezterm.on("open-uri", function(window, pane, uri)
	local is_file = uri:sub(1, 7) == "file://"
	local is_nvim = uri:sub(1, 12) == "nvim-open://"
	if not is_file and not is_nvim then
		return
	end
	-- Windows 本地盘符链接（如 file:///C:/...）仍交给默认打开程序
	if is_file and uri:match("^file:///[A-Za-z]:") then
		return
	end

	local pane_title = pane:get_title() or ""
	local cwd_url = pane:get_current_working_dir()
	local pane_cwd = cwd_url and tostring(cwd_url) or ""

	local cmd
	if wezterm.target_triple == "x86_64-pc-windows-msvc" then
		cmd = {
			"wsl.exe",
			"--exec",
			"sh",
			"-c",
			'exec "$HOME/vimrc/root/scripts/wsl/wezterm-open-nvim" "$@"',
			"wezterm-open-nvim",
			uri,
			pane_title,
			pane_cwd,
		}
	else
		cmd = {
			os.getenv("HOME") .. "/vimrc/root/scripts/wsl/wezterm-open-nvim",
			uri,
			pane_title,
			pane_cwd,
		}
	end

	local ok, stdout, stderr = wezterm.run_child_process(cmd)
	if not ok then
		wezterm.log_error(
			"wezterm-open-nvim failed: uri="
				.. tostring(uri)
				.. " stdout="
				.. tostring(stdout)
				.. " stderr="
				.. tostring(stderr)
		)
		return false
	end

	local kv = {}
	for line in (stdout or ""):gmatch("[^\r\n]+") do
		local k, v = line:match("^([A-Z_]+)=(.*)$")
		if k then
			kv[k] = v
		end
	end

	if kv.ACTION == "OPENED" then
		activate_nvim_tab(window, pane:pane_id(), tonumber(kv.PANE), kv.SOCK, kv.CWD)
	elseif kv.ACTION == "SPAWN" and kv.PATH and kv.PATH ~= "" then
		local line_num = tonumber(kv.LINE) or 1
		local col_num = tonumber(kv.COL) or 1
		local spawn_cwd = (kv.CWD and kv.CWD ~= "") and kv.CWD or "~"
		local jump = string.format("+call cursor(%d,%d) | normal! zz", line_num, col_num)
		local spawn_args = wezterm.target_triple == "x86_64-pc-windows-msvc"
				and {
					"wsl.exe",
					"--cd",
					spawn_cwd,
					"--exec",
					"bash",
					"-lc",
					'nvim "$1" "$2"; exec bash',
					"nvim-spawn",
					jump,
					kv.PATH,
				}
			or {
				"bash",
				"-lc",
				'cd "$1" && nvim "$2" "$3"; exec bash',
				"nvim-spawn",
				spawn_cwd,
				jump,
				kv.PATH,
			}
		window:mux_window():spawn_tab({ args = spawn_args })
	end
	return false
end)

-- and finally, return the configuration to wezterm
return config
