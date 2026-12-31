--[[raymarch
name = "Caffeinate"
description = "Prevent system sleep or idle (systemd-inhibit / caffeinate)"
symbol = "cup.and.saucer"

[commands.list]
name = "Caffeinate: Keep Awake"
description = "Start, stop, or check sleep prevention status"
output = "items"

[commands.start]
name = "Caffeinate: Start"
output = "notify"
hidden = true

[commands.stop]
name = "Caffeinate: Stop"
description = "Stop keeping the system awake"
output = "notify"

[commands.toggle]
name = "Caffeinate: Toggle"
description = "Toggle sleep prevention on or off"
output = "notify"
]]

local PRESETS = {
    { key = "15m",        label = "15 minutes", seconds = 900 },
    { key = "30m",        label = "30 minutes", seconds = 1800 },
    { key = "1h",         label = "1 hour",     seconds = 3600 },
    { key = "2h",         label = "2 hours",    seconds = 7200 },
    { key = "indefinite", label = "Indefinite", seconds = 0 },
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
    return trim(api.exec({"uname", "-s"})) == "Darwin"
end

local function env_get(env, key)
    if env then return env[key] end
    return os.getenv(key)
end

local function shell_quote(s)
    return "'" .. s:gsub("'", "'\\''") .. "'"
end

local function state_path(env, api)
    local rt = env_get(env, "XDG_RUNTIME_DIR")
    if rt and rt ~= "" then return rt .. "/raymarch/caffeinate.pid" end
    local st = env_get(env, "XDG_STATE_HOME")
    if st and st ~= "" then return st .. "/raymarch/caffeinate.pid" end
    local home = env_get(env, "HOME")
    if home and home ~= "" then
        if api and api.os == "macos" then
            return home .. "/Library/Caches/raymarch/caffeinate.pid"
        end
        return home .. "/.local/state/raymarch/caffeinate.pid"
    end
    local user = (env_get(env, "USER") or "user"):gsub("[^A-Za-z0-9_-]", "_")
    return "/tmp/raymarch-" .. user .. "/caffeinate.pid"
end

local function read_state(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local raw = f:read("a") or ""
    f:close()
    local pid, expires = raw:match("^(%d+)%s+(%d+)")
    if not pid then return nil end
    return { pid = pid, expires = tonumber(expires) or 0 }
end

local function write_state(path, pid, expires)
    local dir = path:match("^(.*)/[^/]+$")
    if dir and dir ~= "" then
        assert(os.execute("mkdir -p -m 700 -- " .. shell_quote(dir)), "Failed to create state dir")
    end
    local f = assert(io.open(path, "w"), "Failed to write caffeinate state")
    f:write(tostring(pid), " ", tostring(expires or 0), "\n")
    f:close()
    os.execute("chmod 600 -- " .. shell_quote(path))
end

local function is_alive(pid, api)
    if not pid or not pid:match("^%d+$") then return false end
    return api.exec({"kill", "-0", "--", pid}) ~= nil
end

local function is_inhibitor_pid(pid, api)
    if not is_alive(pid, api) then return false end
    local comm = trim(api.exec({"ps", "-o", "comm=", "-p", pid}) or ""):lower()
    return comm:find("caffeinate", 1, true) ~= nil
        or comm:find("systemd-inhibit", 1, true) ~= nil
        or comm == "sleep"
end

local function parse_duration(raw)
    local s = trim(raw):lower()
    if s == "" or s == "0" or s == "indefinite" or s == "forever" then return 0 end
    local n, unit = s:match("^(%d+)([smhd]?)$")
    if not n then return nil end
    local mult = ({ [""] = 1, s = 1, m = 60, h = 3600, d = 86400 })[unit]
    local total = tonumber(n) * mult
    if total < 0 or total > 604800 then return nil end
    return total
end

local function stop_active(api, env)
    local path = state_path(env, api)
    local st = read_state(path)
    local stopped = false
    if st and is_inhibitor_pid(st.pid, api) then
        api.exec({"kill", "--", st.pid})
        stopped = true
    end
    os.remove(path)
    return stopped
end

local function start_awake(query, api, env)
    local seconds = parse_duration(query)
    assert(seconds ~= nil, "Invalid duration (use 15m, 30m, 1h, 2h, or indefinite)")
    stop_active(api, env)

    local cmd
    if is_macos(api) then
        assert(has_exec("caffeinate", api), "caffeinate not found")
        if seconds > 0 then
            cmd = string.format("caffeinate -di -t %d </dev/null >/dev/null 2>&1 & echo $!", seconds)
        else
            cmd = "caffeinate -di </dev/null >/dev/null 2>&1 & echo $!"
        end
    else
        assert(has_exec("systemd-inhibit", api), "systemd-inhibit not found")
        local dur = seconds > 0 and tostring(seconds) or "infinity"
        local has_setsid = has_exec("setsid", api)
        local prefix = has_setsid and "setsid " or "nohup "
        cmd = string.format(
            '%ssystemd-inhibit --what=idle:sleep --who=raymarch --why="Keep awake" sleep %s </dev/null >/dev/null 2>&1 & echo $!',
            prefix, dur
        )
    end

    local out = trim(api.exec({"sh", "-c", cmd}))
    local pid = out:match("(%d+)$")
    assert(pid, "Failed to start sleep inhibitor")
    local expires = seconds > 0 and (os.time() + seconds) or 0
    write_state(state_path(env, api), pid, expires)
    return seconds > 0 and ("Keeping awake for " .. trim(query)) or "Keeping awake indefinitely"
end

local function status_info(api, env)
    local st = read_state(state_path(env, api))
    if not st then return nil end
    if st.expires > 0 and os.time() >= st.expires then
        os.remove(state_path(env, api))
        return nil
    end
    if not is_inhibitor_pid(st.pid, api) then
        os.remove(state_path(env, api))
        return nil
    end
    return st
end

local function list_items(query, api, env)
    local q = trim(query):lower()
    local st = status_info(api, env)
    local rows = {}
    if st then
        local detail = st.expires > 0
            and ("Active · " .. tostring(math.max(0, math.ceil((st.expires - os.time()) / 60))) .. "m remaining (PID " .. st.pid .. ")")
            or ("Active indefinitely (PID " .. st.pid .. ")")
        rows[#rows + 1] = {
            title = "● Stop Caffeinate",
            detail = detail,
            symbol = "cup.and.saucer.fill",
            actions = { { title = "Stop", command = "plugin:caffeinate:stop" } },
        }
    end
    for _, p in ipairs(PRESETS) do
        local title = "Keep Awake: " .. p.label
        if q == "" or title:lower():find(q, 1, true) or p.key:find(q, 1, true) then
            rows[#rows + 1] = {
                title = title,
                detail = "Prevent idle and sleep (" .. p.key .. ")",
                symbol = "cup.and.saucer",
                actions = { { title = "Start", command = "plugin:caffeinate:start", query = p.key } },
            }
        end
    end
    return rows
end

local function stop_cmd(_, api, env)
    if stop_active(api, env) then return "Stopped caffeinate (sleep allowed)" end
    return "Caffeinate is not running"
end

local function toggle_cmd(_, api, env)
    if status_info(api, env) then
        stop_active(api, env)
        return "Stopped caffeinate (sleep allowed)"
    end
    return start_awake("indefinite", api, env)
end

return {
    list = list_items,
    start = start_awake,
    stop = stop_cmd,
    toggle = toggle_cmd,
    _internal = {
        parse_duration = parse_duration,
        state_path = state_path,
    },
}
