--[[raymarch
name = "Calendar"
description = "Show the next 3 upcoming calendar events (macOS Calendar, khal, or KDE/local .ics)"
symbol = "calendar"

[commands.list]
name = "Calendar: Next 3 Events"
description = "List your next 3 upcoming calendar events"
output = "items"
]]

local MAX_EVENTS = 3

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

local function file_exists(path)
    if not path or path == "" then return false end
    local f = io.open(path, "r")
    if f then f:close(); return true end
    return false
end

local function unescape_ics(s)
    return (s or ""):gsub("\\n", " "):gsub("\\N", " "):gsub("\\,", ","):gsub("\\;", ";"):gsub("\\\\", "\\")
end

local function utc_offset_sec(ref_now)
    local now = ref_now or os.time()
    local utc = os.date("!*t", now)
    utc.isdst = false
    return os.difftime(now, os.time(utc))
end

local function parse_ics_time(val, ref_now)
    if not val then return nil, false end
    val = trim(val)
    local y, m, d, hh, mm, ss, z = val:match("^(%d%d%d%d)(%d%d)(%d%d)T(%d%d)(%d%d)(%d%d)(Z?)$")
    if y then
        local t = {
            year = tonumber(y), month = tonumber(m), day = tonumber(d),
            hour = tonumber(hh), min = tonumber(mm), sec = tonumber(ss),
        }
        local ts = os.time(t)
        -- shortcut: uses current UTC offset for 'Z' events; DST-crossing dates can shift by 1h.
        if z == "Z" then ts = ts + utc_offset_sec(ref_now) end
        return ts, false
    end
    local ay, am, ad = val:match("^(%d%d%d%d)(%d%d)(%d%d)$")
    if ay then
        return os.time({
            year = tonumber(ay), month = tonumber(am), day = tonumber(ad),
            hour = 0, min = 0, sec = 0,
        }), true
    end
    return nil, false
end

local function format_event_time(ts, all_day)
    if not ts then return "" end
    if all_day then return os.date("%Y-%m-%d (all day)", ts) end
    return os.date("%Y-%m-%d %H:%M", ts)
end

local function parse_ics(text, cal_name, ref_now)
    local now = ref_now or os.time()
    local dt = os.date("*t", now)
    local today_start = os.time({ year = dt.year, month = dt.month, day = dt.day, hour = 0, min = 0, sec = 0 })

    -- Unfold RFC 5545 continuation lines.
    local unfolded = (text or ""):gsub("\r\n", "\n"):gsub("\n[ \t]", "")
    local events = {}
    local cur = nil
    for line in unfolded:gmatch("[^\n]+") do
        if line == "BEGIN:VEVENT" then
            cur = {}
        elseif line == "END:VEVENT" then
            if cur and cur.summary and cur.ts then
                local cutoff = cur.all_day and today_start or now
                if cur.ts >= cutoff then
                    events[#events + 1] = {
                        ts = cur.ts,
                        all_day = cur.all_day,
                        when = format_event_time(cur.ts, cur.all_day),
                        title = cur.summary,
                        calendar = cal_name or "",
                        location = cur.location or "",
                    }
                end
            end
            cur = nil
        elseif cur then
            local k, v = line:match("^([^:]+):(.*)$")
            if k then
                local base = k:match("^([^;]+)"):upper()
                if base == "SUMMARY" then
                    cur.summary = trim(unescape_ics(v))
                elseif base == "LOCATION" then
                    cur.location = trim(unescape_ics(v))
                elseif base == "DTSTART" then
                    cur.ts, cur.all_day = parse_ics_time(v, now)
                end
            end
        end
    end
    return events
end

local function parse_khal(raw)
    local events = {}
    for line in (raw or ""):gmatch("[^\r\n]+") do
        local when, title, cal, loc = line:match("^([^\t]*)\t([^\t]*)\t([^\t]*)\t?(.*)$")
        if title and trim(title) ~= "" then
            events[#events + 1] = {
                when = trim(when),
                title = trim(title),
                calendar = trim(cal),
                location = trim(loc),
            }
        end
    end
    return events
end

local function parse_macos_osascript(raw)
    local events = {}
    for line in (raw or ""):gmatch("[^\r\n]+") do
        local ymd, sec_s, title, cal, loc = line:match("^(%d+)\t(%d+)\t([^\t]*)\t([^\t]*)\t?(.*)$")
        if ymd and title and trim(title) ~= "" then
            local n = tonumber(ymd)
            local sec = tonumber(sec_s) or 0
            local y = math.floor(n / 10000)
            local m = math.floor((n % 10000) / 100)
            local d = n % 100
            local ts = os.time({
                year = y, month = m, day = d,
                hour = math.floor(sec / 3600),
                min = math.floor((sec % 3600) / 60),
                sec = sec % 60,
            })
            events[#events + 1] = {
                ts = ts,
                when = format_event_time(ts, false),
                title = trim(title),
                calendar = trim(cal),
                location = trim(loc),
            }
        end
    end
    table.sort(events, function(a, b) return (a.ts or 0) < (b.ts or 0) end)
    return events
end

