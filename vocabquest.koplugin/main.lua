--[[--
Hành Trình Từ Vựng: learn English words in context, in short Duolingo-style lessons. 108 chặng (54 everyday topics, each in
an easier and a harder half), each one about 6 lessons of 5 words and a test that opens the next chặng. In a lesson a new
word is a question first (guess it from a sentence, then see its card), then it is practised in another sentence and matched
with its meaning; due reviews are mixed in. Right answers go straight on; wrong ones are explained and asked again.
@module koplugin.VocabQuest
--]]--
local C = require("vq_ui_common")
local ConfirmBox = C.ConfirmBox
local DataStorage = C.DataStorage
local Device = C.Device
local Dispatcher = C.Dispatcher
local Geom = C.Geom
local InfoMessage = C.InfoMessage
local LuaSettings = C.LuaSettings
local Size = C.Size
local UIManager = C.UIManager
local WidgetContainer = C.WidgetContainer
local L = C.L
local Screen = C.Screen
local Journey = C.Journey
local Data -- the words (vq_data), loaded on the first open so KOReader itself starts as fast as before
local built -- the journey, built on the first open: the data doesn't change while KOReader runs

function Journey:init()
    self.w, self.h = Screen:getWidth(), Screen:getHeight()
    self.card_w = self.w - 2 * C.px(16) -- a 16 margin, as Trang chủ (review 2/12)
    self.inner_w = self.card_w - 2 * (Size.padding.large + Size.border.thick)
    self.dimen = Geom:new{ x = 0, y = 0, w = self.w, h = self.h }
    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
    end
    self.ges_events = self.ges_events or {} -- hold anywhere: look up a word of the screen (vq_lookup.lua)
    self.ges_events.HoldLookup = { C.GestureRange:new{ ges = "hold", range = self.dimen } }
    self.store = LuaSettings:open(DataStorage:getSettingsDir() .. "/vocabquest.lua")
    self.st = self.store:readSetting("state") or L.fresh()
    for k, v in pairs(L.fresh()) do -- fields added by later versions
        if self.st[k] == nil then self.st[k] = v end
    end
    local t = self.st.today -- a day finished under the old, smaller goal isn't finished under this one (once only:
    if not self.st.v2 and t.done and (t.learned or 0) < L.GOAL then t.done = false end -- its bonus is paid once a day)
    if t.goal and t.goal > L.GOAL then t.goal = L.GOAL end -- a goal set before the 10-word days (1/12) applies at once
    if not built then
        Data = require("vq_data")
        local ok_themes, Themes = pcall(require, "vq_themes") -- everyday words grouped by theme (optional)
        local ok_cloze, Cloze = pcall(require, "vq_cloze") -- better wrong options for fill-the-blank (optional)
        built = { L.build(Data, ok_themes and Themes or nil) }
        if ok_cloze then L.use_cloze(built[3], Cloze) end
        local ok_g, G = pcall(require, "vq_grammar") -- Mẫu câu (optional)
        built.G = ok_g and G or {}
        local ok_c, CH = pcall(require, "vq_challenge") -- the Thử thách ngày pool (optional)
        built.CH = ok_c and CH or {}
        local ok_r, R = pcall(require, "vq_reading") -- Luyện đọc passages (optional)
        built.R = ok_r and R or {}
        local ok_m, MK = pcall(require, "vq_mock") -- Đề thi thử (optional)
        built.MK = ok_m and MK or {}
    end
    self.maps, self.idx, self.all, self.G, self.CH, self.R = built[1], built[2], built[3], built.G, built.CH, built.R
    self.MK = built.MK
    L.migrate(self.st, self.maps, self:today())
    self.ach_list = L.achievements(Data, self.maps)
    -- a word missing from the data (renamed or dropped by an update) is put aside, not deleted: it would stay due
    -- forever, and it comes back if a later update brings the word back
    self.st.dropped = self.st.dropped or {}
    for w, s in pairs(self.st.dropped) do
        if self.idx[w] then self.st.words[w], self.st.dropped[w] = s, nil end
    end
    for w, s in pairs(self.st.words) do -- an odd record (hand-edited, from an old version) is put aside or completed
        if not self.idx[w] or type(s) ~= "table" or type(s.b) ~= "number" or type(s.d) ~= "number" then
            self.st.dropped[w], self.st.words[w] = s, nil
        else
            s.b, s.n, s.x = math.max(1, math.min(math.floor(s.b), #L.INTERVALS)), tonumber(s.n) or 0, tonumber(s.x) or 0
        end
    end
    self:showHome()
    self.ready = true
end

-- First open of this journey (shown over it, so called once it is on screen): how it works; for a learner of the old
-- version, what changed and that nothing learned was lost.
function Journey:welcome()
    if not self.st.v2 then
        self.st.v2, self.st.v3 = true, true
        self:save()
        local old = next(self.st.words) ~= nil or self.st.xp > 0
        UIManager:show(InfoMessage:new{ low = true, text = (old and "Hành Trình Tiếng Anh có cách học mới:\n" or "Chào mừng bạn đến với Hành Trình Tiếng Anh!\n")
            .. "• Gặp từ mới: đoán nghĩa trước, rồi xem thẻ từ.\n"
            .. "• Mỗi ngày 10 từ mới, ôn mỗi từ 1–2 lần; muốn học thêm cứ học.\n"
            .. "• Thấy dễ thì chạm ô Boss để vượt chặng."
            .. (old and "\nTừ đã học, điểm và chuỗi ngày vẫn giữ nguyên." or ""),
            dismiss_callback = function() self:askGoal() end }) -- under the picture; a heavy day's question comes after it
        return true
    end
    if not self.st.v3 then -- the two games became one (28/11/2026): what changed, once
        self.st.v3 = true
        self:save()
        UIManager:show(InfoMessage:new{ low = true, text = "Hai game tiếng Anh nay là một:\n"
            .. "• Học từ như cũ; cuối chặng đánh boss.\n"
            .. "• Mẫu câu (mới): học ngữ pháp rồi đánh boss.\n"
            .. "• Sổ tay lọc được theo chủ đề và tìm từ.\n"
            .. "Tiến độ của bạn vẫn giữ nguyên.",
            dismiss_callback = function() self:askGoal() end })
        return true
    end
end

-- A day that starts with many words overdue suggests a smaller new-word goal (L.goal); the learner keeps 20 if they
-- want: asked once that day, over the home screen.
function Journey:askGoal()
    local st, today = self.st, self:today()
    local t = L.today_rec(st, today)
    local goal = L.goal(st, today)
    if goal >= L.GOAL or t.asked or t.learned >= goal then return end
    t.asked = true
    self:save()
    UIManager:show(ConfirmBox:new{ -- the suggestion is the black button; no count here (the missions show it, review 2/12)
        text = string.format("Nhiều từ đang chờ ôn.\nHôm nay nên học %d từ mới để kịp ôn (muốn học thêm vẫn được).", goal),
        ok_text = string.format("Học %d từ", goal), cancel_text = string.format("Giữ %d từ", L.GOAL),
        cancel_callback = function() t.goal = L.GOAL; self:save(); self:showHome() end,
    })
end

function Journey:save()
    self.unsaved = 0
    self.store:saveSetting("state", self.st)
    self.store:flush()
end

-- Saving rewrites the whole progress file, so during a run it happens every 5 answers (and at the end of a run, when it
-- is stopped, and on closing).
function Journey:saveSoon()
    self.unsaved = (self.unsaved or 0) + 1
    if self.unsaved >= 5 then self:save() end
end

-- KOReader sends these before the Kindle sleeps and when it saves its own settings: answers not written yet are saved.
function Journey:onSuspend() self:save() end
function Journey:onFlushSettings() self:save() end

function Journey:onClose()
    self:save()
    UIManager:close(self, "partial")
    return true
end

-- Closed (whatever closed it): the one who opened the game is told once, e.g. Trang chủ redraws its numbers. Nothing has
-- to ask every few seconds whether the game is still open (battery, the user 2/12).
function Journey:onCloseWidget()
    local f = self.on_closed
    self.on_closed = nil
    if f then UIManager:nextTick(f) end
end

function Journey:today() return self.run and self.run.today or L.day() end -- a run keeps the day it began

-- the screens: each file adds its Journey methods
require("vq_ui")
require("vq_home")
require("vq_run")
require("vq_pages")
require("vq_patterns")
require("vq_read")
require("vq_lookup")
require("vq_mockui")
require("vq_week")

---- plugin -------------------------------------------------------------------------------------------------------

local VocabQuest = WidgetContainer:extend{
    name = "vocabquest",
    is_doc_only = false,
}

-- The old boss game was merged into this one (28/11/2026): its plugin folder next to this one goes, once. Updaters
-- before that date can't remove a plugin, so the game does it itself; only that one folder, nothing else.
local function remove_old_boss_game(path)
    local lfs = require("libs/libkoreader-lfs")
    if type(path) ~= "string" or not path:match("/vocabquest%.koplugin$") then return end
    local old = path:gsub("vocabquest%.koplugin$", "englishboss.koplugin")
    if lfs.attributes(old, "mode") ~= "directory" then return end
    local function rm(p)
        if lfs.attributes(p, "mode") == "directory" then
            for f in lfs.dir(p) do if f ~= "." and f ~= ".." then rm(p .. "/" .. f) end end
            lfs.rmdir(p)
        else
            os.remove(p)
        end
    end
    rm(old)
end

function VocabQuest:init()
    pcall(remove_old_boss_game, self.path)
    Dispatcher:registerAction("vocabquest_open", {
        category = "none", event = "VocabQuestOpen", title = "Hành Trình Tiếng Anh", general = true,
    })
    self.ui.menu:registerToMainMenu(self)
end

function VocabQuest:addToMainMenu(menu_items)
    menu_items.vocabquest = {
        text = "Hành Trình Tiếng Anh",
        sorting_hint = "tools",
        callback = function() self:onVocabQuestOpen() end,
    }
end

function VocabQuest:onVocabQuestOpen(on_closed) -- on_closed: called once the game has closed (Trang chủ passes it)
    local j = Journey:new{ path = self.path, on_closed = type(on_closed) == "function" and on_closed or nil }
    UIManager:show(j, "partial")
    if not j:welcome() then
        if j:weekDue() then j:save(); j:showWeek(true) else j:askGoal() end -- a new week: the week before, once
    end
    return true
end

return VocabQuest
