--[[--
Trang chủ: a calm home screen for KOReader. Today's English study (one tap into Hành Trình Tiếng Anh), the book being
read, the books as a cover grid, and a small bar to the file browser, the history, the game update and the menu.
It opens over the file browser when KOReader starts (the setting can turn that off) and always after a book is closed,
from the menu (Trang chủ; in a book also "Về Trang chủ" in its first tab) and from a gesture (Dispatcher action
"Trang chủ"). It only reads files, never changes them.
@module koplugin.TrangChu
--]]--
local Dispatcher = require("dispatcher")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Home = require("trangchu_ui")

local TrangChu = WidgetContainer:extend{
    name = "trangchu",
    is_doc_only = false,
}

-- For this run of KOReader: shown once at the start; a book was open (the home comes back when it closes); asked for
-- from inside a book (shown even with the setting off).
local shown_once, from_reader, wanted = false, false, false
local open_home -- the home on screen now, so a second gesture doesn't stack another one

local function on_start() return G_reader_settings:readSetting("trangchu_on_start") ~= false end

function TrangChu:init()
    Dispatcher:registerAction("trangchu_open", {
        category = "none", event = "TrangChuOpen", title = "Trang chủ", general = true,
    })
    self.ui.menu:registerToMainMenu(self)
    if self.ui.document then -- a book is open (the reader): the home comes back once it closes
        from_reader, self.in_book = true, true -- in_book: by CloseWidget KOReader has already let go of the document
        return
    end
    if wanted or from_reader or (on_start() and not shown_once) then -- after a book: always back here (the user, 2/12)
        shown_once, from_reader, wanted = true, false, false
        UIManager:nextTick(function() self:onTrangChuOpen() end) -- after the file browser is on screen
    end
end

function TrangChu:addToMainMenu(menu_items)
    menu_items.trangchu = {
        text = "Trang chủ",
        sorting_hint = "main",
        callback = function() self:onTrangChuOpen() end,
    }
    if self.ui.document then -- in a book, also in the first tab, where it is found (the user, 2/12: no way back)
        menu_items.trangchu_back = {
            text = "Về Trang chủ",
            sorting_hint = "navi", -- the reader menu's first tab ("navigation" is Settings ▸ Navigation)
            callback = function() self:onTrangChuOpen() end,
        }
    end
    if not self.ui.document then
        menu_items.trangchu_on_start = {
            text = "Mở Trang chủ khi vào KOReader",
            sorting_hint = "main",
            checked_func = on_start,
            callback = function() G_reader_settings:saveSetting("trangchu_on_start", not on_start()) end,
        }
    end
end

-- A book closing: if the file browser is back a moment later without the home (whatever path KOReader took), the home
-- comes up. Not when KOReader quits or another book opens: then there is no file browser.
function TrangChu:onCloseWidget()
    if not self.in_book then return end
    local path = self.path
    UIManager:scheduleIn(0.5, function()
        local FM, RUI = package.loaded["apps/filemanager/filemanager"], package.loaded["apps/reader/readerui"]
        if not (FM and FM.instance) or (RUI and RUI.instance) or (open_home and not open_home.closed) then return end
        local ok, home = pcall(Home.new, Home, { path = path })
        if ok and home then open_home = home; UIManager:show(home, "partial") end
    end)
end

function TrangChu:onTrangChuOpen()
    if self.ui.document then -- in a book: close it; the file browser that follows shows the home
        wanted = true
        if self.ui.onHome then self.ui:onHome() end
        return true
    end
    if open_home and not open_home.closed then return true end
    local ok, home = pcall(Home.new, Home, { path = self.path })
    if ok and home then
        open_home = home
        UIManager:show(home, "partial") -- no flash of its own: closing a book has just flashed (user 2/12)
    else
        require("logger").warn("Trang chủ:", home)
    end
    return true
end

return TrangChu
