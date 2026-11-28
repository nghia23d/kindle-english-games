-- Hành Trình Từ Vựng: building blocks shared by every screen (cards, chips, text with bold words, buttons, pictures, the day card, rendering).
local C = require("vq_ui_common")
local Blitbuffer = C.Blitbuffer
local ButtonTable = C.ButtonTable
local CenterContainer = C.CenterContainer
local ConfirmBox = C.ConfirmBox
local Font = C.Font
local FrameContainer = C.FrameContainer
local Geom = C.Geom
local HorizontalGroup = C.HorizontalGroup
local HorizontalSpan = C.HorizontalSpan
local ImageWidget = C.ImageWidget
local InfoMessage = C.InfoMessage
local OverlapGroup = C.OverlapGroup
local ProgressWidget = C.ProgressWidget
local Size = C.Size
local TextBoxWidget = C.TextBoxWidget
local TextWidget = C.TextWidget
local TitleBar = C.TitleBar
local UIManager = C.UIManager
local VerticalGroup = C.VerticalGroup
local VerticalSpan = C.VerticalSpan
local lfs = C.lfs
local L = C.L
local Streak = C.Streak
local GRAY = C.GRAY
local px = C.px
local stars = C.stars
local Tap = C.Tap
local Journey = C.Journey
local vgroup = C.vgroup
local hgroup = C.hgroup

---- building blocks ----------------------------------------------------------------------------------------

function Journey:text(str, size, opts)
    opts = opts or {}
    return TextBoxWidget:new{
        text = str, width = opts.width or self.inner_w, face = Font:getFace("cfont", size),
        bold = opts.bold, alignment = opts.align or "left", fgcolor = opts.color,
    }
end

function Journey:gap(n) return VerticalSpan:new{ width = px(n or 10) } end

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
        bordersize = opts.small and Size.border.thin or Size.border.thick, radius = Size.radius.window,
        padding = opts.small and px(3) or px(6), padding_left = opts.small and px(7) or px(12), padding_right = opts.small and px(7) or px(12),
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

-- A boss fight's state as two small panels in the picture's top corners (the art stays visible between them):
-- the boss's HP on the left, the hearts left on the right.
function Journey:bossHud(hp, hp_max, hearts, hearts_max)
    local w = px(120)
    local function side(label, cur, max)
        cur = math.max(0, cur)
        return FrameContainer:new{ bordersize = Size.border.thin, radius = Size.radius.window, padding = px(3),
            padding_left = px(6), padding_right = px(6), background = Blitbuffer.COLOR_WHITE,
            vgroup({ self:text(string.format("%s  %d/%d", label, cur, max), 12, { bold = true, width = w }),
                VerticalSpan:new{ width = px(2) }, self:bar(cur / math.max(1, max), w, px(8)) }) }
    end
    local l, r = side("BOSS", hp, hp_max), side("TIM", hearts, hearts_max)
    local gap = self.card_w - 2 * Size.border.thick - 2 * px(10) - l:getSize().w - r:getSize().w
    return hgroup({ l, HorizontalSpan:new{ width = gap }, r })
end

-- The chặng's picture across a card, labels laid over it: tl = top left (black), tr = top right (black), bl = bottom left,
-- note = bottom left (black): the longest of its texts that fits the picture's width; hud = a boss fight's panel on top;
-- boss = a grammar boss's picture instead of the chặng's (m unused).
function Journey:picture(m, h, tl, tr, bl, note, note_tap, hud, boss)
    local bw = self.card_w - 2 * Size.border.thick
    local over = OverlapGroup:new{ dimen = Geom:new{ w = bw, h = h } }
    local pic
    if boss then -- a grammar boss: its square scene (white around it) in the middle
        pic = self:art(string.format("boss/boss%d.png", boss), h, h)
        if pic then pic.overlap_offset = { math.floor((bw - h) / 2), 0 } end
    else
        pic = self:mapArt("hero/", m, nil, bw, h)
    end
    if pic then table.insert(over, pic) end
    if hud then -- a boss fight's HP and hearts, on their own white panel across the top
        hud.overlap_offset = { px(10), px(10) }
        table.insert(over, hud)
    end
    if tl then
        local c = self:chip(tl, 12, { invert = true, small = true })
        c.overlap_offset = { px(10), px(10) }
        table.insert(over, c)
    end
    if tr then
        local c = self:chip(tr, 12, { invert = true, small = true })
        c.overlap_offset = { bw - c:getSize().w - px(10), px(10) }
        table.insert(over, c)
    end
    if bl then
        local c = self:chip(bl, 17, { small = true })
        c.overlap_offset = { px(10), h - c:getSize().h - px(10) }
        table.insert(over, c)
    end
    for i, text in ipairs(note or {}) do
        local c = self:chip(note_tap and (text .. "  ›") or text, 13, { invert = true, small = true })
        if c:getSize().w <= math.floor(bw * 0.8) or i == #note then -- small, so most of the picture stays in view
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
    return self:card({ self:missionsGrid() }, { pad = px(10) })
