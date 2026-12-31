--[[raymarch
name = "Windows"
description = "Fuzzy-search open windows, virtual desktops, and saved workspace sessions"
symbol = "macwindow"

[commands.list]
name = "Windows: Switch Window, Desktop or Session"
description = "Fuzzy-search across open windows, virtual desktops, and saved sessions"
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

[commands.run_session]
name = "Windows: Run Session"
output = "hide"
confirm = true
hidden = true

[commands.save_session]
name = "Windows: Save Current Session"
description = "Save the current desktop and open window titles to window-sessions.conf"
argument = "Session name"
output = "notify"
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

local function env_get(env, key)
    if env then return env[key] end
    return os.getenv(key)
end

local function shell_quote(s)
    return "'" .. s:gsub("'", "'\\''") .. "'"
end

local function valid_id(id)
    return type(id) == "string"
        and id ~= ""
        and not id:match("^%-")
        and id:match("^[A-Za-z0-9_.:{}%-]+$") ~= nil
end

-- Simple subsequence fuzzy scorer (higher = better match; nil = no match).
local function fuzzy_score(query, text)
    local q = trim(query):lower()
    if q == "" then return 1 end
    local t = (text or ""):lower()
    local sub_pos = t:find(q, 1, true)
    if sub_pos then
        local bonus = (sub_pos == 1) and 50 or (t:sub(sub_pos - 1, sub_pos - 1):match("[%s%p]") and 30 or 10)
        return 100 + bonus - math.min(sub_pos, 40)
    end
    local qi, qlen, score, last = 1, #q, 0, 0
    for ti = 1, #t do
        if t:sub(ti, ti) == q:sub(qi, qi) then
            score = score + 10
            if ti == last + 1 then score = score + 15 end
            if ti == 1 or t:sub(ti - 1, ti - 1):match("[%s%p]") then score = score + 12 end
            last = ti
            qi = qi + 1
            if qi > qlen then return score end
        end
    end
    return nil
end

-- Unescape basic \uXXXX / \n / \' sequences from gdbus output.
local function unescape_gdbus(s)
    s = s:gsub("\\u(%x%x%x%x)", function(hex)
        local cp = tonumber(hex, 16)
        if not cp then return "" end
        -- Strip zero-width space often appended by browsers (e.g. "Microsoft\u200b Edge").
        if cp == 0x200B then return "" end
        local ok, ch = pcall(utf8.char, cp)
        return ok and ch or ""
    end)
    s = s:gsub("\\'", "'"):gsub("\\\\", "\\")
    return s
end

-- Parse org.kde.krunner1.Match output from /WindowsRunner, ignoring huge icon-data byte arrays.
local function parse_kwin_runner(raw)
    if not raw or raw == "" then return {} end
    -- Strip icon-data byte blobs before pattern matching.
    local cleaned = raw:gsub(",?%s*'icon%-data':%s*<%b()>", "")
    cleaned = cleaned:gsub("'icon%-data':%s*<%b()>,?%s*", "")
    local arr = cleaned:match("%b[]")
    if not arr then return {} end
    local out, seen = {}, {}
    for entry in arr:gmatch("%b()") do
        local pos = 2
        local function read_q()
            local s = entry:find("'", pos, true)
            if not s then return nil end
            local i, buf = s + 1, {}
            while i <= #entry do
                local ch = entry:sub(i, i)
                if ch == "\\" and i < #entry then
                    buf[#buf + 1] = ch .. entry:sub(i + 1, i + 1)
                    i = i + 2
                elseif ch == "'" then
                    pos = i + 1
                    return table.concat(buf)
                else
                    buf[#buf + 1] = ch
                    i = i + 1
                end
            end
            return nil
        end
        local id = read_q()
        local title = read_q()
        local icon = read_q()
        if id and title and id ~= "" and not id:match("^8_") and not seen[id] then
            seen[id] = true
            local sub = entry:match("'subtext':%s*<'([^']*)'")
            local detail = sub and unescape_gdbus(sub) or "KDE window"
            if icon and icon ~= "" then detail = icon .. " · " .. detail end
            out[#out + 1] = {
                id = "kwin-run:" .. id,
                title = unescape_gdbus(title),
                detail = detail,
                kind = "window",
            }
        end
    end
    return out
end

-- Parse org.kde.KWin.VirtualDesktopManager Properties.GetAll output.
local function parse_kwin_desktops(raw)
    if not raw or raw == "" then return {} end
    local current = raw:match("'current':%s*<'([^']+)'>")
    local list_block = raw:match("'desktops':%s*<(%b[])>")
    if not list_block then return {} end
    local out = {}
    for tuple in list_block:gmatch("%b()") do
        local pos, uuid, name = tuple:match("^%(%s*u?i?n?t?3?2?%s*(%d+)%s*,%s*'([^']+)'%s*,%s*'([^']*)'%s*%)$")
        if pos and uuid then
            local active = (uuid == current)
            local label = (name and name ~= "") and unescape_gdbus(name) or ("Desktop " .. tostring(tonumber(pos) + 1))
            out[#out + 1] = {
                id = "kwin-vd:" .. uuid .. ":" .. tostring(tonumber(pos) + 1),
                title = (active and "● " or "") .. label,
                detail = active and "Active KDE virtual desktop" or ("Virtual desktop " .. tostring(tonumber(pos) + 1)),
                active = active,
                uuid = uuid,
                pos = tonumber(pos) + 1,
                kind = "workspace",
            }
        end
    end
    return out
end

local function parse_wmctrl_windows(raw)
    local out = {}
    for line in (raw or ""):gmatch("[^\r\n]+") do
        local wid, desk, cls, _, title = line:match("^(0x%x+)%s+(%-?%d+)%s+(%S+)%s+(%S+)%s*(.*)$")
        if wid then
            title = trim(title)
            out[#out + 1] = {
                id = "wmctrl:" .. wid,
                title = title ~= "" and title or cls,
                detail = cls .. " · Desktop " .. desk,
                kind = "window",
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
                kind = "workspace",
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
        local ws_id = block:match('"workspace"%s*:%s*{[^}]*"id"%s*:%s*(%-?%d+)')
        if addr then
            local detail = cls or "Window"
            if ws_id then detail = detail .. " · WS " .. ws_id end
            out[#out + 1] = {
                id = "hypr:" .. addr,
                title = (title and title ~= "") and title or (cls or addr),
                detail = detail,
                kind = "window",
            }
        end
    end
    return out
end

local function parse_niri_windows(raw)
    local out = {}
    for block in (raw or ""):gmatch("%b{}") do
        local id = block:match('"id"%s*:%s*(%d+)')
        local title = block:match('"title"%s*:%s*"([^"]*)"')
        local app_id = block:match('"app_id"%s*:%s*"([^"]*)"')
        local ws = block:match('"workspace_id"%s*:%s*(%d+)')
        if id and (title or app_id) then
            local detail = app_id or "Niri window"
            if ws then detail = detail .. " · WS " .. ws end
            out[#out + 1] = {
                id = "niri:" .. id,
                title = (title and title ~= "") and title or app_id,
                detail = detail,
                kind = "window",
            }
        end
    end
    return out
end

local function parse_niri_workspaces(raw)
    local out = {}
    for block in (raw or ""):gmatch("%b{}") do
        local idx = block:match('"idx"%s*:%s*(%d+)')
        local name = block:match('"name"%s*:%s*"([^"]*)"')
        local focused = block:match('"is_focused"%s*:%s*true') ~= nil
        if idx then
            local label = (name and name ~= "") and name or ("Workspace " .. idx)
            out[#out + 1] = {
                id = "niri-ws:" .. idx,
                title = (focused and "● " or "") .. label,
                detail = focused and "Active Niri workspace" or ("Niri workspace " .. idx),
                kind = "workspace",
            }
        end
    end
    return out
end

local function parse_macos_tsv(raw)
    local out = {}
    for line in (raw or ""):gmatch("[^\r\n]+") do
        local pid, owner, title = line:match("^(%d+)\t([^\t]*)\t(.*)$")
        if pid then
            title = trim(title)
            owner = trim(owner)
            out[#out + 1] = {
                id = "ax:" .. pid .. ":" .. title,
                title = title ~= "" and title or (owner ~= "" and owner or ("PID " .. pid)),
                detail = (owner ~= "" and owner or "App") .. " · PID " .. pid,
                kind = "window",
            }
        end
    end
    return out
end

-- Hyprland Unix domain socket IPC via python3 (falls back to hyprctl).
local function hypr_ipc(cmd, api, env)
    local sig = env_get(env, "HYPRLAND_INSTANCE_SIGNATURE")
    local rt = env_get(env, "XDG_RUNTIME_DIR") or "/tmp"
    if not sig or sig == "" then return nil end
    if has_exec("python3", api) then
        local py = [[
import os, socket, sys
sock_path, msg = sys.argv[1], sys.argv[2]
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.settimeout(2.0)
s.connect(sock_path)
s.sendall(msg.encode())
chunks = []
while True:
    data = s.recv(65536)
    if not data: break
    chunks.append(data)
s.close()
sys.stdout.write(b"".join(chunks).decode("utf-8", "replace"))
]]
        local sock = rt .. "/hypr/" .. sig .. "/.socket.sock"
        local out = api.exec({"python3", "-c", py, sock, cmd})
        if out and out ~= "" then return out end
    end
    return nil
end

-- Niri Unix domain socket IPC via python3 (falls back to niri msg).
local function niri_ipc(payload_json, api, env)
    local sock = env_get(env, "NIRI_SOCKET")
    if not sock or sock == "" then return nil end
    if has_exec("python3", api) then
        local py = [[
import socket, sys
sock_path, msg = sys.argv[1], sys.argv[2]
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.settimeout(2.0)
s.connect(sock_path)
s.sendall((msg + "\n").encode())
line = s.makefile("r", encoding="utf-8", errors="replace").readline()
s.close()
sys.stdout.write(line)
]]
        local out = api.exec({"python3", "-c", py, sock, payload_json})
        if out and out ~= "" then return out end
    end
    return nil
end

local function macos_list_windows(api)
    if has_exec("osascript", api) then
        local jxa = [[
ObjC.import('CoreGraphics');
var list = $.CGWindowListCopyWindowInfo($.kCGWindowListOptionOnScreenOnly | $.kCGWindowListExcludeDesktopElements, 0);
var arr = ObjC.deepUnwrap(list) || [];
var out = [];
for (var i = 0; i < arr.length; i++) {
  var w = arr[i];
  if (w.kCGWindowLayer === 0 && w.kCGWindowOwnerPID) {
    var owner = (w.kCGWindowOwnerName || '').replace(/[\t\r\n]/g, ' ');
    var name = (w.kCGWindowName || owner).replace(/[\t\r\n]/g, ' ');
    out.push(w.kCGWindowOwnerPID + '\t' + owner + '\t' + name);
  }
}
out.join('\n');
]]
        local raw = api.exec({"osascript", "-l", "JavaScript", "-e", jxa})
        local parsed = parse_macos_tsv(raw)
        if #parsed > 0 then return parsed end
    end
    if has_exec("yabai", api) then
        local raw = api.exec({"yabai", "-m", "query", "--windows"}) or ""
        local out = {}
        for block in raw:gmatch("%b{}") do
            local id = block:match('"id"%s*:%s*(%d+)')
            local app = block:match('"app"%s*:%s*"([^"]*)"')
            local title = block:match('"title"%s*:%s*"([^"]*)"')
            if id then
                out[#out + 1] = {
                    id = "yabai:" .. id,
                    title = (title and title ~= "") and title or (app or ("Window " .. id)),
                    detail = app or "macOS window",
                    kind = "window",
                }
            end
        end
        return out
    end
    return {}
end

local function sessions_path(env)
    local home = env_get(env, "HOME") or ""
    local xdg = env_get(env, "XDG_CONFIG_HOME")
    if not xdg or xdg == "" then xdg = home .. "/.config" end
    return xdg .. "/raymarch/window-sessions.conf"
end

local function has_unsafe_chars(s)
    if s:find("[%c]") then return true end
    local ok = pcall(function()
        for _, cp in utf8.codes(s) do
            if (cp >= 0x80 and cp <= 0x9F)
                or (cp >= 0x200B and cp <= 0x200F)
                or (cp >= 0x202A and cp <= 0x202E)
                or (cp >= 0x2066 and cp <= 0x2069)
                or cp == 0xFEFF then
                error("unsafe")
            end
        end
    end)
    return not ok
end

local function parse_sessions(raw)
    local out = {}
    for line in (raw or ""):gmatch("[^\r\n]+") do
        local s = trim(line)
        if s ~= "" and not s:match("^#%s") and s:find("|", 1, true) then
            local parts = {}
            for p in (s .. "|"):gmatch("([^|]*)|") do parts[#parts + 1] = trim(p) end
            local name = parts[1]
            if name and name ~= "" then
                local desk, action = nil, nil
                for i = 2, #parts do
                    local d = parts[i]:match("^desk:(%d+)$")
                    if d then desk = d elseif parts[i] ~= "" then action = parts[i] end
                end
                local detail = "Saved session"
                if desk then detail = detail .. " · Desktop " .. desk end
                if action then detail = detail .. " · " .. action end
                out[#out + 1] = {
                    -- Keep only the session name in id; actions are resolved from disk on run.
                    id = "session:" .. name,
                    title = name,
                    detail = detail,
                    kind = "session",
                    desk = desk,
                    action = action,
                }
            end
        end
    end
    return out
end

local function load_sessions(env)
    local f = io.open(sessions_path(env), "r")
    if not f then return {} end
    local raw = f:read("a") or ""
    f:close()
    return parse_sessions(raw)
end

local function collect_windows(api, env)
    if is_macos(api) then
        return macos_list_windows(api)
    end
    if env_get(env, "HYPRLAND_INSTANCE_SIGNATURE") then
        local raw = hypr_ipc("j/clients", api, env)
            or (has_exec("hyprctl", api) and api.exec({"hyprctl", "clients", "-j"})) or ""
        return parse_hypr_clients(raw)
    end
    if env_get(env, "NIRI_SOCKET") then
        local raw = niri_ipc('"Windows"', api, env)
            or (has_exec("niri", api) and api.exec({"niri", "msg", "--json", "windows"})) or ""
        return parse_niri_windows(raw)
    end
    if has_exec("gdbus", api) then
        local raw = api.exec({"gdbus", "call", "--session", "--dest", "org.kde.KWin", "--object-path", "/WindowsRunner", "--method", "org.kde.krunner1.Match", ""})
        local wins = parse_kwin_runner(raw)
        if #wins > 0 then return wins end
    end
    if has_exec("wmctrl", api) then
        return parse_wmctrl_windows(api.exec({"wmctrl", "-l", "-x"}) or "")
    end
    return {}
end

local function collect_workspaces(api, env)
    if has_exec("gdbus", api) then
        local raw = api.exec({"gdbus", "call", "--session", "--dest", "org.kde.KWin", "--object-path", "/VirtualDesktopManager", "--method", "org.freedesktop.DBus.Properties.GetAll", "org.kde.KWin.VirtualDesktopManager"})
        local ds = parse_kwin_desktops(raw)
        if #ds > 0 then return ds end
    end
    if env_get(env, "HYPRLAND_INSTANCE_SIGNATURE") then
        local raw = hypr_ipc("j/workspaces", api, env)
            or (has_exec("hyprctl", api) and api.exec({"hyprctl", "workspaces", "-j"})) or ""
        local out = {}
        for id in raw:gmatch('"id"%s*:%s*(%d+)') do
            out[#out + 1] = { id = "hypr:" .. id, title = "Workspace " .. id, detail = "Hyprland workspace", kind = "workspace" }
        end
        if #out > 0 then return out end
    end
    if env_get(env, "NIRI_SOCKET") then
        local raw = niri_ipc('"Workspaces"', api, env)
            or (has_exec("niri", api) and api.exec({"niri", "msg", "--json", "workspaces"})) or ""
        local ws = parse_niri_workspaces(raw)
        if #ws > 0 then return ws end
    end
    if has_exec("wmctrl", api) then
        return parse_wmctrl_workspaces(api.exec({"wmctrl", "-d"}) or "")
    end
    return {}
end

local function build_rows(items, query)
    local scored = {}
    for idx, it in ipairs(items) do
        local s1 = fuzzy_score(query, it.title)
        local s2 = fuzzy_score(query, it.detail)
        local score = math.max(s1 or -1, s2 and (s2 - 20) or -1)
        if trim(query) == "" or score >= 0 then
            scored[#scored + 1] = { item = it, score = score, idx = idx }
        end
    end
    table.sort(scored, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.idx < b.idx
    end)
    local rows = {}
    for _, entry in ipairs(scored) do
        local it = entry.item
        local cmd = it.kind == "workspace" and "plugin:window:switch_workspace"
            or (it.kind == "session" and "plugin:window:run_session" or "plugin:window:focus")
        local sym = it.kind == "workspace" and "square.grid.2x2"
            or (it.kind == "session" and "rectangle.stack" or "macwindow")
        rows[#rows + 1] = {
            title = it.title,
            detail = it.detail,
            symbol = sym,
            actions = { { title = it.kind == "workspace" and "Switch" or (it.kind == "session" and "Restore" or "Focus"), command = cmd, query = it.id } },
        }
    end
    return rows
end

local function list_all(query, api, env)
    local items = {}
    for _, w in ipairs(collect_windows(api, env)) do items[#items + 1] = w end
    for _, ws in ipairs(collect_workspaces(api, env)) do items[#items + 1] = ws end
    for _, sess in ipairs(load_sessions(env)) do items[#items + 1] = sess end
    if #items == 0 then
        return {
            {
                title = "No window backend detected",
                detail = "Supports KWin (/WindowsRunner), Hyprland IPC, Niri IPC, wmctrl, and macOS AXUIElement/CoreGraphics",
                symbol = "macwindow",
            },
        }
    end
    return build_rows(items, query)
end

local function list_workspaces(query, api, env)
    return build_rows(collect_workspaces(api, env), query)
end

local function focus_window(query, api, env)
    local raw = trim(query)
    local kind, id = raw:match("^([a-z%-]+):(.+)$")
    assert(kind and id and id ~= "" and not id:find("[%c]"), "Invalid window target")
    if kind == "kwin-run" then
        assert(valid_id(id), "Invalid KWin match ID")
        api.exec({"gdbus", "call", "--session", "--dest", "org.kde.KWin", "--object-path", "/WindowsRunner", "--method", "org.kde.krunner1.Run", id, ""})
    elseif kind == "hypr" then
        assert(id:match("^0x%x+$"), "Invalid Hyprland address")
        if not hypr_ipc("dispatch focuswindow address:" .. id, api, env) then
            api.exec({"hyprctl", "dispatch", "focuswindow", "address:" .. id})
        end
    elseif kind == "niri" then
        assert(id:match("^%d+$"), "Invalid Niri window id")
        if not niri_ipc('{"Action":{"FocusWindow":{"id":' .. id .. '}}}', api, env) then
            api.exec({"niri", "msg", "action", "focus-window", "--id", id})
        end
    elseif kind == "wmctrl" then
        assert(id:match("^0x%x+$"), "Invalid wmctrl window id")
        api.exec({"wmctrl", "-ia", id})
    elseif kind == "yabai" then
        assert(id:match("^%d+$"), "Invalid yabai window id")
        api.exec({"yabai", "-m", "window", "--focus", id})
    elseif kind == "ax" then
        local pid, title = id:match("^(%d+):(.*)$")
        assert(pid, "Invalid AX target")
        local jxa = [[
ObjC.import('ApplicationServices');
ObjC.import('AppKit');
function run(argv) {
  var pid = Number(argv[0]);
  var target = argv[1] || '';
  var app = $.NSRunningApplication.runningApplicationWithProcessIdentifier(pid);
  if (app) app.activateWithOptions($.NSApplicationActivateIgnoringOtherApps);
  var ax = $.AXUIElementCreateApplication(pid);
  var ref = Ref();
  if ($.AXUIElementCopyAttributeValue(ax, 'AXWindows', ref) === 0) {
    var wins = ObjC.castRefToObject(ref[0]);
    for (var i = 0; i < wins.count; i++) {
      var w = wins.objectAtIndex(i);
      var tref = Ref();
      if ($.AXUIElementCopyAttributeValue(w, 'AXTitle', tref) === 0) {
        var t = ObjC.unwrap(ObjC.castRefToObject(tref[0])) || '';
        if (target === '' || t === target) {
          $.AXUIElementPerformAction(w, 'AXRaise');
          break;
        }
      }
    }
  }
}
]]
        api.exec({"osascript", "-l", "JavaScript", "-e", jxa, "--", pid, title or ""})
    else
        error("Unsupported window backend: " .. kind)
    end
    return ""
end

local function switch_workspace(query, api, env)
    local raw = trim(query)
    local kind, id = raw:match("^([a-z%-]+):(.+)$")
    assert(kind and id and id ~= "" and not id:find("[%c]"), "Invalid workspace target")
    if kind == "kwin-vd" then
        local uuid, pos = id:match("^([a-fA-F0-9%-]+):(%d+)$")
        assert(uuid and pos, "Invalid KWin desktop target")
        if has_exec("gdbus", api) then
            api.exec({"gdbus", "call", "--session", "--dest", "org.kde.KWin", "--object-path", "/VirtualDesktopManager", "--method", "org.freedesktop.DBus.Properties.Set", "org.kde.KWin.VirtualDesktopManager", "current", "<'" .. uuid .. "'>"})
        else
            api.exec({"qdbus6", "org.kde.KWin", "/KWin", "setCurrentDesktop", pos})
        end
    elseif kind == "hypr" then
        assert(id:match("^%d+$"), "Invalid Hyprland workspace")
        if not hypr_ipc("dispatch workspace " .. id, api, env) then
            api.exec({"hyprctl", "dispatch", "workspace", id})
        end
    elseif kind == "niri-ws" then
        assert(id:match("^%d+$"), "Invalid Niri workspace")
        if not niri_ipc('{"Action":{"FocusWorkspace":{"reference":{"Index":' .. id .. '}}}}', api, env) then
            api.exec({"niri", "msg", "action", "focus-workspace", id})
        end
    elseif kind == "wmctrl" then
        assert(id:match("^%d+$"), "Invalid desktop index")
        api.exec({"wmctrl", "-s", id})
    else
        error("Unsupported workspace backend: " .. kind)
    end
    return ""
end

local function run_session(query, api, env)
    local name = trim(query):match("^session:(.+)$")
    assert(name and name ~= "" and not has_unsafe_chars(name), "Invalid session target")
    local sess
    for _, s in ipairs(load_sessions(env)) do
        if s.title == name then sess = s; break end
    end
    assert(sess, "Unknown saved session: " .. name)
    local desk, action = sess.desk, sess.action
    if desk and desk:match("^%d+$") then
        if has_exec("qdbus6", api) then
            api.exec({"qdbus6", "org.kde.KWin", "/KWin", "setCurrentDesktop", desk})
        elseif env_get(env, "HYPRLAND_INSTANCE_SIGNATURE") then
            if not hypr_ipc("dispatch workspace " .. desk, api, env) then
                api.exec({"hyprctl", "dispatch", "workspace", desk})
            end
        elseif has_exec("wmctrl", api) then
            api.exec({"wmctrl", "-s", tostring(math.max(0, tonumber(desk) - 1))})
        end
    end
    if action and trim(action) ~= "" then
        assert(not has_unsafe_chars(action), "Rejected unsafe characters in session action")
        local has_setsid = has_exec("setsid", api)
        local cmd = has_setsid
            and ("setsid -f sh -c " .. shell_quote(action) .. " </dev/null >/dev/null 2>&1")
            or ("nohup sh -c " .. shell_quote(action) .. " </dev/null >/dev/null 2>&1 &")
        os.execute(cmd)
    end
    return ""
end

local function save_session(query, api, env)
    local name = trim(query)
    assert(name ~= "" and not name:find("[|\r\n]") and not has_unsafe_chars(name), "Enter a valid session name")
    local path = sessions_path(env)
    local dir = path:match("^(.*)/[^/]+$")
    if dir then os.execute("mkdir -p -- " .. shell_quote(dir)) end
    local desk = nil
    for _, ws in ipairs(collect_workspaces(api, env)) do
        if ws.active and ws.pos then desk = tostring(ws.pos); break end
    end
    local f = assert(io.open(path, "a"), "Failed to write " .. path)
    if desk then
        f:write(name, " | desk:", desk, "\n")
    else
        f:write(name, " |\n")
    end
    f:close()
    return "Saved session: " .. name
end

return {
    list = list_all,
    focus = focus_window,
    workspaces = list_workspaces,
    switch_workspace = switch_workspace,
    run_session = run_session,
    save_session = save_session,
    _internal = {
        fuzzy_score = fuzzy_score,
        parse_kwin_runner = parse_kwin_runner,
        parse_kwin_desktops = parse_kwin_desktops,
        parse_wmctrl_windows = parse_wmctrl_windows,
        parse_wmctrl_workspaces = parse_wmctrl_workspaces,
        parse_hypr_clients = parse_hypr_clients,
        parse_niri_windows = parse_niri_windows,
        parse_niri_workspaces = parse_niri_workspaces,
        parse_macos_tsv = parse_macos_tsv,
        parse_sessions = parse_sessions,
        sessions_path = sessions_path,
    },
}
