-- PageText - strict spoiler-free mode.
-- Sends the AI only the book text up to the reader's current page, then
-- removes anything from the answer whose name is not in that text.
local logger = require("logger")

local PageText = {}

-- Most text sent per request, in bytes. Longer extracts lose their middle.
PageText.MAX_BYTES = { gemini = 700000, chatgpt = 300000 }
-- Less than this is only a cover or title page.
PageText.MIN_BYTES = 500

local LANGUAGE_NAMES = {
    en = "English", tr = "Turkish", es = "Spanish", pt_br = "Brazilian Portuguese",
}

-- Titles and generic words that say nothing about who a character is
local IGNORED_WORDS = {}
for word in ([[the a an of and mr mrs ms miss dr sir lady lord madam master captain
    narrator unnamed unknown protagonist author first second
    narrador narradora el la los las de del don doña señor señora sr sra
    o os as do da dos das e seu dona senhor senhora
    anlatıcı bay bayan bey hanım efendi ve]]):gmatch("%S+") do
    IGNORED_WORDS[word] = true
end

-- EPUB and other reflowable books: page is the last page to include
local function getReflowableText(doc, page, total)
    -- The range ends where the following page starts. There is no following
    -- page at the very end of the book, so stop at the start of the last one.
    local end_page = math.min(page + 1, total)
    return doc:getTextFromXPointers(doc:getPageXPointer(1), doc:getPageXPointer(end_page))
end

-- PDF and DjVu: only text embedded in the file, never OCR
local function getPagedText(doc, page)
    local parts = {}
    for p = 1, page do
        local ok, lines = pcall(doc.getPageTextBoxes, doc, p)
        if ok and type(lines) == "table" then
            for _, line in ipairs(lines) do
                local words = {}
                for _, box in ipairs(line) do
                    if box.word then table.insert(words, box.word) end
                end
                table.insert(parts, table.concat(words, " "))
            end
        end
    end
    return table.concat(parts, "\n")
end

