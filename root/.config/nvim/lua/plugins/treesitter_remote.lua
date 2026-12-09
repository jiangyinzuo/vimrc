return {
	{
		dir = vim.fn.stdpath("config") .. "/local_plugins/treesitter-remote.nvim",
		name = "treesitter-remote.nvim",
		dependencies = { "nvim-treesitter/nvim-treesitter" },
		lazy = false,
		config = function(plugin)
			local doc = plugin.dir .. "/doc"
			if vim.fn.getftime(doc .. "/tags") < vim.fn.getftime(doc .. "/treesitter-remote.txt") then
				vim.cmd.helptags(doc)
			end
			require("treesitter_remote").setup()
		end,
	},
}
