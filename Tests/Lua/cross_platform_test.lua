-- Verify all 9 cross-platform plugins work in both:
-- 1) macOS Swift LuaPlugin.swift sandbox (no io/os/raymarch globals)
-- 2) Linux Blood lua/runner.lua multi-command mode
local files = {
    { path = "plugins/macos/ports.lua", id = "plugin:macos-ports:list" },
    { path = "plugins/macos/procs.lua", id = "plugin:macos-procs:list" },
    { path = "plugins/taildrop/send.lua", id = "plugin:taildrop-send:list" },
    { path = "plugins/downloads/show_last.lua", id = "plugin:downloads-show_last:list" },
    { path = "plugins/downloads/show_last_media.lua", id = "plugin:downloads-show_last_media:list" },
    { path = "plugins/pdf/open.lua", id = "plugin:pdf-open:browse" },
    { path = "plugins/wifi/join.lua", id = "plugin:wifi-join:networks" },
    { path = "plugins/words/synonym_search.lua", id = "plugin:words-synonym_search:search" },
    { path = "plugins/herdr/agents.lua", id = "plugin:herdr-agents:browse" },
}

local function load_sandboxed(path)
    local env = {
        assert = assert, error = error, ipairs = ipairs, pairs = pairs,
        next = next, pcall = pcall, select = select, tonumber = tonumber,
        tostring = tostring, type = type,
        math = math, string = string, table = table, utf8 = utf8,
    }
    local chunk = assert(loadfile(path, "t", env))
    local mod = assert(chunk())
    assert(type(mod) == "table", path .. " must return a table")
    return mod
end

local function check_runner(path, id)
    local cmd = "RAYMARCH_LUA_FILE='" .. path .. "' RAYMARCH_COMMAND_ID='" .. id
        .. "' RAYMARCH_CHECK=1 lua5.4 lua/runner.lua < '" .. path .. "'"
    local h = assert(io.popen(cmd, "r"))
    local out = h:read("a")
    local ok, reason, code = h:close()
    assert(ok and out == "", "RAYMARCH_CHECK failed for " .. path .. ": " .. tostring(reason) .. " " .. tostring(code))
end

-- 1. Load & call Swift-facing API in minimal sandbox, plus runner syntax check.
local mods = {}
for _, f in ipairs(files) do
    mods[f.path] = load_sandboxed(f.path)
    check_runner(f.path, f.id)
end

