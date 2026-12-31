--[[raymarch
name = "Timer"
description = "Start quick countdown/Pomodoro timers and cancel active ones"
symbol = "timer"

[commands.list]
name = "Timer: Start / Manage"
description = "Pick a preset, type a duration (e.g. 90s, 10m, 1h), or cancel active timers"
output = "items"

[commands.start]
name = "Timer: Start"
output = "notify"
hidden = true

[commands.custom]
name = "Timer: Custom Duration"
description = "Start a countdown timer (e.g. 90s, 10m, 1h)"
argument = "Duration (e.g. 90s, 10m, 1h)"
output = "notify"

[commands.cancel]
name = "Timer: Cancel"
output = "notify"
hidden = true
]]

local MAX_SECONDS = 86400

local PRESETS = {
    { sec = 300,  label = "5m",  title = "5m Timer" },
    { sec = 900,  label = "15m", title = "15m Timer" },
    { sec = 1500, label = "25m Pomodoro", title = "25m Pomodoro" },
    { sec = 2700, label = "45m", title = "45m Timer" },
}

local function trim(s)
    return (s or ""):gsub("^%s+", ""):gsub("%s+$", "")
end

local function env_get(env, key)
    if env then return env[key] end
    return os.getenv(key)
end

local function has_exec(name, api)
    if api and api.has_exec then return api.has_exec(name) end
    return api.exec({"sh", "-c", 'command -v -- "$1" >/dev/null 2>&1', "_", name}) ~= nil
end

local function is_macos(api)
    if api and api.os then return api.os == "macos" end
    return trim(api.exec({"uname", "-s"})) == "Darwin"
end

local function valid_id(id)
    return type(id) == "string" and id ~= "" and id:match("^[A-Za-z0-9_%-]+$") ~= nil
end

local function parse_duration(raw)
    local s = trim(raw):lower()
    if s == "" then return nil end
    local num, unit = s:match("^(%d+)([smh]?)$")
    if not num then return nil end
    local n = tonumber(num)
    if not n or n <= 0 then return nil end
    local sec = (unit == "h") and (n * 3600) or ((unit == "s") and n or (n * 60))
    if sec < 1 or sec > MAX_SECONDS then return nil end
    return sec
end

local function format_duration(sec)
    sec = math.max(0, math.floor(sec))
    local h = math.floor(sec / 3600)
    local m = math.floor((sec % 3600) / 60)
    local s = sec % 60
    if h > 0 then return string.format("%dh %dm %ds", h, m, s) end
    if m > 0 then return string.format("%dm %ds", m, s) end
    return string.format("%ds", s)
end

local function state_dir(env)
    local rt = env_get(env, "XDG_RUNTIME_DIR")
    if rt and rt ~= "" then return rt .. "/raymarch-timers" end
    local st = env_get(env, "XDG_STATE_HOME")
    if st and st ~= "" then return st .. "/raymarch-timers" end
    local home = env_get(env, "HOME")
    if home and home ~= "" then return home .. "/.local/state/raymarch-timers" end
    local user = (env_get(env, "USER") or "user"):gsub("[^A-Za-z0-9_-]", "_")
    return "/tmp/raymarch-timers-" .. user
end

local function shell_quote(s)
    return "'" .. s:gsub("'", "'\\''") .. "'"
end

local function active_timers(api, env, now)
    now = now or os.time()
    local dir = state_dir(env)
    local raw = api.exec({"sh", "-c", '[ -d "$1" ] && find "$1" -maxdepth 1 -type f -name "*.timer"; true', "_", dir}) or ""
    local out = {}
    for file in raw:gmatch("[^\r\n]+") do
        local f = io.open(file, "r")
        if f then
            local content = f:read("a")
            f:close()
            local pid, end_ts, label = content:match("^(%d+)\n(%d+)\n([^\n]*)")
            end_ts = tonumber(end_ts)
            if pid and end_ts then
                if end_ts <= now then
                    os.remove(file)
                else
                    local id = file:match("([^/]+)%.timer$")
                    if valid_id(id) then
                        out[#out + 1] = {
                            id = id,
                            pid = pid,
                            end_ts = end_ts,
                            remaining = end_ts - now,
                            label = label ~= "" and label or "Timer",
                        }
                    end
                end
            end
        end
    end
    table.sort(out, function(a, b) return a.end_ts < b.end_ts end)
    return out
