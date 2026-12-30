--[[raymarch
name = "PDFs"
description = "Browse and open recent PDF files"
symbol = "doc.richtext"

[commands.browse]
name = "PDF: Open"
description = "List recent PDFs from Documents and Downloads"
output = "items"

[commands.open_file]
name = "PDF: Open File"
output = "hide"
hidden = true
]]
-- List each PDF once across overlapping roots, newest first with path as the tie-breaker.
local function list(files)
    local seen, order = {}, {}
    for i, path in ipairs(files.paths) do
        if not seen[path] then
            seen[path] = true
            order[#order + 1] = i
        end
    end
    table.sort(order, function(i, j)
        local a, b = files.modified[i], files.modified[j]
        if a ~= b then return a > b end
        return files.paths[i] < files.paths[j]
    end)
    return order
end

local function scan_pdfs(api)
    local home = os.getenv("HOME") or ""
    local script = 'for d in "$(xdg-user-dir DOCUMENTS 2>/dev/null || echo "$1/Documents")" "$(xdg-user-dir DOWNLOAD 2>/dev/null || echo "$1/Downloads")"; do [ -d "$d" ] && find "$d" -maxdepth 3 -type f -iname "*.pdf" -printf "%T@\\t%p\\n"; done; true'
    local raw = api.exec({"sh", "-c", script, "_", home})
    local paths, modified = {}, {}
    for line in (raw or ""):gmatch("[^\r\n]+") do
        local ts, path = line:match("^([%d%.]+)\t(.+)$")
        if ts and path then
            paths[#paths + 1] = path
            modified[#modified + 1] = tonumber(ts) or 0
        end
    end
    return { paths = paths, modified = modified }
end

local function browse(_, api)
    local files = scan_pdfs(api)
    local order = list(files)
    local rows = {}
    for k = 1, math.min(#order, 100) do
        local path = files.paths[order[k]]
        rows[k] = {
            title = path:match("([^/]+)$") or path,
            detail = path:match("^(.*)/") or "",
            actions = {
                { title = "Open PDF", command = "plugin:pdf-open:open_file", query = path },
                { title = "Copy Path", copy = path },
            }
        }
    end
    return rows
end

local function open_file(path, api)
    assert(type(path) == "string" and path:lower():match("%.pdf$") ~= nil, "Expected a PDF path")
    local q = "'" .. path:gsub("'", "'\\''") .. "'"
    local has_setsid = api.exec({"sh", "-c", "command -v setsid >/dev/null 2>&1"}) ~= nil
    local sys = (api.exec({"uname", "-s"}) or ""):match("^%s*(.-)%s*$")
    local opener = sys == "Darwin" and "open" or "xdg-open"
    local cmd = has_setsid
        and ("setsid -f " .. opener .. " -- " .. q .. " </dev/null >/dev/null 2>&1")
        or ("nohup " .. opener .. " -- " .. q .. " </dev/null >/dev/null 2>&1 &")
    local ok, reason, code = os.execute(cmd)
    assert(ok, "Failed to open " .. path .. ": " .. tostring(reason) .. " " .. tostring(code))
    return ""
end

return { list = list, browse = browse, open_file = open_file }
