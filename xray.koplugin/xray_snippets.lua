-- Snippets - passages of the book saved to a character, each with an
-- optional comment. Adds "Add character note" to the text selection menu.
local ConfirmBox = require("ui/widget/confirmbox")
local Event = require("ui/event")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local Menu = require("ui/widget/menu")
local PageText = require("xray_pagetext")
local Screen = require("device").screen
local TextViewer = require("ui/widget/textviewer")
local UIManager = require("ui/uimanager")
local util = require("util")

local Snippets = {}

-- Cut on a whole UTF-8 character
local function shorten(text, max_bytes)
    text = text:gsub("%s+", " ")
    if #text <= max_bytes then return text end
    return (text:sub(1, max_bytes):gsub("[\192-\255][\128-\191]*$", "")) .. "…"
end

local function showMenu(title, items)
    local menu = Menu:new{
        title = title,
        item_table = items,
        is_borderless = true,
        is_popout = false,
        title_bar_fm_style = true,
        width = Screen:getWidth(),
        height = Screen:getHeight(),
    }
    UIManager:show(menu)
    return menu
end

-- Adds the methods below to the plugin class
function Snippets.attach(XRayPlugin)

-- Notes are read from the file each time, so every screen shows the same data
function XRayPlugin:loadCharacterNotes()
    if not self.notes_manager then
        self.notes_manager = require("characternotes"):new()
    end
    self.character_notes = self.notes_manager:loadNotes(self.ui.document.file)
    return self.character_notes
end

function XRayPlugin:saveCharacterNotes()
    local saved = self.notes_manager:saveNotes(self.ui.document.file, self.character_notes)
    if not saved then
        UIManager:show(InfoMessage:new{ text = self.loc:t("notes_save_failed") })
    end
    return saved
end

-- Characters from the X-Ray data, then names that only exist in the notes:
-- typed by the reader, or no longer in the data after a new fetch
function XRayPlugin:getNoteCharacterNames()
    local names, seen = {}, {}
    for _, char in ipairs(self.characters or {}) do
        if type(char.name) == "string" and char.name ~= "" and not seen[char.name] then
            seen[char.name] = true
            table.insert(names, char.name)
        end
    end
    local extra = {}
    for name in pairs(self.character_notes or {}) do
        if not seen[name] then table.insert(extra, name) end
    end
    table.sort(extra)
    for _, name in ipairs(extra) do table.insert(names, name) end
    return names
end

function XRayPlugin:addSelectionMenuButton()
    if not self.ui.highlight or not self.ui.highlight.addToHighlightDialog then return end
    -- Sorted by key: this places it right after KOReader's "04_add_note"
    self.ui.highlight:addToHighlightDialog("04_xray_character_note", function(highlight)
        return {
            text = self.loc:t("add_character_note"),
            callback = function()
                local snippet = self:newSnippet(highlight.selected_text)
                highlight:onClose()
                if snippet then self:chooseSnippetCharacter(snippet) end
            end,
        }
    end)
end

function XRayPlugin:newSnippet(selected)
    local text = selected and selected.text and util.cleanupSelectedText(selected.text)
    if not text or text == "" then return nil end
    local snippet = { text = text, created_at = os.time() }
    if type(selected.pos0) == "string" then
        snippet.xpointer = selected.pos0 -- EPUB: page numbers change with the font size
    else
        snippet.page = type(selected.pos0) == "table" and selected.pos0.page or self.ui:getCurrentPage()
    end
    return snippet
end

function XRayPlugin:getSnippetPage(snippet)
    if snippet.xpointer then
        local ok, page = pcall(function()
            return self.ui.document:getPageFromXPointer(snippet.xpointer)
        end)
        return ok and page or nil
    end
    return snippet.page
end

function XRayPlugin:chooseSnippetCharacter(snippet)
    self:loadCharacterNotes()
    -- Characters named in the passage come first
    local groups = { {}, {}, {} }
    for _, name in ipairs(self:getNoteCharacterNames()) do
        table.insert(groups[PageText:matchName(name, snippet.text)], name)
    end

    local menu
    local items = {{
        text = "➕ " .. self.loc:t("other_character"),
        callback = function()
            UIManager:close(menu)
            self:askSnippetCharacterName(snippet)
        end,
    }}
    for _, group in ipairs(groups) do
        for _, name in ipairs(group) do
            table.insert(items, {
                text = name,
                callback = function()
                    UIManager:close(menu)
                    self:addSnippet(name, snippet)
                end,
            })
        end
    end
    menu = showMenu(self.loc:t("choose_character"), items)
end

