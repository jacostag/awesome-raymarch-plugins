--[[raymarch
name = "Synonyms"
description = "Look up synonyms via WordNet or dictd"
symbol = "text.book.closed"

[commands.search]
name = "Synonyms: Search"
description = "Look up synonyms for a word"
argument = "Word"
output = "items"
]]
-- Interleave thesaurus senses, stripping usage labels and keeping multi-word choices intact.
local labels = {
    "British English", "North American English", "US English", "Canadian English",
    "Australian and New Zealand English", "Australian English", "New Zealand English",
    "Scottish English", "Irish English", "South African English", "Indian English",
    "informal", "formal", "literary", "archaic", "dated", "rare", "humorous",
    "derogatory", "vulgar slang", "slang", "dialect", "technical"
}

local function clean(text)
    text = text:match("^%s*(.-)%s*$")
    while text:find("^%b[]") do
        text = text:gsub("^%b[]%s*", "")
    end
    return (text:gsub("[.;]+$", ""):gsub("%s+$", ""))
end

local function stripLabels(group)
    while true do
        local before = group
        for _, label in ipairs(labels) do
            if group:find("^" .. label .. ",? ") then
                group = group:sub(#label + 1):gsub("^[, ]+", ""):gsub("[, ]+$", "")
                break
            end
        end
        if group == before then return group end
    end
end

local function choices(senses)
    -- The first group of every sense precedes regional or less common variants.
    local groups, result = {}, {}
    for i, sense in ipairs(senses) do
        local depth = 0
        for group in sense:gmatch("[^;]+") do
            depth = depth + 1
            groups[depth] = groups[depth] or {}
            for item in stripLabels(clean(group)):gmatch("[^,]+") do
                local term = clean(item)
                if term ~= "" then
                    table.insert(groups[depth], {sense = i, text = term})
                end
            end
        end
    end
    for _, group in ipairs(groups) do
        for _, choice in ipairs(group) do result[#result + 1] = choice end
    end
    return result
end

local function parse_wordnet(raw)
    local senses = {}
    for line in (raw or ""):gmatch("[^\r\n]+") do
        local body = line:match("^%s*=>%s*(.+)$")
        if body then senses[#senses + 1] = body end
    end
    return senses
end

local function parse_dict(raw)
    local senses, buf = {}, {}
    local function flush()
        if #buf > 0 then
            senses[#senses + 1] = table.concat(buf, " ")
            buf = {}
        end
    end
    for line in (raw or ""):gmatch("[^\r\n]+") do
        if line:match("^%s+%S") then
            buf[#buf + 1] = line:match("^%s*(.-)%s*$")
        elseif line:match("^%s*$") then
            flush()
        end
    end
    flush()
    return senses
end

local function search_synonyms(query, api)
    local word = (query or ""):match("^%s*(.-)%s*$")
    assert(word ~= "" and not word:match("^%-") and not word:find("[%c]"), "Enter a word")
    local senses = {}
    if api.exec({"sh", "-c", "command -v wn >/dev/null 2>&1"}) ~= nil then
        local raw = api.exec({"wn", word, "-synsn", "-synsa", "-synsv", "-synsr"})
        senses = parse_wordnet(raw)
    elseif api.exec({"sh", "-c", "command -v dict >/dev/null 2>&1"}) ~= nil then
        local raw = api.exec({"dict", "-d", "moby-thesaurus", "--", word})
        senses = parse_dict(raw)
    else
        error("Install wordnet (wn) or dictd (dict) to look up synonyms")
    end
    local items = choices(senses)
    local rows = {}
    for i, c in ipairs(items) do
        rows[i] = {
            title = c.text,
            detail = "sense " .. tostring(c.sense),
            actions = {
                { title = "Copy", copy = c.text },
            }
        }
    end
    return rows
end

return { choices = choices, search = search_synonyms, _parse_wordnet = parse_wordnet, _parse_dict = parse_dict }
