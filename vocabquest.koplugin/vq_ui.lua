-- Hành Trình Từ Vựng: building blocks shared by every screen (cards, chips, text with bold words, buttons, pictures, the day card, rendering).
local C = require("vq_ui_common")
local Blitbuffer = C.Blitbuffer
local Button = C.Button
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
local SOFT, EDGE, LINE = C.SOFT, C.EDGE, C.LINE
local LineWidget = require("ui/widget/linewidget")
local LeftContainer = require("ui/widget/container/leftcontainer")
local px = C.px
local serif = C.serif
local stars = C.stars
local Tap = C.Tap
local Journey = C.Journey
local vgroup = C.vgroup
local hgroup = C.hgroup

---- building blocks ----------------------------------------------------------------------------------------

-- Wrapped text. opts: width, bold, align, color, serif (Noto Serif: titles and English content)
function Journey:text(str, size, opts)
    opts = opts or {}
    return TextBoxWidget:new{
        text = str, width = opts.width or self.inner_w, face = opts.serif and serif(size, opts.bold) or Font:getFace("cfont", size),
        bold = not opts.serif and opts.bold, alignment = opts.align or "left", fgcolor = opts.color,
        bgcolor = opts.bg, -- a text box paints its own background (white): on a filled frame, pass the fill
    }
end

function Journey:gap(n) return VerticalSpan:new{ width = px(n or 10) } end

-- A white card with a soft gray outline (DESIGN.md). opts: pad (padding), align, fill (a light background), bare (no line),
-- strong (a black outline: the current item of a list)
function Journey:card(children, opts)
    opts = opts or {}
    local width = opts.width or self.card_w
    local border = Size.border.thin
    local pad = opts.pad or (Size.padding.large + Size.border.thick - border) -- inner_w as before (main.lua)
    local content = vgroup(children, opts.align)
    -- KOReader sizes a frame by its content (width only affects painting): pad the content to the full width,
    -- or a card with short lines gets centred by its own size and painted past the right edge
    table.insert(content, HorizontalSpan:new{ width = width - 2 * (pad + border) })
    return FrameContainer:new{
        width = width,
        bordersize = border,
        color = opts.bare and Blitbuffer.COLOR_WHITE or (opts.strong and Blitbuffer.COLOR_BLACK) or SOFT,
        radius = px(12),
        padding = pad,
        background = opts.fill or Blitbuffer.COLOR_WHITE,
        content,
    }
end

-- A small rounded label: black with white text (opts.invert), else white with a gray outline. opts.small: on a picture.
function Journey:chip(str, size, opts)
    opts = opts or {}
    local dark, small = opts.invert, opts.small
    return FrameContainer:new{
        bordersize = Size.border.thin, color = dark and Blitbuffer.COLOR_BLACK or EDGE, radius = px(small and 10 or 18),
        padding = small and px(3) or px(5), padding_left = small and px(8) or px(14), padding_right = small and px(8) or px(14),
        background = dark and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_WHITE,
        TextWidget:new{ text = str, face = Font:getFace("cfont", size), bold = true, padding = 0,
            fgcolor = dark and Blitbuffer.COLOR_WHITE or nil },
    }
end

-- A thin gray rule across the card's inside
function Journey:rule(width)
    return LineWidget:new{ dimen = Geom:new{ w = width or self.inner_w, h = Size.line.thin }, background = LINE }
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
    local face = opts.serif and serif(size) or Font:getFace("cfont", size)
    local bface = opts.serif and serif(size, true) or face
    local function fc(bold) return bold and bface or face end -- serif: a real bold face; sans: KOReader's bold
    local function measure(t, bold) return TextWidget:new{ text = t, face = fc(bold), bold = bold and not opts.serif, padding = 0 }:getSize().w end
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
                local b = p[2] or opts.bold
                table.insert(hg, TextWidget:new{ text = p[1], face = fc(b), bold = b and not opts.serif, padding = 0,
                    forced_height = line_h, forced_baseline = base, fgcolor = opts.color })
            end
        end
        table.insert(out, hg)
        if i < #lines then table.insert(out, VerticalSpan:new{ width = math.floor(size * 0.35) }) end
    end
    return out