function XRayPlugin:askSnippetCharacterName(snippet)
    local dialog
    dialog = InputDialog:new{
        title = self.loc:t("other_character"),
        buttons = {{
            {
                text = self.loc:t("cancel"),
                id = "close",
                callback = function() UIManager:close(dialog) end,
            },
            {
                text = self.loc:t("ok"),
                is_enter_default = true,
                callback = function()
                    local name = dialog:getInputText():gsub("^%s+", ""):gsub("%s+$", "")
                    if name == "" then return end
                    UIManager:close(dialog)
                    self:addSnippet(name, snippet)
                end,
            },
        }},
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

-- Ask for the optional comment, then call on_save with it
function XRayPlugin:editSnippetComment(name, snippet, on_save)
    local dialog
    dialog = InputDialog:new{
        title = string.format(self.loc:t("add_note_title"), name),
        description = "“" .. shorten(snippet.text, 300) .. "”",
        input = snippet.comment or "",
        input_hint = self.loc:t("snippet_comment_hint"),
        allow_newline = true,
        buttons = {{
            {
                text = self.loc:t("cancel"),
                id = "close",
                callback = function() UIManager:close(dialog) end,
            },
            {
                text = self.loc:t("save"),
                callback = function()
                    local comment = dialog:getInputText()
                    UIManager:close(dialog)
                    snippet.comment = comment ~= "" and comment or nil
                    on_save()
                end,
            },
        }},
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function XRayPlugin:addSnippet(name, snippet)
    self:editSnippetComment(name, snippet, function()
        self:loadCharacterNotes()
        self.notes_manager:addSnippet(self.character_notes, name, snippet)
        if self:saveCharacterNotes() then
            UIManager:show(InfoMessage:new{
                text = string.format(self.loc:t("note_saved"), name),
                timeout = 2,
            })
        end
    end)
end

-- All notes of one character: the general note, then the saved passages
function XRayPlugin:showNotesOfCharacter(name)
    local note = self:loadCharacterNotes()[name] or {}
    local char = { name = name }
    local items = {{
        text = "📝 " .. (note.text and shorten(note.text, 200) or self.loc:t("add_note")),
        callback = function()
            UIManager:close(self.snippets_menu)
            if note.text then
                self:showCharacterWithNote(char, note)
            else
                self:addCharacterNote(char)
            end
        end,
    }}
    for _, snippet in ipairs(note.snippets or {}) do
        local page = self:getSnippetPage(snippet)
        table.insert(items, {
            text = "“" .. shorten(snippet.text, 200) .. "”"
                .. (snippet.comment and "\n   " .. shorten(snippet.comment, 150) or ""),
            mandatory = page and tostring(page) or nil,
            callback = function() self:showSnippet(name, snippet) end,
        })
    end
    self.snippets_menu = showMenu(name, items)
end

function XRayPlugin:showSnippet(name, snippet)
    local page = self:getSnippetPage(snippet)
    local viewer
    local function refresh()
        if self.snippets_menu then UIManager:close(self.snippets_menu) end
        self:showNotesOfCharacter(name)
    end
    viewer = TextViewer:new{
        title = name,
        text = "“" .. snippet.text .. "”" .. (snippet.comment and "\n\n" .. snippet.comment or ""),
        buttons_table = {
            {
                {
                    text = page and string.format(self.loc:t("go_to_page"), page) or "—",
                    enabled = page ~= nil,
                    callback = function()
                        UIManager:close(viewer)
                        self:goToSnippet(snippet)
                    end,
                },
                {
                    text = self.loc:t("edit_note"),
                    callback = function()
                        UIManager:close(viewer)
                        self:editSnippetComment(name, snippet, function()
                            if self:saveCharacterNotes() then refresh() end
                        end)
                    end,
                },
            },
            {
                {
                    text = self.loc:t("delete"),
                    callback = function()
                        UIManager:show(ConfirmBox:new{
                            text = self.loc:t("delete_snippet_confirm"),
                            ok_text = self.loc:t("delete"),
                            cancel_text = self.loc:t("cancel"),
                            ok_callback = function()
                                UIManager:close(viewer)
                                self.notes_manager:deleteSnippet(self.character_notes, name, snippet)
                                if self:saveCharacterNotes() then refresh() end
                            end,
                        })
                    end,
                },
                {
                    text = self.loc:t("close"),
                    callback = function() UIManager:close(viewer) end,
                },
            },
        },
    }
    UIManager:show(viewer)
end

function XRayPlugin:goToSnippet(snippet)
    for _, key in ipairs{ "snippets_menu", "notes_menu", "characters_menu", "details_viewer", "full_menu" } do
        if self[key] then
            UIManager:close(self[key])
            self[key] = nil
        end
    end
    self.ui:handleEvent(Event:new("CloseReaderMenu"))
    if self.ui.link then self.ui.link:addCurrentLocationToStack() end -- so "Back" returns here
    if snippet.xpointer then
        self.ui:handleEvent(Event:new("GotoXPointer", snippet.xpointer, snippet.xpointer))
    else
        self.ui:handleEvent(Event:new("GotoPage", snippet.page))
    end
end

-- Character details with the reader's notes below them.
-- Returns false if there are none.
function XRayPlugin:showDetailsWithNotes(name, details)
    local note = self:loadCharacterNotes()[name]
    if not note then return false end
    local parts = { details, "──────────\n" .. self.loc:t("menu_character_notes") }
    if note.text then table.insert(parts, note.text) end
    for _, snippet in ipairs(note.snippets or {}) do
        local page = self:getSnippetPage(snippet)
        table.insert(parts, "“" .. snippet.text .. "”" .. (page and " (" .. page .. ")" or "")
            .. (snippet.comment and "\n→ " .. snippet.comment or ""))
    end
    self.details_viewer = TextViewer:new{
        title = name,
        text = table.concat(parts, "\n\n"),
        buttons_table = {{
            {
                text = self.loc:t("edit_note"),
                callback = function()
                    UIManager:close(self.details_viewer)
                    self:showNotesOfCharacter(name)
                end,
            },
            {
                text = self.loc:t("close"),
                callback = function() UIManager:close(self.details_viewer) end,
            },
        }},
    }
    UIManager:show(self.details_viewer)
    return true
end

end

return Snippets
