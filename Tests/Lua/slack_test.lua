local mod = assert(dofile("plugins/slack/init.lua"))
local d = mod._internal

assert(d.valid_url("slack://channel?team=T1&id=C1"))
assert(d.valid_url("https://app.slack.com/client"))
assert(not d.valid_url("javascript:alert(1)"))

local favs = d.parse_conf("# comment\n#eng | slack://channel?team=T1&id=C2\nbad | file:///etc/passwd\n")
assert(#favs == 1 and favs[1].title == "#eng")

local rows = mod.list("unreads", {}, { HOME = "/nonexistent" })
assert(#rows == 1 and rows[1].title == "Slack: Unreads")

print("slack_test passed")
