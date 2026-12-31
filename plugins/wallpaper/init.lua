--[[raymarch
name = "Wallpaper"
description = "Browse and change the desktop wallpaper (KDE, GNOME, swww, Hyprland, feh, macOS)"
symbol = "photo"

[commands.list]
name = "Wallpaper: Choose"
description = "Browse wallpapers or enter a direct image path"
output = "items"

[commands.set]
name = "Wallpaper: Set"
output = "notify"
hidden = true

[commands.random]
name = "Wallpaper: Random"
description = "Set a random wallpaper from your wallpaper directories"
output = "notify"
]]

local EXTS = { png = true, jpg = true, jpeg = true, webp = true, bmp = true, heic = true, tiff = true }

local function trim(s)
    return (s or ""):gsub("^%s+", ""):gsub("%s+$", "")
end

local function has_exec(name, api)
    if api and api.has_exec then return api.has_exec(name) end
    return api.exec({"sh", "-c", 'command -v -- "$1" >/dev/null 2>&1', "_", name}) ~= nil
end

local function env_get(env, key)
    if env then return env[key] end
    return os.getenv(key)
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

local function is_gnome(env)
    local raw = env_get(env, "XDG_CURRENT_DESKTOP") or ""
    for part in raw:gmatch("[^:]+") do
        if trim(part):lower() == "gnome" then return true end
    end
    return false
end

local function is_image(path)
    if type(path) ~= "string" then return false end
    local ext = path:match("%.([A-Za-z0-9]+)$")
    return ext ~= nil and EXTS[ext:lower()] == true
end

local function valid_path(path)
    return type(path) == "string"
        and path ~= ""
        and path:sub(1, 1) == "/"
        and not path:find("[%c]")
        and is_image(path)
end

local function expand_home(path, env)
    local home = env_get(env, "HOME") or ""
    if path:sub(1, 2) == "~/" and home ~= "" then
        return home .. path:sub(2)
    end
    return path
end

local function file_exists(path)
    local f = io.open(path, "r")
    if f then f:close(); return true end
    return false
end

