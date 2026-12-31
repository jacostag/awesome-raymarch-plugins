-- Lua 5.4 tests for plugins/zoxide/init.lua.
local function same_argv(a, b)
    if type(a) ~= "table" or type(b) ~= "table" or #a ~= #b then return false end
    for i = 1, #a do if a[i] ~= b[i] then return false end end
    return true
end

local plugin = assert(dofile("plugins/zoxide/init.lua"))
local internal = plugin._internal

-- Path & query argv validation.
assert(internal.valid_dir_path("/home/u/projects/app"))
assert(not internal.valid_dir_path("relative/path"))
assert(not internal.valid_dir_path("/bad\npath"))
assert(same_argv(internal.query_argv(""), {"zoxide", "query", "-l"}))
assert(same_argv(internal.query_argv("ray proj"), {"zoxide", "query", "-l", "--", "ray", "proj"}))

-- Missing zoxide.
local missing = plugin.list("", { has_exec = function() return false end, exec = function() error("nope") end })
assert(#missing == 1 and missing[1].title:find("not found", 1, true))

-- List rows & action order.
local rows = plugin.list("proj", {
    has_exec = function(n) return n == "zoxide" end,
    exec = function(argv)
        assert(same_argv(argv, {"zoxide", "query", "-l", "--", "proj"}))
        return "/home/u/code/raymarch\nrelative/skip\n/home/u/docs\n"
    end,
})
assert(#rows == 2 and rows[1].title == "raymarch" and rows[1].detail == "/home/u/code/raymarch")
assert(rows[1].actions[1].command == "plugin:zoxide:open_dir")
assert(rows[1].actions[2].command == "plugin:zoxide:open_terminal")
assert(rows[1].actions[3].copy == "/home/u/code/raymarch")
assert(rows[1].actions[4].command == "plugin:zoxide:open_editor")

-- Terminal & editor selection.
local function make_api(os_name, avail)
    return { os = os_name, has_exec = function(n) return avail[n] == true end, exec = function() return "" end }
end
assert(same_argv(internal.terminal_argv("/tmp", make_api("macos", {})), {"open", "-a", "Terminal", "--", "/tmp"}))
assert(same_argv(internal.terminal_argv("/tmp", make_api("linux", { konsole = true })), {"konsole", "--workdir", "/tmp"}))
assert(same_argv(internal.terminal_argv("/tmp", make_api("linux", { alacritty = true })), {"alacritty", "--working-directory", "/tmp"}))
assert(same_argv(internal.editor_argv("/tmp", make_api("linux", { code = true }), {}), {"code", "--", "/tmp"}))
assert(same_argv(internal.editor_argv("/tmp", make_api("linux", { nvim = true, konsole = true }), { EDITOR = "nvim" }),
    {"konsole", "--workdir", "/tmp", "-e", "nvim", "--", "/tmp"}))
assert(not internal.editor_argv("/tmp", make_api("linux", {}), {}))

-- Rejects invalid or missing dir on open.
assert(not pcall(plugin.open_dir, "relative", { exec = function() return "" end }))
assert(not pcall(plugin.open_dir, "/does/not/exist", { exec = function() return nil end }))

-- Runner syntax check.
assert(os.execute("RAYMARCH_LUA_FILE='plugins/zoxide/init.lua' RAYMARCH_COMMAND_ID='plugin:zoxide:list' RAYMARCH_CHECK=1 lua5.4 lua/runner.lua < plugins/zoxide/init.lua"))

print("zoxide_test.lua: ok")
