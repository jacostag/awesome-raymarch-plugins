--[[raymarch
name = "Bookmarks"
description = "Search and open browser bookmarks (Chrome, Brave, Chromium, Firefox, Zen)"
symbol = "bookmark"

[commands.list]
name = "Bookmarks: Search"
description = "Search bookmarks across installed browsers"
output = "items"

[commands.history]
name = "Bookmarks: History"
description = "Search recent browser history across installed browsers"
output = "items"

[commands.tabs]
name = "Bookmarks: Open Tabs"
description = "List open browser tabs (macOS AppleScript or Chromium CDP)"
output = "items"

[commands.open]
name = "Bookmarks: Open"
output = "hide"
hidden = true
]]

local MAX_ITEMS = 2000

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

local function valid_url(url)
    return type(url) == "string"
        and (url:match("^https?://[^%s%c]+$") ~= nil)
end

local function shell_quote(s)
    return "'" .. s:gsub("'", "'\\''") .. "'"
end

-- Minimal stdlib-only JSON decoder (same pattern as plugins/taskwarrior/init.lua).
local function decode_json(src)
    local pos, len = 1, #src
    local function skip_ws() pos = src:find("[^ \t\r\n]", pos) or (len + 1) end
    local function fail(msg) error("invalid JSON at " .. pos .. ": " .. msg) end
    local function parse_string()
        pos = pos + 1
        local out = {}
        while pos <= len do
            local ch = src:sub(pos, pos)
            if ch == '"' then
                pos = pos + 1
                return table.concat(out)
            elseif ch == "\\" then
                pos = pos + 1
                local esc = src:sub(pos, pos)
                pos = pos + 1
                if esc == "u" then
                    local hex = src:sub(pos, pos + 3)
                    local code = tonumber(hex, 16)
                    if not code or #hex ~= 4 then fail("bad unicode escape") end
                    pos = pos + 4
                    if code >= 0xD800 and code <= 0xDBFF and src:sub(pos, pos + 1) == "\\u" then
                        local low = tonumber(src:sub(pos + 2, pos + 5), 16)
                        if low and low >= 0xDC00 and low <= 0xDFFF then
                            code = 0x10000 + (code - 0xD800) * 0x400 + (low - 0xDC00)
                            pos = pos + 6
                        end
                    end
                    out[#out + 1] = utf8.char(code)
                else
                    local map = {['"'] = '"', ['\\'] = '\\', ['/'] = '/', b = '\b', f = '\f', n = '\n', r = '\r', t = '\t'}
                    if not map[esc] then fail("bad escape \\" .. esc) end
                    out[#out + 1] = map[esc]
                end
            else
                local next_special = src:find('["\\]', pos) or (len + 1)
                out[#out + 1] = src:sub(pos, next_special - 1)
                pos = next_special
            end
        end
        fail("unterminated string")
    end
    local parse_value
    local function parse_array()
        pos = pos + 1
        local arr = {}
        skip_ws()
        if src:sub(pos, pos) == "]" then pos = pos + 1; return arr end
        while true do
            arr[#arr + 1] = parse_value()
            skip_ws()
            local ch = src:sub(pos, pos)
            if ch == "]" then pos = pos + 1; return arr end
            if ch ~= "," then fail("expected ',' or ']'") end
            pos = pos + 1
            skip_ws()
        end
    end
    local function parse_object()
        pos = pos + 1
        local obj = {}
        skip_ws()
        if src:sub(pos, pos) == "}" then pos = pos + 1; return obj end
        while true do
            if src:sub(pos, pos) ~= '"' then fail("expected string key") end
            local key = parse_string()
            skip_ws()
            if src:sub(pos, pos) ~= ":" then fail("expected ':'") end
            pos = pos + 1
            skip_ws()
            obj[key] = parse_value()
            skip_ws()
            local ch = src:sub(pos, pos)
            if ch == "}" then pos = pos + 1; return obj end
            if ch ~= "," then fail("expected ',' or '}'") end
            pos = pos + 1
            skip_ws()
        end
    end
    parse_value = function()
        skip_ws()
        local ch = src:sub(pos, pos)
        if ch == '"' then return parse_string()
        elseif ch == "[" then return parse_array()
        elseif ch == "{" then return parse_object()
        elseif src:sub(pos, pos + 3) == "true" then pos = pos + 4; return true
        elseif src:sub(pos, pos + 4) == "false" then pos = pos + 5; return false
        elseif src:sub(pos, pos + 3) == "null" then pos = pos + 4; return nil
        else
            local num = src:match("^-?%d+%.?%d*[eE]?[+-]?%d*", pos)
            if not num or num == "" then fail("unexpected token") end
            local val = tonumber(num)
            if val == nil then fail("invalid number") end
            pos = pos + #num
            return val
        end
    end
    local result = parse_value()
    skip_ws()
    if pos <= len then fail("trailing content") end
    return result
end

local function parse_chromium_json(raw, browser)
    local out = {}
    local ok, data = pcall(decode_json, raw or "")
    if not ok or type(data) ~= "table" or type(data.roots) ~= "table" then return out end
    local function walk(node)
        if type(node) ~= "table" then return end
        if node.type == "url" and valid_url(node.url) then
            local title = trim(node.name)
            out[#out + 1] = {
                title = title ~= "" and title or node.url,
                url = node.url,
                browser = browser or "Browser",
            }
        elseif type(node.children) == "table" then
            for _, child in ipairs(node.children) do walk(child) end
        end
    end
    for _, root in pairs(data.roots) do walk(root) end
    return out
end

local function parse_firefox_tsv(raw, browser)
    local out = {}
    for line in (raw or ""):gmatch("[^\r\n]+") do
        local title, url = line:match("^([^\t]*)\t(.*)$")
        if url and valid_url(trim(url)) then
            url = trim(url)
            title = trim(title)
            out[#out + 1] = {
                title = title ~= "" and title or url,
                url = url,
                browser = browser or "Firefox",
            }
        end
    end
    return out
end

local function read_file(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local raw = f:read("a")
    f:close()
    return raw
end

local function browser_sources(api, env)
    local home = env_get(env, "HOME") or ""
    if home == "" then return {}, {} end
    local xdg = env_get(env, "XDG_CONFIG_HOME")
    if not xdg or xdg == "" then xdg = home .. "/.config" end
    if is_macos(api) then
        local sup = home .. "/Library/Application Support"
        return {
            { name = "Chrome",   dir = sup .. "/Google/Chrome" },
            { name = "Brave",    dir = sup .. "/BraveSoftware/Brave-Browser" },
            { name = "Chromium", dir = sup .. "/Chromium" },
        }, {
            { name = "Firefox", dir = sup .. "/Firefox/Profiles" },
            { name = "Zen",     dir = sup .. "/zen/Profiles" },
        }
    end
    return {
        { name = "Chrome",   dir = xdg .. "/google-chrome" },
        { name = "Brave",    dir = xdg .. "/BraveSoftware/Brave-Browser" },
        { name = "Chromium", dir = xdg .. "/chromium" },
    }, {
        { name = "Firefox", dir = home .. "/.mozilla/firefox" },
        { name = "Zen",     dir = home .. "/.zen" },
    }
end

local function load_bookmarks(api, env)
    local chrom_dirs, ff_dirs = browser_sources(api, env)
    local items, seen = {}, {}
    local function add_all(list)
        for _, bm in ipairs(list) do
            if not seen[bm.url] then
                seen[bm.url] = true
                items[#items + 1] = bm
            end
        end
    end

    for _, src in ipairs(chrom_dirs) do
        local raw = api.exec({"sh", "-c", '[ -d "$1" ] && find "$1" -maxdepth 2 -type f -name Bookmarks; true', "_", src.dir}) or ""
        for file in raw:gmatch("[^\r\n]+") do
            local content = read_file(file)
            if content then add_all(parse_chromium_json(content, src.name)) end
        end
    end

    if has_exec("sqlite3", api) then
        for _, src in ipairs(ff_dirs) do
            local raw = api.exec({"sh", "-c", '[ -d "$1" ] && find "$1" -maxdepth 2 -type f -name places.sqlite; true', "_", src.dir}) or ""
            for db in raw:gmatch("[^\r\n]+") do
                -- Copy live SQLite DB (+ WAL/SHM) to a temp file so we never lock a running browser.
                local q_sql = "SELECT COALESCE(b.title,''), p.url FROM moz_bookmarks b JOIN moz_places p ON b.fk=p.id WHERE b.type=1 AND p.url LIKE 'http%' ORDER BY b.lastModified DESC LIMIT 500;"
                local sh = 'tmp=$(mktemp -d) || exit 1; trap \'rm -rf "$tmp"\' EXIT; '
                    .. 'cp -- "$1" "$tmp/places.sqlite" 2>/dev/null || exit 0; '
                    .. '[ -f "$1-wal" ] && cp -- "$1-wal" "$tmp/places.sqlite-wal" 2>/dev/null || true; '
                    .. '[ -f "$1-shm" ] && cp -- "$1-shm" "$tmp/places.sqlite-shm" 2>/dev/null || true; '
                    .. 'sqlite3 -readonly -separator "$(printf \'\\t\')" "$tmp/places.sqlite" "$2" 2>/dev/null || true'
                local tsv = api.exec({"sh", "-c", sh, "_", db, q_sql}) or ""
                add_all(parse_firefox_tsv(tsv, src.name))
            end
        end
    end

    table.sort(items, function(a, b) return a.title:lower() < b.title:lower() end)
    return items
end

local function list_bookmarks(query, api, env)
    local q = trim(query):lower()
    local items = load_bookmarks(api, env)
    local rows = {}
    for _, bm in ipairs(items) do
        if q == "" or bm.title:lower():find(q, 1, true) or bm.url:lower():find(q, 1, true) or bm.browser:lower():find(q, 1, true) then
            rows[#rows + 1] = {
                title = bm.title,
                detail = bm.browser .. " · " .. bm.url,
                symbol = "bookmark",
                actions = {
                    { title = "Open", command = "plugin:bookmarks:open", query = bm.url },
                    { title = "Copy URL", copy = bm.url },
                },
            }
            if #rows >= MAX_ITEMS then break end
        end
    end
    return rows
end

local function load_history(api, env)
    local chrom_dirs, ff_dirs = browser_sources(api, env)
    local items, seen = {}, {}
    local function add_all(list)
        for _, bm in ipairs(list) do
            if not seen[bm.url] then
                seen[bm.url] = true
                items[#items + 1] = bm
            end
        end
    end

    if has_exec("sqlite3", api) then
        local q_chrom = "SELECT COALESCE(title,''), url FROM urls WHERE url LIKE 'http%' ORDER BY last_visit_time DESC LIMIT 100;"
        for _, src in ipairs(chrom_dirs) do
            local raw = api.exec({"sh", "-c", '[ -d "$1" ] && find "$1" -maxdepth 2 -type f -name History; true', "_", src.dir}) or ""
            for db in raw:gmatch("[^\r\n]+") do
                local sh = 'tmp=$(mktemp -d) || exit 1; trap \'rm -rf "$tmp"\' EXIT; '
                    .. 'cp -- "$1" "$tmp/History" 2>/dev/null || exit 0; '
                    .. 'sqlite3 -readonly -separator "$(printf \'\\t\')" "$tmp/History" "$2" 2>/dev/null || true'
                local tsv = api.exec({"sh", "-c", sh, "_", db, q_chrom}) or ""
                add_all(parse_firefox_tsv(tsv, src.name))
            end
        end
        local q_ff = "SELECT COALESCE(title,''), url FROM moz_places WHERE url LIKE 'http%' AND last_visit_date IS NOT NULL ORDER BY last_visit_date DESC LIMIT 100;"
        for _, src in ipairs(ff_dirs) do
            local raw = api.exec({"sh", "-c", '[ -d "$1" ] && find "$1" -maxdepth 2 -type f -name places.sqlite; true', "_", src.dir}) or ""
            for db in raw:gmatch("[^\r\n]+") do
                local sh = 'tmp=$(mktemp -d) || exit 1; trap \'rm -rf "$tmp"\' EXIT; '
                    .. 'cp -- "$1" "$tmp/places.sqlite" 2>/dev/null || exit 0; '
                    .. '[ -f "$1-wal" ] && cp -- "$1-wal" "$tmp/places.sqlite-wal" 2>/dev/null || true; '
                    .. '[ -f "$1-shm" ] && cp -- "$1-shm" "$tmp/places.sqlite-shm" 2>/dev/null || true; '
                    .. 'sqlite3 -readonly -separator "$(printf \'\\t\')" "$tmp/places.sqlite" "$2" 2>/dev/null || true'
                local tsv = api.exec({"sh", "-c", sh, "_", db, q_ff}) or ""
                add_all(parse_firefox_tsv(tsv, src.name))
            end
        end
    end
    return items
end

local function list_history(query, api, env)
    local q = trim(query):lower()
    local rows = {}
    for _, bm in ipairs(load_history(api, env)) do
        if q == "" or bm.title:lower():find(q, 1, true) or bm.url:lower():find(q, 1, true) or bm.browser:lower():find(q, 1, true) then
            rows[#rows + 1] = {
                title = bm.title,
                detail = bm.browser .. " history · " .. bm.url,
                symbol = "clock",
                actions = {
                    { title = "Open", command = "plugin:bookmarks:open", query = bm.url },
                    { title = "Copy URL", copy = bm.url },
                },
            }
            if #rows >= MAX_ITEMS then break end
        end
    end
    return rows
end

local function parse_cdp_tabs(raw)
    local ok, data = pcall(decode_json, raw or "")
    if not ok or type(data) ~= "table" then return {} end
    local out = {}
    for _, t in ipairs(data) do
        if type(t) == "table" and t.type == "page" and valid_url(t.url) then
            local title = trim(t.title or "")
            out[#out + 1] = { title = title ~= "" and title or t.url, url = t.url, browser = "Chromium" }
        end
    end
    return out
end

local function list_tabs(query, api)
    local q = trim(query):lower()
    local items = {}
    if is_macos(api) and has_exec("osascript", api) then
        local script = [[
set out to ""
repeat with b in {"Google Chrome", "Brave Browser", "Chromium"}
  if application b is running then
    tell application b
      repeat with w in windows
        repeat with t in tabs of w
          set out to out & (title of t) & "\t" & (URL of t) & "\n"
        end repeat
      end repeat
    end tell
  end if
end repeat
return out]]
        local tsv = api.exec({"osascript", "-e", script}) or ""
        for _, t in ipairs(parse_firefox_tsv(tsv, "Browser")) do
            items[#items + 1] = t
        end
    elseif has_exec("curl", api) then
        local raw = api.exec({"curl", "-fsS", "--max-time", "2", "--max-filesize", "1048576", "--", "http://127.0.0.1:9222/json/list"}) or ""
        items = parse_cdp_tabs(raw)
    end
    if #items == 0 then
        return {
            {
                title = "No live tabs detected",
                detail = "Start Chromium/Chrome with --remote-debugging-port=9222 (or use macOS)",
                symbol = "macwindow",
                actions = {
                    { title = "Copy flag", copy = "--remote-debugging-port=9222" },
                },
            },
        }
    end
    local rows = {}
    for _, t in ipairs(items) do
        if q == "" or t.title:lower():find(q, 1, true) or t.url:lower():find(q, 1, true) then
            rows[#rows + 1] = {
                title = t.title,
                detail = t.browser .. " tab · " .. t.url,
                symbol = "macwindow",
                actions = {
                    { title = "Open", command = "plugin:bookmarks:open", query = t.url },
                    { title = "Copy URL", copy = t.url },
                },
            }
            if #rows >= MAX_ITEMS then break end
        end
    end
    return rows
end

local function open_url(query, api)
    local url = trim(query)
    assert(valid_url(url), "Invalid URL (only http/https supported)")
    local opener = is_macos(api) and "open" or "xdg-open"
    local has_setsid = has_exec("setsid", api)
    local cmd = has_setsid
        and ("setsid -f " .. opener .. " -- " .. shell_quote(url) .. " </dev/null >/dev/null 2>&1")
        or ("nohup " .. opener .. " -- " .. shell_quote(url) .. " </dev/null >/dev/null 2>&1 &")
    assert(os.execute(cmd), "Failed to open URL")
    return ""
end

return {
    list = list_bookmarks,
    history = list_history,
    tabs = list_tabs,
    open = open_url,
    _internal = {
        valid_url = valid_url,
        parse_chromium_json = parse_chromium_json,
        parse_firefox_tsv = parse_firefox_tsv,
        parse_cdp_tabs = parse_cdp_tabs,
    },
}