-- 2. Test Swift-side pure functions in sandboxed VM.
assert(#mods["plugins/macos/ports.lua"].parse({raw = "p1\0cssh\0\nf3\0PTCP\0n*:22\0\n"}) == 1)
assert(#mods["plugins/macos/procs.lua"].parse({raw = " 1 2.0 512 Tue Dec 30 16:00:00 2026 /usr/bin/foo\n"}) == 1)
assert(#mods["plugins/taildrop/send.lua"].targets("100.64.0.1\tbox\t\n") == 1)
assert(mods["plugins/downloads/show_last.lua"].isPartial("part"))
assert(mods["plugins/downloads/show_last_media.lua"].isMedia({image = true}))
assert(mods["plugins/pdf/open.lua"].list({paths = {"/a.pdf"}, modified = {1}})[1] == 1)
assert(mods["plugins/wifi/join.lua"].list({{ssid = "A", rssi = -50, current = false, known = false, nameOrder = 1}})[1] == 1)
assert(#mods["plugins/words/synonym_search.lua"].choices({"fast, quick"}) == 2)
assert(#mods["plugins/herdr/agents.lua"].agents({terminals = {{address = "t1", state = "live", status = "blocked"}}}) == 1)

-- 3. Test Linux-side command handlers with full Lua env and stubbed api.exec.
local p_ports = assert(dofile("plugins/macos/ports.lua"))
local port_rows = p_ports.list("", {exec = function(argv)
    assert(argv[#argv] == "-F0fpcPn")
    return "p99\0csshd\0\nf4\0PTCP\0n*:22\0\n"
end})
assert(#port_rows == 1 and port_rows[1].title == "sshd:22")
assert(port_rows[1].actions[1].copy == "22")

local p_procs = assert(dofile("plugins/macos/procs.lua"))
local proc_rows = p_procs.list("foo", {exec = function()
    return " 10 3.5 2048 Tue Dec 30 16:00:00 2026 /usr/bin/foo\n 20 9.0 1024 Tue Dec 30 16:00:00 2026 /usr/bin/bar\n"
end})
assert(#proc_rows == 1 and proc_rows[1].title == "foo")
assert(proc_rows[1].actions[2].command == "plugin:macos-procs:kill")
assert(proc_rows[1].actions[3].command == "plugin:macos-procs:kill_force")
assert(not pcall(p_procs.kill, "-1", {exec = function() return "" end}))
local kill_argv
p_procs.kill_force("10", {exec = function(argv) kill_argv = argv; return "" end})
assert(kill_argv[1] == "kill" and kill_argv[2] == "-KILL" and kill_argv[4] == "10")

local p_td = assert(dofile("plugins/taildrop/send.lua"))
local td_rows = p_td.list("", {exec = function()
    return "100.64.0.1\toffline-box\toffline\n100.64.0.2\tlive-box\t\n"
end})
assert(#td_rows == 2 and td_rows[1].title == "live-box" and td_rows[2].title == "offline-box")

local p_dl = assert(dofile("plugins/downloads/show_last.lua"))
local dl_rows = p_dl.list("", {exec = function(argv)
    if argv[1] == "sh" then return "/tmp/dl" end
    return "100.0\t/tmp/dl/old.txt\n200.0\t/tmp/dl/new.txt\n300.0\t/tmp/dl/wip.crdownload\n"
end})
assert(#dl_rows == 2 and dl_rows[1].title == "new.txt" and dl_rows[2].title == "old.txt")

local p_dlm = assert(dofile("plugins/downloads/show_last_media.lua"))
local dlm_rows = p_dlm.list("", {exec = function(argv)
    if argv[1] == "sh" then return "/tmp/dl" end
    return "100.0\t/tmp/dl/doc.pdf\n200.0\t/tmp/dl/pic.png\n300.0\t/tmp/dl/vid.mp4\n"
end})
assert(#dlm_rows == 2 and dlm_rows[1].title == "vid.mp4" and dlm_rows[2].title == "pic.png")

local p_pdf = assert(dofile("plugins/pdf/open.lua"))
local pdf_rows = p_pdf.browse("", {exec = function()
    return "10.0\t/tmp/a.pdf\n20.0\t/tmp/b.pdf\n20.0\t/tmp/b.pdf\n"
end})
assert(#pdf_rows == 2 and pdf_rows[1].title == "b.pdf" and pdf_rows[2].title == "a.pdf")

local p_wifi = assert(dofile("plugins/wifi/join.lua"))
local wifi_rows = p_wifi.networks("", {exec = function(argv)
    if argv[4] == "NAME,TYPE" then return "Home\\:5G:802-11-wireless\n" end
    return " :Guest:90:WPA2\n*:Curr:60:WPA2\n :Home\\:5G:50:WPA2\n"
end})
assert(#wifi_rows == 3 and wifi_rows[1].title == "Curr" and wifi_rows[2].title == "Home:5G" and wifi_rows[3].title == "Guest")

local p_words = assert(dofile("plugins/words/synonym_search.lua"))
local w_rows = p_words.search("fast", {exec = function(argv)
    if argv[1] == "sh" then return argv[3]:find("wn", 1, true) and "" or nil end
    return "Sense 1\n       => swift, quick\n"
end})
assert(#w_rows == 2 and w_rows[1].title == "swift" and w_rows[2].title == "quick")
local dm_rows = p_words.search("fast", {exec = function(argv)
    if argv[1] == "sh" then return argv[3]:find("curl", 1, true) and "" or nil end
    return '[{"word":"rapid","score":100},{"word":"brisk","score":90}]'
end})
assert(#dm_rows == 2 and dm_rows[1].title == "rapid" and dm_rows[2].title == "brisk")

local p_herdr = assert(dofile("plugins/herdr/agents.lua"))
local h_rows = p_herdr.browse("", {exec = function(argv)
    if argv[1] == "sh" then return "" end
    return '{"terminals":[{"address":"t1","state":"live","status":"working","agent":"claude","where":"tab1"}]}'
end})
assert(#h_rows == 1 and h_rows[1].title == "claude · tab1" and h_rows[1].actions[1].query == "t1")
local focus_argv
assert(p_herdr.focus_agent("t1", {exec = function(argv)
    if argv[1] == "sh" then return "" end
    focus_argv = argv
    return ""
end}) == "")
assert(focus_argv[1] == "herdr-app" and focus_argv[2] == "do" and focus_argv[3] == "agent.focus" and focus_argv[5] == "t1")

print("cross-platform Lua tests passed (9 plugins, sandbox + runner)")
