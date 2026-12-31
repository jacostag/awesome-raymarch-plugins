local mod = assert(dofile("plugins/teams/init.lua"))
local d = mod._internal

assert(d.valid_url("msteams://teams.microsoft.com/l/chat/0/0"))
assert(d.valid_url("https://teams.microsoft.com/_#/calendarv2"))
assert(not d.valid_url("javascript:alert(1)"))

local favs = d.parse_conf("# comment\nStandup | msteams://teams.microsoft.com/l/meetup-join/123\nbad | file:///x\n")
assert(#favs == 1 and favs[1].title == "Standup")

local rows = mod.list("calendar", {}, { HOME = "/nonexistent" })
assert(#rows == 1 and rows[1].title == "Teams: Calendar")

print("teams_test passed")
