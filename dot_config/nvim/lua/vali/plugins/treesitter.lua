--- @type LazyPluginSpec[] | LazyPluginSpec

-- nvim-treesitter's `master` branch explicitly does not support Neovim 0.12+
-- ("Neovim 0.12 is not supported" per upstream README), and `main` (the
-- rewrite) requires 0.12+. No single branch works on both, so the spec
-- picks a branch based on the running Neovim version. See MIGRATION.md for
-- what changes behaviorally between the two (esp. incremental_selection,
-- which has no equivalent on `main`). The matching setup/keymap code lives
-- in lua/vali/remap.lua, guarded the same way.
if vim.fn.has('nvim-0.12') == 1 then
    return {
        {
            "nvim-treesitter/nvim-treesitter",
            branch = 'main',
            lazy = false,
            build = ':TSUpdate',
            dependencies = {
                { 'nvim-treesitter/nvim-treesitter-textobjects', branch = 'main' },
            },
            config = function()
                -- `setup()` (with install_dir passed explicitly) is what
                -- actually prepends the parser/query install dir to
                -- 'runtimepath' -- without it, nvim-treesitter's own
                -- `runtime/queries/*` are never found, and Neovim silently
                -- falls back to whatever unrelated partial query files other
                -- plugins ship, which breaks highlighting with cryptic
                -- "Invalid field name" errors.
                --
                -- NOTE: no `force = true` here. install() is a no-op for
                -- parsers already present -- force would re-download and
                -- recompile all of them on *every* startup (which is what
                -- happened when this briefly had force=true baked in during
                -- the initial migration; that flag was only meant for a
                -- one-time repair of stale master-branch parser files, done
                -- once from the command line, not for the persisted config).
                local install_dir = vim.fs.joinpath(vim.fn.stdpath('data'), 'site')
                require('nvim-treesitter').setup { install_dir = install_dir }
                require('nvim-treesitter').install {
                    'c', 'cpp', 'go', 'lua', 'python', 'rust', 'tsx', 'typescript',
                    'vimdoc', 'vim', 'comment', 'jsdoc', 'c_sharp',
                }
            end,
        },
        {
            enabled = false,
            "nvim-treesitter/playground",
        },
    }
end

return {
    {
        "nvim-treesitter/nvim-treesitter",
        dependencies = {
            'nvim-treesitter/nvim-treesitter-textobjects',
        },
        branch = 'master',
        version = 'v0.10.*',
        build = ':TSUpdate',
        config = function()
            -- NOTE: this used to be under a `configs` key, which lazy.nvim
            -- doesn't recognize as a callback, so it never ran. Fixed here;
            -- `main` branch has no equivalent compiler override (it shells
            -- out to the `tree-sitter` CLI -- set $CC/$CXX instead if needed).
            require('nvim-treesitter.install').compilers = { 'clang++' }
        end,
    },
    {
        enabled = false,
        "nvim-treesitter/playground",
    },
}
