-- Lua 5.4 tests for plugins/clipboard/init.lua (KDE Klipper, cliphist, local JSON).
local plugin = assert(dofile("plugins/clipboard/init.lua"))
local internal = plugin._internal

-- Helpers: deterministic ID, UTF-8-safe preview, JSON round-trip.
local id_a = internal.entry_id("hello world")
assert(id_a == internal.entry_id("hello world"))
assert(id_a ~= internal.entry_id("hello world!"))
assert(internal.preview_text("line1\n\tline2") == "line1 line2")
assert(internal.preview_text("   ") == "(whitespace)")
local rt = internal.decode_json(internal.encode_json({ { id = "1", text = "hi\n\"q\"" } }))
assert(rt[1].id == "1" and rt[1].text == "hi\n\"q\"")

-- Backend selection across OS/DE.
local function make_api(os_name, avail, exec_fn, clip)
    return {
        os = os_name,
        has_exec = function(n) return avail[n] == true end,
        exec = exec_fn or function() return "" end,
        clipboard = clip,
    }
end
assert(internal.detect_backend(make_api("macos", { cliphist = true, qdbus6 = true }), { XDG_CURRENT_DESKTOP = "KDE" }) == "local")
assert(internal.detect_backend(make_api("linux", { qdbus6 = true, cliphist = true }), { XDG_CURRENT_DESKTOP = "KDE" }) == "klipper")
assert(internal.detect_backend(make_api("linux", { cliphist = true }), { XDG_CURRENT_DESKTOP = "GNOME" }) == "cliphist")
assert(internal.detect_backend(make_api("linux", {}), { XDG_CURRENT_DESKTOP = "GNOME" }) == "local")

-- Temp XDG_DATA_HOME for isolated favorites/history tests.
local tmp = assert(io.popen("mktemp -d", "r")):read("l")
local env = { XDG_DATA_HOME = tmp, HOME = tmp, XDG_CURRENT_DESKTOP = "KDE" }

-- KDE Klipper list, copy, favorite pin/unpin, single-entry delete via replay.
local klipper_items = { "newest", "middle", "oldest" }
local klipper_calls = {}
local klipper_api = make_api("linux", { qdbus6 = true }, function(argv)
    local method = argv[4] or ""
    klipper_calls[#klipper_calls + 1] = method .. ":" .. tostring(argv[5] or "")
    if method:find("getClipboardHistoryMenu", 1, true) then
        return table.concat(klipper_items, "\n") .. "\n"
    elseif method:find("getClipboardHistoryItem", 1, true) then
        local idx = tonumber(argv[5]) + 1
        return (klipper_items[idx] or "") .. "\n"
    elseif method:find("clearClipboardHistory", 1, true) then
        klipper_items = {}
        return ""
    elseif method:find("setClipboardContents", 1, true) then
        table.insert(klipper_items, 1, argv[5])
        return ""
    end
    return ""
end)

local rows = plugin.list("", klipper_api, env)
assert(#rows == 3 and rows[1].title == "newest" and rows[3].title == "oldest")

-- Pin "oldest" as favorite -> appears first with star.
local mid_id = internal.entry_id("middle")
local old_id = internal.entry_id("oldest")
assert(plugin.favorite(old_id, klipper_api, env):find("Pinned", 1, true))
rows = plugin.list("", klipper_api, env)
assert(rows[1].title == "★ oldest" and rows[2].title == "newest" and rows[3].title == "middle")

-- Delete "middle" -> Klipper replays newest + oldest in order.
assert(plugin.delete(mid_id, klipper_api, env):find("Deleted", 1, true))
assert(#klipper_items == 2 and klipper_items[1] == "newest" and klipper_items[2] == "oldest")

-- Unfavorite "oldest".
assert(plugin.favorite(old_id, klipper_api, env):find("Removed", 1, true))

-- Local/macOS backend: polls current clipboard, deduplicates, deletes.
local mac_env = { XDG_DATA_HOME = tmp .. "/mac", HOME = tmp .. "/mac" }
local cur_clip = "alpha"
local copied = nil
local mac_api = make_api("macos", {}, function() return "" end, {
    read = function() return cur_clip end,
    write = function(v) copied = v; return true end,
})
assert(#plugin.list("", mac_api, mac_env) == 1)
cur_clip = "beta"
local mac_rows = plugin.list("", mac_api, mac_env)
assert(#mac_rows == 2 and mac_rows[1].title == "beta" and mac_rows[2].title == "alpha")
assert(plugin.copy(internal.entry_id("alpha"), mac_api, mac_env):find("alpha", 1, true))
assert(copied == "alpha")

-- Rejects invalid IDs.
assert(not pcall(plugin.copy, "-bad;id", mac_api, mac_env))
assert(not pcall(plugin.delete, "", mac_api, mac_env))

-- cliphist list parser.
local ch = internal.parse_cliphist_list("42\thello\n99\tsecond item\n")
assert(#ch == 2 and ch[1].id == "ch_42" and ch[1].cliphist_id == "42" and ch[2].preview == "second item")

-- Ensure existing macOS helper plugins/clipboard/typewrite.lua is untouched and valid.
local tw = assert(dofile("plugins/clipboard/typewrite.lua"))
assert(type(tw.strokes) == "function")

assert(os.execute("rm -rf '" .. tmp .. "'"))
assert(os.execute("RAYMARCH_LUA_FILE='plugins/clipboard/init.lua' RAYMARCH_COMMAND_ID='plugin:clipboard:list' RAYMARCH_CHECK=1 lua5.4 lua/runner.lua < plugins/clipboard/init.lua"))

print("clipboard_test.lua: ok")