-- Text from the start of the book to the end of the given page, or nil
function PageText:getTextUpToPage(ui, page)
    local doc = ui.document
    local ok, text = pcall(function()
        if ui.rolling then
            return getReflowableText(doc, page, doc:getPageCount())
        end
        return getPagedText(doc, page)
    end)
    if not ok or type(text) ~= "string" then
        logger.warn("PageText: could not read text:", text)
        return nil
    end
    -- Control characters are not valid in the request
    text = text:gsub("[%z\1-\8\11-\31]", " ")
    logger.info("PageText: read", #text, "bytes up to page", page)
    if #text < self.MIN_BYTES then return nil end
    return text
end

-- Keep the opening and the most recent part if the text is too long.
-- Cuts on spaces so that no UTF-8 character is split.
function PageText:limit(text, max_bytes)
    if #text <= max_bytes then return text end
    local head_end = text:find(" ", math.floor(max_bytes * 0.4), true)
    local tail_start = text:find(" ", #text - math.floor(max_bytes * 0.6), true)
    if not head_end or not tail_start or head_end >= tail_start then return text end
    logger.warn("PageText: text too long, leaving out the middle")
    return text:sub(1, head_end) .. "\n[...]\n" .. text:sub(tail_start)
end

-- template is the localized spoiler-free prompt; only its JSON format is used
function PageText:buildPrompt(title, author, text, language, template)
    local json_format = template:sub((template:find("{", 1, true)))
    return table.concat({
        "BOOK EXTRACT START\n", text, "\nBOOK EXTRACT END\n\n",
        'The extract above is from "', title, '" by ', author, ". ",
        "It is everything the reader has read so far. Create X-Ray data for it.\n\n",
        "STRICT RULES:\n",
        "1. Use ONLY the extract. You may know this book: ignore that knowledge completely. ",
        "The reader must not learn anything that is not stated in the extract.\n",
        "2. Never hint at, foreshadow or confirm anything later: no future events, deaths, ",
        "relationships, hidden identities, or remarks that someone will become important.\n",
        "3. The extract usually stops in the middle of a scene. Stop exactly where it stops. ",
        "Never complete, resolve or explain the last scene, or any open question or mystery.\n",
        "4. characters: list every story character named in the extract, including those only ",
        "mentioned briefly, up to 30, most prominent first. Write names exactly as the extract does. ",
        "Describe only what the extract says about them. If little is said, keep it short. ",
        "Do not list the author or people from the preface, dedication or notes.\n",
        "5. role: judge it from the extract alone. Do not label anyone an antagonist ",
        "unless the extract already shows it.\n",
        "6. locations, themes, timeline and summary: only what is in the extract.\n",
        "7. timeline: up to 25 events in the order they are told, one short sentence each. ",
        'Each event also needs an "evidence" field: 5 to 12 consecutive words copied exactly ',
        "from the extract that show the event happening. Leave out events you cannot quote.\n",
        "8. historical_figures: only real people named in the extract. Use [] if there are none.\n",
        "9. author_bio: 2-3 sentences about the author's life. Do not describe this book's plot.\n",
        "10. Write all values except evidence in ", LANGUAGE_NAMES[language] or "English", ".\n\n",
        "Reply with ONLY valid JSON in this format:\n", json_format,
    })
end

-- Lower-case, with typographic quotes, dashes and spaces turned into spaces
local function normalize(s)
    return (s:gsub("\226\128[\128-\191]", " "):gsub("\194[\160-\191]", " "):lower())
end

local function isLetter(byte)
    return byte and (byte >= 128 or (byte >= 97 and byte <= 122))
end

-- Whole-word search, so that "Cal" is not found in "California"
local function containsWord(text, word)
    -- Chinese, Japanese and Korean have no spaces between words
    local whole = not word:find("[\227-\237]")
    local from = 1
    while true do
        local s, e = text:find(word, from, true)
        if not s then return false end
        if not whole or not (isLetter(text:byte(s - 1)) or isLetter(text:byte(e + 1))) then
            return true
        end
        from = s + 1
    end
end

-- Number of proper name words in name, and how many of them are in the text
local function countNameWords(name, text)
    name = name:gsub("%b()", " "):gsub("\226\128[\128-\191]", " ")
    local checked, found = 0, 0
    for word in name:gmatch("[%w\128-\255]+") do
        local lower = normalize(word)
        if #word > 1 and word:find("^[%u\128-\255]") and not IGNORED_WORDS[lower] then
            checked = checked + 1
            if containsWord(text, lower) then found = found + 1 end
        end
    end
    return checked, found
end

-- 1: the whole name is in the text, 2: part of it is, 3: none of it is
function PageText:matchName(name, text)
    local checked, found = countNameWords(name, normalize(text))
    if found == 0 then return 3 end
    return found == checked and 1 or 2
end

-- need_all: every name word must be in the text, otherwise one is enough.
-- Descriptions without a proper name ("the maid") are accepted.
local function nameInText(name, text, need_all)
    if type(name) ~= "string" then return false end
    local checked, found = countNameWords(name, text)
    if checked == 0 then return true end
    if need_all then return found == checked end
    return found > 0
end

local function filterList(list, text, need_all)
    local kept = {}
    for _, item in ipairs(type(list) == "table" and list or {}) do
        local name = type(item) == "table" and item.name or item
        if nameInText(name, text, need_all) then
            table.insert(kept, item)
        else
            logger.info("PageText: removed an entry that is not in the text read so far")
        end
    end
    return kept
end

-- Only words and single spaces, to compare quotes regardless of punctuation
local function wordsOnly(s)
    return (normalize(s):gsub("[^%w\128-\255]+", " "):gsub("^ ", ""):gsub(" $", ""))
end

-- Keep only the events whose quote really is in the text
local function filterTimeline(timeline, text)
    text = " " .. wordsOnly(text) .. " "
    local kept = {}
    for _, event in ipairs(type(timeline) == "table" and timeline or {}) do
        local quote = type(event) == "table" and type(event.evidence) == "string" and wordsOnly(event.evidence)
        if quote and #quote >= 10 and text:find(quote, 1, true) then
            event.evidence = nil
            table.insert(kept, event)
        else
            logger.info("PageText: removed an event without a matching quote")
        end
    end
    return kept
end

-- Remove people, places and events that are not in the text
function PageText:filter(data, text)
    text = normalize(text)
    data.timeline = filterTimeline(data.timeline, text)
    data.characters = filterList(data.characters, text, true)
    data.locations = filterList(data.locations, text, true)
    data.historical_figures = filterList(data.historical_figures, text, false)
    return data
end

return PageText
