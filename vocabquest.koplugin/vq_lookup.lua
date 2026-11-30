-- Tra từ (30/11: "những từ trong câu hỏi t cũng không biết"): hold anywhere on a screen that has English on it, pick a
-- word from that screen's text, see its meaning, kind of word and an example, and add it to Sổ tay to review it.
-- Words outside the deck go to KOReader's own dictionary (if one is installed).
local C = require("vq_ui_common")
local L = require("vq_logic")
local UIManager = require("ui/uimanager")
local InputContainer = require("ui/widget/container/inputcontainer")
local CenterContainer = require("ui/widget/container/centercontainer")
local FrameContainer = require("ui/widget/container/framecontainer")
local InfoMessage = require("ui/widget/infomessage")
local Blitbuffer = require("ffi/blitbuffer")
local Geom = require("ui/geometry")
local Device = require("device")
local Size = require("ui/size")
local Screen = Device.screen
local Journey = C.Journey
local px = C.px

local STOP = {} -- words nobody needs to look up
for w in ([[the a an and or but if so to of in on at by for from with as is are was were be been being am do does did
done have has had having it its it's this that these those there their they them he him his she her we us our you your
i me my not no yes can could will would shall should may might must than then too very just also only about into over
what which who whom whose when where why how all any some each more most much many such own same other one two three
up down out off again here now get got let]]):gmatch("%S+") do STOP[w] = true end