end

local function list_items(query, api, env, now)
    local rows = {}
    for _, t in ipairs(active_timers(api, env, now)) do
        rows[#rows + 1] = {
            title = "Cancel: " .. t.label,
            detail = format_duration(t.remaining) .. " remaining",
            symbol = "timer",
            actions = { { title = "Cancel Timer", command = "plugin:timer:cancel", query = t.id } },
        }
    end
    local custom = parse_duration(query)
    if custom then
        local lbl = format_duration(custom)
        rows[#rows + 1] = {
            title = "Start " .. lbl .. " Timer",
            detail = "Countdown in background with notification",
            symbol = "timer",
            actions = { { title = "Start Timer", command = "plugin:timer:start", query = tostring(custom) } },
        }
    end
    local q = trim(query):lower()
    for _, p in ipairs(PRESETS) do
        if q == "" or p.title:lower():find(q, 1, true) or p.label:lower():find(q, 1, true) then
            rows[#rows + 1] = {
                title = p.title,
                detail = format_duration(p.sec) .. " countdown",
                symbol = "timer",
                actions = { { title = "Start", command = "plugin:timer:start", query = tostring(p.sec) } },
            }
        end
    end
    return rows
end

local function start_timer(query, api, env)
    local sec = parse_duration(query .. "s") or parse_duration(query)
    if query and trim(query):match("^%d+$") then sec = tonumber(trim(query)) end
    assert(sec and sec >= 1 and sec <= MAX_SECONDS, "Invalid timer duration (use e.g. 90s, 10m, 1h)")
    local dir = state_dir(env)
    assert(os.execute("mkdir -p -m 700 -- " .. shell_quote(dir)), "Failed to create timer dir")
    local id = string.format("%d_%d", os.time(), math.random(1000, 9999))
    local end_ts = os.time() + sec
    local label = format_duration(sec)
    local state_file = dir .. "/" .. id .. ".timer"
    local notify = is_macos(api)
        and ('osascript -e ' .. shell_quote('display notification "' .. label .. ' done" with title "Raymarch Timer"'))
        or ('notify-send "Raymarch Timer" ' .. shell_quote(label .. " done"))
    local script = "sleep " .. tostring(sec) .. " && " .. notify .. "; rm -f -- " .. shell_quote(state_file)
    local runner = has_exec("setsid", api)
        and ("setsid sh -c " .. shell_quote(script) .. " </dev/null >/dev/null 2>&1 & echo $!")
        or ("nohup sh -c " .. shell_quote(script) .. " </dev/null >/dev/null 2>&1 & echo $!")
    local h = assert(io.popen(runner, "r"), "Failed to start timer")
    local pid = trim(h:read("a"))
    h:close()
    assert(pid:match("^%d+$"), "Failed to capture timer PID")
    local f = assert(io.open(state_file, "w"))
    f:write(pid .. "\n" .. tostring(end_ts) .. "\n" .. label .. "\n")
    f:close()
    return "Started " .. label .. " timer"
end

local function cancel_timer(query, api, env)
    local id = trim(query)
    assert(valid_id(id), "Invalid timer ID")
    local state_file = state_dir(env) .. "/" .. id .. ".timer"
    local f = io.open(state_file, "r")
    assert(f, "Timer not found")
    local pid = trim(f:read("l"))
    f:close()
    if pid and pid:match("^%d+$") then
        local comm = trim(api.exec({"ps", "-o", "comm=", "-p", pid}) or ""):lower()
        if comm == "sh" or comm == "dash" or comm == "bash" or comm == "sleep" or comm == "setsid" then
            api.exec({"kill", "--", pid})
        end
    end
    os.remove(state_file)
    return "Canceled timer"
end

return {
    list = list_items,
    start = start_timer,
    custom = start_timer,
    cancel = cancel_timer,
    _internal = {
        parse_duration = parse_duration,
        format_duration = format_duration,
        active_timers = active_timers,
        state_dir = state_dir,
    },
}
