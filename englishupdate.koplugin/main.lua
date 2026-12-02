--[[--
Cập nhật phần mềm: updates the English game, the Trang chủ home screen and itself over Wi-Fi from GitHub (not the
Kindle firmware, which stays blocked).
Only files whose md5 differs from the installed manifest are downloaded, each one is checked (size + md5) in a
staging folder, and nothing is replaced unless every file arrived. See englishupdate_core.lua.
@module koplugin.EnglishUpdate
--]]--

local ConfirmBox = require("ui/widget/confirmbox")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Updater = require("englishupdate_core")

local EnglishUpdate = WidgetContainer:extend{
    name = "englishupdate",
    is_doc_only = false,
}

function EnglishUpdate:init()
    self.ui.menu:registerToMainMenu(self)
end

function EnglishUpdate:addToMainMenu(menu_items)
    menu_items.englishupdate = {
        text = "Cập nhật phần mềm",
        sorting_hint = "tools",
        callback = function() self:check() end,
    }
end

local function say(text, timeout) UIManager:show(InfoMessage:new{ text = text, timeout = timeout }) end

function EnglishUpdate:updater()
    local plugins = self.path:match("^(.*)/[^/]+$") -- the folder holding the plugins
    return Updater:new{ dir = self.path, plugins = plugins }
end

function EnglishUpdate:check()
    local NetworkMgr = require("ui/network/manager")
    NetworkMgr:runWhenConnected(function()
        local up = self:updater()
        local busy = InfoMessage:new{ text = "Đang kiểm tra bản mới…" }
        UIManager:show(busy)
        UIManager:forceRePaint()
        local manifest, err, stale = up:fetchManifest()
        UIManager:close(busy)
        if not manifest and stale then return say("Phần mềm đã là bản mới nhất.", 3) end -- only older copies were found
        if not manifest then
            return say("Chưa kiểm tra được bản mới. Hãy xem lại Wi‑Fi rồi thử lại.\n\n(" .. tostring(err) .. ")")
        end
        local todo, bytes = up:changes(manifest)
        if #todo == 0 then
            up:saveInstalled(manifest)
            return say("Phần mềm đã là bản mới nhất (" .. tostring(manifest.version) .. ").", 3)
        end
        local size = bytes < 1048576 and string.format("%d KB", math.ceil(bytes / 1024)) -- small fixes showed "0.0 MB"
            or string.format("%.1f MB", bytes / 1048576)
        UIManager:show(ConfirmBox:new{
            text = string.format("Có bản mới %s:\n%s\n\nTải %d tệp (%s)?", tostring(manifest.version),
                tostring(manifest.notes or ""), #todo, size),
            ok_text = "Cập nhật",
            ok_callback = function() self:install(up, manifest, todo) end,
        })
    end)
end

-- The games' saved progress, copied next to itself before an update changes anything (vocabquest.before_update.lua):
-- a way back if a new version ever reads it wrongly.
local function backup_progress()
    local ok, DataStorage = pcall(require, "datastorage")
    if not ok then return end
    local dir = DataStorage:getSettingsDir()
    local src = io.open(dir .. "/vocabquest.lua", "rb")
    if not src then return end
    local data = src:read("*a")
    src:close()
    local dst = io.open(dir .. "/vocabquest.before_update.lua", "wb")
    if dst then dst:write(data); dst:close() end
end

function EnglishUpdate:install(up, manifest, todo)
    backup_progress()
    local busy = InfoMessage:new{ text = "Đang tải bản cập nhật…" }
    UIManager:show(busy)
    UIManager:forceRePaint()
    local shown = os.time()
    local ok, err = up:apply(manifest, todo, function(done, total)
        if os.time() - shown < 2 then return end -- e-ink is slow to redraw: a new percentage every 2 seconds at most
        shown = os.time()
        UIManager:close(busy)
        busy = InfoMessage:new{ text = string.format("Đang tải bản cập nhật… %d%%", math.min(99, math.floor(100 * done / math.max(total, 1)))) }
        UIManager:show(busy)
        UIManager:forceRePaint()
    end)
    UIManager:close(busy)
    if not ok then
        return say("Cập nhật chưa thành công, phần mềm vẫn giữ bản cũ.\n\n" .. tostring(err))
    end
    UIManager:askForRestart("Đã cập nhật xong! Khởi động lại KOReader để dùng bản mới.")
end

return EnglishUpdate
