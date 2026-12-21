return {
    -- BufNewFile as well as BufReadPre: `:e brand_new.kt` fires only BufNewFile,
    -- so a BufReadPre-only plugin never loaded in a new file (no ys/ds/cs). The
    -- lsp.lua warning against BufNewFile is specific to nvim-lspconfig, which
    -- must catch the buffer's own FileType; this only registers keymaps.
    {
        "kylechui/nvim-surround",
        version = "*",
        event = { "BufReadPre", "BufNewFile" },
        -- By default the OPENING bracket pads with spaces (ysiw( -> `( word )`)
        -- and only the closing one does not. Make both add a tight pair, so
        -- ysiw( / cs"( / S( give `(word)`. Only `add` is overridden: the
        -- defaults are deep-merged, so find/delete keep working (and ds( still
        -- trims padding that is already there).
        opts = {
            surrounds = {
                ["("] = { add = { "(", ")" } },
                ["["] = { add = { "[", "]" } },
                ["{"] = { add = { "{", "}" } },
                ["<"] = { add = { "<", ">" } },
            },
        },
    },
    -- Commenting uses Neovim's built-in gc/gcc/gc{motion} (0.10+), which is
    -- treesitter-aware for embedded languages. Comment.nvim was dropped: its only
    -- extras were block comments (gb/gbc) and gco/gcO/gcA, which weren't used.
    {
        "m4xshen/autoclose.nvim",
        event = "InsertEnter",
        -- Plugin defaults only: (), [], {}, quotes and backticks.
        --
        -- `<` is deliberately NOT paired. autoclose.nvim ships no `<` entry, and
        -- adding one pairs it by *filetype*, never by context — so it cannot tell
        -- an HTML tag from `a <= b` or `List<String>` and inserts a stray `>` in
        -- every comparison and generic. Angle brackets are closed by hand. Do not
        -- re-add a `keys = { ["<"] = ... }` block here.
        --
        -- The default `[">"]` entry stays: it only escapes over an existing `>`,
        -- it never opens a pair.
        opts = {},
    },
    {
        -- Diagnostics are shown via Telescope (<leader>xx / <leader>xb); Trouble
        -- stays available as the :Trouble command (and as a kotlin.nvim dep).
        "folke/trouble.nvim",
        dependencies = { "nvim-tree/nvim-web-devicons" },
        cmd = "Trouble",
        opts = {},
    },
    {
        "vim-test/vim-test",
        -- vim-test's Gradle runners find a module from the nearest build.gradle.
        -- Builds that configure every module from ONE root build.gradle (Apache
        -- Kafka) got a bare `./gradlew test --tests X`: it ran in every
        -- subproject, and each one without the test failed with "No tests found
        -- for given includes" before the real module ran (2026-12-01). Scope
        -- single-test / single-file runs to the file's module instead:
        -- <module>/src/... -> `:<module>:test`. Builds with per-module build
        -- files already get vim-test's own `-p <module>`, single-project builds
        -- have no module, and TestSuite stays whole: all pass through unchanged.
        -- Set in init, so it exists before the first key press loads vim-test.
        -- Regression checks: scripts/tests/vim_test_gradle_module.lua.
        init = function()
            vim.g["test#custom_transformations"] = {
                gradle_module = function(cmd)
                    if not cmd:match("^%S*gradlew? test ") or not cmd:find(" %-%-tests ") or cmd:find(" %-p ") then
                        return cmd
                    end
                    -- The file vim-test built the command for: TestLast, or a
                    -- run from a non-test buffer, reuses the last position
                    -- (cwd-relative), not the current buffer.
                    local pos = vim.g["test#last_position"]
                    local file = type(pos) == "table" and pos.file or vim.fn.expand("%")
                    file = vim.fn.fnamemodify(file, ":p")
                    -- Symlinks resolved on both sides: getcwd() returns the real
                    -- path, a buffer name keeps the link (/var vs /private/var).
                    file = vim.fs.normalize(vim.uv.fs_realpath(file) or file)
                    local cwd = vim.fn.getcwd()
                    cwd = vim.fs.normalize(vim.uv.fs_realpath(cwd) or cwd)
                    local markers = { "settings.gradle", "settings.gradle.kts" }
                    local root = vim.fs.root(file, markers)
                    -- ./gradlew runs the build enclosing the cwd; a nested or
                    -- included build is a different one.
                    if not root or vim.fs.root(cwd, markers) ~= root then
                        return cmd
                    end
                    -- The FIRST src/ below the root: a package directory named
                    -- `src` must not win. No match = a root-project test.
                    local module = file:sub(#root + 2):match("^(.-)/src/")
                    if not module then
                        return cmd
                    end
                    -- Project paths mirror directories only while settings
                    -- never relocates a project.
                    for _, name in ipairs(markers) do
                        local f = io.open(root .. "/" .. name)
                        if f then
                            local text = f:read("*a")
                            f:close()
                            if text:find("projectDir") then
                                return cmd
                            end
                        end
                    end
                    local path = ":" .. module:gsub("/", ":")
                    return (cmd:gsub("^(%S*gradlew?) test ", function(exe)
                        return exe .. " " .. path .. ":test "
                    end, 1))
                end,
            }
            vim.g["test#transformation"] = "gradle_module"
        end,
        keys = {
            { "<leader>tt", "<cmd>TestNearest -strategy=neovim<cr>", silent = true, desc = "Test nearest" },
            { "<leader>tf", "<cmd>TestFile -strategy=neovim<cr>", silent = true, desc = "Test file" },
            { "<leader>ta", "<cmd>TestSuite -strategy=neovim<cr>", silent = true, desc = "Test suite" },
        },
    },
}
