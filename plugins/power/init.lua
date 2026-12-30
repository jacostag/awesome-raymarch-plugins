--[[raymarch
name = "Power"
description = "Lock, log out, reboot, or power off the computer"
symbol = "power"

[commands.list]
name = "Power: Actions"
description = "Browse lock, log out, reboot, and power off actions"
output = "items"

[commands.lock]
name = "Power: Lock"
description = "Lock the screen"
output = "hide"
symbol = "lock"

[commands.logout]
name = "Power: Log Out"
description = "Log out of the current session"
output = "hide"
confirm = true

[commands.reboot]
name = "Power: Reboot"
description = "Reboot the computer"
output = "hide"
confirm = true

[commands.poweroff]
name = "Power: Power Off"
description = "Power off (shut down) the computer"
output = "hide"
confirm = true
]]

local function trim(s)
    return (s or ""):gsub("^%s+", ""):gsub("%s+$", "")
end

local function valid_id(s)
    return type(s) == "string"
        and s ~= ""
        and not s:match("^%-")
        and s:match("^[A-Za-z0-9_%-]+$") ~= nil
end

local function env_get(env, key)
    if env then return env[key] end
    return os.getenv(key)
end

local function has_executable(name, api)
    if api and api.has_exec then return api.has_exec(name) end
    local text = api.exec({"sh", "-c", 'command -v -- "$1" >/dev/null 2>&1', "_", name})
    return text ~= nil
end

local function desktop_matches(env, target)
    local raw = env_get(env, "XDG_CURRENT_DESKTOP") or ""
    for part in raw:gmatch("[^:]+") do
        if trim(part):lower() == target then return true end
    end
    return false
end

local function is_kde(env)
    if desktop_matches(env, "kde") then return true end
    local flag = env_get(env, "KDE_FULL_SESSION")
    return flag ~= nil and trim(flag):lower() == "true"
end

local function find_qdbus(api)
    if has_executable("qdbus6", api) then return "qdbus6" end
    if has_executable("qdbus", api) then return "qdbus" end
    return nil
end

local function parse_session_id(text, user)
    if not text or text == "" then return nil end
    local fallback = nil
    for line in text:gmatch("[^\r\n]+") do
        local cols = {}
        for tok in line:gmatch("%S+") do cols[#cols + 1] = tok end
        local sid, row_user, seat, class = cols[1], cols[3], cols[4], cols[6]
        if valid_id(sid) and (not user or user == "" or row_user == user) then
            if class == "user" then
                if seat and seat ~= "-" then return sid end
                if not fallback then fallback = sid end
            end
        end
    end
    return fallback
end

local function resolve_session_id(api, env)
    local sid = trim(env_get(env, "XDG_SESSION_ID"))
    if valid_id(sid) then return sid end
    local out = api.exec({"loginctl", "list-sessions", "--no-legend"})
    local user = trim(env_get(env, "USER"))
    return parse_session_id(out, user)
end

local function build_command(action, api, env)
    if action == "lock" then
        if is_kde(env) then
            local qdbus = find_qdbus(api)
            if qdbus then
                return {qdbus, "org.freedesktop.ScreenSaver", "/ScreenSaver", "Lock"}
            end
        end
        if has_executable("loginctl", api) then
            local sid = trim(env_get(env, "XDG_SESSION_ID"))
            if valid_id(sid) then
                return {"loginctl", "lock-session", "--", sid}
            end
            return {"loginctl", "lock-session"}
        end
        if has_executable("xdg-screensaver", api) then
            return {"xdg-screensaver", "lock"}
        end
        return nil, "No supported screen locker found (need qdbus6/qdbus, loginctl, or xdg-screensaver)"
    end

    if action == "logout" then
        if is_kde(env) then
            local qdbus = find_qdbus(api)
            if qdbus then
                return {qdbus, "org.kde.Shutdown", "/Shutdown", "org.kde.Shutdown.logout"}
            end
        end
        if desktop_matches(env, "gnome") and has_executable("gnome-session-quit", api) then
            return {"gnome-session-quit", "--logout", "--no-prompt"}
        end
        if desktop_matches(env, "xfce") and has_executable("xfce4-session-logout", api) then
            return {"xfce4-session-logout", "--logout", "--fast"}
        end
        if has_executable("loginctl", api) then
            local sid = resolve_session_id(api, env)
            if sid then
                return {"loginctl", "terminate-session", "--", sid}
            end
            local user = trim(env_get(env, "USER"))
            if valid_id(user) then
                return {"loginctl", "terminate-user", "--", user}
            end
        end
        return nil, "No supported logout command found"
    end

    if action == "reboot" or action == "poweroff" then
        if is_kde(env) then
            local qdbus = find_qdbus(api)
            if qdbus then
                local method = action == "reboot"
                    and "org.kde.Shutdown.logoutAndReboot"
                    or "org.kde.Shutdown.logoutAndShutdown"
                return {qdbus, "org.kde.Shutdown", "/Shutdown", method}
            end
        end
        if has_executable("systemctl", api) then
            return {"systemctl", action}
        end
        if has_executable("loginctl", api) then
            return {"loginctl", action}
        end
        return nil, "No supported " .. action .. " command found (need qdbus6/qdbus, systemctl, or loginctl)"
    end

    return nil, "Unknown power action: " .. tostring(action)
end

local function run_action(action, api, env)
    local argv, err = build_command(action, api, env)
    assert(argv, err)
    local out, exec_err = api.exec(argv)
    assert(out ~= nil, exec_err or ("Failed to run " .. argv[1]))
    return ""
end

local ITEMS = {
    {
        title = "Lock",
        detail = "Lock the screen",
        symbol = "lock",
        actions = { { title = "Lock", command = "plugin:power:lock" } },
    },
    {
        title = "Log Out",
        detail = "End the current session (asks for confirmation)",
        actions = { { title = "Log Out", command = "plugin:power:logout" } },
    },
    {
        title = "Reboot",
        detail = "Restart the computer (asks for confirmation)",
        actions = { { title = "Reboot", command = "plugin:power:reboot" } },
    },
    {
        title = "Power Off",
        detail = "Shut down the computer (asks for confirmation)",
        actions = { { title = "Power Off", command = "plugin:power:poweroff" } },
    },
}

return {
    list = function()
        return ITEMS
    end,
    lock = function(_, api)
        return run_action("lock", api)
    end,
    logout = function(_, api)
        return run_action("logout", api)
    end,
    reboot = function(_, api)
        return run_action("reboot", api)
    end,
    poweroff = function(_, api)
        return run_action("poweroff", api)
    end,
    _internal = {
        valid_id = valid_id,
        is_kde = is_kde,
        parse_session_id = parse_session_id,
        build_command = build_command,
    },
}
