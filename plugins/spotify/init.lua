--[[raymarch
name = "Spotify"
description = "Control Spotify playback (play, pause, skip, seek, volume)"
symbol = "music.note"

[commands.list]
name = "Spotify: Controls"
description = "Show now playing track and Spotify controls"
output = "items"

[commands.play_pause]
name = "Spotify: Play / Pause"
output = "notify"

[commands.play]
name = "Spotify: Play"
output = "notify"

[commands.pause]
name = "Spotify: Pause"
output = "notify"

[commands.next]
name = "Spotify: Next Track"
output = "notify"

[commands.previous]
name = "Spotify: Previous Track"
output = "notify"

[commands.rewind]
name = "Spotify: Rewind 10s"
output = "notify"

[commands.forward]
name = "Spotify: Forward 10s"
output = "notify"

[commands.volume_up]
name = "Spotify: Volume +10%"
output = "notify"

[commands.volume_down]
name = "Spotify: Volume -10%"
output = "notify"
]]

local function trim(s)
    return (s or ""):gsub("^%s+", ""):gsub("%s+$", "")
end

local function has_exec(name, api)
    if api and api.has_exec then return api.has_exec(name) end
    return api.exec({"sh", "-c", 'command -v -- "$1" >/dev/null 2>&1', "_", name}) ~= nil
end

local function is_macos(api)
    if api and api.os then return api.os == "macos" end
    return trim(api.exec({"uname", "-s"})) == "Darwin"
end

local function now_playing(api)
    if is_macos(api) and has_exec("osascript", api) then
        local script = [[
if application "Spotify" is running then
  tell application "Spotify"
    if player state is stopped then return "Stopped"
    return (player state as string) & " — " & (artist of current track) & " - " & (name of current track)
  end tell
end if
return "Spotify not running"]]
        return trim(api.exec({"osascript", "-e", script}))
    end
    if has_exec("playerctl", api) then
        local status = trim(api.exec({"playerctl", "--player=spotify", "status"}))
        local meta = trim(api.exec({"playerctl", "--player=spotify", "metadata", "--format", "{{artist}} - {{title}}"}))
        if meta ~= "" then return (status ~= "" and (status .. " — ") or "") .. meta end
        return status ~= "" and status or "Spotify not running"
    end
    if has_exec("qdbus6", api) then
        local raw = trim(api.exec({"qdbus6", "org.mpris.MediaPlayer2.spotify", "/org/mpris/MediaPlayer2", "org.freedesktop.DBus.Properties.Get", "org.mpris.MediaPlayer2.Player", "PlaybackStatus"}))
        if raw ~= "" then return raw end
    end
    return "Spotify"
end

local function build_argv(action, api)
    if is_macos(api) then
        if not has_exec("osascript", api) then return nil, "osascript not found" end
        local map = {
            play_pause = "tell application \"Spotify\" to playpause",
            play = "tell application \"Spotify\" to play",
            pause = "tell application \"Spotify\" to pause",
            next = "tell application \"Spotify\" to next track",
            previous = "tell application \"Spotify\" to previous track",
            rewind = "tell application \"Spotify\" to set player position to (player position - 10)",
            forward = "tell application \"Spotify\" to set player position to (player position + 10)",
            volume_up = "tell application \"Spotify\" to set sound volume to (sound volume + 10)",
            volume_down = "tell application \"Spotify\" to set sound volume to (sound volume - 10)",
        }
        return map[action] and {"osascript", "-e", map[action]} or nil, "Unknown Spotify action"
    end

    if has_exec("playerctl", api) then
        local map = {
            play_pause = {"playerctl", "--player=spotify", "play-pause"},
            play = {"playerctl", "--player=spotify", "play"},
            pause = {"playerctl", "--player=spotify", "pause"},
            next = {"playerctl", "--player=spotify", "next"},
            previous = {"playerctl", "--player=spotify", "previous"},
            rewind = {"playerctl", "--player=spotify", "position", "10-"},
            forward = {"playerctl", "--player=spotify", "position", "10+"},
            volume_up = {"playerctl", "--player=spotify", "volume", "0.1+"},
            volume_down = {"playerctl", "--player=spotify", "volume", "0.1-"},
        }
        return map[action], map[action] and nil or "Unknown Spotify action"
    end

    local dbus = has_exec("qdbus6", api) and "qdbus6" or (has_exec("qdbus", api) and "qdbus" or nil)
    if dbus then
        local m = {
            play_pause = "PlayPause",
            play = "Play",
            pause = "Pause",
            next = "Next",
            previous = "Previous",
        }
        if m[action] then
            return {dbus, "org.mpris.MediaPlayer2.spotify", "/org/mpris/MediaPlayer2", "org.mpris.MediaPlayer2.Player." .. m[action]}
        end
        if action == "rewind" or action == "forward" then
            local offset = action == "rewind" and "-10000000" or "10000000"
            return {dbus, "org.mpris.MediaPlayer2.spotify", "/org/mpris/MediaPlayer2", "org.mpris.MediaPlayer2.Player.Seek", offset}
        end
        return nil, "Install playerctl for Spotify volume control"
    end

    return nil, "Install playerctl (Linux) or run on macOS to control Spotify"
end

local function run_action(action, api, label)
    local argv, err = build_argv(action, api)
    assert(argv, err)
    local out, exec_err = api.exec(argv)
    assert(out ~= nil, exec_err or ("Failed: " .. label))
    return label
end

local function list_items(query, api)
    local q = trim(query):lower()
    local status = now_playing(api)
    local controls = {
        { id = "play_pause",  title = "Play / Pause",  detail = status },
        { id = "next",        title = "Next Track",    detail = "Skip forward" },
        { id = "previous",    title = "Previous Track", detail = "Go back" },
        { id = "rewind",      title = "Rewind 10s",    detail = "Seek backward" },
        { id = "forward",     title = "Forward 10s",   detail = "Seek forward" },
        { id = "volume_up",   title = "Volume +10%",   detail = "Spotify volume up" },
        { id = "volume_down", title = "Volume -10%",   detail = "Spotify volume down" },
        { id = "pause",       title = "Pause",         detail = "Pause playback" },
        { id = "play",        title = "Play",          detail = "Resume playback" },
    }
    local rows = {}
    for _, c in ipairs(controls) do
        if q == "" or c.title:lower():find(q, 1, true) or c.detail:lower():find(q, 1, true) then
            rows[#rows + 1] = {
                title = c.title,
                detail = c.detail,
                symbol = "music.note",
                actions = { { title = c.title, command = "plugin:spotify:" .. c.id } },
            }
        end
    end
    return rows
end

return {
    list = list_items,
    play_pause = function(_, api) return run_action("play_pause", api, "Spotify: Play/Pause") end,
    play = function(_, api) return run_action("play", api, "Spotify: Play") end,
    pause = function(_, api) return run_action("pause", api, "Spotify: Pause") end,
    next = function(_, api) return run_action("next", api, "Spotify: Next") end,
    previous = function(_, api) return run_action("previous", api, "Spotify: Previous") end,
    rewind = function(_, api) return run_action("rewind", api, "Spotify: Rewind 10s") end,
    forward = function(_, api) return run_action("forward", api, "Spotify: Forward 10s") end,
    volume_up = function(_, api) return run_action("volume_up", api, "Spotify: Volume +10%") end,
    volume_down = function(_, api) return run_action("volume_down", api, "Spotify: Volume -10%") end,
    _internal = { build_argv = build_argv },
}
