--[[--
Hành Trình Từ Vựng: learn English words in context on a journey through 14 places,
with spaced review, tests, passport stamps and achievements.
@module koplugin.VocabQuest
--]]--

local Blitbuffer = require("ffi/blitbuffer")
local ButtonTable = require("ui/widget/buttontable")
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
local TextViewer = require("ui/widget/textviewer")
local TextWidget = require("ui/widget/textwidget")
local TitleBar = require("ui/widget/titlebar")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local lfs = require("libs/libkoreader-lfs")
local L = require("vq_logic")
local Streak = require("vq_streak")
local Data = require("vq_data")
local Screen = Device.screen

local POS_VI = { noun = "danh từ", verb = "động từ", adjective = "tính từ", adverb = "trạng từ",
    ["phrasal verb"] = "cụm động từ", idiom = "thành ngữ", collocation = "cụm từ" }
-- upper-case labels are written out: string.upper breaks Vietnamese letters
local POS_UP = { noun = "DANH TỪ", verb = "ĐỘNG TỪ", adjective = "TÍNH TỪ", adverb = "TRẠNG TỪ",
    ["phrasal verb"] = "CỤM ĐỘNG TỪ", idiom = "THÀNH NGỮ", collocation = "CỤM TỪ" }
local KIND = { meaning = "TỪ IN ĐẬM NGHĨA LÀ GÌ?", cloze_vi = "ĐIỀN TỪ VÀO CHỖ TRỐNG", cloze = "ĐIỀN TỪ VÀO CHỖ TRỐNG" }
local GRAY = Blitbuffer.COLOR_GRAY_5
math.randomseed(os.time())

local function px(n) return Screen:scaleBySize(n) end
local function thousands(n) return (tostring(math.floor(n)):reverse():gsub("(%d%d%d)", "%1."):reverse():gsub("^%.", "")) end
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

local function stars(n) return n > 0 and (string.rep("★", n) .. string.rep("☆", 3 - n)) or "" end

