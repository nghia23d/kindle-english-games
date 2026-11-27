--[[--
Hành Trình Từ Vựng: learn English words in context, in short Duolingo-style lessons. 108 chặng (54 everyday topics, each in
an easier and a harder half), each one about 6 lessons of 5 words and a test that opens the next chặng. In a lesson a new
word is a question first (guess it from a sentence, then see its card), then it is practised in another sentence and matched
with its meaning; due reviews are mixed in. Right answers go straight on; wrong ones are explained and asked again.
@module koplugin.VocabQuest
--]]--

local Blitbuffer = require("ffi/blitbuffer")
local ButtonTable = require("ui/widget/buttontable")
local CenterContainer = require("ui/widget/container/centercontainer")
local ConfirmBox = require("ui/widget/confirmbox")
local DataStorage = require("datastorage")
local Device = require("device")
local Dispatcher = require("dispatcher")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local ImageWidget = require("ui/widget/imagewidget")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local LuaSettings = require("luasettings")
local OverlapGroup = require("ui/widget/overlapgroup")
local ProgressWidget = require("ui/widget/progresswidget")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local TitleBar = require("ui/widget/titlebar")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local lfs = require("libs/libkoreader-lfs")
local L = require("vq_logic")
local Streak = require("vq_streak")
local Data -- the words (vq_data), loaded on the first open so KOReader itself starts as fast as before
local Screen = Device.screen
local built -- the journey, built on the first open: the data doesn't change while KOReader runs

local POS_VI = { noun = "danh từ", verb = "động từ", adjective = "tính từ", adverb = "trạng từ",
    ["phrasal verb"] = "cụm động từ", idiom = "thành ngữ", collocation = "cụm từ" }
-- upper-case labels are written out: string.upper breaks Vietnamese letters
local POS_UP = { noun = "DANH TỪ", verb = "ĐỘNG TỪ", adjective = "TÍNH TỪ", adverb = "TRẠNG TỪ",
    ["phrasal verb"] = "CỤM ĐỘNG TỪ", idiom = "THÀNH NGỮ", collocation = "CỤM TỪ" }
local KIND = { new = "TỪ MỚI  ·  ĐOÁN NGHĨA TỪ IN ĐẬM", meaning = "TỪ IN ĐẬM NGHĨA LÀ GÌ?", vi2en = "CHỌN TỪ TIẾNG ANH CÓ NGHĨA",
    cloze_vi = "ĐIỀN TỪ VÀO CHỖ TRỐNG", cloze = "ĐIỀN TỪ VÀO CHỖ TRỐNG", cloze2 = "ĐIỀN TỪ VÀO CHỖ TRỐNG" }
local HALF = { "Cơ bản", "Nâng cao" }
-- The level a chặng's words really are (a "Cơ bản" chặng late in the journey can be mostly B2).
local function level(m) return m.diff < 1.5 and "B1" or m.diff < 2.3 and "B2" or "C1" end
local GRAY = Blitbuffer.COLOR_GRAY_5
math.randomseed(os.time())

local function px(n) return Screen:scaleBySize(n) end
local function thousands(n) return (tostring(math.floor(n)):reverse():gsub("(%d%d%d)", "%1."):reverse():gsub("^%.", "")) end
local function stars(n) return n > 0 and (string.rep("★", n) .. string.rep("☆", 3 - n)) or "" end
local function shuffle(t)
    for i = #t, 2, -1 do local j = math.random(i); t[i], t[j] = t[j], t[i] end
    return t
end
-- Font sizes for the four answer buttons, all rendered at the same size: the largest size (from `size` down to `min`)
-- at which every label fits on one line; if some label is longer, everything is `min` and those long labels get
-- `min + 1`, which KOReader's button steps down once to `min` while wrapping them on 2 lines.
local function answer_fonts(self, texts, size, min)
    local max_w = math.floor((self.card_w - 2 * Size.border.thick - Size.line.medium) / 2) - 2 * Size.padding.large
    local function width(t, s) return TextWidget:new{ text = t, face = Font:getFace("cfont", s), bold = true }:getSize().w end
    for s = size, min, -1 do
        local fits = true
        for _, t in ipairs(texts) do
            if width(t, s) > max_w then fits = false; break end
        end
        if fits then
            local out = {}
            for i = 1, #texts do out[i] = s end
            return out
        end
    end
    local out = {}
    for i, t in ipairs(texts) do out[i] = width(t, min) > max_w and min + 1 or min end
    return out
end

