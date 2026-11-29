return {
	{
		"lambdalisue/vim-doctest",
		ft = "python",
	},
	{
		"linux-cultist/venv-selector.nvim",
		dependencies = {
			{ "nvim-telescope/telescope.nvim" }, -- optional: you can also use fzf-lua, snacks, mini-pick instead.
		},
		-- ft = "python", -- Load when opening Python files
		opts = {
			options = {}, -- plugin-wide options
			search = {}, -- custom search definitions
		},
	},
}
