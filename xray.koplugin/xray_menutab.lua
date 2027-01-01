-- MenuTab - an X-Ray icon in the top row of the reader menu
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")

local MenuTab = {
    ID = "xray_tab",
    POSITION = 2, -- KOReader adds unsorted items to the first tab, so stay out of it
    FALLBACK_ICON = "appbar.search",
}

-- KOReader only looks up icons by name inside its own icon folders, so the
-- name has to lead from there to the plugin folder: up to the root of the
-- file system, then down the absolute path.
function MenuTab.getIcon(plugin_path)
    local path = plugin_path
    if type(path) ~= "string" then return MenuTab.FALLBACK_ICON end
    if path:sub(1, 1) ~= "/" then
        path = (lfs.currentdir() or "") .. "/" .. path
    end
    path = path .. "/icons/xray"
    if lfs.attributes(path .. ".svg", "mode") ~= "file" then
        logger.warn("MenuTab: icon not found:", path)
        return MenuTab.FALLBACK_ICON
    end
    return string.rep("../", 32) .. path:gsub("^/+", "")
end

-- Called while KOReader collects the menu items, before it sorts them.
-- If the reader has a custom menu order without this tab, KOReader leaves it
-- out, and X-Ray is still in the Tools menu.
function MenuTab.add(menu_items, items, plugin_path)
    local ok, order = pcall(require, "ui/elements/reader_menu_order")
    local tabs = ok and type(order) == "table" and order["KOMenu:menu_buttons"]
    if type(tabs) ~= "table" then return end

    local found = false
    for _, id in ipairs(tabs) do
        if id == MenuTab.ID then found = true end
    end
    if not found then table.insert(tabs, MenuTab.POSITION, MenuTab.ID) end
    order[MenuTab.ID] = {} -- the items are already in order

    items.icon = MenuTab.getIcon(plugin_path)
    menu_items[MenuTab.ID] = items
end

return MenuTab