-- The words of a text worth looking up, in order: the deck's multi-word entries first ("turn out"), then single words
-- of 3+ letters that aren't in STOP.
local function words_of(self, text)
    local plain = text:gsub("[*_]", ""):lower()
    local out, seen = {}, {}
    for _, c in ipairs(self.all or {}) do
        if c.w:find(" ", 1, true) and plain:find(c.w:lower(), 1, true) and not seen[c.w] then seen[c.w] = true; out[#out + 1] = c.w end
    end
    for raw in plain:gmatch("[%a][%a'%-]*[%a]") do
        local w = raw:gsub("'s$", "")
        if #w >= 3 and not STOP[w] and not seen[w] then seen[w] = true; out[#out + 1] = w end
    end
    return out
end

-- The deck's entry for a word as it appears in a text ("booked" → book, "cities" → city), or nil.
function Journey:findWord(w)
    local idx = self.idx or {}
    local function hit(x) return x and idx[x] end
    local cands = { w }
    local function add(x) if x and #x >= 2 then cands[#cands + 1] = x end end
    add(w:match("^(.+)ies$") and w:match("^(.+)ies$") .. "y"); add(w:match("^(.+)ied$") and w:match("^(.+)ied$") .. "y")
    add(w:match("^(.+)es$")); add(w:match("^(.+)s$")); add(w:match("^(.+)ed$")); add(w:match("^(.+)d$"))
    add(w:match("^(.+)ing$")); add(w:match("^(.+)ing$") and w:match("^(.+)ing$") .. "e")
    add(w:match("^(.+)er$")); add(w:match("^(.+)est$")); add(w:match("^(.+)ly$"))
    local dbl = w:match("^(.+)(%a)%2ed$") or w:match("^(.+)(%a)%2ing$") or w:match("^(.+)(%a)%2er$")
    if dbl then local base, ch = w:match("^(.+)(%a)%2[ei][dnr]g?$"); if base then add(base .. ch) end end
    for _, x in ipairs(cands) do
        local e = hit(x)
        if e then return e end
    end
end

-- A small window over the screen: a frame with the given widgets; a tap outside it closes it.
local Pop = InputContainer:extend{}
function Pop:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self.ges_events = { TapOutside = { C.GestureRange:new{ ges = "tap", range = self.dimen } } }
    self.frame = FrameContainer:new{ bordersize = Size.border.thick, radius = px(16), padding = px(18),
        background = Blitbuffer.COLOR_WHITE, C.vgroup(self.body) }
    self[1] = CenterContainer:new{ dimen = self.dimen, self.frame }
end
function Pop:onTapOutside(_, ges)
    if ges and ges.pos and self.frame.dimen and ges.pos:notIntersectWith(self.frame.dimen) then self:close() end
    return true
end
function Pop:close() UIManager:close(self, "ui") end

function Journey:popup(body)
    local p = Pop:new{ body = body, name = "lookup" }
    UIManager:show(p, "ui")
    return p
end

-- The words of the screen as buttons, 3 a row, 24 a page.
function Journey:showLookup(text, page)
    local words = words_of(self, text or self.lookup_text or "")
    if #words == 0 then
        UIManager:show(InfoMessage:new{ text = "Màn này không có từ tiếng Anh để tra.", timeout = 2 })
        return
    end
    local per = 24
    local pages = math.ceil(#words / per)
    page = math.max(1, math.min(page or 1, pages))
    local w = math.floor(self.card_w * 0.92) - 2 * px(18)
    local pop
    local rows = {}
    for i = (page - 1) * per + 1, math.min(#words, page * per) do
        local word = words[i]
        rows[#rows + 1] = { text = word, font_size = 18, font_bold = self:findWord(word) ~= nil,
            callback = function() pop:close(); self:showWord(word) end }
    end
    local foot = { { text = "Đóng", font_size = 18, callback = function() pop:close() end } }
    if pages > 1 then
        table.insert(foot, 1, { text = page < pages and "Thêm từ  ›" or "‹  Trang đầu", font_size = 18,
            callback = function() pop:close(); self:showLookup(text, page < pages and page + 1 or 1) end })
    end
    pop = self:popup({
        self:text("Tra từ", 22, { bold = true, serif = true, width = w }),
        self:text("Chạm vào từ muốn xem nghĩa. Từ in đậm có trong bộ từ của game.", 15, { color = C.GRAY, width = w }),
        self:gap(12),
        self:buttons(rows, 3, 48, { width = w, gap = px(6) }),
        self:gap(12),
        self:buttons(foot, #foot, 48, { width = w }),
    })
end

-- One word: its meaning, kind and an example; "Thêm vào Sổ tay" puts it in the reviews (due tomorrow, no points).
function Journey:showWord(word)
    local e = self:findWord(word)
    if not e then
        local ok, ui = pcall(function()
            return require("apps/reader/readerui").instance or require("apps/filemanager/filemanager").instance
        end)
        if ok and ui and ui.dictionary then return ui.dictionary:onLookupWord(word) end
        UIManager:show(InfoMessage:new{ text = string.format("“%s” chưa có trong bộ từ của game.", word), timeout = 3 })
        return
    end
    local c = e.card
    local w = math.floor(self.card_w * 0.92) - 2 * px(18)
    local known = self.st.words[c.w] ~= nil
    local pop
    pop = self:popup({
        self:text(c.w, 28, { bold = true, serif = true, width = w }),
        self:text(((c.ipa and c.ipa ~= "") and (c.ipa .. "   ·   ") or "") .. (C.POS_VI[c.pos] or c.pos or ""), 16, { color = C.GRAY, width = w }),
        self:gap(10),
        self:text(c.vi, 20, { width = w }),
        self:gap(12),
        self:rich(c.ex, 18, w, { serif = true }),
        self:text(c.ex_vi or "", 15, { color = C.GRAY, width = w }),
        self:gap(14),
        self:buttons({
            known and { text = "✓  Đã có trong Sổ tay", font_size = 18, font_bold = false, callback = function() pop:close() end }
                or { text = "Thêm vào Sổ tay", font_size = 18, primary = true, callback = function()
                    pop:close()
                    local today = L.day()
                    self.st.words[c.w] = { b = 1, d = today + L.INTERVALS[1], n = 0, x = 0, t = today }
                    self:save()
                    UIManager:show(InfoMessage:new{ text = string.format("Đã thêm “%s” vào Sổ tay: mai bạn sẽ ôn từ này.", c.w), timeout = 3 })
                end },
            { text = "Đóng", font_size = 18, callback = function() pop:close() end },
        }, 2, 52, { width = w }),
    })
end

-- Hold anywhere on a screen with English on it (set by the screen as self.lookup_text before render).
function Journey:onHoldLookup()
    if self.lookup_text and self.lookup_text ~= "" then self:showLookup(self.lookup_text) end
    return true
end

return { words_of = words_of }
