-- Former telescope keys, now served by snacks.picker. telescope.nvim itself is
-- only installed as a dependency of yaml-companion (see lsp.lua).
-- <leader>fg is mapped in snacks.lua.
--- @type LazyPluginSpec[] | LazyPluginSpec
return {
    {
        -- pinned to 0.1.x for yaml-companion; fzf-native sorter comes from the dropbar dependency
        "nvim-telescope/telescope.nvim",
        tag = "0.1.8",
        config = function() pcall(require("telescope").load_extension, "fzf") end,
    },
    {
        "folke/snacks.nvim",
        keys = {
            { "<leader>f<tab>", function() Snacks.picker.pickers() end,      desc = "Pickers" },
            { "<leader>gcb",    function() Snacks.picker.git_branches() end, desc = "Search Branches" },
            { "<leader>gcc",    function() Snacks.picker.git_log() end,      desc = "Search Commits" },
            { "<leader>fq",     function() Snacks.picker.resume() end,       desc = "Resume" },
            { "<C-w>V",         function() vim.cmd.vsplit(); Snacks.picker.git_files() end, desc = "Split Vertical and Search" },
            { "<C-w>S",         function() vim.cmd.split(); Snacks.picker.git_files() end,  desc = "Split Horizontal and Search" },
            { "<leader>u",      function() Snacks.picker.undo() end,         desc = "Undo Tree" },
        },
    },
    {
        "folke/which-key.nvim",
        opts = { spec = { { "<leader>gc", group = "Search" } } },
    },
}
