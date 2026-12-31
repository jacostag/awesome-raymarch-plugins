local mod = assert(dofile("plugins/spotify/init.lua"))
local d = mod._internal

local linux_api = {
    os = "linux",
    has_exec = function(n) return n == "playerctl" end,
    exec = function(argv)
        if argv[3] == "status" then return "Playing\n" end
        if argv[3] == "metadata" then return "Artist - Track\n" end
        return ""
    end,
}
local argv = d.build_argv("play_pause", linux_api)
assert(argv[1] == "playerctl" and argv[2] == "--player=spotify" and argv[3] == "play-pause")
assert(d.build_argv("volume_up", linux_api)[4] == "0.1+")

local rows = mod.list("", linux_api)
assert(#rows == 9 and rows[1].detail:find("Artist - Track", 1, true))

local mac_api = {
    os = "macos",
    has_exec = function(n) return n == "osascript" end,
    exec = function() return "" end,
}
local m_argv = d.build_argv("next", mac_api)
assert(m_argv[1] == "osascript" and m_argv[3]:find("Spotify", 1, true))

print("spotify_test passed")