end

-- Nhiệm vụ hôm nay: the missions in a 2 x 2 grid, each one not done yet a tap away (✓ = done).
function Journey:missionsGrid()
    local st, today = self.st, self:today()
    local due = #L.due(st, today)
    local gp, gre = L.grammar_next(st, self.maps, self.G or {}, today)
    local open = false
    for _, p in ipairs(self.G or {}) do if L.pattern_open(st, self.maps, p) then open = true; break end end
    local ms = L.missions(st, today, L.reviews_left(st, today, due), L.goal(st, today), open)
    local go = {
        review = due > 0 and function() self:startReview() end,
        new = function() self:startLesson() end,
        grammar = function() if gp then self:showLesson(gp, gre) else self:showPatterns() end end,
        challenge = function() self:startChallenge() end,
    }
    local w = math.floor((self.inner_w - 3 * px(6)) / 4)
    local function cell(m)
        if not m then return HorizontalSpan:new{ width = w } end
        local act = not m.done and go[m.id]
        local box = FrameContainer:new{ bordersize = Size.border.thin, radius = Size.radius.window, padding = px(5),
            padding_left = px(6), padding_right = px(4), color = m.done and Blitbuffer.COLOR_GRAY_9 or nil,
            self:text((m.done and "✓ " or "○ ") .. m.text .. (act and " ›" or ""), 14,
                { bold = not m.done, width = w - px(10) - 2 * Size.border.thin, color = m.done and GRAY or nil }) }
        return act and Tap:new{ callback = act, box } or box
    end
    local done = 0
    for _, m in ipairs(ms) do if m.done then done = done + 1 end end
    local n = Streak.current() -- the streak (shared by the games) and the missions in one row
    local fs = px(30)
    local flame = self:art("streak/flame.png", fs, fs)
    local head = string.format("%s  ·  NHIỆM VỤ HÔM NAY %d/%d%s", n > 0 and string.format("%d ngày liên tiếp", n) or "Bắt đầu chuỗi ngày!",
        done, #ms, done == #ms and string.format("  ·  ✓ +%d điểm", L.XP.missions) or "")
    return vgroup({
        hgroup({ flame or HorizontalSpan:new{ width = fs }, HorizontalSpan:new{ width = px(8) },
            self:text(head, 16, { bold = true, width = self.inner_w - fs - px(8) }) }),
        self:gap(6),
        hgroup({ cell(ms[1]), HorizontalSpan:new{ width = px(6) }, cell(ms[2]), HorizontalSpan:new{ width = px(6) }, cell(ms[3]),
            HorizontalSpan:new{ width = px(6) }, cell(ms[4]) }, "top"),
    })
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
    local t = node(passed and stars(passed) or "BOSS", test_w, passed and "done" or (k == nil and "next" or "later"))
    table.insert(row, passed and t or Tap:new{ callback = function() self:testNode(ci, k) end, t })
    return row
end

function Journey:testNode(ci, k)
    if not k then return self:startTest(ci) end -- every word learned: the chặng's own test
    local n = L.skip_size(self.st, self.maps[ci])
    if not L.can_skip(self.st, self.maps[ci]) then -- a few words left: their lessons, then the real test
        UIManager:show(InfoMessage:new{ text = string.format("Còn %d từ chưa học: học nốt rồi đánh boss chặng nhé.", n), timeout = 3 })
        return
    end
    UIManager:show(ConfirmBox:new{
        text = string.format("Đánh boss vượt chặng: %d câu về các từ chưa học của chặng.\nĐúng %d/%d câu là qua chặng luôn. "
            .. "Từ bạn trả lời đúng sẽ ôn lại sau 4 ngày, từ trả lời sai thì ôn ngày mai.", n, L.need(n, L.SKIP_PASS), n),
        ok_text = "Làm bài", cancel_text = "Để sau", ok_callback = function() self:startTest(ci, true) end,
    })
end

