-- Run: nvim --headless -u NONE -i NONE -l scripts/tests/kotlin_mason_shadow.lua
-- A Mason kotlin-lsp package shadows the self-managed build: kotlin.nvim
-- launches $MASON/packages/kotlin-lsp whenever that directory exists and only
-- falls back to KOTLIN_LSP_DIR (`current`) without it. On 2026-11-17 an expired
-- Mason copy kept crashing while :KotlinLspUpdate reported `current` UP-TO-DATE
-- and changed nothing. These checks keep the shadow visible and removable.
vim.opt.rtp:prepend(vim.fn.getcwd())
local root = vim.fn.tempname()
local mason, home = root .. "/mason", root .. "/kotlin-lsp"
vim.fn.mkdir(mason, "p")
vim.fn.mkdir(home .. "/kotlin-server-271.2085.0/bin", "p")
vim.env.MASON, vim.env.KOTLIN_LSP_HOME, vim.env.KOTLIN_LSP_DIR = mason, home, nil
local package_dir = mason .. "/packages/kotlin-lsp"
local function add_mason_copy() vim.fn.mkdir(package_dir .. "/kotlin-server-263.4702.0/bin", "p") end

local notices, levels, prompts, scripts, uninstalls, restarts = {}, {}, {}, {}, {}, {}
vim.notify = function(message, level) notices[#notices + 1] = message; levels[#levels + 1] = level end
package.loaded["tajbanana.kotlin_update_prompt"] = {
    ask = function(title, lines, label, callback)
        prompts[#prompts + 1] = { title = title, lines = lines, label = label, callback = callback }
    end,
}
package.loaded["tajbanana.lsp_status"] = { _expired_kotlin = true }
local stops = 0
vim.lsp.get_clients = function() return { { stop = function() stops = stops + 1 end } } end
vim.defer_fn = function(callback) restarts[#restarts + 1] = callback end
vim.system = function(cmd, opts, callback)
    scripts[#scripts + 1] = { cmd = cmd, opts = opts, callback = callback }
    return { write = function() end }
end
local function drain() vim.wait(20, function() return false end) end
local update = require("tajbanana.kotlin_update")
update._uninstall_mason = function(callback) uninstalls[#uninstalls + 1] = callback end

-- Detection mirrors kotlin.nvim's `$MASON/packages/kotlin-lsp` probe.
assert(update.mason_shadow() == nil, "no Mason package: no shadow")
add_mason_copy()
local shadow = update.mason_shadow()
assert(shadow and shadow.version == "263.4702.0", "Mason copy and its build are reported")

-- Load-time warning: only when a self-managed `current` exists to be shadowed.
update.warn_if_shadowed()
assert(#notices == 0, "Mason-only machine (no `current`): no warning")
vim.uv.fs_symlink(home .. "/kotlin-server-271.2085.0", home .. "/current")
update.warn_if_shadowed()
assert(#notices == 1 and levels[1] == vim.log.levels.WARN, "shadowed `current` warns")
assert(notices[1]:find("263.4702.0", 1, true) and notices[1]:find(":KotlinLspUpdate", 1, true),
    "warning names the Mason build and the remedy")
update.warn_if_shadowed()
assert(#notices == 1, "warned once per session")

-- :KotlinLspUpdate asks about the shadow before running the updater.
update.start()
assert(#prompts == 1 and #scripts == 0 and update.is_running(), "shadow prompt comes first")
assert(table.concat(prompts[1].lines, "\n"):find("263.4702.0 (Mason)", 1, true), "prompt names the Mason build")
update.start()
assert(#prompts == 1, "guard covers the shadow prompt")
prompts[1].callback(false)
assert(#uninstalls == 0 and #scripts == 0 and not update.is_running(), "declined: nothing changes")
assert(levels[#levels] == vim.log.levels.WARN and notices[#notices]:find("Mason", 1, true),
    "declined: says why an update would not take effect")

-- Accepted, but the uninstall fails: ERROR, no update.
update.start()
prompts[2].callback(true)
assert(#uninstalls == 1 and update.is_running())
uninstalls[1](false, "permission denied")
drain()
assert(#scripts == 0 and not update.is_running(), "failed uninstall: no update")
assert(levels[#levels] == vim.log.levels.ERROR and notices[#notices]:find("permission denied", 1, true))

-- Accepted and uninstalled: the update runs, and even an UP-TO-DATE result
-- restarts the client -- the running one was the Mason build.
update.start()
prompts[3].callback(true)
uninstalls[2](true)
drain()
assert(#scripts == 1 and scripts[1].cmd[3] == "--interactive", "update runs after the uninstall")
scripts[1].opts.stdout(nil, "UP-TO-DATE kotlin-server-271.2085.0\n")
scripts[1].callback({ code = 0 })
drain()
assert(stops == 1, "client restarted onto `current` although it was already up to date")
restarts[1]()
assert(not update.is_running())

-- Without a shadow, :KotlinLspUpdate runs the updater straight away.
vim.fn.delete(package_dir, "rf")
update.start()
assert(#prompts == 3 and #scripts == 2, "no shadow: no prompt")
scripts[2].opts.stdout(nil, "UP-TO-DATE kotlin-server-271.2085.0\n")
scripts[2].callback({ code = 0 })
drain()
assert(stops == 1 and not update.is_running(), "no shadow, up to date, client attached: no restart")

-- Native Windows: the updater script supports macOS/Linux only, so Mason is
-- the only way to install kotlin-lsp there. Never offer to remove it (the
-- update would then fail with "unsupported platform", leaving no server), and
-- never warn about it.
add_mason_copy()
package.loaded["tajbanana.platform"] = { windows = true, mac = false, linux = false, wsl = false, name = "windows" }
package.loaded["tajbanana.kotlin_update"] = nil
update = require("tajbanana.kotlin_update")
update._uninstall_mason = function(callback) uninstalls[#uninstalls + 1] = callback end
local warned = #notices
update.warn_if_shadowed()
assert(#notices == warned, "Windows: no shadow warning")
update.start()
assert(#prompts == 3 and #uninstalls == 2 and #scripts == 3, "Windows: no uninstall offer, updater runs as before")
scripts[3].callback({ code = 1 })
drain()
prompts[#prompts].callback(false)
assert(not update.is_running())

vim.fn.delete(root, "rf")
vim.lsp.get_clients = function() return {} end -- vim.lsp's VimLeavePre walks real clients
print("Kotlin Mason-shadow detection, warning, prompt and restart checks passed")
