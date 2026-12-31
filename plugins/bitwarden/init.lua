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

local function bw_exec(args, api, env)
    local tok = trim(env_get(env, "BW_SESSION"))
    if tok ~= "" then
        local argv = {"bw"}
        for _, a in ipairs(args) do argv[#argv + 1] = a end
        return api.exec(argv)
    end
    local sf = session_file(api, env)
    local f = io.open(sf, "r")
    if f then
        f:close()
        -- Read session token inside sh from the 0600 file so it never appears on argv.
        local argv = {"sh", "-c", 'BW_SESSION=$(cat -- "$1") || exit 1; shift; export BW_SESSION; exec bw "$@"', "_", sf}
        for _, a in ipairs(args) do argv[#argv + 1] = a end
        return api.exec(argv)
    end
    local argv = {"bw"}
    for _, a in ipairs(args) do argv[#argv + 1] = a end
    return api.exec(argv)
end

local function schedule_clipboard_clear(api, env)
    local script
    if is_macos(api) then
        script = 'h=$(pbpaste 2>/dev/null | shasum -a 256 | awk \'{print $1}\'); [ -n "$h" ] || exit 0; sleep 45; cur=$(pbpaste 2>/dev/null | shasum -a 256 | awk \'{print $1}\'); [ "$cur" = "$h" ] && pbcopy </dev/null'
    elseif (env_get(env, "WAYLAND_DISPLAY") or "") ~= "" and has_exec("wl-paste", api) and has_exec("wl-copy", api) then
        script = 'h=$(wl-paste --no-newline 2>/dev/null | sha256sum | awk \'{print $1}\'); [ -n "$h" ] || exit 0; sleep 45; cur=$(wl-paste --no-newline 2>/dev/null | sha256sum | awk \'{print $1}\'); [ "$cur" = "$h" ] && wl-copy --clear'
    elseif has_exec("xclip", api) then
        script = 'h=$(xclip -o -selection clipboard 2>/dev/null | sha256sum | awk \'{print $1}\'); [ -n "$h" ] || exit 0; sleep 45; cur=$(xclip -o -selection clipboard 2>/dev/null | sha256sum | awk \'{print $1}\'); [ "$cur" = "$h" ] && xclip -selection clipboard </dev/null'
    end
    if not script then return end
    local q = "'" .. script:gsub("'", "'\\''") .. "'"
    local launch = has_exec("setsid", api)
        and ("setsid -f sh -c " .. q .. " </dev/null >/dev/null 2>&1")
        or ("nohup sh -c " .. q .. " </dev/null >/dev/null 2>&1 &")
    os.execute(launch)
end

local function write_clipboard(text, api, env, is_secret)
    if api and api.clipboard and api.clipboard.write and not (is_secret and api.id) then
        assert(api.clipboard.write(text), "Failed to write to clipboard")
        return
    end
    local cmd
    if is_macos(api) then
        cmd = "pbcopy"
    elseif (env_get(env, "WAYLAND_DISPLAY") or "") ~= "" and has_exec("wl-copy", api) then
        if is_secret and api.exec({"sh", "-c", "wl-copy --help 2>&1 | grep -q -- --sensitive"}) ~= nil then
            cmd = "wl-copy --sensitive"
        else
            cmd = "wl-copy"
        end
    else
        cmd = "xclip -selection clipboard"
    end
    local h = assert(io.popen(cmd, "w"), "Failed to open clipboard command: " .. cmd)
    assert(h:write(text))
    assert(h:close(), "Clipboard command failed: " .. cmd)
    if is_secret then schedule_clipboard_clear(api, env) end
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
    local status_raw = bw_exec({"status"}, api, env)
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
    local raw, err = bw_exec({"list", "items"}, api, env)
    assert(raw and trim(raw) ~= "", err or "Failed to list Bitwarden items")
    local ok_list, items = pcall(decode_json, raw)
    assert(ok_list and type(items) == "table", "Failed to parse `bw list items` output")
    return build_item_rows(items, query)
end

local function copy_secret(query, api, kind, env)
    local id = trim(query)
    assert(valid_id(id), "Invalid Bitwarden item ID")
    local raw, err = bw_exec({"get", "item", "--", id}, api, env)
    assert(raw and raw ~= "", err or "Failed to fetch Bitwarden item")
    local item = decode_json(raw)
    local login = type(item) == "table" and item.login or nil
    local value = type(login) == "table" and login[kind] or nil
    assert(type(value) == "string" and value ~= "", "No " .. kind .. " found on item")
    write_clipboard(value, api, env, kind == "password")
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
    local inner = { "sh", "-c", cmd_str }
    local terms = {}
    local custom = trim(env_get(env, "TERMINAL"))
    if custom ~= "" and not custom:match("^%-") and custom:match("^[A-Za-z0-9_./%-]+$") and has_exec(custom, api) then
        local base = custom:match("([^/]+)$") or custom
        local argv = { custom }
        if base == "wezterm" then
            argv[#argv + 1] = "start"
            argv[#argv + 1] = "--"
        elseif base ~= "kitty" then
            argv[#argv + 1] = "-e"
        end
        for _, a in ipairs(inner) do argv[#argv + 1] = a end
        terms[#terms + 1] = argv
    end
    for _, argv in ipairs({
        { "konsole", "-e", table.unpack(inner) },
        { "alacritty", "-e", table.unpack(inner) },
        { "kitty", table.unpack(inner) },
        { "wezterm", "start", "--", table.unpack(inner) },
        { "ghostty", "-e", table.unpack(inner) },
        { "xterm", "-e", table.unpack(inner) },
    }) do terms[#terms + 1] = argv end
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
