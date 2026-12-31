--[[raymarch
name = "Teams"
description = "Quick-jump to Microsoft Teams chats, channels, calendar, and calls"
symbol = "video"

[commands.list]
name = "Teams: Quick-Jump"
description = "Jump to Microsoft Teams chats, channels, or quick actions"
output = "items"

[commands.open]
name = "Teams: Open"
output = "hide"
hidden = true
]]

local BUILTINS = {
    { title = "Open Teams",       detail = "Launch Microsoft Teams",     url = "msteams://" },
    { title = "Teams: Chat",      detail = "Jump to Teams chat",         url = "msteams://teams.microsoft.com/l/chat/0/0" },
    { title = "Teams: Calendar",  detail = "Open Teams calendar",        url = "https://teams.microsoft.com/_#/calendarv2" },
    { title = "Teams: Activity",  detail = "Open Teams activity feed",   url = "https://teams.microsoft.com/_#/activity" },
    { title = "Teams: Calls",     detail = "Open Teams calls",           url = "https://teams.microsoft.com/_#/calls" },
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

local function valid_url(url)
    return type(url) == "string"
        and (url:match("^msteams://[^%s%c]*$") ~= nil or url:match("^https?://[^%s%c]+$") ~= nil)
end

local function parse_conf(raw)
    local items = {}
    for line in (raw or ""):gmatch("[^\r\n]+") do
        local s = trim(line)
        if s ~= "" and not s:match("^#%s") and s:find("|", 1, true) then
            local title, url = s:match("^(.-)%s*|%s*(.+)$")
            if title and url and valid_url(trim(url)) then
                items[#items + 1] = { title = trim(title), url = trim(url), detail = "Favorite · " .. trim(url) }
            end
        end
    end
    return items
end

local function load_items(env)
    local home = env_get(env, "HOME") or ""
    local xdg = env_get(env, "XDG_CONFIG_HOME")
    if not xdg or xdg == "" then xdg = home .. "/.config" end
    local items = {}
    local f = io.open(xdg .. "/raymarch/teams.conf", "r")
    if f then
        for _, it in ipairs(parse_conf(f:read("a") or "")) do items[#items + 1] = it end
        f:close()
    end
    for _, b in ipairs(BUILTINS) do items[#items + 1] = b end
    return items
end

local function list_items(query, _, env)
    local q = trim(query):lower()
    local rows = {}
    for _, it in ipairs(load_items(env)) do
        if q == "" or it.title:lower():find(q, 1, true) or it.detail:lower():find(q, 1, true) then
            rows[#rows + 1] = {
                title = it.title,
                detail = it.detail,
                symbol = "video",
                actions = {
                    { title = "Open", command = "plugin:teams:open", query = it.url },
                    { title = "Copy Link", copy = it.url },
                },
            }
        end
    end
    return rows
end

local function open_url(query, api)
    local url = trim(query)
    assert(valid_url(url), "Invalid Teams URL (use msteams:// or https://)")
    local opener = is_macos(api) and "open" or "xdg-open"
    local has_setsid = has_exec("setsid", api)
    local cmd = has_setsid
        and ("setsid -f " .. opener .. " -- " .. shell_quote(url) .. " </dev/null >/dev/null 2>&1")
        or ("nohup " .. opener .. " -- " .. shell_quote(url) .. " </dev/null >/dev/null 2>&1 &")
    assert(os.execute(cmd), "Failed to open Teams link")
    return ""
end

return {
    list = list_items,
    open = open_url,
    _internal = { valid_url = valid_url, parse_conf = parse_conf },
}
