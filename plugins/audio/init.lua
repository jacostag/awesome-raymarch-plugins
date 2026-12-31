--[[raymarch
name = "Audio"
description = "Switch audio outputs, toggle mute, and adjust volume"
symbol = "speaker.wave.2"

[commands.list]
name = "Audio: Outputs & Controls"
description = "Switch output sink, toggle mute, or adjust volume"
output = "items"

[commands.set_sink]
name = "Audio: Set Output"
output = "notify"
hidden = true

[commands.mute_toggle]
name = "Audio: Toggle Mute"
description = "Mute or unmute the default audio output"
output = "notify"

[commands.mic_mute_toggle]
name = "Audio: Toggle Mic Mute"
description = "Mute or unmute the default microphone"
output = "notify"

[commands.volume_up]
name = "Audio: Volume +5%"
description = "Increase output volume by 5%"
output = "notify"

[commands.volume_down]
name = "Audio: Volume -5%"
description = "Decrease output volume by 5%"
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

local function valid_sink_id(id)
    return type(id) == "string"
        and id ~= ""
        and not id:match("^%-")
        and id:match("^[A-Za-z0-9_.:%-]+$") ~= nil
end

local function parse_wpctl_sinks(text)
    local sinks = {}
    local in_audio, in_sinks = false, false
    for line in (text or ""):gmatch("[^\r\n]+") do
        if line:match("^Audio") then
            in_audio, in_sinks = true, false
        elseif line:match("^Video") or line:match("^Settings") then
            in_audio, in_sinks = false, false
        elseif in_audio then
            if line:match("Sinks:%s*$") then
                in_sinks = true
            elseif in_sinks and (line:match("Sources:%s*$") or line:match("Filters:%s*$") or line:match("Streams:%s*$")) then
                in_sinks = false
            elseif in_sinks then
                local star, id, rest = line:match("(%*?)%s*(%d+)%.%s+(.+)$")
                if id and rest then
                    local name = trim(rest:gsub("%s*%[vol:.*$", ""))
                    local vol = rest:match("%[vol:%s*([0-9.]+)")
                    local pct = vol and tostring(math.floor(tonumber(vol) * 100 + 0.5)) .. "%" or nil
                    sinks[#sinks + 1] = { id = id, name = name, active = star == "*", vol = pct }
                end
            end
        end
    end
    return sinks
end

local function parse_pactl_sinks(text, default_name)
    local sinks = {}
    for line in (text or ""):gmatch("[^\r\n]+") do
        local _, name = line:match("^(%d+)\t([^\t]+)")
        if name and valid_sink_id(name) then
            sinks[#sinks + 1] = { id = name, name = name, active = default_name == name }
        end
    end
    return sinks
end

local function build_action_argv(action, api, sink_id)
    if is_macos(api) then
        if action == "set_sink" then
            if not valid_sink_id(sink_id) then return nil, "Invalid audio device" end
            if has_exec("SwitchAudioSource", api) then
                return {"SwitchAudioSource", "-s", sink_id}
            end
            return nil, "Install SwitchAudioSource to switch macOS audio outputs"
        end
        if not has_exec("osascript", api) then return nil, "osascript not found" end
        local scripts = {
            mute_toggle = "set volume output muted not (output muted of (get volume settings))",
            mic_mute_toggle = "set volume input volume (if (input volume of (get volume settings)) > 0 then 0 else 100)",
            volume_up = "set volume output volume ((output volume of (get volume settings)) + 5)",
            volume_down = "set volume output volume ((output volume of (get volume settings)) - 5)",
        }
        -- Fix AppleScript conditional syntax for mic mute.
        if action == "mic_mute_toggle" then
            return {"osascript", "-e", "if (input volume of (get volume settings)) > 0 then\nset volume input volume 0\nelse\nset volume input volume 100\nend if"}
        end
        if scripts[action] then return {"osascript", "-e", scripts[action]} end
        return nil, "Unknown audio action"
    end

    if has_exec("wpctl", api) then
        if action == "set_sink" then
            if not sink_id or not sink_id:match("^%d+$") then return nil, "Invalid wpctl sink ID" end
            return {"wpctl", "set-default", sink_id}
        end
        local map = {
            mute_toggle = {"wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"},
            mic_mute_toggle = {"wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", "toggle"},
            volume_up = {"wpctl", "set-volume", "-l", "1.0", "@DEFAULT_AUDIO_SINK@", "5%+"},
            volume_down = {"wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", "5%-"},
        }
        return map[action], map[action] and nil or "Unknown audio action"
    end

    if has_exec("pactl", api) then
        if action == "set_sink" then
            if not valid_sink_id(sink_id) then return nil, "Invalid pactl sink" end
            return {"pactl", "set-default-sink", "--", sink_id}
        end
        local map = {
            mute_toggle = {"pactl", "set-sink-mute", "@DEFAULT_SINK@", "toggle"},
            mic_mute_toggle = {"pactl", "set-source-mute", "@DEFAULT_SOURCE@", "toggle"},
            volume_up = {"pactl", "set-sink-volume", "@DEFAULT_SINK@", "+5%"},
            volume_down = {"pactl", "set-sink-volume", "@DEFAULT_SINK@", "-5%"},
        }
        return map[action], map[action] and nil or "Unknown audio action"
    end

    return nil, "No audio backend found (need wpctl, pactl, or osascript)"
end

local function list_sinks(api)
    if is_macos(api) then
        if has_exec("SwitchAudioSource", api) then
            local cur = trim(api.exec({"SwitchAudioSource", "-c"}))
            local raw = api.exec({"SwitchAudioSource", "-a", "-t", "output"}) or ""
            local out = {}
            for line in raw:gmatch("[^\r\n]+") do
                local name = trim(line)
                if name ~= "" then out[#out + 1] = { id = name, name = name, active = name == cur } end
            end
            return out
        end
        return {}
    end
    if has_exec("wpctl", api) then
        return parse_wpctl_sinks(api.exec({"wpctl", "status"}) or "")
    end
    if has_exec("pactl", api) then
        local def = trim(api.exec({"pactl", "get-default-sink"}))
        return parse_pactl_sinks(api.exec({"pactl", "list", "short", "sinks"}) or "", def)
    end
    return {}
end

local function list_items(query, api)
    local q = trim(query):lower()
    local rows = {}
    local controls = {
        { id = "mute_toggle",     title = "Toggle Mute",     detail = "Mute or unmute default output" },
        { id = "mic_mute_toggle", title = "Toggle Mic Mute", detail = "Mute or unmute default microphone" },
        { id = "volume_up",       title = "Volume +5%",      detail = "Increase output volume" },
        { id = "volume_down",     title = "Volume -5%",      detail = "Decrease output volume" },
    }
    for _, c in ipairs(controls) do
        if q == "" or c.title:lower():find(q, 1, true) or c.detail:lower():find(q, 1, true) then
            rows[#rows + 1] = {
                title = c.title,
                detail = c.detail,
                symbol = "speaker.wave.2",
                actions = { { title = c.title, command = "plugin:audio:" .. c.id } },
            }
        end
    end
    for _, s in ipairs(list_sinks(api)) do
        local title = (s.active and "● " or "") .. s.name
        local detail = (s.active and "Active output" or "Output sink") .. (s.vol and (" · " .. s.vol) or "")
        if q == "" or title:lower():find(q, 1, true) or detail:lower():find(q, 1, true) then
            rows[#rows + 1] = {
                title = title,
                detail = detail,
                symbol = "speaker.wave.2",
                actions = { { title = "Set Output", command = "plugin:audio:set_sink", query = s.id } },
            }
        end
    end
    return rows
end

local function run_action(action, api, sink_id, label)
    local argv, err = build_action_argv(action, api, sink_id)
    assert(argv, err)
    local out, exec_err = api.exec(argv)
    assert(out ~= nil, exec_err or ("Failed to run " .. argv[1]))
    return label
end

return {
    list = list_items,
    set_sink = function(q, api) return run_action("set_sink", api, trim(q), "Switched audio output") end,
    mute_toggle = function(_, api) return run_action("mute_toggle", api, nil, "Toggled mute") end,
    mic_mute_toggle = function(_, api) return run_action("mic_mute_toggle", api, nil, "Toggled mic mute") end,
    volume_up = function(_, api) return run_action("volume_up", api, nil, "Volume +5%") end,
    volume_down = function(_, api) return run_action("volume_down", api, nil, "Volume -5%") end,
    _internal = {
        parse_wpctl_sinks = parse_wpctl_sinks,
        parse_pactl_sinks = parse_pactl_sinks,
        build_action_argv = build_action_argv,
    },
}
