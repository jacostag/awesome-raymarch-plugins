--[[raymarch
name = "Windows"
description = "Switch open windows and virtual desktops/workspaces"
symbol = "macwindow"

[commands.list]
name = "Windows: Switch Window"
description = "List and focus open windows"
output = "items"

[commands.focus]
name = "Windows: Focus"
output = "hide"
hidden = true

[commands.workspaces]
name = "Windows: Switch Workspace"
description = "List and switch virtual desktops or workspaces"
output = "items"

[commands.switch_workspace]
name = "Windows: Switch Workspace ID"
output = "hide"
hidden = true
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

local function valid_id(id)
    return type(id) == "string"
        and id ~= ""
        and not id:match("^%-")
        and id:match("^[A-Za-z0-9_.:%-]+$") ~= nil
end

local function parse_wmctrl_windows(raw)
    local out = {}
    for line in (raw or ""):gmatch("[^\r\n]+") do
        local wid, desk, cls, host, title = line:match("^(0x%x+)%s+(%-?%d+)%s+(%S+)%s+(%S+)%s*(.*)$")
        if wid then
            title = trim(title)
            out[#out + 1] = {
                id = "wmctrl:" .. wid,
                title = title ~= "" and title or cls,
                detail = cls .. " · Desktop " .. desk,
            }
        end
    end
    return out
end

local function parse_wmctrl_workspaces(raw)
    local out = {}
    for line in (raw or ""):gmatch("[^\r\n]+") do
        local idx, star, name = line:match("^(%d+)%s+([%-%*])%s+.-%s+([^%s].*)$")
        if idx then
            out[#out + 1] = {
                id = "wmctrl:" .. idx,
                title = (star == "*" and "● " or "") .. trim(name),
                detail = (star == "*" and "Active workspace" or "Workspace") .. " " .. tostring(tonumber(idx) + 1),
            }
        end
    end
    return out
end

local function parse_hypr_clients(raw)
    local out = {}
    for block in (raw or ""):gmatch("%b{}") do
        local addr = block:match('"address"%s*:%s*"(0x%x+)"')
        local title = block:match('"title"%s*:%s*"([^"]*)"')
        local cls = block:match('"class"%s*:%s*"([^"]*)"')
        if addr then
            out[#out + 1] = {
                id = "hypr:" .. addr,
                title = (title and title ~= "") and title or (cls or addr),
                detail = (cls or "Window") .. " · " .. addr,
            }
        end
    end
    return out
end

local function list_windows(query, api)
    local q = trim(query):lower()
    local items = {}

    if is_macos(api) then
        if has_exec("yabai", api) then
            local raw = api.exec({"yabai", "-m", "query", "--windows"}) or ""
            for block in raw:gmatch("%b{}") do
                local id = block:match('"id"%s*:%s*(%d+)')
                local app = block:match('"app"%s*:%s*"([^"]*)"')
                local title = block:match('"title"%s*:%s*"([^"]*)"')
                if id then
                    items[#items + 1] = {
                        id = "yabai:" .. id,
                        title = (title and title ~= "") and title or (app or ("Window " .. id)),
                        detail = app or "macOS window",
                    }
                end
            end
        elseif has_exec("osascript", api) then
            local script = 'tell application "System Events" to get name of every process whose visible is true'
            local raw = api.exec({"osascript", "-e", script}) or ""
            for app in raw:gmatch("[^,]+") do
                local name = trim(app)
                if name ~= "" then
                    items[#items + 1] = { id = "osa:" .. name, title = name, detail = "Running app" }
                end
            end
        end
    elseif has_exec("hyprctl", api) and os.getenv("HYPRLAND_INSTANCE_SIGNATURE") then
        items = parse_hypr_clients(api.exec({"hyprctl", "clients", "-j"}) or "")
    elseif has_exec("swaymsg", api) and os.getenv("SWAYSOCK") then
        local raw = api.exec({"swaymsg", "-t", "get_tree"}) or ""
        for id, name in raw:gmatch('"id"%s*:%s*(%d+).-"name"%s*:%s*"([^"]+)"') do
            if name ~= "root" and not name:match("^__") then
                items[#items + 1] = { id = "sway:" .. id, title = name, detail = "Sway window #" .. id }
            end
        end
    elseif has_exec("wmctrl", api) then
        items = parse_wmctrl_windows(api.exec({"wmctrl", "-l", "-x"}) or "")
    elseif has_exec("qdbus6", api) then
        local cur = trim(api.exec({"qdbus6", "org.kde.KWin", "/KWin", "currentDesktop"}))
        if cur ~= "" then
            items[#items + 1] = {
                id = "kwin-ws:" .. cur,
                title = "KDE Plasma (Desktop " .. cur .. ")",
                detail = "Install kdotool or wmctrl for per-window listing on KWin Wayland",
            }
        end
    end

    if #items == 0 then
        return {
            {
                title = "No window backend detected",
                detail = "Supports KWin (qdbus6/kdotool), Hyprland, Sway, wmctrl, or macOS yabai/osascript",
                symbol = "macwindow",
            },
        }
    end

    local rows = {}
    for _, w in ipairs(items) do
        if q == "" or w.title:lower():find(q, 1, true) or w.detail:lower():find(q, 1, true) then
            rows[#rows + 1] = {
                title = w.title,
                detail = w.detail,
                symbol = "macwindow",
                actions = { { title = "Focus", command = "plugin:window:focus", query = w.id } },
            }
        end
    end
    return rows
end

local function list_workspaces(query, api)
    local q = trim(query):lower()
    local items = {}

    if has_exec("qdbus6", api) then
        local cur = trim(api.exec({"qdbus6", "org.kde.KWin", "/KWin", "currentDesktop"}))
        if cur:match("^%d+$") then
            for i = 1, 8 do
                local active = tostring(i) == cur
                items[#items + 1] = {
                    id = "kwin:" .. tostring(i),
                    title = (active and "● " or "") .. "Desktop " .. tostring(i),
                    detail = active and "Active KDE virtual desktop" or "Switch to KDE desktop " .. tostring(i),
                }
            end
        end
    elseif has_exec("wmctrl", api) then
        items = parse_wmctrl_workspaces(api.exec({"wmctrl", "-d"}) or "")
    elseif has_exec("hyprctl", api) and os.getenv("HYPRLAND_INSTANCE_SIGNATURE") then
        local raw = api.exec({"hyprctl", "workspaces", "-j"}) or ""
        for id in raw:gmatch('"id"%s*:%s*(%d+)') do
            items[#items + 1] = { id = "hypr:" .. id, title = "Workspace " .. id, detail = "Hyprland workspace" }
        end
    elseif has_exec("swaymsg", api) and os.getenv("SWAYSOCK") then
        local raw = api.exec({"swaymsg", "-t", "get_workspaces"}) or ""
        for name in raw:gmatch('"name"%s*:%s*"([^"]+)"') do
            items[#items + 1] = { id = "sway:" .. name, title = "Workspace " .. name, detail = "Sway workspace" }
        end
    end

    local rows = {}
    for _, ws in ipairs(items) do
        if q == "" or ws.title:lower():find(q, 1, true) or ws.detail:lower():find(q, 1, true) then
            rows[#rows + 1] = {
                title = ws.title,
                detail = ws.detail,
                symbol = "square.grid.2x2",
                actions = { { title = "Switch", command = "plugin:window:switch_workspace", query = ws.id } },
            }
        end
    end
    return rows
end

local function focus_window(query, api)
    local raw = trim(query)
    local kind, id = raw:match("^([a-z%-]+):(.+)$")
    assert(kind and id and id ~= "" and not id:find("[%c]"), "Invalid window target")
    if kind == "wmctrl" then
        assert(id:match("^0x%x+$"), "Invalid wmctrl window id")
        api.exec({"wmctrl", "-ia", id})
    elseif kind == "hypr" then
        assert(id:match("^0x%x+$"), "Invalid Hyprland window address")
        api.exec({"hyprctl", "dispatch", "focuswindow", "address:" .. id})
    elseif kind == "sway" then
        assert(id:match("^%d+$"), "Invalid Sway con_id")
        api.exec({"swaymsg", "[con_id=" .. id .. "]", "focus"})
    elseif kind == "yabai" then
        assert(id:match("^%d+$"), "Invalid yabai window id")
        api.exec({"yabai", "-m", "window", "--focus", id})
    elseif kind == "osa" then
        assert(not id:find('"'), "Invalid app name")
        api.exec({"osascript", "-e", 'tell application "' .. id .. '" to activate'})
    elseif kind == "kwin-ws" then
        assert(id:match("^%d+$"), "Invalid desktop number")
        api.exec({"qdbus6", "org.kde.KWin", "/KWin", "setCurrentDesktop", id})
    else
        error("Unsupported window backend: " .. kind)
    end
    return ""
end

local function switch_workspace(query, api)
    local raw = trim(query)
    local kind, id = raw:match("^([a-z]+):(.+)$")
    assert(kind and valid_id(id), "Invalid workspace target")
    if kind == "kwin" then
        assert(id:match("^%d+$"), "Invalid desktop number")
        api.exec({"qdbus6", "org.kde.KWin", "/KWin", "setCurrentDesktop", id})
    elseif kind == "wmctrl" then
        assert(id:match("^%d+$"), "Invalid desktop index")
        api.exec({"wmctrl", "-s", id})
    elseif kind == "hypr" then
        assert(id:match("^%d+$"), "Invalid Hyprland workspace")
        api.exec({"hyprctl", "dispatch", "workspace", id})
    elseif kind == "sway" then
        api.exec({"swaymsg", "workspace", "--", id})
    else
        error("Unsupported workspace backend: " .. kind)
    end
    return ""
end

return {
    list = list_windows,
    focus = focus_window,
    workspaces = list_workspaces,
    switch_workspace = switch_workspace,
    _internal = {
        parse_wmctrl_windows = parse_wmctrl_windows,
        parse_wmctrl_workspaces = parse_wmctrl_workspaces,
        parse_hypr_clients = parse_hypr_clients,
    },
}
