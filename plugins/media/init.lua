--[[raymarch
name = "Media"
description = "Control media playback (play, pause, stop, seek, skip, back)"
symbol = "play"

[commands.list]
name = "Media: Controls"
description = "Show now playing info and playback controls"
output = "items"

[commands.play_pause]
name = "Media: Play / Pause"
description = "Toggle media playback"
output = "notify"

[commands.play]
name = "Media: Play"
description = "Start or resume media playback"
output = "notify"

[commands.pause]
name = "Media: Pause"
description = "Pause media playback"
output = "notify"

[commands.stop]
name = "Media: Stop"
description = "Stop media playback"
output = "notify"

[commands.rewind]
name = "Media: Rewind 10s"
description = "Seek backward 10 seconds"
output = "notify"

[commands.forward]
name = "Media: Forward 10s"
description = "Seek forward 10 seconds"
output = "notify"

[commands.next]
name = "Media: Skip Next"
description = "Skip to the next track"
output = "notify"

[commands.previous]
name = "Media: Skip Back"
description = "Go back to the previous track"
output = "notify"
]]

local SEEK_SECONDS = 10
local SEEK_USEC = SEEK_SECONDS * 1000000
local MPRIS_PATH = "/org/mpris/MediaPlayer2"
local MPRIS_IFACE = "org.mpris.MediaPlayer2.Player"

local LABELS = {
    play_pause = "Toggled playback",
    play = "Playing",
    pause = "Paused",
    stop = "Stopped",
    rewind = "Rewound 10s",
    forward = "Forwarded 10s",
    next = "Skipped to next track",
    previous = "Went to previous track",
}

local function trim(s)
    return (s or ""):gsub("^%s+", ""):gsub("%s+$", "")
end

local function has_exec(name, api)
    if api and api.has_exec then return api.has_exec(name) end
    return api.exec({"sh", "-c", 'command -v -- "$1" >/dev/null 2>&1', "_", name}) ~= nil
end

local function is_macos(api)
    if api and api.os then return api.os == "macos" end
    local out = api.exec({"uname", "-s"})
    return trim(out) == "Darwin"
end

local function valid_bus_name(name)
    return type(name) == "string"
        and name:match("^org%.mpris%.MediaPlayer2%.[A-Za-z0-9_.:%-]+$") ~= nil
end