end

-- Buttons as separate rounded pills, `per_row` per row with white space between them. The screen's main action is a
-- black pill with white text (opts.invert, or an entry's primary); the others are white with a gray outline. Answers
-- (align = "left") get softer corners; entries with plain = true have no outline (tabs that aren't selected).
-- The returned group keeps the entries (rows) in .buttons, as KOReader's ButtonTable does, for the tests.
function Journey:buttons(entries, per_row, height, opts)
    opts = opts or {}
    per_row = per_row or 1
    local gap = opts.gap or px(10)
    local rows = {}
    for i, b in ipairs(entries) do
        local r = math.ceil(i / per_row)
        rows[r] = rows[r] or {}
        table.insert(rows[r], b)
    end
    local box = VerticalGroup:new{ align = "left" }
    local total = px(height or 64)
    local pad = Size.padding.button
    for r, row in ipairs(rows) do
        if r > 1 then table.insert(box, VerticalSpan:new{ width = gap }) end
        local w = math.floor(((opts.width or self.card_w) - gap * (#row - 1)) / #row)
        local hg = HorizontalGroup:new{ align = "top" }
        for j, b in ipairs(row) do
            if j > 1 then table.insert(hg, HorizontalSpan:new{ width = gap }) end
            local dark = b.primary or (opts.invert and b.primary ~= false)
            local border = (dark or b.plain) and 0 or Size.border.thin
            local btn = Button:new{
                text = b.text, callback = b.callback, hold_callback = b.hold_callback, enabled = b.enabled, show_parent = self,
                width = b.width or w, height = total - 2 * (pad + border), padding = pad,
                padding_h = b.align == "left" and px(14) or px(6), align = b.align,
                bordersize = border, radius = b.align == "left" and px(12) or math.floor(total / 2),
                background = dark and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_WHITE, -- set: KOReader then keeps the round corners
                text_font_size = b.font_size or 19, text_font_bold = b.font_bold ~= false, avoid_text_truncation = true,
            }
            if dark then btn.label_widget.fgcolor = Blitbuffer.COLOR_WHITE else btn.frame.color = EDGE end
            table.insert(hg, btn)
        end
        table.insert(box, hg)
    end
    local group = VerticalGroup:new{ align = "left", box }
    group.buttons, group.pills = rows, true
    return group
end

-- A list: rows in one soft card with thin lines between them (entries as for buttons: text, callback, font_size,
-- font_bold, enabled). Like buttons, the group keeps the entries in .buttons.
function Journey:list(entries, height, size)
    local inner = self.card_w - 2 * Size.border.thin
    local box = VerticalGroup:new{ align = "left" }
    local h = px(height or 56)
    local rows = {}
    for i, b in ipairs(entries) do
        if i > 1 then table.insert(box, LineWidget:new{ dimen = Geom:new{ w = inner, h = Size.line.thin }, background = LINE }) end
        if b.title then -- a two-line row (DESIGN.md lists): serif title, gray line under it, status on the right, ›
            local right = {}
            if b.right then right = { TextWidget:new{ text = b.right, face = Font:getFace("cfont", 16), fgcolor = GRAY }, HorizontalSpan:new{ width = px(12) } } end
            local chev = TextWidget:new{ text = "›", face = Font:getFace("cfont", 24), fgcolor = GRAY }
            local rw = chev:getSize().w + (right[1] and right[1]:getSize().w + px(12) or 0)
            local lw = inner - px(32) - rw - px(12)
            local left = VerticalGroup:new{ align = "left",
                TextWidget:new{ text = b.title, face = serif(b.title_size or 20, true), max_width = lw } }
            if b.sub then table.insert(left, TextWidget:new{ text = b.sub, face = Font:getFace("cfont", 15), fgcolor = GRAY, max_width = lw }) end
            local line = hgroup({ HorizontalSpan:new{ width = px(16) }, left, HorizontalSpan:new{ width = lw - left:getSize().w + px(12) } })
            for _, w in ipairs(right) do table.insert(line, w) end
            table.insert(line, chev)
            line:resetLayout()
            table.insert(box, Tap:new{ callback = b.callback, LeftContainer:new{ dimen = Geom:new{ w = inner, h = h }, line } })
        elseif b.rich then -- a row with *bold* words: a tap area (KOReader's buttons have one font weight)
            table.insert(box, Tap:new{ callback = b.callback, LeftContainer:new{ dimen = Geom:new{ w = inner, h = h },
                hgroup({ HorizontalSpan:new{ width = px(16) }, self:rich(b.text, b.font_size or size or 19, inner - px(32)) }) } })
        else
            table.insert(box, Button:new{ text = b.text, callback = b.callback, enabled = b.enabled, show_parent = self, width = inner,
                height = h - 2 * Size.padding.button, padding = Size.padding.button, padding_h = px(16), align = b.align or "left",
                bordersize = 0, background = Blitbuffer.COLOR_WHITE, radius = px(10),
                text_font_size = b.font_size or size or 19, text_font_bold = b.font_bold == true, avoid_text_truncation = true })
        end
        rows[i] = { b }
    end
    local group = VerticalGroup:new{ align = "left", FrameContainer:new{ bordersize = Size.border.thin, color = SOFT,
        radius = px(12), padding = 0, background = Blitbuffer.COLOR_WHITE, box } }
    group.buttons, group.pills = rows, true
    return group
end

-- Tabs in a row: the selected one is a black pill, the others plain text. items: { text, active, callback }
function Journey:tabs(items, height, size, width)
    local entries = {}
    for i, it in ipairs(items) do
        entries[i] = { text = it.text, callback = it.callback, primary = it.active or false, plain = not it.active,
            font_size = size or 17, font_bold = it.active or false }
    end
    return self:buttons(entries, #entries, height or 46, { gap = px(4), width = width })
end

-- The main screens a tap away, at the bottom: small line icons over their names. items: { icon, text, callback }
function Journey:navBar(items)
    local w = math.floor(self.card_w / #items)
    local row = HorizontalGroup:new{ align = "top" }
    local is = px(30)
    for _, it in ipairs(items) do
        local icon = self:art("icons/" .. it.icon .. ".png", is, is) or VerticalSpan:new{ width = is }
        local cell = CenterContainer:new{ dimen = Geom:new{ w = w, h = is + px(36) }, vgroup({
            icon, VerticalSpan:new{ width = px(4) },
            TextWidget:new{ text = it.text, face = Font:getFace("cfont", 14), bold = it.bold, padding = 0 },
        }, "center") }
        table.insert(row, Tap:new{ callback = it.callback, cell })
    end
    local group = vgroup({ self:rule(self.card_w), VerticalSpan:new{ width = px(8) }, row }, "center")
    group.buttons, group.pills = { items }, true -- like buttons(): the entries, for the tests
    return group
end

-- The top of an answer's explanation: "✓ Đúng" / "✗ Chưa đúng" (with what it cost) and, in gray, what was chosen.
function Journey:verdict(title, sub)
    local parts = { self:text(title, 22, { bold = true }) }
    if sub and sub ~= "" then
        parts[2] = self:gap(2)
        parts[3] = self:text(sub, 16, { color = GRAY })
    end
    return vgroup(parts)
end

-- An explanation in sections: each "Label: text" line becomes a small gray label over its text, with room between them;
-- other lines are plain paragraphs. bold: the sentence (with *bold* words) shown first, if any.
function Journey:sections(text, size, width)
    local out = {}
    for line in (text or ""):gmatch("[^\n]+") do
        local label, body = line:match("^([^:]+):%s*(.+)$")
        if #out > 0 then out[#out + 1] = self:gap(10) end
        if label and #label <= 22 then
            out[#out + 1] = self:text(label, 13, { bold = true, color = GRAY, width = width })
            out[#out + 1] = self:gap(2)
            out[#out + 1] = self:text(body, size or 18, { width = width })
        else
            out[#out + 1] = self:text(line, size or 18, { width = width })
        end
    end
    return vgroup(out)
end

-- Swap the whole screen; `bottom` is pinned to the bottom edge. Returns the free height (< 0: overflow).
function Journey:render(title, subtitle, back, children, bottom, refresh)
    self.lookup_text, self.pending_lookup = self.pending_lookup, nil
    local page = vgroup({
        FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, background = Blitbuffer.COLOR_WHITE, -- title stays on plain white
            TitleBar:new{
                width = self.w, fullscreen = true, title = title, subtitle = subtitle, title_face = serif(22, true),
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
    self[1] = FrameContainer:new{
        width = self.w, height = self.h, padding = 0, bordersize = 0, background = Blitbuffer.COLOR_WHITE,
        page,
    }
    refresh = refresh or self:maybeFlash() or "ui" -- every screen counts, so ghosts never pile up (user, 30/11)
    if self.ready then UIManager:setDirty(self, refresh) end
    self.since_flash = refresh == "flashui" and 0 or (self.since_flash or 0) + 1
    if not self.gc_pending then -- old screens hold text bitmaps that Lua's GC doesn't count: collect them, but a second
        self.gc_pending = true    -- later, once the new screen is drawn (a task run now would delay the repaint)
        UIManager:scheduleIn(1, function() self.gc_pending = false; collectgarbage() end)
    end
    return free
end

-- e-ink: a flashing refresh clears ghosting (faded old pictures, grey text where a black button was), but flashing every
-- screen tires the eyes: every 5th screen, in every part of the game.
function Journey:maybeFlash()
    return (self.since_flash or 0) >= 4 and "flashui" or nil
end

-- Numbers side by side in one soft card, thin lines between them: { { big, label }, ... }
function Journey:stats(items)
    local n = #items
    local w = math.floor(self.inner_w / n)
    local row = HorizontalGroup:new{ align = "center" }
    for i, it in ipairs(items) do
        if i > 1 then table.insert(row, LineWidget:new{ dimen = Geom:new{ w = Size.line.thin, h = px(56) }, background = LINE }) end
        table.insert(row, vgroup({
            self:text(it[1], 28, { bold = true, align = "center", width = w - Size.line.thin }),
            self:text(it[2], 14, { align = "center", width = w - Size.line.thin, color = GRAY }),
        }, "center"))
    end
    return self:card({ row }, { pad = px(10) })
end

function Journey:bar(ratio, width, height)
    return ProgressWidget:new{ width = width or self.inner_w, height = height or px(10), percentage = math.max(0, math.min(1, ratio)),
        fillcolor = Blitbuffer.COLOR_BLACK, bordercolor = EDGE, bordersize = Size.border.thin, radius = px(4), margin_h = 0, margin_v = 0 }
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
    local l, r = side("Boss", hp, hp_max), side("Tim", hearts, hearts_max)
    local gap = self.card_w - 2 * Size.border.thin - 2 * px(10) - l:getSize().w - r:getSize().w
    return hgroup({ l, HorizontalSpan:new{ width = gap }, r })
end

-- The last answer's note ("✓ Đúng · word = meaning"), at the top of the question card instead of on the picture;
-- with tap, a "›" that shows the last sentence again.
function Journey:note(flash, tap)
    local t = self:text(flash[1] .. (tap and "  ›" or ""), 15, { bold = true })
    return tap and Tap:new{ callback = tap, t } or t
end

-- A picture with its title (serif) and a gray line under it, in one card: no text over the art.
function Journey:pictureCard(pic, title, sub)
    local inner = self.card_w - 2 * Size.border.thin - 2 * px(14)
    local t = { self:text(title, 24, { bold = true, serif = true, width = inner }) }
    if sub and sub ~= "" then t[2] = self:gap(2); t[3] = self:text(sub, 15, { color = GRAY, width = inner }) end
    return self:card({ pic, FrameContainer:new{ bordersize = 0, padding = px(14), padding_top = px(10), padding_bottom = px(12), vgroup(t) } },
        { pad = 0 })
end

-- The chặng's picture across a card, labels laid over it: tl = top left (black), tr = top right (black), bl = bottom left,
-- note = bottom left (black): the longest of its texts that fits the picture's width; hud = a boss fight's panel on top;
-- boss = a grammar boss's picture instead of the chặng's (m unused).
function Journey:picture(m, h, tl, tr, bl, note, note_tap, hud, boss)
    local bw = self.card_w - 2 * Size.border.thin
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
function Journey:dayCard(no_tip)
    return self:card({ self:missionsGrid(no_tip) })
end

-- Nhiệm vụ hôm nay: the missions in a 2 x 2 grid, each one not done yet a tap away (✓ = done).
function Journey:missionsGrid(no_tip)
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
    local col_w = math.floor((self.inner_w - px(16)) / 2)
    local function cell(m) -- one mission: ○ to do (› when a tap starts it), ✓ done in gray
        if not m then return HorizontalSpan:new{ width = col_w } end
        local act = not m.done and go[m.id]
        local t = self:text((m.done and "✓  " or "○  ") .. m.text .. (act and "  ›" or ""), 15,
            { bold = act and true or false, width = col_w, color = m.done and GRAY or nil })
        return act and Tap:new{ callback = act, t } or t
    end
    local done = 0
    for _, m in ipairs(ms) do if m.done then done = done + 1 end end
    local n = Streak.current() -- the streak (shared by the games) and the missions in one card
    local fs = px(28)
    local flame = self:art("streak/flame.png", fs, fs)
    local right = string.format("Nhiệm vụ %d/%d%s", done, #ms, done == #ms and string.format("  ·  +%d", L.XP.missions) or "")
    local rw = TextWidget:new{ text = right, face = Font:getFace("cfont", 15), padding = 0 }:getSize().w + px(4)
    return vgroup({
        hgroup({ flame or HorizontalSpan:new{ width = fs }, HorizontalSpan:new{ width = px(8) },
            self:text(n > 0 and string.format("%d ngày liên tiếp", n) or "Bắt đầu chuỗi ngày!", 16,
                { bold = true, width = self.inner_w - fs - px(8) - rw }),
            self:text(right, 15, { color = GRAY, width = rw, align = "right" }) }),
        self:gap(10),
        hgroup({ cell(ms[1]), HorizontalSpan:new{ width = px(16) }, cell(ms[2]) }, "top"),
        self:gap(8),
        hgroup({ cell(ms[3]), HorizontalSpan:new{ width = px(16) }, cell(ms[4]) }, "top"),
        done == 0 and not no_tip and self:gap(8) or nil,
        done == 0 and not no_tip and self:text("Ít thời gian? Làm một nhiệm vụ cũng giữ chuỗi ngày.", 14, { color = GRAY }) or nil,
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
    local function node(label, width, state) -- pills: done (light gray, ✓), next (black), later (outlined, gray text)
        local dark = state == "next"
        local border = state == "later" and Size.border.thin or 0
        local tw = TextWidget:new{ text = label, face = Font:getFace("cfont", 17), bold = state ~= "later", padding = 0,
            fgcolor = dark and Blitbuffer.COLOR_WHITE or (state == "later" and GRAY or nil) }
        local h = tw:getSize().h + 2 * px(7)
        return FrameContainer:new{ bordersize = border, color = EDGE, radius = math.floor(h / 2), padding = 0,
            background = dark and Blitbuffer.COLOR_BLACK or (state == "done" and Blitbuffer.COLOR_GRAY_E or Blitbuffer.COLOR_WHITE),
            CenterContainer:new{ dimen = Geom:new{ w = width - 2 * border, h = h - 2 * border }, tw } }
    end
    for j, ls in ipairs(lessons) do
        local state = L.lesson_done(st, ls) and "done" or (j == k and "next" or "later")
        local n = node(state == "done" and "✓" or tostring(j), w, state)
        table.insert(row, state == "next" and Tap:new{ callback = function() self:startLesson() end, n } or n)
        table.insert(row, HorizontalSpan:new{ width = sep })
    end
    local passed = st.passed[m.id]
    local t = node(passed and stars(passed) or "Boss", test_w, passed and "done" or (k == nil and "next" or "later"))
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