-- A tappable area around any widget (rows with pictures, which ButtonTable can't hold).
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
    -- one fixed layout for every word card (sizes chosen so the longest card still fits; see test_vq_ui.lua)
    layout = { word = 38, vi = 25, ex = 22, ex_vi = 17, note = 17 },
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
    self.idx, self.all = L.index(Data)
    for w in pairs(self.st.words) do -- words dropped by a data update would otherwise stay due forever
        if not self.idx[w] then self.st.words[w] = nil end
    end
    self:showHome()
    self.ready = true
end

function Journey:save()
    self.store:saveSetting("state", self.st)
    self.store:flush()
end

function Journey:onClose()
    self:save()
    UIManager:close(self, "full")
    return true
end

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
    if bottom then
        page:resetLayout()
        free = self.h - page:getSize().h - bottom:getSize().h - Size.padding.large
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
    if not self.gc_pending then -- old screens hold text bitmaps that Lua's GC doesn't count: collect once per scene change
        self.gc_pending = true
        UIManager:nextTick(function() self.gc_pending = false; collectgarbage(); collectgarbage() end)
    end
    return free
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

-- Picture card for a stop, with labels laid over the picture.
-- key: a topic picture ("airport.hotel") if there is one, else the stop's picture.
function Journey:banner(dest_id, top_label, name, height, dir, key)
    local bw = self.card_w - 2 * Size.border.thick
    local bh = height or math.floor(bw * 540 / 1188)
    local pic = key and self:art((dir or "banner/") .. key .. ".png", bw, bh) or self:art((dir or "banner/") .. dest_id .. ".png", bw, bh)
    local over = OverlapGroup:new{ dimen = Geom:new{ w = bw, h = bh } }
    if pic then table.insert(over, pic) end
    if top_label then
        local c = self:chip(top_label, 15, { invert = true })
        c.overlap_offset = { px(10), px(10) }
        table.insert(over, c)
    end
    if name then
        local c = self:chip(name, 26)
        c.overlap_offset = { px(10), bh - c:getSize().h - px(10) }
        table.insert(over, c)
    end
    return over
end

-- "airport.hotel" for a word's topic (pictures are per topic when drawn), nil without topics.
local function topic_key(dest, tp)
    local t = dest and dest.topics and dest.topics[tp]
    return t and (dest.id .. "." .. t.id) or nil
end

-- The themed topic the next new words of a stop come from (general "core" words are mixed in and don't count).
local function next_topic(st, dest)
    for _, c in ipairs(dest.words) do
        local t = dest.topics and dest.topics[c.tp]
        if not st.words[c.w] and not (t and t.id == "core") then return c.tp end
    end
end

-- Thin picture of the stop with a black label, on top of practice screens.
function Journey:strip(dest_id, label, key)
    local bw = self.card_w - 2 * Size.border.thick
    local bh = math.floor(bw * 248 / 1188)
    local over = OverlapGroup:new{ dimen = Geom:new{ w = bw, h = bh } }
    local pic = key and self:art("strip/" .. key .. ".png", bw, bh) or self:art("strip/" .. dest_id .. ".png", bw, bh)
    if pic then table.insert(over, pic) end
    local c = self:chip(label, 16, { invert = true })
    c.overlap_offset = { px(10), px(10) }
    table.insert(over, c)
    return self:card({ over }, { pad = 0 })
end

-- Flame, days in a row and this week's study days (shared with the other English games), on one compact row.
function Journey:streakCard()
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
    return self:card({ hgroup({
        flame or HorizontalSpan:new{ width = fs },
        HorizontalSpan:new{ width = px(12) },
        self:text(n > 0 and string.format("%d ngày liên tiếp", n) or "Thắp lửa hôm nay!", 22, { bold = true, width = text_w }),
        week,
    }) }, { pad = px(10) })
end

---- home -----------------------------------------------------------------------------------------------------

function Journey:today() return L.day() end

function Journey:showHome()
    local st = self.st
    local today = self:today()
    st.current = L.current(st, Data)
    local di = st.current
    local dest = Data[di]
    local learned, mastered, total = L.dest_progress(st, dest)
    local due = #L.due(st, today)
    local t = st.today.day == today and st.today or { learned = 0 }
    local new_left = math.min(math.max(0, st.goal - t.learned), total - learned)
    local all_learned = L.totals(st)
    local rank, lo, hi, next_rank = L.rank(st.xp)

    local topic -- the topic the next new words come from
    for _, c in ipairs(dest.words) do
        if not st.words[c.w] then topic = dest.topics and dest.topics[c.tp]; break end
    end
    local function hero(tall)
        local info = {}
        if topic then
            table.insert(info, self:text("Chủ đề: " .. topic.name, 19, { bold = true }))
            table.insert(info, self:gap(2))
        end
        table.insert(info, self:text(string.format("Đã học %d/%d từ  ·  thành thạo %d%s", learned, total, mastered,
            st.stamps[dest.id] and ("  ·  " .. stars(st.tests[dest.id] or 0)) or ""), 17, { bold = not topic, color = topic and GRAY or nil }))
        table.insert(info, self:gap(6))
        table.insert(info, self:bar(learned / total))
        return self:card({
            self:banner(dest.id, string.format("CHẶNG %d/%d", di, #Data), dest.name, px(233), "hero/", topic_key(dest, next_topic(st, dest))),
            FrameContainer:new{ bordersize = 0, padding = Size.padding.large, vgroup(info) },
        }, { pad = 0 })
    end

    local primary, action
    local ready = L.test_ready(st, dest)
    if due > 0 or new_left > 0 then
        local parts = {}
        if due > 0 then table.insert(parts, math.min(due, L.REVIEW_CAP) .. " ÔN") end
        if new_left > 0 then table.insert(parts, new_left .. " TỪ MỚI") end
        primary, action = "HỌC HÔM NAY  ·  " .. table.concat(parts, " + ") .. "  ▶", function() self:startSession() end
    elseif ready and not st.stamps[dest.id] then
        primary, action = "THI QUA CHẶNG ĐỂ ĐI TIẾP  ▶", function() self:showTestMenu() end
    elseif all_learned >= 4 then
        primary, action = "HÔM NAY XONG RỒI · LUYỆN THÊM  ▶", function() self:startQuiz() end
    else
        primary, action = "HẸN GẶP LẠI NGÀY MAI", function() self:showHome() end
    end
    local bottom = vgroup({
        self:streakCard(),
        self:gap(10),
        self:buttons({ { text = primary, font_size = 23, callback = action } }, 1, 66, { invert = true }),
        self:gap(10),
        self:buttons({
            { text = "BẢN ĐỒ", callback = function() self:showMap() end },
            { text = "KIỂM TRA", callback = function() self:showTestMenu() end },
            { text = "HỘ CHIẾU", callback = function() self:showPassport("stamps") end },
            { text = "SỔ TỪ", callback = function() self:showWords(1) end },
            { text = "LUYỆN THÊM", callback = function() self:startQuiz() end },
            { text = string.format("MỤC TIÊU %d TỪ", st.goal), callback = function() self:cycleGoal() end },
        }, 3, 52),
        self:gap(10),
        FrameContainer:new{ bordersize = 0, padding = px(4), padding_left = 0, padding_right = 0, radius = Size.radius.window,
            background = Blitbuffer.COLOR_WHITE, vgroup({
                self:text(string.format("%s  ·  %s XP%s", rank, thousands(st.xp),
                    hi and string.format("  ·  còn %s XP lên %s", thousands(hi - st.xp), next_rank) or ""), 15, { color = GRAY, width = self.card_w }),
                self:gap(4),
                self:bar(hi and (st.xp - lo) / (hi - lo) or 1, self.card_w, px(10)),
            }) },
    }, "center")
    self:render("Hành Trình Từ Vựng", nil, function() self:onClose() end, { hero(false) }, bottom, "flashui")
end

-- New words per day: 5 -> 10 -> 15 -> 20 -> 5 ...
function Journey:cycleGoal()
    local nxt = L.GOALS[1]
    for i, g in ipairs(L.GOALS) do
        if g == self.st.goal then nxt = L.GOALS[i % #L.GOALS + 1] end
    end
    self.st.goal = nxt
    self:save()
    self:showHome()
    UIManager:show(InfoMessage:new{ text = string.format("Mục tiêu mới: %d từ mới mỗi ngày.", nxt), timeout = 2 })
end

---- learning session ----------------------------------------------------------------------------------------------

function Journey:startSession()
    local today = self:today()
    local steps = L.plan(self.st, Data, today)
    if #steps == 0 then
        UIManager:show(InfoMessage:new{ text = "Hôm nay không còn gì để học. Hẹn mai nhé!", timeout = 3 })
        return
    end
    self.gap_days = L.touch(self.st, today)
    Streak.touch()
    self.session = { steps = steps, i = 0, right = 0, total = 0, learned = 0, xp0 = self.st.xp, requeued = {}, kind = "learn" }
    self:nextStep()
end

function Journey:stepTitle()
    local s = self.session
    return string.format("Bước %d/%d", s.i, #s.steps)
end

function Journey:nextStep()
    local s = self.session
    s.i = s.i + 1
    local step = s.steps[s.i]
    if not step then return self:finishSession() end
    local entry = self.idx[step.w]
    if not entry then return self:nextStep() end -- word removed by an update
    if step.type == "learn" then
        self:showLearn(entry.card, entry.dest, function()
            if L.learn(self.st, step.w, self:today()) then s.learned = s.learned + 1 end
            self:save()
            self:nextStep()
        end)
    else
        local q = L.question(entry.card, step.kind, entry.dest, self.all)
        self:showQuestion(q, step)
    end
end

-- The word card shown before practising a new word (also used by the word book).
-- Largest bold size (from `size` down to `min`) at which `str` fits on one line of the content width.
function Journey:oneLine(str, size, min)
    while size > min and TextWidget:new{ text = str, face = Font:getFace("cfont", size), bold = true }:getSize().w > self.inner_w do
        size = size - 1
    end
    return size
end

-- One fixed structure for every word: the word, both examples, then usage notes (sizes in self.layout).
function Journey:showLearn(c, dest, on_done, done_label, title)
    local Y = self.layout
    title = title or ("Từ mới  ·  " .. self:stepTitle())
    local head = self:card({
        self:text(string.format("%s  ·  %s%s", c.lv or "", POS_UP[c.pos] or "",
            dest.topics and dest.topics[c.tp] and ("  ·  " .. dest.topics[c.tp].name_up) or ""), 15, { bold = true, color = GRAY }),
        self:gap(2),
        self:text(c.w, self:oneLine(c.w, Y.word, 26), { bold = true }),
        self:text(c.ipa or "", 19, { color = GRAY }),
        self:gap(4),
        self:text(c.vi, Y.vi, { bold = true }),
    })
    local ex = {
        self:text("VÍ DỤ", 15, { bold = true, color = GRAY }),
        self:gap(4),
        self:rich(c.ex, Y.ex),
        self:gap(2),
        self:text(c.ex_vi, Y.ex_vi, { color = GRAY }),
        self:gap(12),
        self:rich(c.ex2, Y.ex),
        self:gap(2),
        self:text(c.ex2_vi, Y.ex_vi, { color = GRAY }),
    }
    local more = {}
    for _, f in ipairs({ { "Hay đi với:", c.col }, { "Đồng nghĩa:", c.syn }, { "Mẹo:", c.tip } }) do
        if f[2] and f[2] ~= "" then
            if #more > 0 then table.insert(more, self:gap(6)) end
            table.insert(more, self:rich("*" .. f[1] .. "* " .. f[2]:gsub("%*", ""), Y.note)) -- label in bold
        end
    end
    local children = { head, self:card(ex, { thin = true }) }
    if #more > 0 then table.insert(children, self:card(more, { thin = true })) end
    self:render(title, nil, function() self:showHome() end, children,
        self:buttons({ { text = done_label or "ĐÃ HIỂU, LUYỆN NGAY  ▶", font_size = 23, callback = on_done } }, 1, 72))
end

-- One question; `step` belongs to a session (learning) or a test (no feedback until the end).
function Journey:showQuestion(q, step, title, on_answer)
    local labels = {}
    for n, opt in ipairs(q.options) do labels[n] = string.char(64 + n) .. ".  " .. opt end
    local fsizes = answer_fonts(self, labels, 20, 18)
    local rows = {}
    for n in ipairs(q.options) do -- always 2 x 2, one font size for all four
        rows[n] = { text = labels[n], align = "left", font_size = fsizes[n],
            callback = function()
                if self.answer_lock then return end -- a double tap on the previous screen must not answer this question
                (on_answer or function(c) self:onAnswer(q, step, c) end)(n)
            end }
    end
    local body = {
        self:text(KIND[q.kind], 15, { bold = true, color = GRAY }),
        self:gap(6),
        self:rich(q.text, 30),
    }
    if q.hint then
        table.insert(body, self:gap(10))
        table.insert(body, self:text(q.hint, 19, { color = GRAY }))
    end
    local s = self.session
    local dest = self.idx[q.card.w] and self.idx[q.card.w].dest
    local children = { self:card(body) }
    if dest then
        local t = dest.topics and dest.topics[q.card.tp]
        table.insert(children, 1, self:strip(dest.id, t and t.name_up or dest.name_up or dest.name, topic_key(dest, q.card.tp)))
    end
    self:render(title or (s and ("Luyện tập  ·  " .. self:stepTitle()) or "Luyện tập"), nil,
        function() self:showHome() end, children, self:buttons(rows, 2, 78))
    self.answer_lock = true
    UIManager:scheduleIn(0.5, function() self.answer_lock = false end)
end

function Journey:onAnswer(q, step, choice)
    local s = self.session
    local correct = choice == q.answer
    local today = self:today()
    L.answer(self.st, q.card.w, correct, today, step.first)
    s.total = s.total + 1
    if correct then s.right = s.right + 1
    elseif not s.requeued[q.card.w] then -- one more try at the end, with the Vietnamese hint
        s.requeued[q.card.w] = true
        table.insert(s.steps, { type = "q", w = q.card.w, kind = "cloze_vi", first = true })
    end
    self:save()
    self:showFeedback(q, choice, correct, function() self:nextStep() end)
end

-- Fill the blank with the answer in bold.
local function filled(q)
    if q.kind == "meaning" then return q.card.ex2, q.card.ex2_vi end
    return (q.card.cz:gsub("___", "*" .. q.card.cz_a:gsub("%%", "%%%%") .. "*", 1)), q.card.cz_vi
end

function Journey:showFeedback(q, choice, correct, on_next)
    local c = q.card
    local verdict = correct and string.format("ĐÚNG RỒI!   +%d XP", L.XP.right) or "CHƯA ĐÚNG, NHỚ LẠI NHÉ"
    local sentence, sentence_vi = filled(q)
    local word = self:card({
        self:text(c.w, 34, { bold = true }),
        self:text((c.ipa or "") .. "   ·   " .. (POS_VI[c.pos] or c.pos or ""), 17, { color = GRAY }),
        self:gap(4),
        self:text(c.vi, 23, { bold = true }),
    })
    local ctx = {
        self:text("TRONG CÂU NÀY", 14, { bold = true, color = GRAY }),
        self:gap(4),
        self:rich(sentence, 22),
        self:gap(4),
        self:text(sentence_vi or "", 18, { color = GRAY }),
    }
    if not correct then
        table.insert(ctx, self:gap(10))
        table.insert(ctx, self:text("Bạn chọn: " .. q.options[choice] .. "   ·   Đáp án: " .. q.options[q.answer], 18, { bold = true }))
    end
    table.insert(ctx, self:gap(12))
    table.insert(ctx, self:text("VÍ DỤ KHÁC", 14, { bold = true, color = GRAY }))
    table.insert(ctx, self:gap(4))
    table.insert(ctx, self:rich(q.kind == "meaning" and c.ex or c.ex2, 19))
    table.insert(ctx, self:text(q.kind == "meaning" and c.ex_vi or c.ex2_vi, 16, { color = GRAY }))
    self:render(self.session and ("Luyện tập  ·  " .. self:stepTitle()) or "Luyện tập", nil, function() self:showHome() end, {
        self:card({ self:text(verdict, 26, { bold = true, align = "center" }) }, { invert = true }),
        word,
        self:card(ctx, { thin = true }),
    }, self:buttons({ { text = "TIẾP TỤC  ▶", font_size = 23, callback = on_next } }, 1, 72))
end

function Journey:finishSession()
    local s, st = self.session, self.st
    local today = self:today()
    local due_left = #L.due(st, today)
    local cur = Data[L.current(st, Data)]
    local learned, _, total = L.dest_progress(st, cur)
    local new_left = math.min(math.max(0, st.goal - (st.today.day == today and st.today.learned or 0)), total - learned)
    local goal = L.finish_day(st, today, due_left, new_left)
    st.sessions = (st.sessions or 0) + 1
    local new_ach = L.check_achievements(st, {
        hour = tonumber(os.date("%H")), gap = self.gap_days, session_right = s.right, session_total = s.total,
        nwords = #self.all, ndest = #Data, best = Streak.get().best }, today)
    self:save()
    self:showResult({
        title = "Hoàn thành buổi học!",
        label = goal and "ĐẠT MỤC TIÊU HÔM NAY" or "HOÀN THÀNH",
        stats = { { string.format("%d/%d", s.right, s.total), "câu đúng" }, { tostring(s.learned), "từ mới" },
            { "+" .. thousands(st.xp - s.xp0), "XP" }, { tostring((Streak.current())), "ngày liên tiếp" } },
        note = goal and string.format("Mục tiêu hôm nay xong! +%d XP thưởng.", L.XP.goal) or
            (due_left > 0 and string.format("Còn %d từ cần ôn, bấm học tiếp khi rảnh nhé.", due_left) or nil),
        achievements = new_ach,
    })
    self.session = nil
end

-- Result screen for sessions, quizzes and tests. r: { title, label, stats, note, achievements, stamp, extra_buttons }
function Journey:showResult(r)
    local dest = Data[self.st.current]
    local cards = {}
    if r.stamp then
        local pic = self:art("stamp/" .. r.stamp .. (r.stamp_on and ".png" or "_off.png"), px(150), px(150))
        table.insert(cards, self:card({ hgroup({
            pic or HorizontalSpan:new{ width = 0 }, HorizontalSpan:new{ width = px(14) },
            vgroup({ self:text(r.label, 26, { bold = true, width = self.inner_w - px(164) }),
                self:text(r.sublabel or "", 18, { width = self.inner_w - px(164) }) }),
        }) }))
    else
        local bh = math.floor((self.card_w - 2 * Size.border.thick) * 248 / 1188) -- the thin picture of the practice screens
        table.insert(cards, self:card({ self:banner(dest.id, r.label, nil, bh, "strip/", topic_key(dest, next_topic(self.st, dest))) }, { pad = 0 }))
    end
    table.insert(cards, self:stats(r.stats))
    if r.note then table.insert(cards, self:card({ self:text(r.note, 18, { align = "center" }) }, { thin = true })) end
    for i, a in ipairs(r.achievements or {}) do
        if i > 3 then break end
        local pic = self:art("badge/" .. a[4] .. ".png", px(90), px(90))
        table.insert(cards, self:card({ hgroup({
            pic or HorizontalSpan:new{ width = 0 }, HorizontalSpan:new{ width = px(14) },
            vgroup({ self:text("THÀNH TÍCH MỚI!", 14, { bold = true, color = GRAY, width = self.inner_w - px(104) }),
                self:text(a[2], 22, { bold = true, width = self.inner_w - px(104) }),
                self:text(a[3], 16, { width = self.inner_w - px(104) }) }),
        }) }, { thin = true }))
    end
    local rows = r.buttons or {}
    table.insert(rows, { text = "VỀ TRANG CHÍNH", callback = function() self:showHome() end })
    while self:render(r.title, nil, function() self:showHome() end, cards, self:buttons(rows, 1, 64), "flashui") < 0 and #cards > 2 do
        table.remove(cards) -- too many new achievements for one screen: the passport lists them all anyway
    end
end

---- quick practice and stop tests -------------------------------------------------------------------------------

-- Runs a list of questions without feedback in between; on_end(right, wrong_list).
function Journey:runQuiz(qs, title, on_end)
    local i, right, wrong = 0, 0, {}
    local today = self:today()
    local function ask()
        i = i + 1
        local q = qs[i]
        if not q then return on_end(right, wrong) end
        self:showQuestion(q, nil, string.format("%s  ·  Câu %d/%d", title, i, #qs), function(choice)
            local ok = choice == q.answer
            L.answer(self.st, q.card.w, ok, today, true)
            if ok then right = right + 1 else table.insert(wrong, { q = q, choice = choice }) end
            self:save()
            ask()
        end)
    end
    self.gap_days = L.touch(self.st, today)
    Streak.touch()
    self.session = nil
    ask()
end

function Journey:mistakesText(wrong)
    local parts = {}
    for n, m in ipairs(wrong) do
        local sentence, vi = filled(m.q)
        table.insert(parts, string.format("%d) %s — %s\n%s\n%s\nBạn chọn: %s · Đáp án: %s", n, m.q.card.w, m.q.card.vi,
            sentence:gsub("%*", ""), vi or "", m.q.options[m.choice], m.q.options[m.q.answer]))
    end
    return table.concat(parts, "\n\n")
end

-- 15 questions on words already learned: extra practice, no stamp.
function Journey:startQuiz()
    local words = {}
    for w in pairs(self.st.words) do if self.idx[w] then table.insert(words, w) end end
    if #words < 4 then
        UIManager:show(InfoMessage:new{ text = "Học ít nhất 4 từ rồi luyện nhé!", timeout = 3 })
        return
    end
    table.sort(words)
    for k = #words, 2, -1 do local j = math.random(k); words[k], words[j] = words[j], words[k] end
    local qs = {}
    for k = 1, math.min(15, #words) do
        local e = self.idx[words[k]]
        table.insert(qs, L.question(e.card, k % 2 == 0 and "meaning" or "cloze", e.dest, self.all))
    end
    local xp0 = self.st.xp
    self:runQuiz(qs, "Luyện thêm", function(right, wrong)
        local new_ach = L.check_achievements(self.st, { hour = tonumber(os.date("%H")), gap = self.gap_days,
            session_right = right, session_total = #qs, nwords = #self.all, ndest = #Data, best = Streak.get().best }, self:today())
        self:save()
        local buttons = {}
        if #wrong > 0 then
            table.insert(buttons, { text = string.format("XEM %d CÂU SAI", #wrong), callback = function()
                UIManager:show(TextViewer:new{ title = "Câu sai", text = self:mistakesText(wrong) }) end })
        end
        self:showResult({ title = "Luyện thêm xong!", label = right == #qs and "KHÔNG SAI CÂU NÀO!" or "XONG",
            stats = { { string.format("%d/%d", right, #qs), "câu đúng" }, { "+" .. thousands(self.st.xp - xp0), "XP" },
                { tostring((Streak.current())), "ngày liên tiếp" } },
            achievements = new_ach, buttons = buttons })
    end)
end

function Journey:showTestMenu(di)
    local st = self.st
    di = di or st.current
    local dest = Data[di]
    local ready, left = L.test_ready(st, dest)
    local best = st.tests[dest.id] or 0
    local pic = self:art("stamp/" .. dest.id .. (st.stamps[dest.id] and ".png" or "_off.png"), px(170), px(170))
    local info = ready and string.format("%d câu điền từ và hiểu nghĩa về các từ của chặng. Đúng từ %d%% là qua chặng, nhận con dấu "
        .. "và mở chặng tiếp theo.", math.min(L.TEST_SIZE, #dest.words), math.floor(L.TEST_PASS * 100))
        or string.format("Học hết các từ của chặng để mở bài kiểm tra (còn %d từ). Trong lúc chờ, bạn có thể luyện thêm "
        .. "với các từ đã học.", left)
    local card = self:card({ hgroup({
        pic or HorizontalSpan:new{ width = 0 }, HorizontalSpan:new{ width = px(14) },
        vgroup({
            self:text("KIỂM TRA CHẶNG " .. di, 15, { bold = true, color = GRAY, width = self.inner_w - px(184) }),
            self:text(dest.name, 30, { bold = true, width = self.inner_w - px(184) }),
            self:text(best > 0 and ("Kỷ lục: " .. stars(best)) or (st.stamps[dest.id] and "Đã có dấu" or "Chưa có con dấu"),
                18, { width = self.inner_w - px(184) }),
        }),
    }), self:gap(12), self:text(info, 18) })
    local rows = {}
    if ready then
        table.insert(rows, { text = "BẮT ĐẦU KIỂM TRA  ▶", font_size = 23, callback = function() self:startTest(di) end })
    end
    table.insert(rows, { text = "LUYỆN THÊM 15 CÂU (TỪ ĐÃ HỌC)", callback = function() self:startQuiz() end })
    table.insert(rows, { text = "VỀ TRANG CHÍNH", callback = function() self:showHome() end })
    self:render("Kiểm tra", nil, function() self:showHome() end, { card }, self:buttons(rows, 1, 64))
end

function Journey:startTest(di)
    local dest = Data[di]
    local qs = L.test_questions(dest, self.all)
    local xp0 = self.st.xp
    self:runQuiz(qs, "Kiểm tra " .. dest.name, function(right, wrong)
        local need = math.ceil(L.TEST_PASS * #qs)
        local star, first = L.finish_test(self.st, dest, right, #qs)
        local new_ach = L.check_achievements(self.st, { hour = tonumber(os.date("%H")), gap = self.gap_days,
            session_right = right, session_total = #qs, nwords = #self.all, ndest = #Data, best = Streak.get().best }, self:today())
        if first then self.st.current = L.current(self.st, Data) end
        self:save()
        local buttons = {}
        if #wrong > 0 then
            table.insert(buttons, { text = string.format("XEM %d CÂU SAI", #wrong), callback = function()
                UIManager:show(TextViewer:new{ title = "Câu sai", text = self:mistakesText(wrong) }) end })
        end
        if star == 0 then table.insert(buttons, { text = "LÀM LẠI", callback = function() self:startTest(di) end }) end
        self:showResult({
            title = "Kết quả kiểm tra", stamp = dest.id, stamp_on = star > 0,
            label = star > 0 and ("QUA CHẶNG!  " .. stars(star)) or "CHƯA QUA",
            sublabel = star > 0 and (first and (dest.name .. " đã đóng dấu vào hộ chiếu." .. (Data[di + 1] and (" Mở chặng mới: "
                .. Data[di + 1].name .. "!") or "")) or "Kỷ lục mới đã được lưu.")
                or string.format("Cần đúng %d/%d câu. Ôn lại rồi thử lần nữa nhé!", need, #qs),
            stats = { { string.format("%d/%d", right, #qs), "câu đúng" }, { "+" .. thousands(self.st.xp - xp0), "XP" } },
            achievements = new_ach, buttons = buttons,
        })
    end)
end

---- map, passport, word book ------------------------------------------------------------------------------------

function Journey:showMap(page)
    page = page or math.ceil(self.st.current / 5)
    local per = 5
    local pages = math.ceil(#Data / per)
    local rows = {}
    for i = (page - 1) * per + 1, math.min(#Data, page * per) do
        local d = Data[i]
        local open = L.unlocked(self.st, Data, i)
        local learned, _, total = L.dest_progress(self.st, d)
        local status = not open and "KHOÁ" or self.st.stamps[d.id] and ("ĐÃ ĐÓNG DẤU  " .. stars(self.st.tests[d.id] or 0))
            or i == self.st.current and "ĐANG HỌC" or "MỞ"
        local tw = self.inner_w - px(96) - px(14)
        local pic = self:art("thumb/" .. d.id .. (open and ".png" or "_off.png"), px(96), px(96))
        local content = hgroup({
            pic or HorizontalSpan:new{ width = px(96) }, HorizontalSpan:new{ width = px(14) },
            vgroup({
                self:text(string.format("%d. %s", i, d.name), 23, { bold = true, width = tw, color = not open and GRAY or nil }),
                self:text(d.theme_vi or "", 15, { width = tw, color = GRAY }),
                self:gap(4),
                self:text(open and string.format("%d/%d từ  ·  %s", learned, total, status) or "Thi qua chặng trước để mở khoá",
                    16, { bold = true, width = tw }),
            }),
        })
        local row = Tap:new{
            callback = function()
                if not open then
                    UIManager:show(InfoMessage:new{ text = "Thi qua chặng trước để mở khoá chặng này nhé!", timeout = 3 })
                    return
                end
                local learned, _, total = L.dest_progress(self.st, d)
                if learned >= total then return self:showTestMenu(i) end -- finished stop: (re)take its test
                self.st.current = i
                self:save()
                self:showHome()
            end,
            self:card({ content }, { thin = i ~= self.st.current, pad = px(8) }),
        }
        table.insert(rows, row)
    end
    local nav = {}
    if page > 1 then table.insert(nav, { text = "◀  TRANG TRƯỚC", callback = function() self:showMap(page - 1) end }) end
    if page < pages then table.insert(nav, { text = "TRANG SAU  ▶", callback = function() self:showMap(page + 1) end }) end
    table.insert(nav, { text = "VỀ TRANG CHÍNH", callback = function() self:showHome() end })
    self:render(string.format("Bản đồ  ·  %d/%d", page, pages), nil, function() self:showHome() end, rows,
        self:buttons(nav, #nav, 56))
end

-- tab: "stamps" | "badges"
function Journey:showPassport(tab, page)
    page = page or 1
    local per, cols = 9, 3
    local items = {}
    if tab == "stamps" then
        for i, d in ipairs(Data) do
            local got = self.st.stamps[d.id]
            items[i] = { "stamp/" .. d.id .. (got and ".png" or "_off.png"), d.name, got and stars(self.st.tests[d.id] or 0) or "chưa có" }
        end
    else
        for i, a in ipairs(L.ACHIEVEMENTS) do
            local got = self.st.ach[a[1]]
            items[i] = { "badge/" .. a[4] .. (got and ".png" or "_off.png"), a[2], a[3] }
        end
    end
    local pages = math.ceil(#items / per)
    local gpad = px(6)
    local cw = math.floor((self.card_w - 2 * (gpad + Size.border.thin)) / cols)
    local grid = VerticalGroup:new{ align = "left" }
    local row
    for i = (page - 1) * per + 1, math.min(#items, page * per) do
        if (i - 1) % cols == 0 then row = HorizontalGroup:new{ align = "top" }; table.insert(grid, row); table.insert(grid, self:gap(10)) end
        local it = items[i]
        table.insert(row, vgroup({
            self:art(it[1], px(120), px(120)) or VerticalSpan:new{ width = px(120) },
            self:text(it[2], 16, { bold = true, align = "center", width = cw - px(8) }),
            self:text(it[3], 13, { align = "center", width = cw - px(8), color = GRAY }),
        }, "center"))
        table.insert(row, HorizontalSpan:new{ width = px(8) })
    end
    local got = 0
    for _, it in ipairs(items) do if not it[1]:find("_off") then got = got + 1 end end
    local nav = {
        { text = tab == "stamps" and "[ CON DẤU ]" or "CON DẤU", callback = function() self:showPassport("stamps") end },
        { text = tab == "badges" and "[ THÀNH TÍCH ]" or "THÀNH TÍCH", callback = function() self:showPassport("badges") end },
    }
    local nav2 = {}
    if page > 1 then table.insert(nav2, { text = "◀  TRƯỚC", callback = function() self:showPassport(tab, page - 1) end }) end
    if page < pages then table.insert(nav2, { text = "SAU  ▶", callback = function() self:showPassport(tab, page + 1) end }) end
    table.insert(nav2, { text = "VỀ TRANG CHÍNH", callback = function() self:showHome() end })
    self:render(string.format("Hộ chiếu  ·  %d/%d %s", got, #items, tab == "stamps" and "con dấu" or "thành tích"), nil,
        function() self:showHome() end, { self:buttons(nav, 2, 52), self:card({ grid }, { thin = true, pad = gpad, align = "center" }) },
        self:buttons(nav2, #nav2, 52))
end

-- Learned words in journey order; tap one to see its card.
function Journey:showWords(page)
    local list = {}
    for _, d in ipairs(Data) do
        for _, c in ipairs(d.words) do
            if self.st.words[c.w] then table.insert(list, { c = c, d = d, s = self.st.words[c.w] }) end
        end
    end
    if #list == 0 then
        UIManager:show(InfoMessage:new{ text = "Sổ từ còn trống. Học từ đầu tiên nào!", timeout = 3 })
        return
    end
    local per = 9
    local pages = math.ceil(#list / per)
    page = math.max(1, math.min(page or 1, pages))
    local rows = {}
    for i = (page - 1) * per + 1, math.min(#list, page * per) do
        local e = list[i]
        local dots = string.rep("●", e.s.b) .. string.rep("○", #L.INTERVALS - e.s.b)
        table.insert(rows, { text = string.format("%s — %s   %s", e.c.w, e.c.vi, dots), align = "left", font_size = 19,
            callback = function()
                self:showLearn(e.c, e.d, function() self:showWords(page) end, "◀  QUAY LẠI SỔ TỪ", "Sổ từ")
            end })
    end
    local nav = {}
    if page > 1 then table.insert(nav, { text = "◀  TRƯỚC", callback = function() self:showWords(page - 1) end }) end
    if page < pages then table.insert(nav, { text = "SAU  ▶", callback = function() self:showWords(page + 1) end }) end
    table.insert(nav, { text = "VỀ TRANG CHÍNH", callback = function() self:showHome() end })
    local learned, mastered = L.totals(self.st)
    self:render(string.format("Sổ từ  ·  %d từ  ·  %d thành thạo", learned, mastered), string.format("Trang %d/%d  ·  ● = độ nhớ", page, pages),
        function() self:showHome() end, { self:buttons(rows, 1, 52) }, self:buttons(nav, #nav, 52))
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
    UIManager:show(Journey:new{ path = self.path }, "full")
    return true
end

return VocabQuest
