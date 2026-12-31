local mod = assert(dofile("plugins/window/init.lua"))
local d = mod._internal

-- Fuzzy scorer
assert(d.fuzzy_score("kc", "KDE Connect") ~= nil)
assert(d.fuzzy_score("kde", "KDE Connect") > d.fuzzy_score("kc", "KDE Connect"))
assert(d.fuzzy_score("zzz", "KDE Connect") == nil)

-- KWin /WindowsRunner parser (with huge icon-data stripped + \u200b cleanup + 8_ desktop rows skipped)
local runner_raw = [[([('0_{6c4d6f5a-87cc-40de-a979-c94b30a69f18}', 'KDE Connect', 'kdeconnect', 100, 0.8, {'subtext': <'Activate running window on Desktop 1'>}), ('8_c7685390-3818-47bd-8737-c54e47a5d361', 'Desktop 2', 'user-desktop', 100, 0.8, {'subtext': <'Switch to desktop Desktop 2'>}), ('0_{a2f5aac4-add1-48a1-8b10-e98570b08a1c}', 'Microsoft\u200b Edge', '', 100, 0.8, {'icon-data': <(93, 93, 372, true, 8, 4, [byte 0x00, 0x01])>, 'subtext': <'Activate running window on Desktop 2'>})])]]
local kwin_wins = d.parse_kwin_runner(runner_raw)
assert(#kwin_wins == 2)
assert(kwin_wins[1].id == "kwin-run:0_{6c4d6f5a-87cc-40de-a979-c94b30a69f18}" and kwin_wins[1].title == "KDE Connect")
assert(kwin_wins[2].title == "Microsoft Edge" and kwin_wins[2].detail:find("Desktop 2", 1, true))

-- KWin /VirtualDesktopManager GetAll parser
local vd_raw = [[({'count': <uint32 4>, 'current': <'e63b0f6a-34b5-4f92-b95e-be46531f231f'>, 'desktops': <[(uint32 0, 'e63b0f6a-34b5-4f92-b95e-be46531f231f', 'Desktop 1'), (1, 'c7685390-3818-47bd-8737-c54e47a5d361', 'Desktop 2')]>},)]]
local vds = d.parse_kwin_desktops(vd_raw)
assert(#vds == 2 and vds[1].active and vds[1].pos == 1 and not vds[2].active and vds[2].pos == 2)

-- Hyprland, Niri, wmctrl, macOS parsers
local hypr = d.parse_hypr_clients('[{"address":"0xabc1","title":"Editor","class":"nvim","workspace":{"id":2}}]')
assert(#hypr == 1 and hypr[1].id == "hypr:0xabc1" and hypr[1].detail:find("WS 2", 1, true))

local niri_w = d.parse_niri_windows('[{"id":42,"title":"Term","app_id":"kitty","workspace_id":1}]')
assert(#niri_w == 1 and niri_w[1].id == "niri:42" and niri_w[1].title == "Term")

local niri_ws = d.parse_niri_workspaces('[{"idx":1,"name":"Code","is_focused":true}]')
assert(#niri_ws == 1 and niri_ws[1].title:find("Code", 1, true) and niri_ws[1].id == "niri-ws:1")

local wm_win = d.parse_wmctrl_windows("0x03600003  0 kitty.kitty host Terminal\n")
assert(#wm_win == 1 and wm_win[1].id == "wmctrl:0x03600003")

local mac = d.parse_macos_tsv("1234\tTerminal\tbash — 80x24\n")
assert(#mac == 1 and mac[1].id:find("^ax:1234:", 1) ~= nil)

-- Sessions parser + unified fuzzy search
local sess = d.parse_sessions("# comment\nCoding | desk:2 | kitty\n")
assert(#sess == 1 and sess[1].title == "Coding" and sess[1].detail:find("Desktop 2", 1, true))

local tmp = os.tmpname()
os.remove(tmp)
assert(os.execute("mkdir -p " .. tmp .. "/raymarch"))
local env = { HOME = tmp, XDG_CONFIG_HOME = tmp }
local last
local api = {
    os = "linux",
    has_exec = function(n) return n == "gdbus" or n == "qdbus6" end,
    exec = function(argv)
        last = argv
        if argv[7] == "/WindowsRunner" and argv[9] == "org.kde.krunner1.Match" then return runner_raw end
        if argv[7] == "/VirtualDesktopManager" and argv[9] == "org.freedesktop.DBus.Properties.GetAll" then return vd_raw end
        return ""
    end,
}

mod.save_session("Work", api, env)
local all_rows = mod.list("kdec", api, env)
assert(#all_rows >= 1 and all_rows[1].title == "KDE Connect")
local sess_rows = mod.list("Work", api, env)
assert(#sess_rows >= 1 and sess_rows[1].title == "Work")

mod.focus("kwin-run:0_{6c4d6f5a-87cc-40de-a979-c94b30a69f18}", api, env)
assert(last[1] == "gdbus" and last[7] == "/WindowsRunner" and last[9] == "org.kde.krunner1.Run")

mod.switch_workspace("kwin-vd:c7685390-3818-47bd-8737-c54e47a5d361:2", api, env)
assert(last[1] == "gdbus" and last[7] == "/VirtualDesktopManager" and last[9] == "org.freedesktop.DBus.Properties.Set")

assert(not pcall(mod.focus, "kwin-run:-bad", api, env))
assert(not pcall(mod.switch_workspace, "kwin-vd:not-a-uuid:2", api, env))
assert(not pcall(mod.run_session, "session:evil\t1\tid", api, env))
assert(not pcall(mod.run_session, "session:nonexistent", api, env))

-- macOS AX focus passes pid and title via osascript argv instead of interpolating into JXA.
local mac_argv
local mac_api = {
    os = "macos",
    has_exec = function(n) return n == "osascript" end,
    exec = function(argv) mac_argv = argv; return "" end,
}
mod.focus('ax:1234:Tab "quote" \\n', mac_api, env)
assert(mac_argv[1] == "osascript" and mac_argv[2] == "-l" and mac_argv[3] == "JavaScript")
assert(mac_argv[5]:find("function run(argv)", 1, true))
assert(not mac_argv[5]:find("quote", 1, true))
assert(mac_argv[6] == "--" and mac_argv[7] == "1234" and mac_argv[8] == 'Tab "quote" \\n')
os.execute("rm -rf " .. tmp)

print("window_test passed")
