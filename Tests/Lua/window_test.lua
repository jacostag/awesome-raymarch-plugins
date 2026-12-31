local mod = assert(dofile("plugins/window/init.lua"))
local d = mod._internal

local wm_win = d.parse_wmctrl_windows("0x03600003  0 kitty.kitty host Terminal\n0x04000001  1 firefox.Firefox host Docs\n")
assert(#wm_win == 2 and wm_win[1].id == "wmctrl:0x03600003" and wm_win[1].title == "Terminal")

local wm_ws = d.parse_wmctrl_workspaces("0  * DG: 1920x1080  VP: 0,0  WA: 0,0 1920x1080  Code\n1  - DG: 1920x1080  VP: 0,0  WA: 0,0 1920x1080  Web\n")
assert(#wm_ws == 2 and wm_ws[1].title:find("Code", 1, true) and wm_ws[2].id == "wmctrl:1")

local hypr = d.parse_hypr_clients('[{"address":"0xabc1","title":"Editor","class":"nvim"}]')
assert(#hypr == 1 and hypr[1].id == "hypr:0xabc1" and hypr[1].title == "Editor")

local last
local api = {
    os = "linux",
    has_exec = function(n) return n == "qdbus6" end,
    exec = function(argv)
        last = argv
        if argv[4] == "currentDesktop" then return "2\n" end
        return ""
    end,
}

local ws = mod.workspaces("", api)
assert(#ws == 8 and ws[2].title:find("●", 1, true))
mod.switch_workspace("kwin:3", api)
assert(last[1] == "qdbus6" and last[4] == "setCurrentDesktop" and last[5] == "3")
assert(not pcall(mod.switch_workspace, "kwin:-1", api))
assert(not pcall(mod.focus, "wmctrl:badid", api))

print("window_test passed")
