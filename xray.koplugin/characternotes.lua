-- CharacterNotes - Personal notes for characters
local logger = require("logger")
local lfs = require("libs/libkoreader-lfs")
local DocSettings = require("docsettings")

local CharacterNotes = {}

function CharacterNotes:new(o)
    o = o or {}
    setmetatable(o, self)
    self.__index = self
    return o
end

-- Get notes file path
function CharacterNotes:getNotesPath(book_path)
    if not book_path then
        return nil
    end
    
    local cache_dir = DocSettings:getSidecarDir(book_path)
    local notes_file = cache_dir .. "/xray_notes.lua"
    
    return notes_file
end

-- Load all notes for a book
function CharacterNotes:loadNotes(book_path)
    local notes_file = self:getNotesPath(book_path)
    if not notes_file then
        return {}
    end
    
    local attr = lfs.attributes(notes_file)
    if not attr then
        logger.info("CharacterNotes: No notes file found")
        return {}
    end
    
    local success, notes = pcall(function()
        return dofile(notes_file)
    end)
    
    if success and notes then
        logger.info("CharacterNotes: Loaded", self:countNotes(notes), "notes")
        return notes
    end
    
    return {}
end

-- Save notes for a book
function CharacterNotes:saveNotes(book_path, notes)
    local notes_file = self:getNotesPath(book_path)
    if not notes_file then
        return false
    end
    
    local success, saved = pcall(function()
        -- The sidecar folder does not exist yet in a newly opened book
        local dir = notes_file:match("(.+)/[^/]+$")
        if dir and not lfs.attributes(dir) then
            lfs.mkdir(dir)
        end
        local f = io.open(notes_file, "w")
        if f then
            f:write("-- X-Ray Character Notes\n")
            f:write("return " .. self:serialize(notes))
            f:close()
            logger.info("CharacterNotes: Saved notes to:", notes_file)
            return true
        end
        return false
    end)
    
    return success and saved
end

-- Get note for a specific character
function CharacterNotes:getNote(notes, character_name)
    if not notes or not character_name then
        return nil
    end
    
    return notes[character_name]
end

-- Add or update note for a character
function CharacterNotes:setNote(notes, character_name, note_text)
    if not notes or not character_name then
        return false
    end
    
    if note_text == "" then
        return self:deleteNote(notes, character_name)
    end
    
    -- Keep the saved passages
    local note = notes[character_name] or {}
    note.text = note_text
    note.updated_at = os.time()
    notes[character_name] = note
    
    logger.info("CharacterNotes: Updated note for:", character_name)
    return true
end

-- Delete note for a character
function CharacterNotes:deleteNote(notes, character_name)
    if not notes or not character_name then
        return false
    end
    
    local note = notes[character_name]
    if note and note.snippets and #note.snippets > 0 then
        note.text = nil -- keep the saved passages
    else
        notes[character_name] = nil
    end
    logger.info("CharacterNotes: Deleted note for:", character_name)
    return true
end

-- Save a passage of the book for a character
function CharacterNotes:addSnippet(notes, character_name, snippet)
    local note = notes[character_name] or {}
    note.snippets = note.snippets or {}
    table.insert(note.snippets, snippet)
    note.updated_at = os.time()
    notes[character_name] = note
end

-- Delete a saved passage, and the character's entry if nothing is left
function CharacterNotes:deleteSnippet(notes, character_name, snippet)
    local note = notes[character_name]
    if not note or not note.snippets then return end
    for i, saved in ipairs(note.snippets) do
        if saved == snippet then
            table.remove(note.snippets, i)
            break
        end
    end
    if #note.snippets == 0 then note.snippets = nil end
    if not note.snippets and not note.text then notes[character_name] = nil end
end

-- Count total notes
function CharacterNotes:countNotes(notes)
    if not notes then
        return 0
    end
    
    local count = 0
    for _ in pairs(notes) do
        count = count + 1
    end
    
    return count
end

-- Serialize table to string
function CharacterNotes:serialize(obj, indent)
    indent = indent or ""
    local t = type(obj)
    
    if t == "table" then
        local s = "{\n"
        for k, v in pairs(obj) do
            s = s .. indent .. "  "
            if type(k) == "string" then
                s = s .. "[" .. string.format("%q", k) .. "] = "
            else
                s = s .. "[" .. k .. "] = "
            end
            s = s .. self:serialize(v, indent .. "  ") .. ",\n"
        end
        s = s .. indent .. "}"
        return s
    elseif t == "string" then
        return string.format("%q", obj)
    elseif t == "number" or t == "boolean" then
        return tostring(obj)
    else
        return "nil"
    end
end

return CharacterNotes
