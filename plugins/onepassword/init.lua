--[[raymarch
name = "1Password"
description = "List 1Password items and copy username or password via op CLI"
symbol = "key"

[commands.list]
name = "1Password: Items"
description = "Search 1Password items (copy username or password on demand)"
output = "items"

[commands.copy_username]
name = "1Password: Copy Username"
output = "notify"
hidden = true

[commands.copy_password]
name = "1Password: Copy Password"
output = "notify"
hidden = true

[commands.open_signin]
name = "1Password: Sign In"
description = "Open a terminal to run op signin"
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

local function write_clipboard(text, api)
    if api and api.clipboard and api.clipboard.write then
        assert(api.clipboard.write(text), "Failed to write to clipboard")
        return
    end
    local cmd = is_macos(api) and "pbcopy"
        or ((os.getenv("WAYLAND_DISPLAY") or "") ~= "" and "wl-copy" or "xclip -selection clipboard")
    local h = assert(io.popen(cmd, "w"), "Failed to open clipboard command: " .. cmd)
    assert(h:write(text))
    assert(h:close(), "Clipboard command failed: " .. cmd)
end

local function extract_field(item, kind)
    if type(item) ~= "table" or type(item.fields) ~= "table" then return nil end
    local want_purpose = kind == "username" and "USERNAME" or "PASSWORD"
    local want_name = kind == "username" and "username" or "password"
    local fallback = nil
    for _, f in ipairs(item.fields) do
        if type(f) == "table" and type(f.value) == "string" and f.value ~= "" then
            if f.purpose == want_purpose then return f.value end
            local id = (f.id or ""):lower()
            local label = (f.label or ""):lower()
            if not fallback and (id == want_name or label == want_name) then
                fallback = f.value
            end
        end
    end
    return fallback
end

local function build_item_rows(items, query)
    local q = trim(query):lower()
    local rows = {}
    for _, item in ipairs(items or {}) do
        local id = item.id
        local title = item.title or ""
        if valid_id(id) and title ~= "" then
            local vault = type(item.vault) == "table" and item.vault.name or ""
            local cat = item.category or ""
            local info = item.additional_information or ""
            local detail_parts = {}
            if cat ~= "" then detail_parts[#detail_parts + 1] = cat end
            if vault ~= "" then detail_parts[#detail_parts + 1] = vault end
            if info ~= "" then detail_parts[#detail_parts + 1] = info end
            local detail = table.concat(detail_parts, " · ")
            if q == "" or title:lower():find(q, 1, true) or detail:lower():find(q, 1, true) then
                -- Never embed credentials in list output; actions pass only the item ID.
                rows[#rows + 1] = {
                    title = title,
                    detail = detail ~= "" and detail or id,
                    symbol = "key",
                    actions = {
                        { title = "Copy Password", command = "plugin:onepassword:copy_password", query = id },
                        { title = "Copy Username", command = "plugin:onepassword:copy_username", query = id },
                    },
                }
            end
        end
    end
    table.sort(rows, function(a, b) return a.title:lower() < b.title:lower() end)
    return rows
end

local function list_items(query, api)
    if not has_exec("op", api) then
        return { {
            title = "1Password CLI (op) not found",
            detail = "Install op CLI and enable desktop app integration",
            symbol = "key",
        } }
    end
    local raw, err = api.exec({"op", "item", "list", "--format", "json"})
    if not raw or trim(raw) == "" then
        return { {
            title = "Sign in / Unlock 1Password",
            detail = trim(err or "") ~= "" and trim(err) or "Run op signin in a terminal or unlock 1Password desktop",
            symbol = "lock",
            actions = { { title = "Open Terminal (op signin)", command = "plugin:onepassword:open_signin" } },
        } }
    end
    local ok, decoded = pcall(decode_json, raw)
    if not ok or type(decoded) ~= "table" then
        error("Failed to parse `op item list` output")
    end
    return build_item_rows(decoded, query)
end

local function copy_secret(query, api, kind)
    local id = trim(query)
    assert(valid_id(id), "Invalid 1Password item ID")
    local raw, err = api.exec({"op", "item", "get", "--format", "json", "--reveal", "--", id})
    assert(raw and raw ~= "", err or "Failed to fetch 1Password item")
    local item = decode_json(raw)
    local value = extract_field(item, kind)
    assert(value, "No " .. kind .. " field found on item")
    write_clipboard(value, api)
    return "Copied " .. kind .. " for " .. (item.title or id)
end

local function launch_terminal_signin(_, api)
    local cmd_str = "op signin; echo; echo 'Press Enter to close'; read -r _"
    if is_macos(api) then
        local script = 'tell application "Terminal" to do script "op signin"'
        assert(api.exec({"osascript", "-e", script}), "Failed to open Terminal")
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
    error("No terminal emulator found to run `op signin`")
end

return {
    list = list_items,
    copy_username = function(q, api) return copy_secret(q, api, "username") end,
    copy_password = function(q, api) return copy_secret(q, api, "password") end,
    open_signin = launch_terminal_signin,
    _internal = {
        valid_id = valid_id,
        extract_field = extract_field,
        build_item_rows = build_item_rows,
        decode_json = decode_json,
    },
}
