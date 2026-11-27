--[[--
English Boss Battle: answer B1-C2 English questions to defeat 10 bosses.
@module koplugin.EnglishBoss
--]]--

local Blitbuffer = require("ffi/blitbuffer")
local ButtonTable = require("ui/widget/buttontable")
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
local Bosses = require("englishboss_bosses")
local Game = require("englishboss_game")
local Questions = require("englishboss_questions")
local Streak = require("englishboss_streak") -- daily streak shared with Hành Trình Từ Vựng
local Screen = Device.screen

local SETTING = "englishboss_cleared" -- number of stages beaten so far
local DECKS = "englishboss_decks"     -- per level: questions already shown, so stages and replays don't repeat
math.randomseed(os.time())

local function pick(list) return list[math.random(#list)] end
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

local function letter(n) return string.char(64 + n) end
local function px(n) return Screen:scaleBySize(n) end

-- A tappable area around any widget (map tiles with pictures, which ButtonTable can't hold).
local Tap = InputContainer:extend{ callback = nil }
function Tap:init()
    self.ges_events = { TapSelect = { GestureRange:new{ ges = "tap", range = function() return self.dimen end } } }
end
function Tap:onTapSelect()
    if self.callback then self.callback() end
    return true
end

local BattleScreen = InputContainer:extend{
    covers_fullscreen = true,
    path = nil, -- plugin folder, for boss art
    -- One fixed layout for every question and every answer (sizes chosen so the longest content still fits; see test_ui.lua)
    layout = { art = 265, opt_h = 78, opt_font = 20, expl = 20, recap = 300, answer_quip = false, header = false,
        map_pic = 100, victory = 230 },
}

function BattleScreen:init()
    self.w, self.h = Screen:getWidth(), Screen:getHeight()
    self.card_w = self.w - 2 * Size.padding.large
    self.inner_w = self.card_w - 2 * (Size.padding.large + Size.border.thick) -- content width inside a card
    self.dimen = Geom:new{ x = 0, y = 0, w = self.w, h = self.h }
    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
    end
    self:showMap()
    self.ready = true -- renders before the first show must not call setDirty
end

function BattleScreen:onClose()
    UIManager:close(self, "full")
    return true
end

---- building blocks ---------------------------------------------------------

function BattleScreen:text(str, size, opts)
    opts = opts or {}
    return TextBoxWidget:new{
        text = str,
        width = opts.width or self.inner_w,
        face = Font:getFace(opts.font or "cfont", size),
        bold = opts.bold,
        alignment = opts.align or "center",
    }
end

local function group(children, align)
    local g = VerticalGroup:new{ align = align or "center" }
    for _, c in ipairs(children) do table.insert(g, c) end
    return g
end

-- Rounded box. opts: invert (white on black banner), thin (light border), align
function BattleScreen:card(children, opts)
    opts = opts or {}
    local border = opts.thin and Size.border.thin or Size.border.thick
    local content = group(children, opts.align)
    -- KOReader sizes a frame by its content (width only affects painting): pad the content to the full width,
    -- or a narrow card (e.g. a picture) gets centred by its own size and painted past the right edge
    table.insert(content, HorizontalSpan:new{ width = self.card_w - 2 * (Size.padding.large + border) })
    return FrameContainer:new{
        width = self.card_w,
        bordersize = border,
        radius = Size.radius.window,
        padding = Size.padding.large,
        background = Blitbuffer.COLOR_WHITE,
        invert = opts.invert,
        content,
    }
end

-- Paragraph whose *starred* part is bold (TextBoxWidget can't mix bold and regular), wrapped to the content width.
function BattleScreen:rich(str, size, width, color)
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
    for _, ln in ipairs(lines) do
        local hg = HorizontalGroup:new{ align = "bottom" }
        for j, t in ipairs(ln) do
            if j > 1 then table.insert(hg, HorizontalSpan:new{ width = space }) end
            for _, p in ipairs(t.parts) do
                table.insert(hg, TextWidget:new{ text = p[1], face = face, bold = p[2], padding = 0,
                    forced_height = line_h, forced_baseline = base, fgcolor = color })
            end
        end
        table.insert(out, hg)
    end
    return out
end

function BattleScreen:gap(n)
    return VerticalSpan:new{ width = px(n or 10) }
end

-- Boss art if bundled (big sizes show the boss in its scene), else the ASCII face.
function BattleScreen:bossArt(i, size)
    for _, name in ipairs(size >= 200 and { "boss%d_scene.png", "boss%d.png" } or { "boss%d.png" }) do
        local file = self.path and string.format("%s/art/" .. name, self.path, i)
        if file and lfs.attributes(file, "mode") == "file" then
            return ImageWidget:new{ file = file, width = px(size), height = px(size), scale_factor = 0 }
        end
    end
    return self:text(Bosses[i].face, math.floor(size / 5), { font = "infont", bold = true, width = px(size) })
end

function BattleScreen:hpBar(label, cur, max, width, small)
    local ticks = {}
    for i = 1, max - 1 do ticks[i] = i end
    return group({
        self:text(string.format("%s  %d/%d", label, cur, max), small and 15 or 17, { bold = true, align = "left", width = width }),
        self:gap(2),
        ProgressWidget:new{
            width = width, height = px(small and 14 or 20), percentage = cur / max,
            ticks = ticks, last = max, fillcolor = Blitbuffer.COLOR_BLACK,
        },
    }, "left")
end

-- entries laid out `per_row` per row (or already grouped in rows: { {a}, {b, c} }); tall buttons with big text
function BattleScreen:buttons(entries, per_row, height)
    per_row = per_row or 1
    local t = {}
    for i, b in ipairs(entries) do
        local row = b[1] and b or { b }
        for _, e in ipairs(row) do
            e.height = e.height or px(height or 64)
            e.font_size = e.font_size or 21
        end
        if b[1] then
            table.insert(t, row)
        else
            local r = math.ceil(i / per_row)
            t[r] = t[r] or {}
            table.insert(t[r], b)
        end
    end
    return FrameContainer:new{
        bordersize = Size.border.thick, radius = Size.radius.window, padding = 0,
        background = Blitbuffer.COLOR_WHITE,
        ButtonTable:new{ width = self.card_w - 2 * Size.border.thick, buttons = t, show_parent = self },
    }
end

-- Swap the whole screen. `bottom` (optional) is pinned to the bottom edge like game controls.
-- "flashui" on scene changes clears e-ink ghosting. Returns the free height (< 0: `bottom` is pushed off screen).
function BattleScreen:render(title, subtitle, back, children, bottom, refresh)
    local page = group({
        FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, background = Blitbuffer.COLOR_WHITE, -- title stays on plain white
            TitleBar:new{
                width = self.w, fullscreen = true, title = title, subtitle = subtitle,
                with_bottom_line = true, close_callback = back, show_parent = self,
            } },
        self:gap(8),
    })
    for _, c in ipairs(children) do
        table.insert(page, c)
        table.insert(page, self:gap(8))
    end
    local free = 0
    if not bottom then -- still report whether the content fits
        page:resetLayout()
        free = self.h - page:getSize().h
    end
    if bottom then
        page:resetLayout()
        free = self.h - page:getSize().h - bottom:getSize().h - Size.padding.large
        if free > 0 then table.insert(page, VerticalSpan:new{ width = free }) end
        table.insert(page, bottom)
        page:resetLayout() -- children changed after getSize() cached the layout
    end
    -- light paper texture behind the cards (optional art file)
    local tex = self.path and string.format("%s/art/texture.png", self.path)
    if tex and lfs.attributes(tex, "mode") == "file" then
        page = OverlapGroup:new{ dimen = Geom:new{ w = self.w, h = self.h },
            ImageWidget:new{ file = tex, width = self.w, height = self.h, scale_factor = 0 }, page }
    end
    self[1] = FrameContainer:new{
        width = self.w, height = self.h, padding = 0, bordersize = 0,
        background = Blitbuffer.COLOR_WHITE,
        page,
    }
    if self.ready then
        UIManager:setDirty(self, refresh or "ui")
    end
    if not self.gc_pending then -- old screens hold text bitmaps that Lua's GC doesn't count: collect them, but a second
        self.gc_pending = true    -- later, once the new screen is drawn (a task run now would delay the repaint)
        UIManager:scheduleIn(1, function() self.gc_pending = false; collectgarbage() end)
    end
    return free
end

---- scenes ------------------------------------------------------------------

-- The 10 bosses as portrait tiles, 2 per row: beaten ones say ĐÃ HẠ, the next one is framed in black, locked ones are faint.
function BattleScreen:showMap()
    local cleared = G_reader_settings:readSetting(SETTING, 0)
    local nxt = math.min(cleared + 1, #Bosses)
    local gap = px(8)
    local tile_w = math.floor((self.card_w - gap) / 2)
    local pic = px(self.layout.map_pic)
    local grid = VerticalGroup:new{ align = "left" }
    local row
    for i, b in ipairs(Bosses) do
        local open, beaten = i <= cleared + 1, i <= cleared
        local file = string.format("%s/art/thumb/boss%d%s.png", self.path or "", i, open and "" or "_off")
        local art = lfs.attributes(file, "mode") == "file" and ImageWidget:new{ file = file, width = pic, height = pic, scale_factor = 0 }
            or HorizontalSpan:new{ width = pic }
        local bw = Size.border.thick -- same frame for every tile so rows line up; the black label marks the next boss
        local inner = tile_w - 2 * (px(8) + bw) -- frames size by content: this makes every tile exactly tile_w wide
        local text_w = inner - pic - px(10)
        local status = beaten and "ĐÃ HẠ ✓" or (i == nxt and "ĐÁNH NGAY ▶" or (open and "ĐÁNH LẠI" or "KHÓA"))
        local label = FrameContainer:new{
            bordersize = 0, radius = Size.radius.window, padding = px(4), padding_left = px(8), padding_right = px(8),
            background = Blitbuffer.COLOR_WHITE, invert = i == nxt,
            TextWidget:new{ text = status, face = Font:getFace("cfont", 14), bold = true, padding = 0 },
        }
        local tile = FrameContainer:new{
            width = tile_w, bordersize = bw,
            radius = Size.radius.window, padding = px(8), background = Blitbuffer.COLOR_WHITE,
            HorizontalGroup:new{ align = "center",
                art, HorizontalSpan:new{ width = px(10) },
                group({
                    self:text(open and b.name or "???", 17, { bold = true, align = "left", width = text_w }),
                    self:text(string.format("Màn %d  ·  %s", i, b.level), 14, { align = "left", width = text_w, color = Blitbuffer.COLOR_GRAY_5 }),
                    self:gap(6),
                    label,
                    HorizontalSpan:new{ width = text_w }, -- keeps the text column full width (frames size by content)
                }, "left"),
            },
        }
        local t = Tap:new{ callback = function()
            if open then self:startStage(i) end
        end, tile }
        if i % 2 == 1 then
            row = HorizontalGroup:new{ align = "top" }
            table.insert(grid, row)
            table.insert(row, t)
            table.insert(row, HorizontalSpan:new{ width = gap })
        else
            table.insert(row, t)
            table.insert(grid, self:gap(8))
        end
    end
    local days = Streak.current()
    self:render("English Boss Battle", string.format("Đã hạ %d/%d boss  ·  %s  ·  3 câu đúng liền: đánh x2", cleared, #Bosses,
        days > 0 and string.format("%d ngày liên tiếp", days) or "Học hôm nay để bắt đầu chuỗi ngày"),
        function() self:onClose() end, { grid }, nil, "flashui")
end

function BattleScreen:startStage(i)
    local boss = Bosses[i]
    self.stage = i
    local decks = G_reader_settings:readSetting(DECKS, {})
    decks[boss.level] = decks[boss.level] or { order = {}, pos = 0 }
    self.game = Game.new(boss, Questions[boss.level], nil, decks[boss.level])
    self.mistakes = {}
    self.line = boss.intro
    self:showQuestion("flashui")
end

function BattleScreen:stageTitle()
    return string.format("Màn %d/%d  ·  %s", self.stage, #Bosses, self.game.boss.level)
end

-- Boss art on the left; on the right: name, round, both HP bars and what the boss just said.
-- art: picture size; compact (answer screens): no name/round line (the boss line starts with the name), slimmer bars.
-- verdict: result of the answer as a black label on top (answer screens); quiet: leave out the boss line.
function BattleScreen:bossCard(art, compact, verdict, quiet)
    local g, boss = self.game, self.game.boss
    local right_w = self.inner_w - px(art) - px(14)
    local right = {}
    if verdict then
        table.insert(right, FrameContainer:new{
            bordersize = 0, radius = Size.radius.window, padding = px(6), padding_left = px(10), padding_right = px(10),
            background = Blitbuffer.COLOR_WHITE, invert = true,
            self:text(verdict, compact and 22 or 19, { bold = true, align = "left", width = right_w - 2 * px(10) }),
        })
        table.insert(right, self:gap(8))
    end
    if not compact then
        local round = string.format("HIỆP %d/%d", g.round, g.rounds)
        if g:isRage() then round = round .. "  ·  CUỒNG NỘ!" end
        if g.streak >= 2 then round = round .. string.format("  ·  %d câu đúng liền", g.streak) end
        if not verdict then -- with a verdict on top, the boss line below already starts with the name
            table.insert(right, self:text(boss.name, 24, { bold = true, align = "left", width = right_w }))
        end
        table.insert(right, self:text(round, 15, { bold = true, align = "left", width = right_w }))
        table.insert(right, self:gap(8))
    end
    table.insert(right, self:hpBar("BOSS", g.boss_hp, boss.hp, right_w, compact))
    table.insert(right, self:gap(compact and 4 or 8))
    table.insert(right, self:hpBar("BẠN", g.player_hp, Game.PLAYER_HP, right_w, compact))
    if not quiet then
        table.insert(right, self:gap(compact and 6 or 10))
        table.insert(right, self:text("« " .. self.line .. " »", compact and 16 or 17, { align = "left", width = right_w }))
    end
    return self:card({
        HorizontalGroup:new{
            align = "center",
            self:bossArt(self.stage, art),
            HorizontalSpan:new{ width = px(14) },
            group(right, "left"),
        },
    })
end

function BattleScreen:showQuestion(refresh)
    local L = self.layout
    local cur = self.game:nextQuestion()
    G_reader_settings:saveSetting(DECKS, G_reader_settings:readSetting(DECKS)) -- deck tables were changed in place
    local labels = {}
    for n, opt in ipairs(cur.options) do labels[n] = letter(n) .. ".  " .. opt end
    local fsizes = answer_fonts(self, labels, L.opt_font, 18)
    local rows = {}
    for n in ipairs(cur.options) do -- always 2 x 2, one font size for all four
        rows[n] = { text = labels[n], align = "left", height = px(L.opt_h), font_size = fsizes[n],
            avoid_text_truncation = true, callback = function() if not self.answer_lock then self:onAnswer(n) end end }
    end
    local size = #cur.q > 260 and 18 or (#cur.q > 170 and 21 or (#cur.q > 110 and 24 or 26))
    local question = self:card({
        self:text(cur.kind or "", 14, { bold = true, align = "left" }), -- already upper case: string.upper breaks Vietnamese
        self:gap(4),
        -- TÌM LỖI SAI: the parts to choose from (_marked_ in the data) are bold
        cur.kind == "TÌM LỖI SAI" and self:rich((cur.q:gsub("_(.-)_", "*%1*")), size) or self:text(cur.q, size, { align = "left" }),
    }, { align = "left", thin = true })
    local flash = self.flash -- the last answer was right: its verdict sits on the boss card instead of its own screen
    self.flash = nil
    self:render(self:stageTitle(), nil, function() self:showMap() end,
        { self:bossCard(L.art, false, flash), question }, self:buttons(rows, 2), refresh)
    self.answer_lock = true -- a double tap on the previous screen's button must not answer this question
    UIManager:scheduleIn(0.5, function() self.answer_lock = false end)
end

function BattleScreen:onAnswer(choice)
    Streak.touch()
    local g = self.game
    local cur, boss = g.current, g.boss
    local r = g:answer(choice)
    local verdict
    if r.correct then
        verdict = (r.combo and "COMBO x2!  " or "CHÍNH XÁC!  ") .. string.format("Boss -%d máu", r.damage)
        self.line = boss.name .. ': "' .. pick(boss.hurt) .. '"'
    else
        verdict = string.format("SAI RỒI!  Bạn -%d máu", r.taken)
        self.line = boss.name .. ': "' .. pick(boss.taunts) .. '"'
        local copy = { q = cur.q, kind = cur.kind, explain = cur.explain, more = cur.more, options = {} }
        for n, o in ipairs(cur.options) do copy.options[n] = o end
        table.insert(self.mistakes, { cur = copy, right = r.right, picked = choice })
    end
    if r.state == "won" then return self:showVictory() end
    if r.state == "lost" then return self:showDefeat(cur, r) end
    if r.state == "fight" and r.correct then -- right: straight on, less to read (the explanations are for mistakes)
        self.flash = r.combo and string.format("COMBO x2!  Boss -%d máu", r.damage) or string.format("✓ ĐÚNG!  Boss -%d máu", r.damage)
        return self:showQuestion()
    end
    if r.state == "round" then -- a round won: the boss's rage, the heal, no explanation (the answer was right)
        self.line = boss.name .. ': "' .. pick(boss.rage) .. '"'
            .. (r.healed > 0 and string.format("  (Bạn hồi %d máu)", r.healed) or "")
            .. (g:isRage() and "  HIỆP CUỐI: sai mất 2 máu!" or "")
        self:render(self:stageTitle(), nil, function() self:showMap() end,
            { self:bossCard(self.layout.art, false, string.format("XONG HIỆP %d!", g.round - 1)) },
            self:buttons({ { { text = string.format("VÀO HIỆP %d  ▶", g.round), height = px(80), font_size = 23,
                callback = function() if not self.answer_lock then self:showQuestion("flashui") end end } } }), "flashui")
        return self:lockTaps()
    end
    -- a wrong answer: the verdict sits in the boss card; the other options, a tip and an example only on request
    local row = { { text = "CÂU TIẾP THEO  ▶", height = px(80), font_size = 22,
        callback = function() if not self.answer_lock then self:showQuestion() end end } }
    if cur.more and cur.more ~= "" then
        table.insert(row, 1, { text = "GIẢI THÍCH THÊM", height = px(80), font_size = 22,
            callback = function() if not self.answer_lock then UIManager:show(InfoMessage:new{ text = cur.more }) end end })
    end
    self:render(self:stageTitle(), nil, function() self:showMap() end, {
        self:bossCard(120, true, verdict, not self.layout.answer_quip),
        self:answerCard(cur, r.right, choice),
    }, self:buttons({ row }))
    self:lockTaps() -- a double tap on the answer must not skip the explanation
end

-- After a screen change, taps are ignored for a moment (the e-ink screen is slow, a second tap lands on the new screen).
function BattleScreen:lockTaps(t)
    self.answer_lock = true
    self.lock_id = (self.lock_id or 0) + 1
    local id = self.lock_id
    UIManager:scheduleIn(t or 0.6, function() if self.lock_id == id then self.answer_lock = false end end)
end

-- A button callback that ignores taps while the screen is locked.
function BattleScreen:unlocked(f)
    return function() if not self.answer_lock then f() end end
end

-- Question recap with the right answer and the Vietnamese explanation (fixed sizes from self.layout).
function BattleScreen:answerCard(cur, right, picked)
    -- the whole question (a passage longer than layout.recap is cut so the explanation and the button still fit), with
    -- the right answer written into its blank in bold, so the sentence the explanation talks about reads whole
    local cut = self.layout.recap
    local q = (#cur.q > cut and cur.q:sub(1, cut - 10):gsub("[\128-\191]*$", ""):gsub("%s+%S*$", "") .. " …" or cur.q):gsub("%*", "")
    if cur.kind ~= "TÌM LỖI SAI" then -- there, _underscores_ mark the parts to choose from: bold, like the question
        q = q:gsub("__+", function() return "*" .. cur.options[right]:gsub("%*", "") .. "*" end, 1)
    else
        q = q:gsub("_(.-)_", "*%1*")
    end
    local lines = {}
    if cut > 0 then
        for line in (q .. "\n"):gmatch("(.-)\n") do table.insert(lines, self:rich(line, 16, nil, Blitbuffer.COLOR_GRAY_5)) end
        table.insert(lines, self:gap(8))
    end
    if picked and picked ~= right then
        table.insert(lines, self:text("Bạn chọn:  " .. letter(picked) .. ". " .. cur.options[picked], 18, { align = "left" }))
    end
    -- in "find the mistake" questions the answer is the wrong part of the sentence, not a correct phrase
    local label = cur.kind == "TÌM LỖI SAI" and "Chỗ sai:  " or "Đáp án đúng:  "
    table.insert(lines, self:text(label .. letter(right) .. ". " .. cur.options[right], 20, { bold = true, align = "left" }))
    if self.layout.header then
        table.insert(lines, self:gap(8))
        table.insert(lines, self:text("GIẢI THÍCH", 14, { bold = true, align = "left" }))
    end
    for part in ((cur.explain or "") .. "\n"):gmatch("(.-)\n") do
        -- a right answer needs no word on the other options: why it is right and the translation
        if part ~= "" and not (picked == right and part:find("^Các đáp án khác:")) then
            table.insert(lines, self:gap(4))
            local size = self.layout.expl
            local label, rest = part:match("^([^:]+:)%s*(.*)$")
            if label and #label <= 24 then -- "Vì sao đúng:", "Dịch:", ... in bold
                table.insert(lines, self:rich("*" .. label .. "* " .. rest:gsub("%*", ""), size))
            else
                table.insert(lines, self:text(part, size, { align = "left" }))
            end
        end
    end
    return self:card(lines, { align = "left", thin = true })
end

function BattleScreen:showVictory()
    local i, boss = self.stage, self.game.boss
    if i > G_reader_settings:readSetting(SETTING, 0) then
        G_reader_settings:saveSetting(SETTING, i)
    end
    local final = i == #Bosses
    local rows = {}
    if not final then
        table.insert(rows, { text = "MÀN TIẾP THEO  ▶", callback = self:unlocked(function() self:startStage(i + 1) end) })
    end
    if #self.mistakes > 0 then
        table.insert(rows, { text = string.format("XEM LẠI %d CÂU SAI", #self.mistakes),
            callback = self:unlocked(function() self:showMistakes(1, function() self:showVictory() end) end) })
    end
    table.insert(rows, { text = "VỀ BẢN ĐỒ", callback = self:unlocked(function() self:showMap() end) })
    G_reader_settings:flush() -- progress survives a crash or a hard reboot
    for _, art in ipairs({ self.layout.victory }) do -- one fixed size for every victory (the final one has an extra card)
        local cards = {
            self:card({ self:bossArt(i, art) }),
            self:card({ self:text("BOSS ĐÃ BỊ HẠ!", 34, { bold = true }) }, { invert = true }),
            self:card({ self:text(boss.defeat, 19) }, { thin = true }),
        }
        if final then
            table.insert(cards, self:card({ self:text("CHÚC MỪNG BẠN ĐÃ PHÁ ĐẢO!\nTừ B1 lên tận C2, đỉnh của chóp!", 24, { bold = true }) }, { invert = true }))
        end
        if self:render(string.format("Màn %d/%d  ·  Chiến thắng!", i, #Bosses), nil, function() self:showMap() end,
            cards, self:buttons(rows, 1, 70), "flashui") >= 0 then break end
    end
    self:lockTaps(0.8) -- a double tap on the last answer must not skip the victory
end

function BattleScreen:showDefeat(cur, r)
    local boss = self.game.boss
    self.line = boss.name .. ': "' .. pick(boss.taunts) .. '"'
    local rows = { { -- one row, so the defeat screen has the same height budget as the answer screen
        { text = "ĐÁNH LẠI", callback = self:unlocked(function() self:startStage(self.stage) end) },
        { text = string.format("CÂU SAI (%d)", #self.mistakes),
            callback = self:unlocked(function() self:showMistakes(1, function() self:showDefeat(cur, r) end) end) },
        { text = "BẢN ĐỒ", callback = self:unlocked(function() self:showMap() end) },
    } }
    -- same layout as the answer screen, the boss card carries the verdict
    self:render(string.format("Màn %d/%d  ·  Thất bại", self.stage, #Bosses), nil, function() self:showMap() end, {
        self:bossCard(120, true, "BẠN ĐÃ GỤC...", not self.layout.answer_quip),
        self:answerCard(cur, r.right, nil),
    }, self:buttons(rows, 1, 80), "flashui")
    self:lockTaps(0.8)
end

-- This fight's wrong answers, one a page, laid out like the answer screen (the whole question with the answer filled
-- in, the bold labels, the short explanation; the rest behind GIẢI THÍCH THÊM). back: the screen to return to.
function BattleScreen:showMistakes(i, back)
    local n = #self.mistakes
    local m = self.mistakes[i]
    local function go(label, j) -- every button keeps its place; one that can't go anywhere does nothing
        return { text = label, callback = self:unlocked(function() if j ~= i then self:showMistakes(j, back) end end) }
    end
    local more = m.cur.more and m.cur.more ~= "" and m.cur.more
    local rows = {
        { go("◀  TRƯỚC", math.max(1, i - 1)), go("SAU  ▶", math.min(n, i + 1)) },
        { { text = "GIẢI THÍCH THÊM", callback = self:unlocked(function() if more then UIManager:show(InfoMessage:new{ text = more }) end end) },
          { text = "QUAY LẠI", callback = self:unlocked(back) } },
    }
    self:render(string.format("Câu sai %d/%d  ·  %s", i, n, self.game.boss.name), nil, back,
        { self:answerCard(m.cur, m.right, m.picked) }, self:buttons(rows, 2, 70))
    self:lockTaps()
end

---- plugin ------------------------------------------------------------------

local EnglishBoss = WidgetContainer:extend{
    name = "englishboss",
    is_doc_only = false,
}

function EnglishBoss:init()
    Dispatcher:registerAction("englishboss_open", {
        category = "none", event = "EnglishBossOpen", title = "English Boss Battle", general = true,
    })
    self.ui.menu:registerToMainMenu(self)
end

function EnglishBoss:addToMainMenu(menu_items)
    menu_items.englishboss = {
        text = "English Boss Battle",
        sorting_hint = "tools",
        callback = function() self:onEnglishBossOpen() end,
    }
end

function EnglishBoss:onEnglishBossOpen()
    UIManager:show(BattleScreen:new{ path = self.path }, "full")
    return true
end

return EnglishBoss
