--[[raymarch
name = "Recent Media"
description = "List recent images and videos from Downloads"
symbol = "photo"

[commands.list]
name = "Downloads: Recent Media"
description = "List recent images and videos from Downloads"
output = "items"

[commands.open_path]
name = "Downloads: Open Media"
output = "hide"
hidden = true
]]
-- Select regular images and movies once across overlapping roots using native file type facts.
local function isMedia(file)
    return file.image or file.movie
end

local function media(files)
    local seen, indices = {}, {}
    for i, file in ipairs(files) do
        if file.regular and isMedia(file) and not seen[file.path] then
            seen[file.path] = true
            indices[#indices + 1] = i
        end
    end
    return indices
end

local image_exts = {
    png = true, jpg = true, jpeg = true, gif = true, webp = true,
    avif = true, heic = true, heif = true, bmp = true, tiff = true, svg = true,
}
local movie_exts = {
    mp4 = true, mov = true, mkv = true, webm = true, avi = true, m4v = true,
}

local function downloads_dir(api)
    local out = api.exec({"sh", "-c", 'd=$(xdg-user-dir DOWNLOAD 2>/dev/null); [ -n "$d" ] && printf "%s" "$d" || printf "%s/Downloads" "$HOME"'})
    local dir = (out or ""):match("^%s*(.-)%s*$")
    return dir ~= "" and dir or ((os.getenv("HOME") or "") .. "/Downloads")
end

local function list_media(_, api)
    local dir = downloads_dir(api)
    local raw = api.exec({"find", dir, "-maxdepth", "2", "-type", "f", "-printf", "%T@\\t%p\\n"})
    local files = {}
    for line in (raw or ""):gmatch("[^\r\n]+") do
        local ts, path = line:match("^([%d%.]+)\t(.+)$")
        if ts and path then
            local name = path:match("([^/]+)$") or path
            local ext = (name:match("%.([^.]+)$") or ""):lower()
            files[#files + 1] = {
                regular = true, image = image_exts[ext] == true, movie = movie_exts[ext] == true,
                path = path, name = name, added = tonumber(ts) or 0,
            }
        end
    end
    local picked = media(files)
    table.sort(picked, function(i, j)
        local a, b = files[i], files[j]
        if a.added ~= b.added then return a.added > b.added end
        return a.path < b.path
    end)
    local rows = {}
    for k = 1, math.min(#picked, 100) do
        local f = files[picked[k]]
        rows[k] = {
            title = f.name,
            detail = (f.image and "image · " or "video · ") .. (f.path:match("^(.*)/") or ""),
            actions = {
                { title = "Open", command = "plugin:downloads-show_last_media:open_path", query = f.path },
                { title = "Copy Path", copy = f.path },
            }
        }
    end
    return rows
end

local function open_media(path, api)
    assert(type(path) == "string" and path ~= "", "Missing file path")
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

return {isMedia = isMedia, media = media, list = list_media, open_path = open_media}
