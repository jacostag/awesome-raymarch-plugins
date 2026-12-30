--[[raymarch
name = "Downloads"
description = "Browse or open the most recent download"
symbol = "arrow.down.circle"

[commands.open]
name = "Downloads: Latest"
description = "Open the newest completed download"
output = "hide"

[commands.list]
name = "Downloads: Recent"
description = "List recent completed downloads"
output = "items"

[commands.open_path]
name = "Downloads: Open File"
output = "hide"
hidden = true
]]
-- Exclude incomplete downloads and select the newest entry, breaking ties by path.
local function isPartial(extension)
    local partial = {crdownload = true, download = true, part = true, partial = true, opdownload = true}
    return partial[extension:lower()] == true
end

local function complete(extensions)
    local indices = {}
    for i, extension in ipairs(extensions) do
        if not isPartial(extension) then indices[#indices + 1] = i end
    end
    return indices
end

local function last(entries)
    local best
    for i, entry in ipairs(entries) do
        local previous = entries[best]
        if not previous or entry.added > previous.added
            or (entry.added == previous.added and entry.path < previous.path) then
            best = i
        end
    end
    return best or 0
end

local function shell_quote(s)
    return "'" .. s:gsub("'", "'\\''") .. "'"
end

local function downloads_dir(api)
    local out = api.exec({"sh", "-c", 'd=$(xdg-user-dir DOWNLOAD 2>/dev/null); [ -n "$d" ] && printf "%s" "$d" || printf "%s/Downloads" "$HOME"'})
    local dir = (out or ""):match("^%s*(.-)%s*$")
    return dir ~= "" and dir or ((os.getenv("HOME") or "") .. "/Downloads")
end

local function scan_downloads(api)
    local dir = downloads_dir(api)
    local raw = api.exec({"find", dir, "-maxdepth", "1", "-type", "f", "-printf", "%T@\\t%p\\n"})
    local entries = {}
    for line in (raw or ""):gmatch("[^\r\n]+") do
        local ts, path = line:match("^([%d%.]+)\t(.+)$")
        if ts and path then
            local name = path:match("([^/]+)$") or path
            local ext = name:match("%.([^.]+)$") or ""
            if not isPartial(ext) then
                entries[#entries + 1] = { added = tonumber(ts) or 0, path = path, name = name }
            end
        end
    end
    return entries
end

local function launch_file(path, api)
    assert(type(path) == "string" and path ~= "", "Missing file path")
    local has_setsid = api.exec({"sh", "-c", "command -v setsid >/dev/null 2>&1"}) ~= nil
    local sys = (api.exec({"uname", "-s"}) or ""):match("^%s*(.-)%s*$")
    local opener = sys == "Darwin" and "open" or "xdg-open"
    local q = shell_quote(path)
    local cmd = has_setsid
        and ("setsid -f " .. opener .. " -- " .. q .. " </dev/null >/dev/null 2>&1")
        or ("nohup " .. opener .. " -- " .. q .. " </dev/null >/dev/null 2>&1 &")
    local ok, reason, code = os.execute(cmd)
    assert(ok, "Failed to open " .. path .. ": " .. tostring(reason) .. " " .. tostring(code))
    return ""
end

local function open_latest(_, api)
    local entries = scan_downloads(api)
    local idx = last(entries)
    assert(idx > 0, "No completed downloads found")
    return launch_file(entries[idx].path, api)
end

local function list_recent(_, api)
    local entries = scan_downloads(api)
    table.sort(entries, function(a, b)
        if a.added ~= b.added then return a.added > b.added end
        return a.path < b.path
    end)
    local rows = {}
    for i = 1, math.min(#entries, 100) do
        local e = entries[i]
        rows[i] = {
            title = e.name,
            detail = e.path:match("^(.*)/") or "",
            actions = {
                { title = "Open", command = "plugin:downloads-show_last:open_path", query = e.path },
                { title = "Copy Path", copy = e.path },
            }
        }
    end
    return rows
end

return {
    isPartial = isPartial, complete = complete, last = last,
    open = open_latest, list = list_recent,
    open_path = function(q, api) return launch_file(q, api) end,
}
