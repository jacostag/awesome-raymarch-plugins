--[[raymarch
name = "Screenshot"
description = "Capture area, active window, or full screen (saves file and copies to clipboard)"
symbol = "camera"

[commands.list]
name = "Screenshot: Capture"
description = "Choose area, active window, or full screen screenshot"
output = "items"

[commands.area]
name = "Screenshot: Area"
description = "Capture a selected region (saves PNG and copies to clipboard)"
output = "hide"

[commands.window]
name = "Screenshot: Active Window"
description = "Capture the active window (saves PNG and copies to clipboard)"
output = "hide"

[commands.fullscreen]
name = "Screenshot: Full Screen"
description = "Capture the full screen (saves PNG and copies to clipboard)"
output = "hide"
]]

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

local function is_kde(env)
    local raw = env_get(env, "XDG_CURRENT_DESKTOP") or ""
    for part in raw:gmatch("[^:]+") do
        if trim(part):lower() == "kde" then return true end
    end
    local flag = env_get(env, "KDE_FULL_SESSION")
    return flag ~= nil and trim(flag):lower() == "true"
end

local function shell_quote(s)
    return "'" .. s:gsub("'", "'\\''") .. "'"
end

local function output_path(env, now)
    local home = env_get(env, "HOME") or "/tmp"
    local dir = home .. "/Pictures/Screenshots"
    local stamp = os.date("%Y%m%d-%H%M%S", now or os.time())
    return dir, dir .. "/screenshot-" .. stamp .. ".png"
end

local function build_shell_command(mode, file, api, env)
    if mode ~= "area" and mode ~= "window" and mode ~= "fullscreen" then
        return nil, "Unknown screenshot mode: " .. tostring(mode)
    end
    local qf = shell_quote(file)
    local qdir = shell_quote(file:match("^(.*)/[^/]+$") or ".")

    if is_macos(api) then
        if not has_exec("screencapture", api) then return nil, "screencapture not found" end
        local flag = mode == "area" and "-i" or (mode == "window" and "-w" or "")
        -- Capture to file, then copy PNG to clipboard via osascript (file passed via argv).
        local copy_cmd = 'osascript -e '
            .. shell_quote('on run argv\nset the clipboard to (read (POSIX file (item 1 of argv)) as «class PNGf»)\nend run')
            .. ' -- ' .. qf
        return "mkdir -p -- " .. qdir .. " && sleep 0.25 && screencapture " .. flag .. (flag ~= "" and " " or "") .. qf .. " && " .. copy_cmd
    end

    local clip_pipe = has_exec("wl-copy", api) and ("wl-copy < " .. qf)
        or (has_exec("xclip", api) and ("xclip -selection clipboard -t image/png -i " .. qf) or "true")

    if is_kde(env) and has_exec("spectacle", api) then
        local flag = mode == "area" and "-r" or (mode == "window" and "-a" or "-f")
        return "mkdir -p -- " .. qdir .. " && sleep 0.25 && spectacle " .. flag .. " -b -n -c -o " .. qf
    end
    if has_exec("grim", api) and (mode == "fullscreen" or has_exec("slurp", api)) then
        if mode == "fullscreen" then
            return "mkdir -p -- " .. qdir .. " && sleep 0.25 && grim " .. qf .. " && " .. clip_pipe
        end
        return "mkdir -p -- " .. qdir .. ' && sleep 0.25 && geom=$(slurp) && [ -n "$geom" ] && grim -g "$geom" ' .. qf .. " && " .. clip_pipe
    end
    if has_exec("gnome-screenshot", api) then
        local flag = mode == "area" and "-a" or (mode == "window" and "-w" or "")
        return "mkdir -p -- " .. qdir .. " && sleep 0.25 && gnome-screenshot " .. flag .. (flag ~= "" and " " or "") .. "-f " .. qf .. " && " .. clip_pipe
    end
    if has_exec("spectacle", api) then
        local flag = mode == "area" and "-r" or (mode == "window" and "-a" or "-f")
        return "mkdir -p -- " .. qdir .. " && sleep 0.25 && spectacle " .. flag .. " -b -n -c -o " .. qf
    end
    return nil, "No screenshot tool found (need spectacle, grim+slurp, gnome-screenshot, or screencapture)"
end

local function capture(mode, api, env)
    local _, file = output_path(env)
    local sh_cmd, err = build_shell_command(mode, file, api, env)
    assert(sh_cmd, err)
    local runner = has_exec("setsid", api)
        and ("setsid -f sh -c " .. shell_quote(sh_cmd) .. " </dev/null >/dev/null 2>&1")
        or ("nohup sh -c " .. shell_quote(sh_cmd) .. " </dev/null >/dev/null 2>&1 &")
    assert(os.execute(runner), "Failed to launch screenshot")
    return ""
end

local ITEMS = {
    { title = "Area",          detail = "Capture selected region (save PNG + clipboard)", symbol = "camera", actions = { { title = "Capture Area", command = "plugin:screenshot:area" } } },
    { title = "Active Window", detail = "Capture active window (save PNG + clipboard)",   symbol = "camera", actions = { { title = "Capture Window", command = "plugin:screenshot:window" } } },
    { title = "Full Screen",   detail = "Capture entire screen (save PNG + clipboard)",   symbol = "camera", actions = { { title = "Capture Screen", command = "plugin:screenshot:fullscreen" } } },
}

return {
    list = function() return ITEMS end,
    area = function(_, api, env) return capture("area", api, env) end,
    window = function(_, api, env) return capture("window", api, env) end,
    fullscreen = function(_, api, env) return capture("fullscreen", api, env) end,
    _internal = {
        output_path = output_path,
        build_shell_command = build_shell_command,
    },
}
