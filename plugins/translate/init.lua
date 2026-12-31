--[[raymarch
name = "Translate"
description = "Translate text via Google Translate (supports inline lang: text)"
symbol = "globe"

[commands.translate]
name = "Translate: Text"
description = "Translate text (e.g. 'es: hello' or 'en>fr hello')"
argument = "Text"
output = "items"
]]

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

local function url_encode(s)
    return (s:gsub("[^A-Za-z0-9%-_%.~]", function(c)
        return string.format("%%%02X", c:byte())
    end))
end

local function default_target(env)
    local home = env_get(env, "HOME") or ""
    local xdg = env_get(env, "XDG_CONFIG_HOME")
    if not xdg or xdg == "" then xdg = home .. "/.config" end
    local f = io.open(xdg .. "/raymarch/translate.conf", "r")
    if f then
        local val = trim(f:read("l") or ""):lower()
        f:close()
        if val:match("^[a-z][a-z%-]*$") then return val end
    end
    return "en"
end

local function parse_query(query, fallback_tl)
    local q = trim(query)
    if q == "" then return nil end
    local sl, tl, text = q:match("^([A-Za-z][A-Za-z%-]*)%s*>%s*([A-Za-z][A-Za-z%-]*)%s+(.+)$")
    if sl and tl and text then
        return sl:lower(), tl:lower(), trim(text)
    end
    local target, rest = q:match("^([A-Za-z][A-Za-z%-]*):%s*(.+)$")
    if target and rest and #target <= 5 then
        return "auto", target:lower(), trim(rest)
    end
    return "auto", fallback_tl or "en", q
end

local function decode_json_string(s)
    return (s:gsub('\\(["\\/bfnrt])', {
        ['"'] = '"', ['\\'] = '\\', ['/'] = '/',
        b = '\b', f = '\f', n = '\n', r = '\r', t = '\t',
    }))
end

local function parse_response(raw)
    if not raw or raw == "" then return nil, nil end
    local first_arr = raw:match("^%s*%[%s*(%b[])")
    if not first_arr then return nil, nil end
    local parts = {}
    for seg in first_arr:gmatch("%b[]") do
        local chunk
        local i = seg:find('"', 2)
        if i then
            local j = i + 1
            local buf = {}
            while j <= #seg do
                local ch = seg:sub(j, j)
                if ch == "\\" and j < #seg then
                    buf[#buf + 1] = ch .. seg:sub(j + 1, j + 1)
                    j = j + 2
                elseif ch == '"' then
                    break
                else
                    buf[#buf + 1] = ch
                    j = j + 1
                end
            end
            chunk = table.concat(buf)
        end
        if chunk then parts[#parts + 1] = decode_json_string(chunk) end
    end
    local translated = table.concat(parts, "")
    local detected = raw:match('%]%s*,%s*null%s*,%s*"([a-zA-Z%-]+)"')
    if translated == "" then return nil, nil end
    return translated, detected
end

local function translate_cmd(query, api, env)
    local sl, tl, text = parse_query(query, default_target(env))
    assert(text and text ~= "", "Enter text to translate (e.g. 'es: hello' or 'en>fr hello')")
    local browser_url = string.format(
        "https://translate.google.com/?sl=%s&tl=%s&text=%s&op=translate",
        url_encode(sl), url_encode(tl), url_encode(text)
    )
    if not has_exec("curl", api) then
        return {
            {
                title = "Open in Google Translate",
                detail = sl .. " → " .. tl .. " (install curl for inline results)",
                symbol = "globe",
                url = browser_url,
                actions = { { title = "Open in Browser", url = browser_url } },
            },
        }
    end
    local api_url = string.format(
        "https://translate.googleapis.com/translate_a/single?client=gtx&sl=%s&tl=%s&dt=t&q=%s",
        url_encode(sl), url_encode(tl), url_encode(text)
    )
    local raw = api.exec({"curl", "-fsSL", "--max-time", "5", "--max-filesize", "1048576", "--", api_url})
    local translated, detected = parse_response(raw)
    if not translated then
        return {
            {
                title = "Translation unavailable — open in browser",
                detail = sl .. " → " .. tl .. " · " .. text,
                symbol = "globe",
                url = browser_url,
                actions = { { title = "Open in Browser", url = browser_url } },
            },
        }
    end
    local pair = (detected or sl) .. " → " .. tl
    return {
        {
            title = translated,
            detail = pair .. " · " .. text,
            symbol = "globe",
            actions = {
                { title = "Copy Translation", copy = translated },
                { title = "Open in Google Translate", url = browser_url },
            },
        },
    }
end

return {
    translate = translate_cmd,
    _internal = {
        parse_query = parse_query,
        parse_response = parse_response,
        url_encode = url_encode,
    },
}
