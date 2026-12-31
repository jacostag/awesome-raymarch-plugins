-- Lua 5.4 tests for plugins/bookmarks/init.lua.
local plugin = assert(dofile("plugins/bookmarks/init.lua"))
local internal = plugin._internal

-- URL validation.
assert(internal.valid_url("https://github.com/jacostag"))
assert(internal.valid_url("http://localhost:8080/app"))
assert(not internal.valid_url("javascript:alert(1)"))
assert(not internal.valid_url("file:///etc/passwd"))
assert(not internal.valid_url("https://a.com\nrm -rf /"))

-- Chromium nested folder parsing.
local chrom = [[
{
  "roots": {
    "bookmark_bar": {
      "type": "folder",
      "children": [
        {"type": "url", "name": "GitHub", "url": "https://github.com"},
        {"type": "folder", "name": "Docs", "children": [
          {"type": "url", "name": "Lua 5.4", "url": "https://www.lua.org/manual/5.4/"},
          {"type": "url", "name": "Evil", "url": "javascript:void(0)"}
        ]}
      ]
    }
  }
}
]]
local c_items = internal.parse_chromium_json(chrom, "Brave")
assert(#c_items == 2 and c_items[1].browser == "Brave")

-- Firefox TSV parsing.
local ff = internal.parse_firefox_tsv("Raymarch\thttps://example.com\nBad\tfile:///tmp\n", "Firefox")
assert(#ff == 1 and ff[1].title == "Raymarch" and ff[1].browser == "Firefox")

-- Rejects invalid URLs on open.
assert(not pcall(plugin.open, "javascript:alert(1)", { os = "linux", has_exec = function() return true end, exec = function() return "" end }))

-- CDP tabs parsing.
local tabs = internal.parse_cdp_tabs('[{"type":"page","title":"Docs","url":"https://example.com"},{"type":"background_page","title":"BG","url":"https://bg.com"}]')
assert(#tabs == 1 and tabs[1].title == "Docs")

-- Runner syntax check.
assert(os.execute("RAYMARCH_LUA_FILE='plugins/bookmarks/init.lua' RAYMARCH_COMMAND_ID='plugin:bookmarks:list' RAYMARCH_CHECK=1 lua5.4 lua/runner.lua < plugins/bookmarks/init.lua"))

print("bookmarks_test.lua: ok")