local function parse_mpris_players(text)
    local players = {}
    if not text or text == "" then return players end
    local seen = {}
    for name in text:gmatch("org%.mpris%.MediaPlayer2%.[A-Za-z0-9_.:%-]+") do
        if valid_bus_name(name) and not seen[name] then
            seen[name] = true
            players[#players + 1] = name
        end
    end
    table.sort(players)
    return players
end

local function find_mpris_player(api)
    local raw
    if has_exec("busctl", api) then
        raw = api.exec({"busctl", "--user", "list", "--no-legend"})
    elseif has_exec("qdbus6", api) then
        raw = api.exec({"qdbus6"})
    elseif has_exec("qdbus", api) then
        raw = api.exec({"qdbus"})
    elseif has_exec("gdbus", api) then
        raw = api.exec({
            "gdbus", "call", "--session",
            "--dest", "org.freedesktop.DBus",
            "--object-path", "/org/freedesktop/DBus",
            "--method", "org.freedesktop.DBus.ListNames",
        })
    end
    return parse_mpris_players(raw)[1]
end

local function macos_script(action)
    local body = {
        play_pause = "playpause",
        play = "play",
        pause = "pause",
        stop = "stop",
        next = "next track",
        previous = "previous track",
        rewind = "set player position to (player position - " .. SEEK_SECONDS .. ")",
        forward = "set player position to (player position + " .. SEEK_SECONDS .. ")",
    }
    local stmt = body[action]
    if not stmt then return nil end
    -- Prefer whichever supported player is running; Music handles both apps' verbs.
    return 'if application "Spotify" is running then\n'
        .. '  tell application "Spotify" to ' .. stmt .. '\n'
        .. 'else if application "Music" is running then\n'
        .. '  tell application "Music" to ' .. stmt .. '\n'
        .. 'else\n'
        .. '  error "No supported player running (Music or Spotify)"\n'
        .. 'end if'
end

local function build_command(action, api)
    if not LABELS[action] then
        return nil, "Unknown media action: " .. tostring(action)
    end

    if is_macos(api) then
        local np_map = {
            play_pause = "togglePlayPause",
            play = "play",
            pause = "pause",
            stop = "stop",
            next = "next",
            previous = "previous",
        }
        if np_map[action] and has_exec("nowplaying-cli", api) then
            return {"nowplaying-cli", np_map[action]}
        end
        if has_exec("osascript", api) then
            return {"osascript", "-e", macos_script(action)}
        end
        return nil, "No macOS media backend found (need osascript or nowplaying-cli)"
    end

    if has_exec("playerctl", api) then
        local pc = {
            play_pause = {"playerctl", "play-pause"},
            play = {"playerctl", "play"},
            pause = {"playerctl", "pause"},
            stop = {"playerctl", "stop"},
            next = {"playerctl", "next"},
            previous = {"playerctl", "previous"},
            rewind = {"playerctl", "position", tostring(SEEK_SECONDS) .. "-"},
            forward = {"playerctl", "position", tostring(SEEK_SECONDS) .. "+"},
        }
        return pc[action]
    end

    local player = find_mpris_player(api)
    if not player then
        return nil, "No active MPRIS media player found (or install playerctl)"
    end

    local methods = {
        play_pause = "PlayPause",
        play = "Play",
        pause = "Pause",
        stop = "Stop",
        next = "Next",
        previous = "Previous",
    }
    local method = methods[action]
    local usec = action == "rewind" and -SEEK_USEC or action == "forward" and SEEK_USEC or nil

    if has_exec("busctl", api) then
        if usec then
            return {"busctl", "--user", "call", "--", player, MPRIS_PATH, MPRIS_IFACE, "Seek", "x", tostring(usec)}
        end
        return {"busctl", "--user", "call", "--", player, MPRIS_PATH, MPRIS_IFACE, method}
    end
    if has_exec("gdbus", api) then
        if usec then
            return {"gdbus", "call", "--session", "--dest", player, "--object-path", MPRIS_PATH,
                "--method", MPRIS_IFACE .. ".Seek", tostring(usec)}
        end
        return {"gdbus", "call", "--session", "--dest", player, "--object-path", MPRIS_PATH,
            "--method", MPRIS_IFACE .. "." .. method}
    end
    local qdbus = has_exec("qdbus6", api) and "qdbus6" or (has_exec("qdbus", api) and "qdbus" or nil)
    if qdbus then
        if usec then
            return {qdbus, player, MPRIS_PATH, MPRIS_IFACE .. ".Seek", tostring(usec)}
        end
        return {qdbus, player, MPRIS_PATH, MPRIS_IFACE .. "." .. method}
    end

    return nil, "No Linux media backend found (need playerctl, busctl, gdbus, or qdbus6)"
end

local function now_playing(api)
    if is_macos(api) then
        if has_exec("nowplaying-cli", api) then
            local raw = trim(api.exec({"nowplaying-cli", "get", "title", "artist"}))
            if raw ~= "" then return raw:gsub("\n", " — ") end
        end
        return nil
    end
    if has_exec("playerctl", api) then
        local raw = trim(api.exec({"playerctl", "metadata", "--format", "{{status}}\t{{artist}}\t{{title}}"}))
        if raw ~= "" then
            local status, artist, title = raw:match("^([^\t]*)\t([^\t]*)\t(.*)$")
            if title and title ~= "" then
                local line = (artist and artist ~= "") and (artist .. " — " .. title) or title
                return (status and status ~= "") and (status .. ": " .. line) or line
            end
        end
    end
    return nil
end

local CONTROLS = {
    { id = "play_pause", title = "Play / Pause", detail = "Toggle playback" },
    { id = "play",       title = "Play",         detail = "Start or resume playback" },
    { id = "pause",      title = "Pause",        detail = "Pause playback" },
    { id = "stop",       title = "Stop",         detail = "Stop playback" },
    { id = "rewind",     title = "Rewind 10s",   detail = "Seek backward 10 seconds" },
    { id = "forward",    title = "Forward 10s",  detail = "Seek forward 10 seconds" },
    { id = "next",       title = "Skip Next",    detail = "Next track" },
    { id = "previous",   title = "Skip Back",    detail = "Previous track" },
}

local function run_action(action, api)
    local argv, err = build_command(action, api)
    assert(argv, err)
    local out, exec_err = api.exec(argv)
    assert(out ~= nil, exec_err or ("Failed to run " .. argv[1]))
    return LABELS[action]
end

local function list_controls(query, api)
    local q = trim(query):lower()
    local status = now_playing(api)
    local rows = {}
    for _, c in ipairs(CONTROLS) do
        local detail = status and (c.detail .. " · " .. status) or c.detail
        if q == "" or c.title:lower():find(q, 1, true) or detail:lower():find(q, 1, true) then
            rows[#rows + 1] = {
                title = c.title,
                detail = detail,
                symbol = "play",
                actions = { { title = c.title, command = "plugin:media:" .. c.id } },
            }
        end
    end
    return rows
end

return {
    list = list_controls,
    play_pause = function(_, api) return run_action("play_pause", api) end,
    play = function(_, api) return run_action("play", api) end,
    pause = function(_, api) return run_action("pause", api) end,
    stop = function(_, api) return run_action("stop", api) end,
    rewind = function(_, api) return run_action("rewind", api) end,
    forward = function(_, api) return run_action("forward", api) end,
    next = function(_, api) return run_action("next", api) end,
    previous = function(_, api) return run_action("previous", api) end,
    _internal = {
        parse_mpris_players = parse_mpris_players,
        build_command = build_command,
        macos_script = macos_script,
    },
}
