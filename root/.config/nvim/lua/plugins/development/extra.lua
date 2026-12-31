if require("config").load_plugin.development.extra then
	return {
		{
			"folke/lazydev.nvim",
			ft = "lua", -- only load on lua files
			priority = 501,
			opts = {},
		},
	}
else
	return {}
end
