local buf = vim.api.nvim_get_current_buf()
local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
local target, parent, leaf, multiline
for row, line in ipairs(lines) do
	if line:find("BaseModelLoader.load_model", 1, true) then
		target = row
	elseif line:find("FlashInferMLASparseSM120Impl.__init__", 1, true) then
		leaf = row
	elseif line:find("self.host_manager.publish_blocks(", 1, true) then
		multiline = row
	elseif line:find("MLAAttention.__init__", 1, true) then
		parent = row
	end
end
assert(
	target and parent and leaf and multiline,
	"open the real vLLM request-flow Markdown file before running this test"
)

vim.wo.foldlevel = 99
vim.cmd("normal! zX")
vim.api.nvim_win_set_cursor(0, { target, 0 })
vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("za", true, false, true), "mx", false)
assert(vim.fn.foldclosed(target) == target, "za did not close the selected deep node")
assert(vim.fn.foldclosedend(target) > target, "selected deep node did not fold its descendants")
vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("za", true, false, true), "mx", false)
assert(vim.fn.foldclosed(target) == -1, "second za did not reopen the selected node")

vim.api.nvim_win_set_cursor(0, { parent, 0 })
vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("za", true, false, true), "mx", false)
assert(vim.fn.foldclosed(parent) == parent, "za did not fold the shallower parent node")
assert(vim.fn.foldclosedend(parent) > parent, "parent fold did not include its child")
print("PASS: za folds and reopens deep nodes and folds their descendants")
vim.api.nvim_win_set_cursor(0, { multiline, 0 })
vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("za", true, false, true), "mx", false)
assert(vim.fn.foldclosed(multiline) == multiline, "multiline tree node did not fold")
assert(
	vim.fn.foldclosedend(multiline) == multiline + 5,
	"multiline fold ended at " .. vim.fn.foldclosedend(multiline) .. " instead of " .. (multiline + 5)
)
vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("za", true, false, true), "mx", false)
assert(vim.fn.foldclosed(multiline) == -1, "second za did not reopen the multiline node")

local tree_buf = vim.api.nvim_create_buf(true, false)
vim.api.nvim_set_current_buf(tree_buf)
local deep = string.rep("│ ", 30)
vim.api.nvim_buf_set_lines(tree_buf, 0, -1, false, {
	"# Trace",
	"",
	"```vllmclass",
	deep .. "├─start_step",
	deep .. "│ ├─[65]",
	deep .. "│ │ ├─request_ids = None",
	deep .. "│ │ └─num_tokens = 0",
	deep .. "│ ├─[99]",
	deep .. "│ │ ├─request_ids = None",
	deep .. "│ │ └─num_tokens = 0",
	deep .. "│ └─other snapshots",
	deep .. "└─unrelated call",
	deep .. "  └─unrelated child",
	"```",
})
vim.bo[tree_buf].filetype = "markdown"
assert(
	vim.wait(1000, function()
		return vim.wo.foldexpr == "v:lua.require'vllmclass.fold'.expr()"
	end),
	"the Markdown fold expression did not attach"
)
vim.wo.foldlevel = 99

local function toggle(row)
	vim.api.nvim_win_set_cursor(0, { row, 0 })
	vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("za", true, false, true), "mx", false)
end

toggle(5)
assert(vim.fn.foldclosedend(5) == 7, "first deep sibling did not close at its last child")
toggle(8)
assert(vim.fn.foldclosedend(5) == 7 and vim.fn.foldclosedend(8) == 10, "closing a sibling reopened the first")
toggle(4)
assert(vim.fn.foldclosedend(4) == 11, "deep parent did not close over all children and stop at its sibling")
assert(vim.fn.foldclosed(12) == -1, "closing a deep parent hid an unrelated sibling")
toggle(4)
assert(
	vim.fn.foldclosed(4) == -1 and vim.fn.foldclosedend(5) == 7 and vim.fn.foldclosedend(8) == 10,
	"reopening the parent lost the closed siblings"
)
toggle(8)
assert(vim.fn.foldclosed(8) == -1 and vim.fn.foldclosedend(5) == 7, "opening a sibling changed the first")
print("PASS: deep siblings stay closed independently and their parent folds the exact subtree")

require("vllmclass.highlight").setup()
local highlight_buf = vim.api.nvim_create_buf(true, false)
vim.api.nvim_set_current_buf(highlight_buf)
vim.api.nvim_buf_set_lines(highlight_buf, 0, -1, false, {
	"<!-- vllmclass -->",
	"Request outside",
	"```python",
	"Request inside",
	"```",
	"Request after",
	"~~~py",
	"Request alias",
	"~~~",
	"Request final",
})
vim.api.nvim_exec_autocmds("BufEnter", { buffer = highlight_buf })
local namespace = vim.api.nvim_get_namespaces().vllmclass
local rows = {}
for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(highlight_buf, namespace, 0, -1, {})) do
	rows[mark[2] + 1] = true
end
assert(not rows[4] and not rows[8], "Python code block received a vllmclass extmark")
assert(rows[2] and rows[6] and rows[10], "vllmclass extmarks were not restored outside Python code blocks")
print("PASS: Python code blocks suppress vllmclass extmarks")
