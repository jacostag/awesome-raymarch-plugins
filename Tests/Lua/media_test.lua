-- Lua 5.4 tests for plugins/media/init.lua.
local function same_argv(a, b)
    if type(a) ~= "table" or type(b) ~= "table" or #a ~= #b then return false end
    for i = 1, #a do if a[i] ~= b[i] then return false end end
    return true
end

local function make_api(os_name, avail, exec_fn)
    return {
        os = os_name,
        has_exec = function(name) return avail[name] == true end,
        exec = exec_fn or function() return "" end,
    }
end

local plugin = assert(dofile("plugins/media/init.lua"))
local internal = plugin._internal

-- MPRIS bus name parsing & sanitization.
local players = internal.parse_mpris_players(
    "org.freedesktop.DBus\norg.mpris.MediaPlayer2.spotify 123\norg.mpris.MediaPlayer2.vlc;id\norg.mpris.MediaPlayer2.spotify\n"
)
assert(#players == 2 and players[1] == "org.mpris.MediaPlayer2.spotify" and players[2] == "org.mpris.MediaPlayer2.vlc")

-- Linux: playerctl preferred.
local pc_api = make_api("linux", { playerctl = true, busctl = true })
assert(same_argv(internal.build_command("play_pause", pc_api), {"playerctl", "play-pause"}))
assert(same_argv(internal.build_command("play", pc_api), {"playerctl", "play"}))
assert(same_argv(internal.build_command("pause", pc_api), {"playerctl", "pause"}))
assert(same_argv(internal.build_command("stop", pc_api), {"playerctl", "stop"}))
assert(same_argv(internal.build_command("rewind", pc_api), {"playerctl", "position", "10-"}))
assert(same_argv(internal.build_command("forward", pc_api), {"playerctl", "position", "10+"}))
assert(same_argv(internal.build_command("next", pc_api), {"playerctl", "next"}))
assert(same_argv(internal.build_command("previous", pc_api), {"playerctl", "previous"}))

-- Linux: MPRIS D-Bus fallback via busctl, gdbus, qdbus6.
local bus_api = make_api("linux", { busctl = true }, function()
    return "org.mpris.MediaPlayer2.firefox.instance_1_2 42 firefox gosz :1.2\n"
end)
assert(same_argv(internal.build_command("pause", bus_api), {
    "busctl", "--user", "call", "--", "org.mpris.MediaPlayer2.firefox.instance_1_2",
    "/org/mpris/MediaPlayer2", "org.mpris.MediaPlayer2.Player", "Pause",
}))
assert(same_argv(internal.build_command("rewind", bus_api), {
    "busctl", "--user", "call", "--", "org.mpris.MediaPlayer2.firefox.instance_1_2",
    "/org/mpris/MediaPlayer2", "org.mpris.MediaPlayer2.Player", "Seek", "x", "-10000000",
}))
assert(same_argv(internal.build_command("forward", bus_api), {
    "busctl", "--user", "call", "--", "org.mpris.MediaPlayer2.firefox.instance_1_2",
    "/org/mpris/MediaPlayer2", "org.mpris.MediaPlayer2.Player", "Seek", "x", "10000000",
}))

local gdbus_api = make_api("linux", { gdbus = true }, function()
    return "(['org.mpris.MediaPlayer2.mpv'],)"
end)
assert(same_argv(internal.build_command("next", gdbus_api), {
    "gdbus", "call", "--session", "--dest", "org.mpris.MediaPlayer2.mpv",
    "--object-path", "/org/mpris/MediaPlayer2", "--method", "org.mpris.MediaPlayer2.Player.Next",
}))

local qdbus_api = make_api("linux", { qdbus6 = true }, function()
    return "org.mpris.MediaPlayer2.vlc\n"
end)
assert(same_argv(internal.build_command("stop", qdbus_api), {
    "qdbus6", "org.mpris.MediaPlayer2.vlc", "/org/mpris/MediaPlayer2", "org.mpris.MediaPlayer2.Player.Stop",
}))

-- No active player / unknown action.
local empty_api = make_api("linux", { busctl = true }, function() return "" end)
assert(not internal.build_command("play", empty_api))
assert(not internal.build_command("bogus", pc_api))

-- macOS: nowplaying-cli + osascript fallback (seek uses osascript).
local mac_api = make_api("macos", { ["nowplaying-cli"] = true, osascript = true })
assert(same_argv(internal.build_command("play_pause", mac_api), {"nowplaying-cli", "togglePlayPause"}))
assert(same_argv(internal.build_command("rewind", mac_api), {"osascript", "-e", internal.macos_script("rewind")}))
local mac_osa_only = make_api("macos", { osascript = true })
assert(same_argv(internal.build_command("forward", mac_osa_only), {"osascript", "-e", internal.macos_script("forward")}))
assert(not internal.build_command("play", make_api("macos", {})))

-- list filtering & now-playing detail.
local rows = plugin.list("", make_api("linux", { playerctl = true }, function()
    return "Playing\tDaft Punk\tInstant Crush\n"
end))
assert(#rows == 8)
assert(rows[1].detail:find("Daft Punk — Instant Crush", 1, true))
assert(#plugin.list("rewind", pc_api) == 1)

-- Runner syntax check + items output.
local cmd = "RAYMARCH_LUA_FILE='plugins/media/init.lua' RAYMARCH_COMMAND_ID='plugin:media:list' RAYMARCH_CHECK=1 lua5.4 lua/runner.lua < plugins/media/init.lua"
assert(os.execute(cmd))
local h = assert(io.popen("RAYMARCH_LUA_FILE='plugins/media/init.lua' RAYMARCH_COMMAND_ID='plugin:media:list' RAYMARCH_ITEMS=1 lua5.4 lua/runner.lua < plugins/media/init.lua", "r"))
local out = h:read("a")
assert(h:close())
assert(out:find('"command":"plugin:media:play_pause"', 1, true))
assert(out:find('"command":"plugin:media:rewind"', 1, true))
assert(out:find('"command":"plugin:media:forward"', 1, true))

print("media_test.lua: ok")