local function parse_icalbuddy(raw)
    local events = {}
    local cur = nil
    for line in (raw or ""):gmatch("[^\r\n]+") do
        if line:match("^•%s+") then
            if cur then events[#events + 1] = cur end
            cur = { title = trim(line:gsub("^•%s+", "")), when = "", calendar = "", location = "" }
        elseif cur then
            local s = trim(line)
            if s:match("^location:") then
                cur.location = trim(s:gsub("^location:", ""))
            elseif cur.when == "" and s ~= "" then
                cur.when = s
            end
        end
    end
    if cur then events[#events + 1] = cur end
    return events
end

local function khal_config_exists(env)
    local xdg = env_get(env, "XDG_CONFIG_HOME")
    if xdg and xdg ~= "" and file_exists(xdg .. "/khal/config") then return true end
    local home = env_get(env, "HOME") or ""
    return home ~= "" and file_exists(home .. "/.config/khal/config")
end

local function ics_paths(api, env)
    local paths = {}
    local from_env = env_get(env, "RAYMARCH_CALENDAR_ICS")
    if from_env and from_env ~= "" then
        for p in from_env:gmatch("[^:]+") do
            local t = trim(p)
            if t ~= "" then paths[#paths + 1] = t end
        end
    end
    local home = env_get(env, "HOME") or ""
    local xdg_cfg = env_get(env, "XDG_CONFIG_HOME")
    if not xdg_cfg or xdg_cfg == "" then xdg_cfg = home .. "/.config" end
    local conf = io.open(xdg_cfg .. "/raymarch/calendar.conf", "r")
    if conf then
        for line in conf:lines() do
            local t = trim(line)
            if t ~= "" and not t:match("^#") then paths[#paths + 1] = t end
        end
        conf:close()
    end
    local xdg_data = env_get(env, "XDG_DATA_HOME")
    if not xdg_data or xdg_data == "" then xdg_data = home .. "/.local/share" end
    paths[#paths + 1] = xdg_data .. "/korganizer"
    paths[#paths + 1] = xdg_data .. "/local-calendar"
    return paths
end

local function load_ics_events(api, env, ref_now)
    local roots = ics_paths(api, env)
    local argv = {"sh", "-c", 'for p in "$@"; do if [ -d "$p" ]; then find "$p" -maxdepth 3 -type f -name "*.ics"; elif [ -f "$p" ]; then printf "%s\\n" "$p"; fi; done; true', "_"}
    for _, p in ipairs(roots) do argv[#argv + 1] = p end
    local found = api.exec(argv) or ""
    local events, seen = {}, {}
    for file in found:gmatch("[^\r\n]+") do
        if not seen[file] then
            seen[file] = true
            local f = io.open(file, "r")
            if f then
                local content = f:read("a")
                f:close()
                local name = file:match("([^/]+)%.ics$") or "calendar"
                for _, ev in ipairs(parse_ics(content, name, ref_now)) do
                    events[#events + 1] = ev
                end
            end
        end
    end
    table.sort(events, function(a, b) return (a.ts or 0) < (b.ts or 0) end)
    return events
end

local MACOS_SCRIPT = [[
set nowDate to current date
set endDate to nowDate + (14 * days)
set out to ""
tell application "Calendar"
  repeat with c in calendars
    set cname to name of c
    set evs to (every event of c whose start date ≥ nowDate and start date ≤ endDate)
    repeat with e in evs
      set sd to start date of e
      set ymd to ((year of sd) * 10000) + (((month of sd) as integer) * 100) + (day of sd)
      set loc to ""
      try
        set loc to (location of e) as text
      end try
      set out to out & ymd & tab & (time of sd) & tab & (summary of e) & tab & cname & tab & loc & linefeed
    end repeat
  end repeat
end tell
return out
]]

local function to_rows(events, query)
    local q = trim(query):lower()
    local rows = {}
    for _, ev in ipairs(events) do
        local parts = {}
        if ev.when and ev.when ~= "" then parts[#parts + 1] = ev.when end
        if ev.calendar and ev.calendar ~= "" then parts[#parts + 1] = ev.calendar end
        if ev.location and ev.location ~= "" then parts[#parts + 1] = ev.location end
        local detail = table.concat(parts, " · ")
        if q == "" or ev.title:lower():find(q, 1, true) or detail:lower():find(q, 1, true) then
            local copy_text = detail ~= "" and (ev.title .. " (" .. detail .. ")") or ev.title
            rows[#rows + 1] = {
                title = ev.title,
                detail = detail,
                symbol = "calendar",
                actions = { { title = "Copy Event", copy = copy_text } },
            }
            if #rows >= MAX_EVENTS then break end
        end
    end
    return rows
end

local function list_events(query, api, env, ref_now)
    local events = {}
    if is_macos(api) then
        if has_exec("osascript", api) then
            local raw = api.exec({"osascript", "-e", MACOS_SCRIPT})
            if raw and trim(raw) ~= "" then events = parse_macos_osascript(raw) end
        end
        if #events == 0 and has_exec("icalBuddy", api) then
            local raw = api.exec({"icalBuddy", "-n", "-nc", "-nrd", "-li", tostring(MAX_EVENTS), "eventsToday+14"})
            if raw and trim(raw) ~= "" then events = parse_icalbuddy(raw) end
        end
    else
        if has_exec("khal", api) and khal_config_exists(env) then
            local raw = api.exec({
                "khal", "list", "-df", "",
                "--format", "{start-date} {start-time}\t{title}\t{calendar}\t{location}",
                "today", "14d",
            })
            if raw and trim(raw) ~= "" then events = parse_khal(raw) end
        end
        if #events == 0 then
            events = load_ics_events(api, env, ref_now)
        end
    end

    if #events == 0 then
        return { {
            title = "No upcoming events found",
            detail = is_macos(api)
                and "Check Calendar.app permissions or install icalBuddy"
                or "Configure khal or add .ics paths to ~/.config/raymarch/calendar.conf",
            symbol = "calendar",
        } }
    end
    return to_rows(events, query)
end

return {
    list = list_events,
    _internal = {
        parse_ics = parse_ics,
        parse_khal = parse_khal,
        parse_macos_osascript = parse_macos_osascript,
        parse_icalbuddy = parse_icalbuddy,
        to_rows = to_rows,
    },
}
