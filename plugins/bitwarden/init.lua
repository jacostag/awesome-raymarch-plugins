--[[raymarch
name = "Bitwarden"
description = "List Bitwarden items and copy username or password via bw CLI"
symbol = "lock.shield"

[commands.list]
name = "Bitwarden: Items"
description = "Search Bitwarden items (copy username or password on demand)"
output = "items"

[commands.copy_username]
name = "Bitwarden: Copy Username"
output = "notify"
hidden = true

[commands.copy_password]
name = "Bitwarden: Copy Password"
output = "notify"
hidden = true

[commands.open_unlock]
name = "Bitwarden: Unlock / Log In"
description = "Open a terminal to run bw login or bw unlock"
output = "hide"
hidden = true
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

local function session_file(api, env)
    local xdg = env_get(env, "XDG_CONFIG_HOME")
    if xdg and xdg ~= "" then return xdg .. "/raymarch/bw-session" end
    local home = env_get(env, "HOME") or ""
    if is_macos(api) then return home .. "/Library/Application Support/raymarch/bw-session" end
    return home .. "/.config/raymarch/bw-session"
end

local function read_session(api, env)
    local tok = trim(env_get(env, "BW_SESSION"))
    if tok ~= "" then return tok end
    local f = io.open(session_file(api, env), "r")
    if not f then return nil end
    local raw = trim(f:read("a"))
    f:close()
    if raw ~= "" and not raw:find("[%c]") then return raw end
    return nil
end

local function bw_argv(args, session)
    local argv = {"bw"}
    for _, a in ipairs(args) do argv[#argv + 1] = a end
    if session and session ~= "" then
        argv[#argv + 1] = "--session"
        argv[#argv + 1] = session
    end
    return argv
end

local function write_clipboard(text, api, env)
    if api and api.clipboard and api.clipboard.write then
        assert(api.clipboard.write(text), "Failed to write to clipboard")
        return
    end
    local cmd = is_macos(api) and "pbcopy"
        or ((env_get(env, "WAYLAND_DISPLAY") or "") ~= "" and "wl-copy" or "xclip -selection clipboard")
    local h = assert(io.popen(cmd, "w"), "Failed to open clipboard command: " .. cmd)
    assert(h:write(text))
    assert(h:close(), "Clipboard command failed: " .. cmd)
end

local function build_item_rows(items, query)
    local q = trim(query):lower()
    local rows = {}
    for _, item in ipairs(items or {}) do
        local id = item.id
        local name = item.name or ""
        if valid_id(id) and name ~= "" and item.type == 1 then
            local uris = (type(item.login) == "table" and type(item.login.uris) == "table") and item.login.uris or {}
            local first_uri = (uris[1] and type(uris[1].uri) == "string") and uris[1].uri or ""
            local detail = first_uri ~= "" and first_uri or "login"
            if q == "" or name:lower():find(q, 1, true) or detail:lower():find(q, 1, true) then
                -- Never embed credentials in list output; actions pass only the item ID.
                rows[#rows + 1] = {
                    title = name,
                    detail = detail,
                    symbol = "lock.shield",
                    actions = {
                        { title = "Copy Password", command = "plugin:bitwarden:copy_password", query = id },
                        { title = "Copy Username", command = "plugin:bitwarden:copy_username", query = id },
                    },
                }
            end
        end
    end
    table.sort(rows, function(a, b) return a.title:lower() < b.title:lower() end)
    return rows
end

local function list_items(query, api, env)
    if not has_exec("bw", api) then
        return { {
            title = "Bitwarden CLI (bw) not found",
            detail = "Install @bitwarden/cli and run bw login",
            symbol = "lock.shield",
        } }
    end
    local session = read_session(api, env)
    local status_raw = api.exec(bw_argv({"status"}, session))
    local ok, st = pcall(decode_json, status_raw or "")
    local state = (ok and type(st) == "table" and st.status) or "locked"
    if state == "unauthenticated" then
        return { {
            title = "Log in to Bitwarden",
            detail = "Run bw login in a terminal to authenticate",
            symbol = "lock",
            actions = { { title = "Open Terminal (bw login)", command = "plugin:bitwarden:open_unlock", query = "login" } },
        } }
    end
    if state ~= "unlocked" then
        return { {
            title = "Unlock Bitwarden",
            detail = "Run bw unlock in a terminal (saves session to bw-session with mode 600)",
            symbol = "lock",
            actions = { { title = "Open Terminal (bw unlock)", command = "plugin:bitwarden:open_unlock", query = "unlock" } },
        } }
    end
    local raw, err = api.exec(bw_argv({"list", "items"}, session))
    assert(raw and trim(raw) ~= "", err or "Failed to list Bitwarden items")
    local ok_list, items = pcall(decode_json, raw)
    assert(ok_list and type(items) == "table", "Failed to parse `bw list items` output")
    return build_item_rows(items, query)
end

local function copy_secret(query, api, kind, env)
    local id = trim(query)
    assert(valid_id(id), "Invalid Bitwarden item ID")
    local session = read_session(api, env)
    local argv = bw_argv({"get", "item"}, session)
    argv[#argv + 1] = "--"
    argv[#argv + 1] = id
    local raw, err = api.exec(argv)
    assert(raw and raw ~= "", err or "Failed to fetch Bitwarden item")
    local item = decode_json(raw)
    local login = type(item) == "table" and item.login or nil
    local value = type(login) == "table" and login[kind] or nil
    assert(type(value) == "string" and value ~= "", "No " .. kind .. " found on item")
    write_clipboard(value, api, env)
    return "Copied " .. kind .. " for " .. (item.name or id)
end

local function open_unlock(query, api, env)
    local mode = trim(query) == "login" and "login" or "unlock"
    local sf = session_file(api, env)
    local qsf = "'" .. sf:gsub("'", "'\\''") .. "'"
    local qdir = "'" .. (sf:match("^(.*)/[^/]+$") or "."):gsub("'", "'\\''") .. "'"
    local cmd_str = mode == "login"
        and ("bw login && echo && echo 'Now run Unlock Bitwarden in Raymarch'; echo 'Press Enter to close'; read -r _")
        or ("mkdir -p -- " .. qdir .. " && umask 077 && bw unlock --raw > " .. qsf .. " && chmod 600 -- " .. qsf
            .. " && echo 'Unlocked.' || rm -f -- " .. qsf .. "; echo 'Press Enter to close'; read -r _")
    if is_macos(api) then
        local escaped = cmd_str:gsub("\\", "\\\\"):gsub('"', '\\"')
        assert(api.exec({"osascript", "-e", 'tell application "Terminal" to do script "' .. escaped .. '"'}), "Failed to open Terminal")
        return ""
    end
    local terms = {
        { "konsole", "-e", "sh", "-c", cmd_str },
        { "alacritty", "-e", "sh", "-c", cmd_str },
        { "kitty", "sh", "-c", cmd_str },
        { "wezterm", "start", "--", "sh", "-c", cmd_str },
        { "ghostty", "-e", "sh", "-c", cmd_str },
        { "xterm", "-e", "sh", "-c", cmd_str },
    }
    for _, argv in ipairs(terms) do
        if has_exec(argv[1], api) then
            local parts = {}
            for i, a in ipairs(argv) do parts[i] = "'" .. a:gsub("'", "'\\''") .. "'" end
            local has_setsid = has_exec("setsid", api)
            local shell = has_setsid
                and ("setsid -f " .. table.concat(parts, " ") .. " </dev/null >/dev/null 2>&1")
                or ("nohup " .. table.concat(parts, " ") .. " </dev/null >/dev/null 2>&1 &")
            assert(os.execute(shell), "Failed to launch terminal")
            return ""
        end
    end
    error("No terminal emulator found to run `bw " .. mode .. "`")
end

return {
    list = list_items,
    copy_username = function(q, api, env) return copy_secret(q, api, "username", env) end,
    copy_password = function(q, api, env) return copy_secret(q, api, "password", env) end,
    open_unlock = open_unlock,
    _internal = {
        valid_id = valid_id,
        build_item_rows = build_item_rows,
        decode_json = decode_json,
        bw_argv = bw_argv,
    },
}