-- A tappable area around any widget (rows with pictures and the matching tiles, which ButtonTable can't hold).
local Tap = InputContainer:extend{ callback = nil }
function Tap:init()
    self.ges_events = { TapSelect = { GestureRange:new{ ges = "tap", range = function() return self.dimen end } } }
end
function Tap:onTapSelect()
    if self.callback then self.callback() end
    return true
end

local Journey = InputContainer:extend{
    covers_fullscreen = true,
    path = nil, -- plugin folder, for art
    -- one fixed layout for every screen of a kind (sizes chosen so the longest content still fits; see test_vq_ui.lua):
    -- word card text sizes, the picture's height on question screens (share of its width), matching tile height
    layout = { word = 38, vi = 25, ex = 22, ex_vi = 17, note = 17, pic = 480 / 1188, tile = 96 }, -- pic: the pictures' shape
}

function Journey:init()
    self.w, self.h = Screen:getWidth(), Screen:getHeight()
    self.card_w = self.w - 2 * Size.padding.large
    self.inner_w = self.card_w - 2 * (Size.padding.large + Size.border.thick)
    self.dimen = Geom:new{ x = 0, y = 0, w = self.w, h = self.h }
    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
    end
    self.store = LuaSettings:open(DataStorage:getSettingsDir() .. "/vocabquest.lua")
    self.st = self.store:readSetting("state") or L.fresh()
    for k, v in pairs(L.fresh()) do -- fields added by later versions
        if self.st[k] == nil then self.st[k] = v end
    end
    local t = self.st.today -- a day finished under the old, smaller goal isn't finished under this one (once only:
    if not self.st.v2 and t.done and (t.learned or 0) < L.GOAL then t.done = false end -- its bonus is paid once a day)
    if not built then
        Data = require("vq_data")
        local ok_themes, Themes = pcall(require, "vq_themes") -- everyday words grouped by theme (optional)
        local ok_cloze, Cloze = pcall(require, "vq_cloze") -- better wrong options for fill-the-blank (optional)
        built = { L.build(Data, ok_themes and Themes or nil) }
        if ok_cloze then L.use_cloze(built[3], Cloze) end
    end
    self.maps, self.idx, self.all = built[1], built[2], built[3]
    L.migrate(self.st, self.maps, self:today())
    self.ach_list = L.achievements(Data, self.maps)
    -- a word missing from the data (renamed or dropped by an update) is put aside, not deleted: it would stay due
    -- forever, and it comes back if a later update brings the word back
    self.st.dropped = self.st.dropped or {}
    for w, s in pairs(self.st.dropped) do
        if self.idx[w] then self.st.words[w], self.st.dropped[w] = s, nil end
    end
    for w, s in pairs(self.st.words) do
        if not self.idx[w] then self.st.dropped[w], self.st.words[w] = s, nil else s.b = math.min(s.b, #L.INTERVALS) end
    end
    self:showHome()
    self.ready = true
end

-- First open of this journey (shown over it, so called once it is on screen): how it works; for a learner of the old
-- version, what changed and that nothing learned was lost.
function Journey:welcome()
    if not self.st.v2 then
        self.st.v2 = true
        self:save()
        local old = next(self.st.words) ~= nil or self.st.xp > 0
        UIManager:show(InfoMessage:new{ text = (old and "Hành Trình Từ Vựng có cách học mới:\n" or "Chào mừng đến Hành Trình Từ Vựng!\n")
            .. "• Gặp từ mới thì đoán nghĩa trước, rồi xem thẻ từ.\n"
            .. "• Mỗi ngày 20 từ mới (ít hơn khi có nhiều từ cần ôn), muốn học thêm bao nhiêu cũng được.\n• Học khoảng 20 từ là có một bài kiểm tra.\n"
            .. string.format("• %d chặng theo chủ đề, mỗi chặng một tranh riêng. Thấy dễ thì chạm ô KIỂM TRA để vượt chặng.", #self.maps)
            .. (old and "\n\nTừ đã học, điểm và chuỗi ngày của bạn vẫn giữ nguyên." or "") })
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
    UIManager:show(ConfirmBox:new{
        text = string.format("Hôm nay có %d từ quá hạn từ những ngày trước.\nĐề xuất học %d từ mới để kịp ôn (muốn học thêm vẫn được). "
            .. "Hay vẫn đặt mục tiêu %d từ mới?", t.overdue or 0, goal, L.GOAL),
        ok_text = string.format("Vẫn học %d từ", L.GOAL), cancel_text = string.format("Học %d từ", goal),
        ok_callback = function() t.goal = L.GOAL; self:save(); self:showHome() end,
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
    UIManager:close(self, "full")
    return true
end

function Journey:today() return self.run and self.run.today or L.day() end -- a run keeps the day it began

---- building blocks ----------------------------------------------------------------------------------------

function Journey:text(str, size, opts)
    opts = opts or {}
    return TextBoxWidget:new{
        text = str, width = opts.width or self.inner_w, face = Font:getFace("cfont", size),
        bold = opts.bold, alignment = opts.align or "left", fgcolor = opts.color,
    }
end

function Journey:gap(n) return VerticalSpan:new{ width = px(n or 10) } end

local function vgroup(children, align)
    local g = VerticalGroup:new{ align = align or "left" }
    for _, c in ipairs(children) do table.insert(g, c) end
    return g
end

local function hgroup(children, align)
    local g = HorizontalGroup:new{ align = align or "center" }
    for _, c in ipairs(children) do table.insert(g, c) end
    return g
end

-- Rounded card. opts: thin, invert, pad (padding), align
function Journey:card(children, opts)
    opts = opts or {}
    local width = opts.width or self.card_w
    local border = opts.thin and Size.border.thin or Size.border.thick
    local pad = opts.pad or Size.padding.large
    local content = vgroup(children, opts.align)
    -- KOReader sizes a frame by its content (width only affects painting): pad the content to the full width,
    -- or a card with short lines gets centred by its own size and painted past the right edge
    table.insert(content, HorizontalSpan:new{ width = width - 2 * (pad + border) })
    return FrameContainer:new{
        width = width,
        bordersize = border,
        radius = Size.radius.window,
        padding = pad,
        background = Blitbuffer.COLOR_WHITE,
        invert = opts.invert,
        content,
    }
end

-- Small white label with a border, e.g. on top of a picture.
function Journey:chip(str, size, opts)
    opts = opts or {}
    return FrameContainer:new{
        bordersize = Size.border.thick, radius = Size.radius.window, padding = px(6), padding_left = px(12), padding_right = px(12),
        background = Blitbuffer.COLOR_WHITE, invert = opts.invert,
        TextWidget:new{ text = str, face = Font:getFace("cfont", size), bold = true, padding = 0 },
    }
end

function Journey:art(rel, w, h)
    local file = self.path and (self.path .. "/art/" .. rel)
    if file and lfs.attributes(file, "mode") == "file" then
        return ImageWidget:new{ file = file, width = w, height = h, scale_factor = 0 }
    end
end

-- A chặng's own picture in folder `dir`, else its topic's, else its place's.
function Journey:mapArt(dir, m, suffix, w, h)
    suffix = suffix or ""
    return self:art(dir .. m.key .. suffix .. ".png", w, h) or self:art(dir .. m.base .. suffix .. ".png", w, h)
        or self:art(dir .. m.dest.id .. suffix .. ".png", w, h)
end

-- Sentence with the *word* in bold, wrapped to `width` (TextBoxWidget can't mix bold and regular text).
function Journey:rich(str, size, width, opts)
    opts = opts or {}
    width = width or self.inner_w
    local face = Font:getFace("cfont", size)
    local function measure(t, bold) return TextWidget:new{ text = t, face = face, bold = bold, padding = 0 }:getSize().w end
    local space = measure("a a") - measure("aa")
    local line_h = math.floor(1.3 * face.size + 0.5)                -- TextBoxWidget's line height
    local base = math.floor((line_h - 1.362 * face.size) / 2 + 1.069 * face.size + 0.5) -- Noto Sans baseline in that line
    local tokens, bold = {}, false
    for word in str:gmatch("%S+") do
        local parts, w = {}, 0
        for piece, star in word:gmatch("([^*]*)(%*?)") do
            if piece ~= "" then
                table.insert(parts, { piece, bold })
                w = w + measure(piece, bold)
            end
            if star == "*" then bold = not bold end
            if piece == "" and star == "" then break end
        end
        if #parts > 0 then table.insert(tokens, { parts = parts, w = w }) end
    end
    local lines, line, lw = {}, {}, 0
    for _, t in ipairs(tokens) do
        if #line > 0 and lw + space + t.w > width then
            table.insert(lines, line); line, lw = {}, 0
        end
        lw = lw + (#line > 0 and space or 0) + t.w
        table.insert(line, t)
    end
    if #line > 0 then table.insert(lines, line) end
    local out = VerticalGroup:new{ align = "left" }
    for i, ln in ipairs(lines) do
        local hg = HorizontalGroup:new{ align = "bottom" }
        for j, t in ipairs(ln) do
            if j > 1 then table.insert(hg, HorizontalSpan:new{ width = space }) end
            for _, p in ipairs(t.parts) do
                table.insert(hg, TextWidget:new{ text = p[1], face = face, bold = p[2] or opts.bold, padding = 0,
                    forced_height = line_h, forced_baseline = base, fgcolor = opts.color })
            end
        end
        table.insert(out, hg)
        if i < #lines then table.insert(out, VerticalSpan:new{ width = math.floor(size * 0.35) }) end
    end
    return out
end

-- entries laid out `per_row` per row; tall buttons with big text
function Journey:buttons(entries, per_row, height, opts)
    opts = opts or {}
    per_row = per_row or 1
    local t = {}
    for i, b in ipairs(entries) do
        b.height = b.height or px(height or 64)
        b.font_size = b.font_size or 21
        b.avoid_text_truncation = true
        local row = math.ceil(i / per_row)
        t[row] = t[row] or {}
        table.insert(t[row], b)
    end
    return FrameContainer:new{
        bordersize = Size.border.thick, radius = Size.radius.window, padding = 0,
        background = Blitbuffer.COLOR_WHITE, invert = opts.invert,
        ButtonTable:new{ width = self.card_w - 2 * Size.border.thick, buttons = t, show_parent = self },
    }
end

-- Swap the whole screen; `bottom` is pinned to the bottom edge. Returns the free height (< 0: overflow).
function Journey:render(title, subtitle, back, children, bottom, refresh)
    local page = vgroup({
        FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, background = Blitbuffer.COLOR_WHITE, -- title stays on plain white
            TitleBar:new{
                width = self.w, fullscreen = true, title = title, subtitle = subtitle,
                with_bottom_line = true, close_callback = back, show_parent = self,
            } },
        self:gap(8),
    }, "center")
    for _, c in ipairs(children) do
        table.insert(page, c)
        table.insert(page, self:gap(8))
    end
    local free = 0
    page:resetLayout()
    free = self.h - page:getSize().h
    if bottom then
        free = free - bottom:getSize().h - Size.padding.large
        if free > 0 then table.insert(page, VerticalSpan:new{ width = free }) end
        table.insert(page, bottom)
        page:resetLayout()
    end
    local tex = self:art("texture.png", self.w, self.h) -- light paper texture behind the cards (optional)
    if tex then page = OverlapGroup:new{ dimen = Geom:new{ w = self.w, h = self.h }, tex, page } end
    self[1] = FrameContainer:new{
        width = self.w, height = self.h, padding = 0, bordersize = 0, background = Blitbuffer.COLOR_WHITE,
        page,
    }
    if self.ready then UIManager:setDirty(self, refresh or "ui") end
    self.since_flash = refresh == "flashui" and 0 or (self.since_flash or 0) + 1
    if not self.gc_pending then -- old screens hold text bitmaps that Lua's GC doesn't count: collect them, but a second
        self.gc_pending = true    -- later, once the new screen is drawn (a task run now would delay the repaint)
        UIManager:scheduleIn(1, function() self.gc_pending = false; collectgarbage() end)
    end
    return free
end

-- e-ink: a flashing refresh clears ghosting, but flashing every screen tires the eyes: every 6th screen of a run.
function Journey:maybeFlash()
    return (self.since_flash or 0) >= 6 and "flashui" or nil
end

-- Numbers in a row of framed boxes: { { big, label }, ... }
function Journey:stats(items)
    local n = #items
    local sep = px(8)
    local w = math.floor((self.card_w - sep * (n - 1)) / n)
    local row = HorizontalGroup:new{ align = "top" }
    for i, it in ipairs(items) do
        if i > 1 then table.insert(row, HorizontalSpan:new{ width = sep }) end
        table.insert(row, FrameContainer:new{
            width = w, bordersize = Size.border.thick, radius = Size.radius.window, padding = px(8),
            background = Blitbuffer.COLOR_WHITE,
            vgroup({
                self:text(it[1], 28, { bold = true, align = "center", width = w - 2 * (px(8) + Size.border.thick) }),
                self:text(it[2], 14, { align = "center", width = w - 2 * (px(8) + Size.border.thick), color = GRAY }),
            }, "center"),
        })
    end
    return row
end

function Journey:bar(ratio, width, height)
    return ProgressWidget:new{ width = width or self.inner_w, height = height or px(16), percentage = math.max(0, math.min(1, ratio)),
        fillcolor = Blitbuffer.COLOR_BLACK }
end

-- The chặng's picture across a card, labels laid over it: tl = top left (black), tr = top right (black), bl = bottom left,
-- note = bottom left (black): the longest of its texts that fits the picture's width.
function Journey:picture(m, h, tl, tr, bl, note, note_tap)
    local bw = self.card_w - 2 * Size.border.thick
    local over = OverlapGroup:new{ dimen = Geom:new{ w = bw, h = h } }
    local pic = self:mapArt("hero/", m, nil, bw, h)
    if pic then table.insert(over, pic) end
    if tl then
        local c = self:chip(tl, 15, { invert = true })
        c.overlap_offset = { px(10), px(10) }
        table.insert(over, c)
    end
    if tr then
        local c = self:chip(tr, 17, { invert = true })
        c.overlap_offset = { bw - c:getSize().w - px(10), px(10) }
        table.insert(over, c)
    end
    if bl then
        local c = self:chip(bl, 26)
        c.overlap_offset = { px(10), h - c:getSize().h - px(10) }
        table.insert(over, c)
    end
    for i, text in ipairs(note or {}) do
        local c = self:chip(note_tap and (text .. "  ›") or text, 17, { invert = true })
        if c:getSize().w <= bw - 2 * px(10) or i == #note then
            local w = note_tap and Tap:new{ callback = note_tap, c } or c -- "›": tap it to see the last sentence again
            w.overlap_offset = { px(10), h - c:getSize().h - px(10) }
            table.insert(over, w)
            break
        end
    end
    return over
end

-- Today's goal as one share: the new words, then the due reviews (up to the day's review limit).
function Journey:dayProgress()
    local st, today = self.st, self:today()
    local t = L.today_rec(st, today)
    if t.done then return 1 end
    local left = L.reviews_left(st, today, #L.due(st, today))
    local goal = L.goal(st, today)
    return (math.min(t.learned, goal) + t.reviewed) / (goal + t.reviewed + left)
end

-- Today's goal in one line: the new words, and the reviews when there are any.
function Journey:goalLine()
    local st, today = self.st, self:today()
    local t = L.today_rec(st, today)
    local left = L.reviews_left(st, today, #L.due(st, today))
    if t.done then return string.format("✓ Xong mục tiêu: %d từ mới  ·  ôn %d từ", t.learned, t.reviewed) end
    local goal = L.goal(st, today)
    local line = t.learned >= goal and string.format("Hôm nay: %d từ mới", t.learned)
        or string.format("Hôm nay: %d/%d từ mới", t.learned, goal)
    if t.reviewed + left > 0 then line = line .. string.format("  ·  ôn %d/%d", t.reviewed, t.reviewed + left) end
    -- about 30 s a new word (question, card, practice, matching) and 9 s a review, page turns included
    local min = math.ceil((math.max(0, goal - t.learned) * 30 + left * 9) / 60)
    return min > 0 and (line .. string.format("  ·  còn ~%d phút", min)) or line
end

-- Flame, days in a row and this week's study days (shared with the other English games), then today's goal.
function Journey:dayCard()
    local n = Streak.current()
    local fs = px(56)
    local flame = self:art("streak/flame.png", fs, fs)
    local week = HorizontalGroup:new{ align = "top" }
    local cell = px(38)
    for _, d in ipairs(Streak.week()) do
        local faint = d.future or (not d.studied and not d.is_today)
        table.insert(week, vgroup({
            self:text(d.label, 14, { bold = d.is_today, align = "center", width = cell, color = not d.is_today and GRAY or nil }),
            self:text(d.studied and "●" or "○", 25, { align = "center", width = cell, color = faint and Blitbuffer.COLOR_GRAY_9 or nil }),
        }, "center"))
    end
    local text_w = self.inner_w - week:getSize().w - fs - px(12)
    return self:card({
        hgroup({
            flame or HorizontalSpan:new{ width = fs },
            HorizontalSpan:new{ width = px(12) },
            self:text(n > 0 and string.format("%d ngày liên tiếp", n) or "Bắt đầu chuỗi ngày!", 21, { bold = true, width = text_w }),
            week,
        }),
        self:gap(8),
        self:text(self:goalLine(), 17, { bold = true }),
        self:gap(4),
        self:bar(self:dayProgress(), self.inner_w, px(12)),
    }, { pad = px(10) })
end

-- The chặng's lessons and its test in a row: done (gray, ✓), next (black), later (light). Tapping the next lesson
-- starts it; tapping the test before the lessons are done offers to skip the chặng.
function Journey:lessonPath(m, k, ci)
    local st = self.st
    local lessons = L.lessons(m)
    local sep = px(6)
    local test_w = px(124)
    local n = #lessons
    local w = math.floor((self.inner_w - test_w - sep * n) / n)
    local row = HorizontalGroup:new{ align = "center" }
    local function node(label, width, state)
        local border = state == "later" and Size.border.thin or Size.border.thick
        local pad = px(5)
        local tw = TextWidget:new{ text = label, face = Font:getFace("cfont", 17), bold = true, padding = 0,
            fgcolor = state == "later" and GRAY or nil }
        return FrameContainer:new{ bordersize = border, radius = Size.radius.window, padding = pad,
            background = state == "done" and Blitbuffer.COLOR_GRAY_E or Blitbuffer.COLOR_WHITE, invert = state == "next",
            CenterContainer:new{ dimen = Geom:new{ w = width - 2 * (pad + border), h = tw:getSize().h }, tw } }
    end
    for j, ls in ipairs(lessons) do
        local state = L.lesson_done(st, ls) and "done" or (j == k and "next" or "later")
        local n = node(state == "done" and "✓" or tostring(j), w, state)
        table.insert(row, state == "next" and Tap:new{ callback = function() self:startLesson() end, n } or n)
        table.insert(row, HorizontalSpan:new{ width = sep })
    end
    local passed = st.passed[m.id]
    local t = node(passed and stars(passed) or "KIỂM TRA", test_w, passed and "done" or (k == nil and "next" or "later"))
    table.insert(row, passed and t or Tap:new{ callback = function() self:testNode(ci, k) end, t })
    return row
end

function Journey:testNode(ci, k)
    if not k then return self:startTest(ci) end -- every word learned: the chặng's own test
    local n = L.skip_size(self.st, self.maps[ci])
    if not L.can_skip(self.st, self.maps[ci]) then -- a few words left: their lessons, then the real test
        UIManager:show(InfoMessage:new{ text = string.format("Còn %d từ chưa học: học nốt rồi làm bài kiểm tra nhé.", n), timeout = 3 })
        return
    end
    UIManager:show(ConfirmBox:new{
        text = string.format("Kiểm tra vượt chặng: %d câu về các từ chưa học của chặng.\nĐúng %d/%d câu là qua chặng luôn. "
            .. "Từ trả lời đúng sẽ ôn lại sau 4 ngày, từ sai thì ôn ngày mai.", n, L.need(n, L.SKIP_PASS), n),
        ok_text = "Làm bài", cancel_text = "Để sau", ok_callback = function() self:startTest(ci, true) end,
    })
end

---- home -----------------------------------------------------------------------------------------------------

-- What the big button does now, in this order: a pile of due reviews; the chặng's test once its words are learned (after
-- a failed test, its missed words first); lessons until the day's new words are learned; the rest of the day's reviews;
-- then more lessons, as many as wanted.
function Journey:nextAction()
    local st, today = self.st, self:today()
    local ci = L.current(st, self.maps)
    local m = self.maps[ci]
    local ndue = #L.due(st, today)
    local left = L.reviews_left(st, today, ndue)
    local finished = st.passed[m.id] ~= nil -- the last chặng is passed: the journey is done
    local k = not finished and L.next_lesson(st, m)
    local t = L.today_rec(st, today)
    local review = { label = string.format("ÔN TẬP  ·  %d TỪ  ▶", math.min(ndue, L.REVIEW_SESSION)),
        action = function() self:startReview() end, review = true }
    if ndue >= L.REVIEW_FIRST and left > 0 then return review end
    if not finished and not k then
        if st.retry and st.retry.map == m.id and #st.retry.missed > 0 then
            return { label = string.format("ÔN LẠI %d TỪ SAI  ▶", #st.retry.missed), action = function() self:startRetry() end, retry = true }
        end
        return { label = "LÀM BÀI KIỂM TRA CHẶNG  ▶", action = function() self:startTest(ci) end, test = true }
    end
    if k and t.learned < L.goal(st, today) then -- lessons and review blocks take turns: no day opens with a wall of reviews
        if t.last == "lesson" and left >= 2 * L.REVIEW_MIN then return review end
        return { label = string.format("HỌC BÀI %d  ▶", k), action = function() self:startLesson() end, k = k }
    end
    if left > 0 then return review end
    if ndue > 0 then -- the day's goal is met but words are overdue: they come before more new words
        return { label = string.format("ÔN THÊM  ·  %d TỪ  ▶", ndue), action = function() self:startReview() end,
            review = true, over = true, k = k }
    end
    if k then
        return { label = string.format("HỌC THÊM  ·  BÀI %d  ▶", k), action = function() self:startLesson() end, k = k }
    end
end

function Journey:showHome()
    self.run = nil
    local st, today = self.st, self:today()
    -- the day's goal can be met outside a lesson (a test's older words, the last reviews): close it here too
    if L.finish_day(st, today, L.totals(st) >= #self.all, #L.due(st, today)) then self:save() end
    local ci = L.current(st, self.maps)
    local m = self.maps[ci]
    local learned, _, total = L.map_progress(st, m)
    local nxt = self:nextAction()
    local rank, lo, hi, next_rank = L.rank(st.xp)
    local due = #L.due(st, today)
    local line = string.format("%s  ·  %s  ·  đã học %d/%d từ", HALF[m.half], level(m), learned, total)
    local sub
    if not nxt then
        sub = string.format("Bạn đã qua cả %d chặng. Tuyệt vời!", #self.maps)
    elseif nxt.over then
        sub = string.format("Xong mục tiêu! Còn %d từ quá hạn: ôn thêm để khỏi quên, hoặc học tiếp.", due)
    elseif nxt.review then
        sub = string.format("Có %d từ đến hạn ôn hôm nay. Ôn xen giữa các bài để nhớ lâu.", L.reviews_left(st, today, due))
    elseif nxt.retry then
        sub = "Ôn lại các từ làm sai, rồi làm lại bài kiểm tra."
    elseif nxt.test then
        local own, old = L.test_counts(st, m, self.idx, today)
        sub = old > 0 and string.format("Bài kiểm tra %d câu: đúng %d/%d câu về từ của chặng là qua.", own + old, L.need(own), own)
            or string.format("Bài kiểm tra %d câu: đúng %d câu là qua chặng.", own, L.need(own))
    else
        local new = 0
        for _, c in ipairs(L.lessons(m)[nxt.k]) do if not st.words[c.w] then new = new + 1 end end
        local rev = L.review_count(st, today, due)
        sub = string.format("Bài %d: %d từ mới%s", nxt.k, new, rev > 0 and string.format(", ôn lại %d từ cũ", rev) or "")
        local goal, t = L.goal(st, today), L.today_rec(st, today)
        if goal < L.GOAL and t.learned < goal then -- say why today's goal is smaller
            sub = string.format("Nhiều từ quá hạn: đề xuất %d từ mới hôm nay. Bài %d: %d từ mới.", goal, nxt.k, new)
        end
    end
    local hero = self:card({
        self:picture(m, math.floor((self.card_w - 2 * Size.border.thick) * self.layout.pic), string.format("CHẶNG %d/%d", ci, #self.maps),
            nil, m.topic.name),
        FrameContainer:new{ bordersize = 0, padding = Size.padding.large, vgroup({
            self:text(line, 18, { bold = true }),
            self:gap(8),
            self:lessonPath(m, L.next_lesson(st, m), ci),
            self:gap(8),
            self:text(sub, 16, { color = GRAY }),
        }) },
    }, { pad = 0 })
    local bottom = vgroup({
        self:dayCard(),
        self:gap(6),
        (nxt and nxt.over and nxt.k) and self:buttons({ -- the day's goal is met: reviewing or learning more, the learner picks
            { text = string.format("ÔN THÊM · %d TỪ  ▶", due), font_size = 21, callback = nxt.action },
            { text = string.format("HỌC THÊM · BÀI %d  ▶", nxt.k), font_size = 21, callback = function() self:startLesson() end },
        }, 2, 66, { invert = true }) or self:buttons({ { text = nxt and nxt.label or "XEM LẠI BẢN ĐỒ", font_size = 23,
            callback = nxt and nxt.action or function() self:showMap() end } }, 1, 66, { invert = true }),
        self:gap(6),
        self:buttons({
            { text = "BẢN ĐỒ", callback = function() self:showMap() end },
            { text = "SỔ TAY", callback = function() self:showNotebook(1) end },
            { text = "THÀNH TÍCH", callback = function() self:showAchievements(1) end },
        }, 3, 56),
        self:gap(6),
        FrameContainer:new{ bordersize = 0, padding = px(4), padding_left = 0, padding_right = 0, radius = Size.radius.window,
            background = Blitbuffer.COLOR_WHITE, vgroup({
                self:text(string.format("%s  ·  %s điểm%s", rank, thousands(st.xp),
                    hi and string.format("  ·  còn %s điểm lên %s", thousands(hi - st.xp), next_rank) or ""), 15, { color = GRAY, width = self.card_w }),
                self:gap(4),
                self:bar(hi and (st.xp - lo) / (hi - lo) or 1, self.card_w, px(10)),
            }) },
    }, "center")
    self:render("Hành Trình Từ Vựng", nil, function() self:onClose() end, { hero }, bottom, "flashui")
    if self.ready then self:askGoal() end -- a new day began while the game was open
end

---- lessons and tests ---------------------------------------------------------------------------------------------

-- run = { kind = "lesson" | "review" | "retry" | "test", map, lesson, steps, i, right, total, combo, learned,
--   guesses, guessed (new words guessed right), missed (test), xp0, requeued, flash, match }
function Journey:begin(kind, i, steps, lesson, skip)
    self.gap_days = L.touch(self.st, self:today())
    Streak.touch()
    L.today_rec(self.st, self:today()).last = kind
    self.run = { today = self:today(), kind = kind, map = i, lesson = lesson, steps = steps, i = 0, right = 0, total = 0, combo = 0, learned = 0,
        guesses = 0, guessed = 0, missed = {}, xp0 = self.st.xp, requeued = {}, skip = skip, asked = {}, here = 0, here_right = 0,
        confirmed = {}, unconfirmed = {} }
    self:nextStep()
end

function Journey:startLesson()
    local ci = L.current(self.st, self.maps)
    local m = self.maps[ci]
    local k = L.next_lesson(self.st, m)
    if not k then return self:startTest(ci) end
    self:begin("lesson", ci, L.lesson_plan(self.st, m, k, self:today(), nil, self.idx), k)
end

function Journey:startReview()
    self:begin("review", L.current(self.st, self.maps), L.review_plan(self.st, self:today()))
end

function Journey:startRetry()
    self:begin("retry", L.current(self.st, self.maps), L.retry_plan(self.st))
end

function Journey:startTest(i, skip)
    local steps = {}
    for j, q in ipairs(L.test_questions(self.st, self.maps[i], self.all, nil, self.idx, self:today(), skip)) do
        steps[j] = { type = "q", q = q, w = q.card.w, think = q.think }
    end
    self:begin("test", i, steps, nil, skip)
end

function Journey:runTitle()
    local r = self.run
    if r.kind == "test" then return string.format("%s chặng %d  ·  Câu %d/%d", r.skip and "Vượt" or "Kiểm tra", r.map, r.i, #r.steps) end
    if r.kind == "review" then return string.format("Ôn tập  ·  Câu %d/%d", r.i, #r.steps) end
    if r.kind == "retry" then return string.format("Ôn lại từ sai  ·  %d/%d", r.i, #r.steps) end
    return string.format("Bài %d/%d  ·  Câu %d/%d", r.lesson, #L.lessons(self.maps[r.map]), r.i, #r.steps)
end

-- How far into the lesson: a thin bar under the title.
function Journey:progress()
    local r = self.run
    return self:bar((r.i - 1) / #r.steps, self.card_w, px(10))
end

-- A second tap on the slow screen must not land on the next screen's buttons: they ignore taps for a moment.
function Journey:lockTaps(t)
    self.answer_lock = true
    self.lock_id = (self.lock_id or 0) + 1
    local id = self.lock_id
    UIManager:scheduleIn(t or 0.6, function() if self.lock_id == id then self.answer_lock = false end end)
end

function Journey:unlocked(f)
    return function() if not self.answer_lock then f() end end
end

function Journey:quitRun()
    UIManager:show(ConfirmBox:new{
        text = (self.run and self.run.kind == "test") and "Dừng bài kiểm tra?\nLần sau sẽ làm lại từ đầu."
            or "Dừng bài học?\nTừ đã học và điểm vẫn được giữ.",
        ok_text = "Dừng", cancel_text = "Học tiếp",
        ok_callback = function() self:save(); self:showHome() end,
    })
end

function Journey:nextStep()
    local r = self.run
    r.i = r.i + 1
    local step = r.steps[r.i]
    if not step then
        if r.kind == "test" then return self:finishTest() end
        return self:finishLesson()
    end
    if step.type == "match" then return self:showMatch(step) end
    local e = step.q and { card = step.q.card, dest = self.idx[step.q.card.w].dest } or self.idx[step.w]
    if not e then return self:nextStep() end -- word removed by an update
    if step.type == "card" then return self:showCard(e.card, { verdict = "TỪ SAI TRONG BÀI KIỂM TRA", ex_label = "VÍ DỤ" }) end
    local q = step.q or L.question(e.card, step.type == "new" and "new" or step.kind, e.dest, self.all)
    q.think = step.think
    if step.confirm then q.label = "XÁC NHẬN TỪ ĐÃ BIẾT  ·  " .. KIND[q.kind] end
    if q.kind == "recall" then return self:showRecall(q) end
    self:showQuestion(q)
end

-- After a graded exercise: the run's counts, the right-answers-in-a-row bonus and the note shown on the next
-- question's picture: what the word means (a right answer shows no screen of its own), or just the streak when the
-- meaning is too long for the picture.
function Journey:graded(right, c)
    local r = self.run
    r.total = r.total + 1
    if not right then
        r.combo, r.flash = 0, nil
        return
    end
    r.right, r.combo = r.right + 1, r.combo + 1
    local bonus = r.combo % L.COMBO == 0
    if bonus then self.st.xp = self.st.xp + L.XP.combo end
    local head = r.combo >= 3 and string.format("✓ %d CÂU LIỀN", r.combo) or "✓ ĐÚNG"
    head = head .. string.format("  +%d", L.XP.right + (bonus and L.XP.combo or 0))
    r.flash = { c and string.format("%s  ·  %s = %s", head, c.w, c.vi) or head,
        c and string.format("%s  ·  %s = %s", head, c.w, (c.vi:match("^[^;,]+") or c.vi):gsub("%s+$", "")) or head, head }
end

-- The sentence of a question with the answer in bold, and its translation.
local function filled(q)
    if q.kind == "new" then return q.card.ex, q.card.ex_vi end
    if q.kind == "meaning" or q.kind == "recall" then return q.card.ex2, q.card.ex2_vi end
    if q.kind == "vi2en" or q.kind == "cloze2" then return q.card.ex2, q.card.ex2_vi end
    return (q.card.cz:gsub("___", "*" .. q.card.cz_a:gsub("%%", "%%%%") .. "*", 1)), q.card.cz_vi
end

-- The question part of the screen: the word's chặng picture (with the last answer's note on it) and a card.
function Journey:questionScreen(q, body, bottom)
    local r = self.run
    local m = self.maps[self.idx[q.card.w].map]
    local h = math.floor((self.card_w - 2 * Size.border.thick) * self.layout.pic)
    local flash, last = r.flash, r.last_q
    r.flash, r.last_q = nil, nil
    local tap = flash and last and function() -- the sentence just answered right, in full and translated (note_tap: tests)
        local sentence, vi = filled(last)
        UIManager:show(InfoMessage:new{ text = last.card.w .. " = " .. last.card.vi .. "\n\n" .. sentence:gsub("%*", "")
            .. (vi and vi ~= "" and ("\n" .. vi) or "") })
    end
    self.note_tap = tap
    self:render(self:runTitle(), nil, function() self:quitRun() end, {
        self:progress(),
        self:card({ self:picture(m, h, m.topic.name_up, nil, nil, flash, tap) }, { pad = 0 }),
        self:card(body),
    }, bottom, self:maybeFlash())
    self:lockTaps()
end

-- "Think first": the question without its options, so the word is recalled before it can be recognised; one tap shows
-- the options.
local THINK = { vi2en = "NGHĨ RA TỪ TIẾNG ANH, RỒI XEM ĐÁP ÁN", cloze = "NGHĨ RA TỪ CẦN ĐIỀN, RỒI XEM ĐÁP ÁN",
    cloze2 = "NGHĨ RA TỪ CẦN ĐIỀN, RỒI XEM ĐÁP ÁN" }

-- One question: the sentence and four answers in 2 x 2 (a "think first" question: the options after a tap).
function Journey:showQuestion(q)
    local labels = {}
    for n, opt in ipairs(q.options) do labels[n] = string.char(64 + n) .. ".  " .. opt end
    local fsizes = answer_fonts(self, labels, 20, 18)
    local rows = {}
    for n in ipairs(q.options) do -- always 2 x 2, one font size for all four
        rows[n] = { text = labels[n], align = "left", font_size = fsizes[n], callback = self:unlocked(function() self:onAnswer(q, n) end) }
    end
    local hidden = q.think and not q.revealed and THINK[q.kind]
    local body = {
        self:text((self.run and self.run.kind == "test" and self.idx[q.card.w].map ~= self.run.map and "TỪ ĐÃ HỌC TRƯỚC  ·  " or "")
            .. (hidden and (q.label and ("XÁC NHẬN TỪ ĐÃ BIẾT  ·  " .. hidden) or hidden) or q.label or KIND[q.kind]), 15,
            { bold = true, color = GRAY }),
        self:gap(6),
    }
    if q.kind == "vi2en" then -- the meaning, its part of speech and a sentence using it, in Vietnamese
        table.insert(body, self:text(q.text, 30, { bold = true }))
        table.insert(body, self:text(POS_VI[q.card.pos] or q.card.pos or "", 17, { color = GRAY }))
        table.insert(body, self:gap(8))
        table.insert(body, self:text(q.card.ex2_vi, 19, { color = GRAY }))
    else
        table.insert(body, self:rich(q.text, 30))
    end
    if q.hint then
        table.insert(body, self:gap(10))
        table.insert(body, self:text(q.hint, 19, { color = GRAY }))
    end
    self:questionScreen(q, body, hidden and self:buttons({ { text = "XEM ĐÁP ÁN  ▶", font_size = 23,
        callback = self:unlocked(function() q.revealed = true; self:showQuestion(q) end) } }, 1, 78) or self:buttons(rows, 2, 78))
end

-- A word known for a while: remember its meaning first, then check it; no options to guess from.
function Journey:showRecall(q, shown)
    local c = q.card
    local body = {
        self:text(shown and "NGHĨA CỦA TỪ IN ĐẬM" or "BẠN CÒN NHỚ NGHĨA TỪ IN ĐẬM?", 15, { bold = true, color = GRAY }),
        self:gap(6),
        self:rich(q.text, 26),
    }
    if shown then
        table.insert(body, self:gap(10))
        table.insert(body, self:text(c.vi, 25, { bold = true }))
        table.insert(body, self:text(c.ex2_vi, 17, { color = GRAY }))
    end
    local bottom = shown and self:buttons({
        { text = "CHƯA NHỚ", font_size = 22, callback = self:unlocked(function() self:onRecall(q, false) end) },
        { text = "NHỚ RỒI  ✓", font_size = 22, callback = self:unlocked(function() self:onRecall(q, true) end) },
    }, 2, 78) or self:buttons({ { text = "XEM NGHĨA  ▶", font_size = 23, callback = self:unlocked(function() self:showRecall(q, true) end) } }, 1, 78)
    self:questionScreen(q, body, bottom)
end

function Journey:onRecall(q, remembered)
    local r = self.run
    L.recall(self.st, q.card.w, remembered, self:today())
    r.last_q = remembered and q or nil
    self:graded(remembered, q.card)
    if not remembered and r.kind ~= "test" and not r.requeued[q.card.w] then
        r.requeued[q.card.w] = true
        table.insert(r.steps, { type = "q", w = q.card.w, kind = "cloze" })
    end
    self:saveSoon()
    self:nextStep()
end

function Journey:onAnswer(q, choice)
    local r, st = self.run, self.st
    local today = self:today()
    local right = choice == q.answer
    local step = r.steps[r.i]
    if step.type == "new" then -- a guess at a word never seen: points, and not counted as a mistake
        L.guess(st, right)
        r.guesses, r.guessed = r.guesses + 1, r.guessed + (right and 1 or 0)
        if L.learn(st, q.card.w, today) then r.learned = r.learned + 1 end
        self:saveSoon()
        return self:showCard(q.card, {
            verdict = right and string.format("ĐÚNG RỒI!  +%d", L.XP.right) or "TỪ MỚI  ·  GHI NHỚ NHÉ",
            sub = not right and ("Bạn đoán: " .. q.options[choice]) or nil, known = right,
        })
    end
    L.answer(st, q.card.w, right, today, q.kind, q.think)
    r.last_q = right and q or nil
    if r.kind == "test" and self.idx[q.card.w].map == r.map then -- the pass mark counts the chặng's own words
        r.here, r.here_right = r.here + 1, r.here_right + (right and 1 or 0)
        r.asked[q.card.w] = right
    end
    if step.confirm then
        if right then L.know(st, q.card.w, today) end
        table.insert(right and r.confirmed or r.unconfirmed, q.card.w)
    end
    self:graded(right, q.card)
    if not right then
        if r.kind == "test" then
            table.insert(r.missed, { w = q.card.w, kind = q.kind })
        elseif not r.requeued[q.card.w] then -- once more at the end, in another sentence
            r.requeued[q.card.w] = true
            table.insert(r.steps, { type = "q", w = q.card.w, kind = L.other_kind(q.kind) })
        end
    end
    self:saveSoon()
    if not right then return self:showFeedback(q, choice) end
    self:nextStep()
end

-- "I knew this word already": its practice is dropped and one question at the end of the lesson confirms it (one
-- guess may be luck): its second sentence, not seen yet, to fill in, recalled before the options show; right there, it
-- comes back in 4 days instead of tomorrow.
function Journey:knowWord(c)
    local r = self.run
    for j = #r.steps, r.i + 1, -1 do
        if r.steps[j].practice and r.steps[j].w == c.w then table.remove(r.steps, j) end
    end
    table.insert(r.steps, { type = "q", w = c.w, kind = "cloze2", think = true, confirm = true })
    r.flash = { "✓ ĐÃ BIẾT  ·  XÁC NHẬN 1 CÂU CUỐI BÀI" } -- on the next question's picture: the tap visibly did something
    self:nextStep()
end


-- Largest bold size (from `size` down to `min`) at which `str` fits on one line of the content width.
function Journey:oneLine(str, size, min)
    while size > min and TextWidget:new{ text = str, face = Font:getFace("cfont", size), bold = true }:getSize().w > self.inner_w do
        size = size - 1
    end
    return size
end

-- A word's card: the word, its sentence(s) and usage notes. In a lesson (after the question that introduced it) it has
-- the verdict on top and one sentence; in the notebook both sentences and the synonyms.
-- o: { verdict, sub, known (offer "already knew it"), ex_label, notebook = { page, tab } }
function Journey:showCard(c, o)
    local Y = self.layout
    local m = self.idx[c.w] and self.maps[self.idx[c.w].map]
    local children = {}
    if self.run and not o.notebook then
        self.run.flash = nil
        table.insert(children, self:progress())
    end
    if o.verdict then
        local v = { self:text(o.verdict, 24, { bold = true, align = "center" }) }
        if o.sub then table.insert(v, self:text(o.sub, 18, { align = "center" })) end
        table.insert(children, self:card(v, { invert = true, pad = px(10) }))
    end
    table.insert(children, self:card({
        self:text(string.format("%s  ·  %s%s", c.lv or "", POS_UP[c.pos] or "", m and ("  ·  " .. m.topic.name_up) or ""),
            15, { bold = true, color = GRAY }),
        self:gap(2),
        self:text(c.w, self:oneLine(c.w, Y.word, 26), { bold = true }),
        self:text(c.ipa or "", 19, { color = GRAY }),
        self:gap(4),
        self:text(c.vi, Y.vi, { bold = true }),
    }))
    local ex = {
        self:text(o.ex_label or (o.notebook and "VÍ DỤ" or "TRONG CÂU VỪA RỒI"), 15, { bold = true, color = GRAY }),
        self:gap(4),
        self:rich(c.ex, Y.ex),
        self:gap(2),
        self:text(c.ex_vi, Y.ex_vi, { color = GRAY }),
    }
    if o.notebook then
        for _, x in ipairs({ self:gap(12), self:rich(c.ex2, Y.ex), self:gap(2), self:text(c.ex2_vi, Y.ex_vi, { color = GRAY }) }) do
            table.insert(ex, x)
        end
    end
    table.insert(children, self:card(ex, { thin = true }))
    local more = {}
    local notes = { { "Hay đi với:", c.col }, { "Đồng nghĩa:", c.syn }, { "Mẹo:", c.tip } }
    for _, f in ipairs(notes) do
        if f[2] and f[2] ~= "" then
            if #more > 0 then table.insert(more, self:gap(6)) end
            table.insert(more, self:rich("*" .. f[1] .. "* " .. f[2]:gsub("%*", ""), Y.note)) -- label in bold
        end
    end
    if #more > 0 then table.insert(children, self:card(more, { thin = true })) end
    if o.notebook then
        local back = function() self:showNotebook(o.notebook.page, o.notebook.tab) end
        return self:render("Sổ tay", nil, back, children,
            self:buttons({ { text = "◀  QUAY LẠI SỔ TAY", font_size = 23, callback = back } }, 1, 72))
    end
    local row = { { text = "TIẾP TỤC  ▶", font_size = 23, callback = self:unlocked(function() self:nextStep() end) } }
    if o.known then
        table.insert(row, 1, { text = "ĐÃ BIẾT TỪ NÀY", font_size = 21, callback = self:unlocked(function() self:knowWord(c) end) })
    end
    self:render(self:runTitle(), nil, function() self:quitRun() end, children, self:buttons(row, #row, 72), self:maybeFlash())
    self:lockTaps()
end

-- After a wrong answer: the right answer in its sentence, with the translation.
function Journey:showFeedback(q, choice)
    local c = q.card
    local sentence, sentence_vi = filled(q)
    local other, other_vi = c.ex2, c.ex2_vi -- a second sentence with the word
    if sentence == c.ex2 then other, other_vi = c.ex, c.ex_vi end
    local picked = q.options[choice]
    local mixed = self.idx[picked] -- picked another word of the game: say what it means, so the two don't blur
    if mixed then picked = picked .. " (" .. mixed.card.vi .. ")" end
    local s = self.st.words[c.w]
    local often = s and s.x >= 3 and string.format("Bạn đã sai từ này %d lần: nó nằm trong Sổ tay › Hay quên.", s.x)
    self:render(self:runTitle(), nil, function() self:quitRun() end, {
        self:progress(),
        self:card({
            self:text("CHƯA ĐÚNG", 26, { bold = true, align = "center" }),
            self:text("Bạn chọn: " .. picked .. "   ·   Đáp án: " .. q.options[q.answer], 18, { align = "center" }),
            often and self:text(often, 16, { align = "center" }) or nil,
        }, { invert = true, pad = px(10) }),
        self:card({
            self:text(c.w, 34, { bold = true }),
            self:text((c.ipa or "") .. "   ·   " .. (POS_VI[c.pos] or c.pos or ""), 17, { color = GRAY }),
            self:gap(4),
            self:text(c.vi, 23, { bold = true }),
        }),
        self:card({
            self:text("TRONG CÂU NÀY", 14, { bold = true, color = GRAY }),
            self:gap(4),
            self:rich(sentence, 22),
            self:gap(4),
            self:text(sentence_vi or "", 18, { color = GRAY }),
            self:gap(12),
            self:text("VÍ DỤ KHÁC", 14, { bold = true, color = GRAY }),
            self:gap(4),
            self:rich(other, 19),
            self:text(other_vi, 16, { color = GRAY }),
        }, { thin = true }),
    }, self:buttons({ { text = "TIẾP TỤC  ▶", font_size = 23, callback = self:unlocked(function() self:nextStep() end) } }, 1, 72),
        self:maybeFlash())
    self:lockTaps()
end

-- Matching: the lesson's words on the left, their meanings (shuffled) on the right; tap one of each to pair them.
-- Once all are paired, the rows show each word next to its meaning.
function Journey:showMatch(step)
    local r = self.run
    local mt = r.match
    if not mt or mt.step ~= step then
        local left, right = {}, {}
        for i, w in ipairs(step.words) do left[i], right[i] = w, w end
        shuffle(left)
        repeat shuffle(right) until #right < 3 or (function()
            for i = 1, #right do if right[i] ~= left[i] then return true end end
        end)()
        mt = { step = step, left = left, right = right, done_l = {}, done_r = {}, matched = 0, mistakes = 0 }
        mt.pick = { side = "L", i = 1 } -- the next English word is picked already: one tap per pair on the slow screen
        r.match = mt
    end
    local sep = px(10)
    local cw = math.floor((self.card_w - sep) / 2)
    local th = px(self.layout.tile)
    local function tile(side, i)
        local w = side == "L" and mt.left[i] or mt.right[i]
        local done = side == "L" and mt.done_l[i] or (side == "R" and mt.done_r[i])
        local picked = mt.pick and mt.pick.side == side and mt.pick.i == i
        local border = done and Size.border.thin or Size.border.thick
        local pad = px(8)
        local iw, ih = cw - 2 * (pad + border), th - 2 * (pad + border)
        local label = TextBoxWidget:new{ text = side == "L" and w or self.idx[w].card.vi, width = iw, alignment = "center",
            face = Font:getFace("cfont", side == "L" and 21 or 18), bold = side == "L",
            fgcolor = done and not mt.complete and Blitbuffer.COLOR_GRAY_9 or nil }
        local f = FrameContainer:new{ width = cw, height = th, bordersize = border, radius = Size.radius.window, padding = pad,
            background = Blitbuffer.COLOR_WHITE, invert = picked,
            CenterContainer:new{ dimen = Geom:new{ w = iw, h = ih }, label } }
        if done or mt.complete then return f end
        return Tap:new{ callback = self:unlocked(function() self:onTile(side, i) end), f }
    end
    local grid = VerticalGroup:new{ align = "left" }
    for i = 1, #mt.left do
        if i > 1 then table.insert(grid, VerticalSpan:new{ width = px(8) }) end
        table.insert(grid, hgroup({ tile("L", i), HorizontalSpan:new{ width = sep }, tile("R", i) }, "top"))
    end
    local note = mt.note or " "
    r.flash = nil
    local head = self:card({
        self:text("GHÉP TỪ VỚI NGHĨA", 15, { bold = true, color = GRAY }),
        self:gap(4),
        self:text("Chạm nghĩa của từ đang tô đen (chạm từ khác để đổi).", 17, { color = mt.complete and nil or GRAY }),
        self:gap(4),
        self:text(note, 19, { bold = true }),
    }, { invert = mt.complete })
    local bottom = mt.complete and self:buttons({ { text = "TIẾP TỤC  ▶", font_size = 23,
        callback = self:unlocked(function() r.match = nil; self:nextStep() end) } }, 1, 72) or nil
    self:render(self:runTitle(), nil, function() self:quitRun() end, { self:progress(), head, grid }, bottom)
    self:lockTaps(mt.complete and 0.6 or 0.4) -- a double tap must not pair twice
end

function Journey:onTile(side, i)
    local r = self.run
    local mt = r.match
    if not mt.pick or mt.pick.side == side then -- first pick, or a change of mind on the same side
        mt.pick, mt.note = { side = side, i = i }, nil
        return self:showMatch(mt.step)
    end
    local li = side == "L" and i or mt.pick.i
    local ri = side == "R" and i or mt.pick.i
    local lw, rw = mt.left[li], mt.right[ri]
    mt.pick = nil
    if self.idx[lw].card.vi == self.idx[rw].card.vi then -- same meaning counts (two words can share one)
        mt.done_l[li], mt.done_r[ri], mt.matched = true, true, mt.matched + 1
        mt.note = "✓  " .. lw .. " = " .. self.idx[lw].card.vi
        for j = 1, #mt.left do if not mt.done_l[j] then mt.pick = { side = "L", i = j }; break end end
        if mt.matched == #mt.left then
            mt.complete = true
            for j, w in ipairs(mt.step.words) do mt.left[j], mt.right[j] = w, w end -- each word next to its meaning
            local right = mt.mistakes == 0
            L.score(self.st, right)
            self:graded(right)
            r.flash = nil
            mt.note = right and string.format("GHÉP ĐÚNG HẾT!  +%d", L.XP.right)
                or string.format("XONG! Sai %d lần, lần sau sẽ tốt hơn.", mt.mistakes)
            self:save()
        end
    else
        mt.mistakes = mt.mistakes + 1
        L.miss(self.st, lw)
        mt.note = "✗  " .. lw .. " không có nghĩa là «" .. self.idx[rw].card.vi .. "»"
        mt.pick = { side = "L", i = li } -- try that word again
    end
    self:showMatch(mt.step)
end

function Journey:achievementsNow()
    local r = self.run
    return L.check_achievements(self.st, self.ach_list, {
        hour = tonumber(os.date("%H")), gap = self.gap_days, session_right = r.right, session_total = r.total,
        nwords = #self.all, nmaps = #self.maps, best = Streak.get().best }, self:today())
end

function Journey:finishLesson()
    local r, st = self.run, self.st
    local today = self:today()
    local m = self.maps[r.map]
    st.sessions = (st.sessions or 0) + 1
    if r.kind == "retry" then st.retry = nil end
    local ndue = #L.due(st, today)
    local goal = L.finish_day(st, today, L.totals(st) >= #self.all, ndue)
    local new_ach = self:achievementsNow()
    self:save()
    local titles = { review = "Ôn tập xong!", retry = "Ôn xong từ sai!" }
    local labels = { review = "ÔN TẬP XONG", retry = "ÔN XONG, LÀM LẠI BÀI KIỂM TRA NHÉ" }
    local third = r.kind == "lesson" and { tostring(r.learned), "từ mới" } or { tostring(r.total), "câu đã ôn" }
    local buttons = {}
    local k = L.next_lesson(st, m)
    if r.kind == "lesson" and k and r.guesses >= 4 and r.guessed >= r.guesses - 1 and r.right >= 0.9 * r.total
        and not st.passed[m.id] and L.can_skip(st, m) then -- most new words guessed, nearly all the rest right
        table.insert(buttons, { text = "THẤY DỄ? KIỂM TRA VƯỢT CHẶNG", font_size = 21, callback = function() self:testNode(r.map, k) end })
    end
    self:showResult({
        title = titles[r.kind] or string.format("Xong bài %d!", r.lesson),
        map = m, label = labels[r.kind] or string.format("HOÀN THÀNH BÀI %d/%d", r.lesson, #L.lessons(m)),
        stats = { { "+" .. thousands(st.xp - r.xp0), "điểm" },
            { string.format("%d%%", r.total > 0 and math.floor(100 * r.right / r.total + 0.5) or 100), "câu đúng" },
            third, { tostring((Streak.current())), "ngày liên tiếp" } },
        goal = { text = goal and string.format("✓ Xong mục tiêu hôm nay!  +%d điểm thưởng", L.XP.goal) or self:goalLine(),
            ratio = self:dayProgress() },
        achievements = new_ach, buttons = buttons,
        note = (#r.confirmed > 0 or #r.unconfirmed > 0) and ( -- the "ĐÃ BIẾT" words, confirmed at the end
            (#r.confirmed > 0 and string.format("Đã xác nhận: %s (ôn lại sau 4 ngày). ", table.concat(r.confirmed, ", ")) or "")
            .. (#r.unconfirmed > 0 and string.format("Chưa chắc: %s (ôn lại ngày mai).", table.concat(r.unconfirmed, ", ")) or "")) or nil,
    })
end

function Journey:finishTest()
    local r, st = self.run, self.st
    local m = self.maps[r.map]
    local before = st.passed[m.id] or 0
    local got, first
    if r.skip then -- a test to skip the chặng: no retry lesson if it fails, the lessons are still there
        got = L.finish_skip(st, m, r.here_right, r.here, self:today(), r.asked)
        first = got > 0
    else
        got, first = L.finish_test(st, m, r.here_right, r.here)
        if got > 0 then
            if st.retry and st.retry.map == m.id then st.retry = nil end
        elseif before == 0 then -- the missed words come back as cards and questions before the next try
            st.retry = { map = m.id, missed = r.missed }
        end
    end
    local today = self:today()
    local goal = L.finish_day(st, today, L.totals(st) >= #self.all, #L.due(st, today))
    local new_ach = self:achievementsNow()
    self:save()
    local nxt = self.maps[r.map + 1]
    local note
    if r.skip then
        note = got > 0 and ("Vượt chặng! Từ trả lời đúng ôn lại sau 4 ngày, từ sai ôn ngày mai."
                .. (nxt and string.format(" Mở chặng %d: %s.", r.map + 1, nxt.topic.name) or ""))
            or string.format("Chưa vượt được (cần đúng %d/%d câu). Cứ học từng bài nhé!",
                L.need(r.here, L.SKIP_PASS), r.here)
    elseif got == 0 then
        note = before > 0 and ("Chặng này vẫn giữ kỷ lục " .. stars(before) .. ".")
            or string.format("Cần đúng %d/%d câu về từ của chặng. Ôn lại %d từ sai rồi làm lại nhé.",
                L.need(r.here), r.here, #r.missed)
    elseif first then
        note = nxt and string.format("Mở chặng %d: %s (%s)", r.map + 1, nxt.topic.name, HALF[nxt.half]) or "Bạn đã đi hết hành trình!"
    else
        note = got > before and "Kỷ lục mới của chặng đã được lưu." or ("Kỷ lục của chặng vẫn là " .. stars(before) .. ".")
    end
    self:showResult({
        title = "Kết quả kiểm tra",
        map = m, label = got > 0 and string.format("%s CHẶNG %d!  %s", r.skip and "VƯỢT" or "QUA", r.map, stars(got))
            or (r.skip and "CHƯA VƯỢT ĐƯỢC" or "CHƯA QUA"),
        stats = r.total > r.here and { -- the pass mark counts the chặng's words; older words are shown apart
                { string.format("%d/%d", r.here_right, r.here), "từ của chặng" },
                { string.format("%d/%d", r.right - r.here_right, r.total - r.here), "từ đã học trước" },
                { "+" .. thousands(st.xp - r.xp0), "điểm" } }
            or { { string.format("%d/%d", r.here_right, r.here), "câu đúng" }, { "+" .. thousands(st.xp - r.xp0), "điểm" },
                { tostring((Streak.current())), "ngày liên tiếp" } },
        note = note, achievements = new_ach,
        goal = goal and { text = string.format("✓ Xong mục tiêu hôm nay!  +%d điểm thưởng", L.XP.goal), ratio = 1 } or nil,
    })
end

-- Result of a lesson or test. o: { title, map, label, stats, goal = { text, ratio }, note, achievements, buttons, go_on }
function Journey:showResult(o)
    self.run = nil
    local cards = {}
    local h = math.floor((self.card_w - 2 * Size.border.thick) * 480 / 1188)
    table.insert(cards, self:card({ self:picture(o.map, h, o.label, nil, o.map.topic.name) }, { pad = 0 }))
    table.insert(cards, self:stats(o.stats))
    if o.goal then
        table.insert(cards, self:card({ self:text(o.goal.text, 19, { bold = true }), self:gap(6), self:bar(o.goal.ratio) }, { thin = true }))
    end
    if o.note then table.insert(cards, self:card({ self:text(o.note, 19, { align = "center" }) }, { thin = true })) end
    for i, a in ipairs(o.achievements or {}) do
        if i > 3 then break end
        local pic = self:art(a[4] .. ".png", px(90), px(90))
        table.insert(cards, self:card({ hgroup({
            pic or HorizontalSpan:new{ width = 0 }, HorizontalSpan:new{ width = px(14) },
            vgroup({ self:text("THÀNH TÍCH MỚI!", 14, { bold = true, color = GRAY, width = self.inner_w - px(104) }),
                self:text(a[2], 22, { bold = true, width = self.inner_w - px(104) }),
                self:text(a[3], 16, { width = self.inner_w - px(104) }) }),
        }) }, { thin = true }))
    end
    local rows = {}
    for _, b in ipairs(o.buttons or {}) do table.insert(rows, b) end
    local nxt = o.go_on ~= false and self:nextAction()
    if nxt then
        table.insert(rows, { text = (nxt.k and not nxt.review) and string.format("HỌC TIẾP  ·  BÀI %d  ▶", nxt.k) or nxt.label,
            font_size = 22, callback = nxt.action })
    end
    table.insert(rows, { text = "VỀ TRANG CHÍNH", callback = function() self:showHome() end })
    for _, b in ipairs(rows) do b.callback = self:unlocked(b.callback) end -- the last answer's double tap lands here
    while self:render(o.title, nil, function() self:showHome() end, cards, self:buttons(rows, 1, 64), "flashui") < 0 and #cards > 2 do
        table.remove(cards) -- too many new achievements for one screen: the achievements screen lists them all anyway
    end
    self:lockTaps(0.8)
end

---- map, achievements, notebook --------------------------------------------------------------------------------

function Journey:showMap(page)
    local per = 5
    local cur = L.current(self.st, self.maps)
    local pages = math.ceil(#self.maps / per)
    page = math.max(1, math.min(page or math.ceil(cur / per), pages))
    local rows = {}
    for i = (page - 1) * per + 1, math.min(#self.maps, page * per) do
        local m = self.maps[i]
        local open = L.unlocked(self.st, self.maps, i)
        local passed = self.st.passed[m.id]
        local learned, _, total = L.map_progress(self.st, m)
        local status = not open and "KHÓA  ·  qua chặng trước để mở" or passed and ("ĐÃ QUA  " .. stars(passed))
            or string.format("ĐANG HỌC  ·  %d/%d từ", learned, total)
        local ps = px(72)
        local tw = self.inner_w - ps - px(14)
        local pic = self:mapArt("thumb/", m, open and "" or "_off", ps, ps)
        local row = Tap:new{
            callback = function()
                if not open then
                    UIManager:show(InfoMessage:new{ text = "Qua bài kiểm tra của chặng trước để mở chặng này nhé!", timeout = 3 })
                elseif not passed then
                    self:showHome()
                else
                    UIManager:show(ConfirmBox:new{ text = string.format("Làm lại bài kiểm tra chặng %d để lấy thêm sao?", i),
                        ok_text = "Làm bài", cancel_text = "Để sau", ok_callback = function() self:startTest(i) end })
                end
            end,
            self:card({ hgroup({
                pic or HorizontalSpan:new{ width = ps }, HorizontalSpan:new{ width = px(14) },
                vgroup({
                    self:text(string.format("%d. %s", i, m.topic.name), 21, { bold = true, width = tw, color = not open and GRAY or nil }),
                    self:text(string.format("%s  ·  %s  ·  %s  ·  %d từ", HALF[m.half], level(m), m.common and "từ thông dụng" or m.dest.name, total),
                        15, { width = tw, color = GRAY }),
                    self:gap(4),
                    self:text(status, 16, { bold = true, width = tw }),
                }),
            }) }, { thin = i ~= cur, pad = px(8) }),
        }
        table.insert(rows, row)
    end
    local here = math.ceil(cur / per)
    local function go(label, p) -- every button keeps its place; one that can't go anywhere does nothing
        return { text = label, font_size = 18, callback = function() if p ~= page then self:showMap(p) end end }
    end
    local hard = #self.maps -- the first Nâng cao chặng
    for i, m in ipairs(self.maps) do if m.half == 2 then hard = i; break end end
    local nav = { go("«  5", math.max(1, page - 5)), go("TRƯỚC", math.max(1, page - 1)), go("SAU", math.min(pages, page + 1)),
        go("5  »", math.min(pages, page + 5)), -- one button jumps to the other half of the journey
        page * per < hard and go("NÂNG CAO", math.ceil(hard / per)) or go("CƠ BẢN", 1), go("ĐANG HỌC", here),
        { text = "VỀ TRANG CHÍNH", font_size = 18, callback = function() self:showHome() end } }
    local done = 0
    for _, s in pairs(self.st.passed) do if s > 0 then done = done + 1 end end
    self:render(string.format("Bản đồ  ·  trang %d/%d", page, pages), string.format("Đã qua %d/%d chặng", done, #self.maps),
        function() self:showHome() end, rows, self:buttons(nav, 4, 52))
end

function Journey:showAchievements(page)
    local per, cols = 9, 3
    local items, got = {}, 0
    for i, a in ipairs(self.ach_list) do
        local has = self.st.ach[a[1]] ~= nil
        if has then got = got + 1 end
        items[i] = { a[4] .. (has and ".png" or "_off.png"), a[2], a[3] }
    end
    local pages = math.ceil(#items / per)
    page = math.max(1, math.min(page or 1, pages))
    local gpad = px(6)
    local cw = math.floor((self.card_w - 2 * (gpad + Size.border.thin)) / cols)
    local grid = VerticalGroup:new{ align = "left" }
    local row
    for i = (page - 1) * per + 1, math.min(#items, page * per) do
        if (i - 1) % cols == 0 then row = HorizontalGroup:new{ align = "top" }; table.insert(grid, row); table.insert(grid, self:gap(10)) end
        local it = items[i]
        table.insert(row, vgroup({
            self:art(it[1], px(110), px(110)) or VerticalSpan:new{ width = px(110) },
            self:text(it[2], 16, { bold = true, align = "center", width = cw - px(8) }),
            self:text(it[3], 13, { align = "center", width = cw - px(8), color = GRAY }),
        }, "center"))
        table.insert(row, HorizontalSpan:new{ width = px(8) })
    end
    local nav = {}
    if page > 1 then table.insert(nav, { text = "◀  TRƯỚC", callback = function() self:showAchievements(page - 1) end }) end
    if page < pages then table.insert(nav, { text = "SAU  ▶", callback = function() self:showAchievements(page + 1) end }) end
    table.insert(nav, { text = "VỀ TRANG CHÍNH", callback = function() self:showHome() end })
    self:render(string.format("Thành tích  ·  %d/%d", got, #items), string.format("Trang %d/%d", page, pages),
        function() self:showHome() end, { self:card({ grid }, { thin = true, pad = gpad, align = "center" }) },
        self:buttons(nav, #nav, 56))
end

-- Learned words; tap one to see its card. tab "all": in journey order; "weak": the ones missed most, to look at again.
function Journey:showNotebook(page, tab)
    tab = tab or "all"
    local list = {}
    for _, m in ipairs(self.maps) do
        for _, c in ipairs(m.words) do
            local s = self.st.words[c.w]
            if s and (tab ~= "weak" or (s.x > 0 and s.b < L.MASTERED)) then table.insert(list, { c = c, s = s, n = #list }) end
        end
    end
    if tab == "new" then -- the latest learned first
        table.sort(list, function(a, b) if (a.s.t or 0) ~= (b.s.t or 0) then return (a.s.t or 0) > (b.s.t or 0) end return a.n > b.n end)
    elseif tab == "weak" then
        table.sort(list, function(a, b) if a.s.x ~= b.s.x then return a.s.x > b.s.x end return a.s.b < b.s.b end)
    end
    if #list == 0 and tab == "all" then
        UIManager:show(InfoMessage:new{ text = "Sổ tay còn trống. Học bài đầu tiên nào!", timeout = 3 })
        return
    end
    local per = 7 -- with two rows of page buttons (« 10 jumps 10 pages)
    local pages = math.max(1, math.ceil(#list / per))
    local face, max_w = Font:getFace("cfont", 19), self.card_w - 2 * Size.border.thick - 2 * Size.padding.large - px(16)
    page = math.max(1, math.min(page or 1, pages))
    local rows = {}
    for i = (page - 1) * per + 1, math.min(#list, page * per) do
        local e = list[i]
        local dots = string.rep("●", e.s.b) .. string.rep("○", #L.INTERVALS - e.s.b)
        local vi = e.c.vi
        local function row() return string.format("%s   %s — %s", dots, e.c.w, vi) end
        local function too_long() return TextWidget:new{ text = row(), face = face, bold = true }:getSize().w > max_w end
        if too_long() then -- one line: the first sense, then cut letter by letter with "…"
            local base = (vi:match("^[^;,]+") or vi):gsub("%s+$", "")
            vi = base
            while too_long() and #base > 1 do
                base = base:gsub("[\1-\127\194-\244][\128-\191]*$", ""):gsub("[%s,;]+$", "")
                vi = base .. "…"
            end
        end
        table.insert(rows, { text = row(), align = "left", font_size = 19,
            callback = function() self:showCard(e.c, { notebook = { page = page, tab = tab } }) end })
    end
    if #rows == 0 then
        table.insert(rows, { text = "Chưa có từ nào bạn hay quên. Giỏi lắm!", font_size = 19, callback = function() end })
    end
    local tabs = {
        { text = tab == "all" and "[ TẤT CẢ ]" or "TẤT CẢ", callback = function() self:showNotebook(1, "all") end },
        { text = tab == "new" and "[ MỚI HỌC ]" or "MỚI HỌC", callback = function() self:showNotebook(1, "new") end },
        { text = tab == "weak" and "[ HAY QUÊN ]" or "HAY QUÊN", callback = function() self:showNotebook(1, "weak") end },
    }
    local function go(label, p) -- every button keeps its place; one that can't go anywhere does nothing
        return { text = label, font_size = 19, callback = function() if p ~= page then self:showNotebook(p, tab) end end }
    end
    local nav = { go("«  10", math.max(1, page - 10)), go("◀  TRƯỚC", math.max(1, page - 1)), go("SAU  ▶", math.min(pages, page + 1)),
        go("10  »", math.min(pages, page + 10)), { text = "VỀ TRANG CHÍNH", font_size = 19, callback = function() self:showHome() end } }
    local learned, mastered = L.totals(self.st)
    self:render(string.format("Sổ tay  ·  %d từ  ·  %d từ đã thuộc", learned, mastered),
        string.format("Trang %d/%d  ·  ● = mức độ nhớ", page, pages),
        function() self:showHome() end, { self:buttons(tabs, 3, 52), self:buttons(rows, 1, 48) }, self:buttons(nav, 4, 52))
end

---- plugin -------------------------------------------------------------------------------------------------------

local VocabQuest = WidgetContainer:extend{
    name = "vocabquest",
    is_doc_only = false,
}

function VocabQuest:init()
    Dispatcher:registerAction("vocabquest_open", {
        category = "none", event = "VocabQuestOpen", title = "Hành Trình Từ Vựng", general = true,
    })
    self.ui.menu:registerToMainMenu(self)
end

function VocabQuest:addToMainMenu(menu_items)
    menu_items.vocabquest = {
        text = "Hành Trình Từ Vựng",
        sorting_hint = "tools",
        callback = function() self:onVocabQuestOpen() end,
    }
end

function VocabQuest:onVocabQuestOpen()
    local j = Journey:new{ path = self.path }
    UIManager:show(j, "full")
    j:welcome()
    j:askGoal()
    return true
end

return VocabQuest
