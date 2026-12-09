local M = {}

local cache_name = "nvim-treesitter-sources"

local function source_key(revision)
	return (revision:gsub("[^%w._-]", function(char)
		return ("%%%02X"):format(char:byte())
	end))
end

local function notify_error(message)
	vim.notify(message, vim.log.levels.ERROR)
end

local function run(command, options, callback)
	local ok, err = pcall(vim.system, command, options, vim.schedule_wrap(callback))
	if not ok then
		callback({ code = 1, stderr = tostring(err) })
	end
end

local function shell_quote(value)
	return "'" .. value:gsub("'", "'\\''") .. "'"
end

local function install_remote_source_path()
	local root = vim.fn.stdpath("cache") .. "/" .. cache_name
	if not vim.uv.fs_stat(root) then
		return
	end
	local using_uploaded_source = false
	for lang, parser in pairs(require("nvim-treesitter.parsers")) do
		local info = parser.install_info
		if info and not info.path then
			local revision = info.revision or info.branch or "main"
			local source = root .. "/" .. lang .. "-" .. source_key(revision)
			local stat = vim.uv.fs_stat(source)
			if stat and stat.type == "directory" then
				info.path = source
				using_uploaded_source = true
			end
		end
	end
	if using_uploaded_source and not vim.env.CC and vim.fn.executable("cc") == 1 then
		vim.env.CC = "cc"
	end
end

local remote_script = [[
set -eu
cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/${NVIM_APPNAME:-nvim}"
root="$cache_dir/$1"
destination="$root/$2"
mkdir -p "$root"
staging=$(mktemp -d "$root/.upload.XXXXXX")
trap 'rm -rf -- "$staging"' EXIT
tar -xzf - -C "$staging" --strip-components=1
mv -Tn -- "$staging" "$destination"
printf '%s\n' "$destination"
]]

local function upload(host, languages)
	local parsers = require("nvim-treesitter.parsers")
	if host:sub(1, 1) == "-" or not host:match("^[^@]+@[^@]+$") then
		notify_error("Expected one remote user@host, for example jiangyinzuo@xiaoqiaoling-a3-124")
		return
	end
	for _, lang in ipairs(languages) do
		if not parsers[lang] then
			notify_error("Unknown parser language: " .. lang .. ". Specify one user@host before the languages.")
			return
		end
	end
	local ssh = vim.g.treesitter_remote_ssh or "ssh2"
	if type(ssh) == "string" then
		ssh = { ssh }
	end
	if type(ssh) ~= "table" or not vim.islist(ssh) or not ssh[1] or ssh[1] == "" then
		notify_error("Set g:treesitter_remote_ssh to an SSH executable or argument list")
		return
	end
	local sources = {}
	for _, grammar in ipairs(require("nvim-treesitter.config").norm_languages(languages, { unsupported = true })) do
		local info = parsers[grammar].install_info
		if info and info.url then
			sources[#sources + 1] = grammar
		end
	end
	local pending = #sources
	if pending == 0 then
		notify_error("No supported Tree-sitter languages were specified")
		return
	end
	local failures = 0
	local function finish(grammar, err)
		if err then
			failures = failures + 1
			notify_error(grammar .. ": " .. err)
		else
			vim.notify(host .. " (" .. grammar .. "): source uploaded")
		end
		pending = pending - 1
		if pending == 0 then
			if failures == 0 then
				vim.notify("Upload complete. In remote Neovim run :TSInstall! " .. table.concat(languages, " "))
			else
				notify_error(failures .. " grammar source upload(s) failed")
			end
		end
	end
	for _, grammar in ipairs(sources) do
		local info = parsers[grammar].install_info
		local revision = info.revision or info.branch or "main"
		local url = info.url:gsub("%.git$", "") .. "/archive/" .. revision .. ".tar.gz"
		local key = grammar .. "-" .. source_key(revision)
		vim.notify("Downloading " .. grammar .. " " .. revision)
		run({ "curl", "-q", "-fsSL", "--retry", "2", "--connect-timeout", "10", "--max-time", "60", url }, {}, function(download)
			if download.code ~= 0 then
				finish(grammar, "download failed: " .. vim.trim(download.stderr or ""))
				return
			end
			local remote = table.concat({ "bash -c", shell_quote(remote_script), "nvim-ts-upload", shell_quote(cache_name), shell_quote(key) }, " ")
			local command = vim.list_extend(vim.deepcopy(ssh), { "-T", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", host, remote })
			run(command, { stdin = download.stdout, text = true }, function(result)
				if result.code == 0 then
					finish(grammar)
				else
					finish(grammar, "upload failed: " .. vim.trim(result.stderr or ""))
				end
			end)
		end)
	end
end

function M.setup()
	vim.api.nvim_create_autocmd("User", {
		group = vim.api.nvim_create_augroup("TreeSitterRemoteSources", { clear = true }),
		pattern = "TSUpdate",
		callback = install_remote_source_path,
	})

	vim.api.nvim_create_user_command("TSUploadRemote", function(args)
		local values = args.fargs
		if #values < 2 then
			notify_error("Usage: TSUploadRemote <user@host> <language> [language ...]")
			return
		end
		local host = table.remove(values, 1)
		upload(host, values)
	end, {
		nargs = "+",
		desc = "Upload Tree-sitter grammar sources to one remote host",
	})
end

return M