local function wallpaper_dirs(api, env)
    local dirs = {}
    local from_env = env_get(env, "RAYMARCH_WALLPAPER_DIRS")
    if from_env and from_env ~= "" then
        for d in from_env:gmatch("[^:]+") do
            local t = expand_home(trim(d), env)
            if t ~= "" then dirs[#dirs + 1] = t end
        end
        if #dirs > 0 then return dirs end
    end
    local home = env_get(env, "HOME") or ""
    local xdg_cfg = env_get(env, "XDG_CONFIG_HOME")
    if not xdg_cfg or xdg_cfg == "" then xdg_cfg = home .. "/.config" end
    local conf = io.open(xdg_cfg .. "/raymarch/wallpapers.conf", "r")
    if conf then
        for line in conf:lines() do
            local t = expand_home(trim(line), env)
            if t ~= "" and not t:match("^#") then dirs[#dirs + 1] = t end
        end
        conf:close()
        if #dirs > 0 then return dirs end
    end
    if home ~= "" then
        dirs[#dirs + 1] = home .. "/Pictures/Wallpapers"
        dirs[#dirs + 1] = home .. "/Pictures"
    end
    if is_macos(api) then
        dirs[#dirs + 1] = "/System/Library/Wallpapers"
        dirs[#dirs + 1] = "/Library/Desktop Pictures"
    else
        dirs[#dirs + 1] = "/usr/share/wallpapers"
    end
    return dirs
end

local function scan_wallpapers(api, env)
    local dirs = wallpaper_dirs(api, env)
    local argv = {
        "sh", "-c",
        'for d in "$@"; do [ -d "$d" ] && find "$d" -maxdepth 4 -type f \\( -iname "*.png" -o -iname "*.jpg" -o -iname "*.jpeg" -o -iname "*.webp" -o -iname "*.bmp" -o -iname "*.heic" -o -iname "*.tiff" \\); done; true',
        "_",
    }
    for _, d in ipairs(dirs) do argv[#argv + 1] = d end
    local raw = api.exec(argv) or ""
    local files, seen = {}, {}
    for line in raw:gmatch("[^\r\n]+") do
        if valid_path(line) and not seen[line] then
            seen[line] = true
            files[#files + 1] = line
        end
    end
    table.sort(files, function(a, b)
        local ba = (a:match("([^/]+)$") or a):lower()
        local bb = (b:match("([^/]+)$") or b):lower()
        if ba ~= bb then return ba < bb end
        return a < b
    end)
    return files
end

local function file_uri(path)
    return "file://" .. path:gsub("([^A-Za-z0-9_/%-%.~])", function(c)
        return string.format("%%%02X", c:byte())
    end)
end

local function build_apply_commands(path, api, env)
    if is_macos(api) then
        if not has_exec("osascript", api) then return nil, "osascript not found" end
        local escaped = path:gsub("\\", "\\\\"):gsub('"', '\\"')
        local script = 'tell application "System Events" to set picture of every desktop to POSIX file "' .. escaped .. '"'
        return { {"osascript", "-e", script} }
    end
    if is_kde(env) and has_exec("plasma-apply-wallpaperimage", api) then
        return { {"plasma-apply-wallpaperimage", "--", path} }
    end
    if is_gnome(env) and has_exec("gsettings", api) then
        local uri = file_uri(path)
        return {
            {"gsettings", "set", "org.gnome.desktop.background", "picture-uri", uri},
            {"gsettings", "set", "org.gnome.desktop.background", "picture-uri-dark", uri},
        }
    end
    if has_exec("swww", api) then
        return { {"swww", "img", "--", path} }
    end
    if has_exec("hyprctl", api) and (env_get(env, "HYPRLAND_INSTANCE_SIGNATURE") or "") ~= "" then
        return { {"hyprctl", "hyprpaper", "reload", "," .. path} }
    end
    if has_exec("feh", api) then
        return { {"feh", "--bg-fill", "--", path} }
    end
    if has_exec("plasma-apply-wallpaperimage", api) then
        return { {"plasma-apply-wallpaperimage", "--", path} }
    end
    return nil, "No wallpaper backend found (need plasma-apply-wallpaperimage, gsettings, swww, hyprctl, feh, or osascript)"
end

local function apply_wallpaper(path, api, env)
    assert(valid_path(path), "Invalid image path (must be an absolute path to a supported image)")
    assert(file_exists(path), "Wallpaper file not found: " .. path)
    local cmds, err = build_apply_commands(path, api, env)
    assert(cmds, err)
    for _, argv in ipairs(cmds) do
        local out, exec_err = api.exec(argv)
        assert(out ~= nil, exec_err or ("Failed to run " .. argv[1]))
    end
    return "Wallpaper set: " .. (path:match("([^/]+)$") or path)
end

local function list_wallpapers(query, api, env)
    local q_raw = trim(query)
    local q = q_raw:lower()
    local rows = {}

    local direct = expand_home(q_raw, env)
    if valid_path(direct) and file_exists(direct) then
        local name = direct:match("([^/]+)$") or direct
        rows[#rows + 1] = {
            title = "Set: " .. name,
            detail = direct,
            symbol = "photo",
            actions = { { title = "Set Wallpaper", command = "plugin:wallpaper:set", query = direct } },
        }
    end

    local files = scan_wallpapers(api, env)
    local count = #rows
    for _, path in ipairs(files) do
        local name = path:match("([^/]+)$") or path
        if path ~= direct and (q == "" or name:lower():find(q, 1, true) or path:lower():find(q, 1, true)) then
            rows[#rows + 1] = {
                title = name,
                detail = path,
                symbol = "photo",
                actions = {
                    { title = "Set Wallpaper", command = "plugin:wallpaper:set", query = path },
                    { title = "Copy Path", copy = path },
                },
            }
            count = count + 1
            if count >= 100 then break end
        end
    end
    return rows
end

local function set_random(_, api, env)
    local files = scan_wallpapers(api, env)
    assert(#files > 0, "No wallpapers found in configured directories")
    math.randomseed(os.time() + (#files * 31))
    local pick = files[math.random(1, #files)]
    return apply_wallpaper(pick, api, env)
end

return {
    list = list_wallpapers,
    set = function(q, api, env) return apply_wallpaper(expand_home(trim(q), env), api, env) end,
    random = set_random,
    _internal = {
        valid_path = valid_path,
        file_uri = file_uri,
        wallpaper_dirs = wallpaper_dirs,
        build_apply_commands = build_apply_commands,
    },
}
