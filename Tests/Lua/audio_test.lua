-- Lua 5.4 tests for plugins/audio/init.lua.
local function same_argv(a, b)
    if type(a) ~= "table" or type(b) ~= "table" or #a ~= #b then return false end
    for i = 1, #a do if a[i] ~= b[i] then return false end end
    return true
end

local plugin = assert(dofile("plugins/audio/init.lua"))
local internal = plugin._internal

local wp_sample = [[
Audio
 ├─ Devices:
 │      42. Built-in Audio
 ├─ Sinks:
 │  *   52. Built-in Audio Analog Stereo         [vol: 0.65]
 │      58. HDMI / DisplayPort Output            [vol: 1.00 MUTED]
 ├─ Sources:
 │  *   53. Built-in Mic                         [vol: 0.90]
Video
 ├─ Sinks:
 │      99. Should Not Appear
]]
local sinks = internal.parse_wpctl_sinks(wp_sample)
assert(#sinks == 2)
assert(sinks[1].id == "52" and sinks[1].active == true and sinks[1].vol == "65%")
assert(sinks[2].id == "58" and sinks[2].active == false and sinks[2].name == "HDMI / DisplayPort Output")

local pa_sinks = internal.parse_pactl_sinks("52\talsa_output.pci\tPipeWire\tRUNNING\n53\tbluez_output.1\tPipeWire\tIDLE\n", "bluez_output.1")
assert(#pa_sinks == 2 and not pa_sinks[1].active and pa_sinks[2].active)

local wp_api = { os = "linux", has_exec = function(n) return n == "wpctl" end, exec = function() return wp_sample end }
assert(same_argv(internal.build_action_argv("set_sink", wp_api, "58"), {"wpctl", "set-default", "58"}))
assert(not internal.build_action_argv("set_sink", wp_api, "bad;id"))
assert(same_argv(internal.build_action_argv("mute_toggle", wp_api), {"wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"}))
assert(same_argv(internal.build_action_argv("volume_up", wp_api), {"wpctl", "set-volume", "-l", "1.0", "@DEFAULT_AUDIO_SINK@", "5%+"}))

local pa_api = { os = "linux", has_exec = function(n) return n == "pactl" end, exec = function() return "" end }
assert(same_argv(internal.build_action_argv("mic_mute_toggle", pa_api), {"pactl", "set-source-mute", "@DEFAULT_SOURCE@", "toggle"}))

local sources = internal.parse_wpctl_sources(wp_sample)
assert(#sources == 1 and sources[1].id == "53" and sources[1].active == true)

local mac_api = { os = "macos", has_exec = function(n) return n == "osascript" or n == "SwitchAudioSource" end, exec = function() return "" end }
assert(same_argv(internal.build_action_argv("set_sink", mac_api, "Headphones"), {"SwitchAudioSource", "-t", "output", "-s", "Headphones"}))
assert(same_argv(internal.build_action_argv("set_source", mac_api, "Mic"), {"SwitchAudioSource", "-t", "input", "-s", "Mic"}))
assert(internal.build_action_argv("mute_toggle", mac_api)[1] == "osascript")

local rows = plugin.list("", wp_api)
assert(#rows == 7)

assert(os.execute("RAYMARCH_LUA_FILE='plugins/audio/init.lua' RAYMARCH_COMMAND_ID='plugin:audio:list' RAYMARCH_CHECK=1 lua5.4 lua/runner.lua < plugins/audio/init.lua"))
print("audio_test.lua: ok")
