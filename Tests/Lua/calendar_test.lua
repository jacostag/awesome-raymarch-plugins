-- Lua 5.4 tests for plugins/calendar/init.lua.
local plugin = assert(dofile("plugins/calendar/init.lua"))
local internal = plugin._internal

local ref_now = os.time({ year = 2026, month = 12, day = 30, hour = 12, min = 0, sec = 0 })

-- ICS parsing: line unfolding, past event filtering, sorting, all-day, escaping.
local sample_ics = table.concat({
    "BEGIN:VCALENDAR",
    "BEGIN:VEVENT",
    "SUMMARY:Past Event",
    "DTSTART:20261229T100000",
    "END:VEVENT",
    "BEGIN:VEVENT",
    "SUMMARY:Later Sync\\, Q1",
    "DTSTART:20270102T150000",
    "LOCATION:Room B",
    "END:VEVENT",
    "BEGIN:VEVENT",
    "SUMMARY:Folded Very Long",
    " Title Here",
    "DTSTART:20261230T140000",
    "LOCATION:Zoom",
    "END:VEVENT",
    "BEGIN:VEVENT",
    "SUMMARY:Holiday",
    "DTSTART;VALUE=DATE:20261230",
    "END:VEVENT",
    "BEGIN:VEVENT",
    "SUMMARY:Fourth Event",
    "DTSTART:20270105T090000",
    "END:VEVENT",
    "END:VCALENDAR",
}, "\r\n")

local parsed = internal.parse_ics(sample_ics, "Work", ref_now)
table.sort(parsed, function(a, b) return a.ts < b.ts end)
assert(#parsed == 4, "expected 4 upcoming events, got " .. #parsed)
assert(parsed[1].title == "Holiday" and parsed[1].all_day == true)
assert(parsed[2].title == "Folded Very LongTitle Here" and parsed[2].location == "Zoom")
assert(parsed[3].title == "Later Sync, Q1" and parsed[3].location == "Room B")

-- Limited to next 3 events.
local rows = internal.to_rows(parsed, "")
assert(#rows == 3 and rows[1].title == "Holiday" and rows[3].title == "Later Sync, Q1")
assert(rows[2].detail:find("Work", 1, true) and rows[2].detail:find("Zoom", 1, true))

-- khal parser.
local khal_evs = internal.parse_khal(
    "2026-12-30 15:00\tStandup\tWork\tRoom 1\n2026-12-31 09:00\tDentist\tPersonal\t\n"
)
assert(#khal_evs == 2 and khal_evs[1].title == "Standup" and khal_evs[1].location == "Room 1" and khal_evs[2].calendar == "Personal")

-- macOS osascript parser.
local mac_evs = internal.parse_macos_osascript(
    "20270102\t36000\tLater\tWork\t\n20261230\t54000\tSoon\tPersonal\tCafe\n"
)
assert(#mac_evs == 2 and mac_evs[1].title == "Soon" and mac_evs[1].location == "Cafe")

-- icalBuddy parser.
local ib_evs = internal.parse_icalbuddy("• Design Review\n    tomorrow at 10:00\n    location: HQ\n• Lunch\n    tomorrow at 12:30\n")
assert(#ib_evs == 2 and ib_evs[1].title == "Design Review" and ib_evs[1].location == "HQ")

-- End-to-end with temp .ics file.
local tmp = assert(io.popen("mktemp -d", "r")):read("l")
local ics_path = tmp .. "/work.ics"
local f = assert(io.open(ics_path, "w"))
f:write(sample_ics)
f:close()
local live_rows = plugin.list("", {
    os = "linux",
    has_exec = function() return false end,
    exec = function() return ics_path .. "\n" end,
}, { HOME = tmp, XDG_CONFIG_HOME = tmp .. "/cfg", XDG_DATA_HOME = tmp .. "/data", RAYMARCH_CALENDAR_ICS = ics_path }, ref_now)
assert(#live_rows == 3 and live_rows[1].title == "Holiday")
assert(os.execute("rm -rf '" .. tmp .. "'"))

-- Unconfigured fallback returns helpful item instead of error.
local empty = plugin.list("", {
    os = "linux",
    has_exec = function() return false end,
    exec = function() return "" end,
}, { HOME = "/nonexistent" }, ref_now)
assert(#empty == 1 and empty[1].title == "No upcoming events found")

-- Runner syntax check.
assert(os.execute("RAYMARCH_LUA_FILE='plugins/calendar/init.lua' RAYMARCH_COMMAND_ID='plugin:calendar:list' RAYMARCH_CHECK=1 lua5.4 lua/runner.lua < plugins/calendar/init.lua"))

print("calendar_test.lua: ok")
