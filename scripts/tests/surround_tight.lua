-- Run: nvim --headless -u NONE -i NONE -n -l scripts/tests/surround_tight.lua
-- nvim-surround with the opts from lua/plugins/editor.lua: an OPENING bracket
-- must add a tight pair like the closing one (ysiw( -> `(word)`, not the
-- plugin default `( word )`), while ds( still trims padding already there.
vim.opt.rtp:prepend(vim.fn.getcwd())
vim.opt.rtp:append(vim.fn.stdpath("data") .. "/lazy/nvim-surround")
vim.cmd.runtime("plugin/nvim-surround.lua") -- defines ys/cs/ds/S; -u NONE never sources plugin/
local spec
for _, s in ipairs(dofile("lua/plugins/editor.lua")) do
    if s[1] == "kylechui/nvim-surround" then
        spec = s
    end
end
assert(spec, "nvim-surround spec not found in lua/plugins/editor.lua")
require("nvim-surround").setup(spec.opts)

local checks = 0
local function expect(text, col, keys, want)
    vim.cmd("enew!")
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { text })
    vim.api.nvim_win_set_cursor(0, { 1, col })
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), "mx", false)
    local got = vim.api.nvim_get_current_line()
    checks = checks + 1
    assert(got == want, ("%s on %q: got %q, want %q"):format(keys, text, got, want))
end

for _, pair in ipairs({ { "(", ")" }, { "[", "]" }, { "{", "}" }, { "<", ">" } }) do
    local open, close = pair[1], pair[2]
    expect("example", 0, "ysiw" .. open, open .. "example" .. close)
    expect("example", 0, "ysiw" .. close, open .. "example" .. close)
end
expect('"example"', 1, 'cs"(', "(example)")
expect("example", 0, "viwS(", "(example)")
expect("( example )", 3, "ds(", "example")
expect("(example)", 2, "ds(", "example")
print(("nvim-surround tight-pair checks passed (%d)"):format(checks))
