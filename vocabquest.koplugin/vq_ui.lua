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
-- One type scale (review 2/12): 14 labels · 17 secondary · 19 body · 22 titles · 30 prompts; the big word (≥35) as asked
local function snap(s)
    if s <= 15 then return 14 elseif s <= 20 then return 18 elseif s <= 27 then return 22 -- 17 and 19 were one step too close (review 2/12)
    elseif s <= 34 then return 30 end
    return s
end
C.snap = snap

-- No orphan: a short last word ("lý.", "(online)") stays with the word before it (a no-break space), and so does a
-- "(…)" aside. Wrapped text only; a string without spaces comes back as it is.
local NBSP = "\194\160"
local function keep(str)
    str = str:gsub(" (%([^%s()]+%))", NBSP .. "%1")
    return (str:gsub(" (%S+)$", function(w) if #w <= 8 then return NBSP .. w end end))
end
C.keep = keep

function Journey:text(str, size, opts)
    opts = opts or {}
    size = opts.exact and size or snap(size)
    return TextBoxWidget:new{
        text = keep(str), width = opts.width or self.inner_w, face = opts.serif and serif(size, opts.bold) or Font:getFace("cfont", size),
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
    local f = FrameContainer:new{
        bordersize = Size.border.thin, color = dark and Blitbuffer.COLOR_BLACK or EDGE, radius = px(small and 10 or 18),
        padding = small and px(3) or px(5), padding_left = small and px(8) or px(14), padding_right = small and px(8) or px(14),
        background = dark and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_WHITE,
        TextWidget:new{ text = str, face = Font:getFace("cfont", snap(size)), bold = true, padding = 0,
            fgcolor = dark and Blitbuffer.COLOR_WHITE or nil },
    }
    if opts and opts.tall then -- a chip that is a button: a 44-high tap area (review 2/12)
        return CenterContainer:new{ dimen = Geom:new{ w = f:getSize().w, h = math.max(px(44), f:getSize().h) }, f }
    end
    return f
end

-- A thin gray rule across the card's inside
function Journey:rule(width)
    return LineWidget:new{ dimen = Geom:new{ w = width or self.inner_w, h = Size.line.thin }, background = LINE }
end

function Journey:art(rel, w, h)
    local line_art = rel:find("^icons/") or rel:find("^badge/") or rel:find("^stamp/") -- these invert with the UI in night mode
    local night = C.Screen and C.Screen.night_mode and not line_art -- night mode: the dimmed copy (art2/make_night.py)
    local file = self.path and (self.path .. (night and "/art_night/" or "/art/") .. rel)
    if night and not (file and lfs.attributes(file, "mode") == "file") then file = self.path .. "/art/" .. rel end
    if file and lfs.attributes(file, "mode") == "file" then
        return ImageWidget:new{ file = file, width = w, height = h, scale_factor = 0, original_in_nightmode = not line_art } -- night mode: pictures keep their colours (no negatives), line icons invert with the UI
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
    str = keep(str) -- no orphan word on the last line, as Journey:text
    size = opts.exact and size or snap(size)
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
    -- one size for every action pill (review 2/12): 56 high, 18 bold; answers and tabs keep theirs (on the type scale)
    local answers = false
    for _, b in ipairs(entries) do if b.align == "left" then answers = true end end
    local action = not (opts.tab or opts.keep or answers) and (height or 64) < 70
    if action then height = 56 end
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
                text_font_size = action and 18 or snap(b.font_size or 18), -- bold: the primary (and answers/tabs as they say);
                text_font_bold = b.font_bold == true or (b.font_bold == nil and (dark or not action)), -- an outlined action, regular
                avoid_text_truncation = true,
            }
            if b.align == "left" then -- an answer too long for one line: 2 lines at its own size, with a line gap (KOReader's
                local f, mw = Font:getFace("cfont", btn.text_font_size), btn.label_container.dimen.w -- button shrinks it, gapless)
                if TextWidget:new{ text = b.text, face = f, bold = btn.text_font_bold }:getSize().w > mw then
                    btn.label_widget = TextBoxWidget:new{ text = keep(b.text), face = f, bold = btn.text_font_bold, width = mw, line_height = 0.3, alignment = "left" }
                    btn.label_container[1] = btn.label_widget
                end
            end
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
            if b.right then right = { TextWidget:new{ text = b.right, face = Font:getFace("cfont", 14), fgcolor = GRAY }, HorizontalSpan:new{ width = px(12) } } end
            local chev = TextWidget:new{ text = "›", face = Font:getFace("cfont", 22), fgcolor = GRAY }
            local rw = chev:getSize().w + (right[1] and right[1]:getSize().w + px(12) or 0)
            local lw = inner - px(32) - rw - px(12)
            local left = VerticalGroup:new{ align = "left",
                TextWidget:new{ text = b.title, face = serif(b.title_size or 18, b.title_bold), max_width = lw } }
            if b.sub then table.insert(left, TextWidget:new{ text = b.sub, face = Font:getFace("cfont", 18), fgcolor = GRAY, max_width = lw }) end -- the meaning is what is studied: readable (review 2/12)
            local line = hgroup({ HorizontalSpan:new{ width = px(16) }, left, HorizontalSpan:new{ width = lw - left:getSize().w + px(12) } })
            for _, w in ipairs(right) do table.insert(line, w) end
            table.insert(line, chev)
            line:resetLayout()
            table.insert(box, Tap:new{ callback = b.callback, LeftContainer:new{ dimen = Geom:new{ w = inner, h = h }, line } })
        elseif b.rich then -- a row with *bold* words: a tap area (KOReader's buttons have one font weight)
            table.insert(box, Tap:new{ callback = b.callback, LeftContainer:new{ dimen = Geom:new{ w = inner, h = h },
                hgroup({ HorizontalSpan:new{ width = px(16) }, self:rich(b.text, b.font_size or size or 18, inner - px(32)) }) } })
        else
            table.insert(box, Button:new{ text = b.text, callback = b.callback, enabled = b.enabled, show_parent = self, width = inner,
                height = h - 2 * Size.padding.button, padding = Size.padding.button, padding_h = px(16), align = b.align or "left",
                bordersize = 0, background = Blitbuffer.COLOR_WHITE, radius = px(10),
                text_font_size = snap(b.font_size or size or 18), text_font_bold = b.font_bold == true, avoid_text_truncation = true })
        end
        rows[i] = { b }
    end
    local group = VerticalGroup:new{ align = "left", FrameContainer:new{ bordersize = Size.border.thin, color = SOFT,
        radius = px(12), padding = 0, background = Blitbuffer.COLOR_WHITE, box } }
    group.buttons, group.pills = rows, true
    return group
end

-- One pager for every list (review 2/12): optional actions on the left, then ‹  p / n  › on the right, as Trang chủ's.
-- Hold ‹ or › to jump 10 pages. go(p) shows page p. One page: only the actions.
function Journey:pager(page, pages, go, left)
    left = left or {}
    if pages <= 1 then return #left > 0 and self:buttons(left, #left, 56) or nil end
    local bw, lw = px(56), px(104)
    local pw = 2 * bw + lw
    local row = HorizontalGroup:new{ align = "center" }
    if #left > 0 then
        table.insert(row, self:buttons(left, #left, 56, { width = self.card_w - pw - px(12) }))
        table.insert(row, HorizontalSpan:new{ width = px(12) })
    else
        table.insert(row, HorizontalSpan:new{ width = self.card_w - pw })
    end
    local function round(t, p, far)
        return self:buttons({ { text = t, callback = function() if p ~= page then go(p) end end, hold_callback = function() go(far) end } },
            1, 56, { width = bw })
    end
    table.insert(row, round("‹", math.max(1, page - 1), math.max(1, page - 10)))
    table.insert(row, CenterContainer:new{ dimen = Geom:new{ w = lw, h = bw },
        TextWidget:new{ text = string.format("%d / %d", page, pages), face = Font:getFace("cfont", 18), bold = true } })
    table.insert(row, round("›", math.min(pages, page + 1), math.min(pages, page + 10)))
    return row
end

-- Tabs in a row: the selected one is a black pill, the others plain text. items: { text, active, callback }
function Journey:tabs(items, height, size, width, quiet)
    local entries = {}
    for i, it in ipairs(items) do -- quiet: a second row of tabs, the chosen one bold and underlined by a black pill's absence
        entries[i] = { text = quiet and it.active and ("•  " .. it.text) or it.text, callback = it.callback, primary = (not quiet) and it.active or false,
            plain = quiet or not it.active, font_size = size or 18, font_bold = it.active or false }
    end
    return self:buttons(entries, #entries, height or 46, { gap = px(4), width = width, tab = true })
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
                width = self.w, fullscreen = true, title = title, subtitle = subtitle, title_face = serif(22, true), subtitle_face = Font:getFace("cfont", 18),
                with_bottom_line = false, close_callback = back, show_parent = self, -- white space, not a thick rule (review 2/12)
            } },
        self:gap(12),
    }, "center")
    self.top_h = page[1]:getSize().h -- the title bar: a popup blanks the page below it (review 8)
    for _, c in ipairs(children) do
        table.insert(page, c)
        table.insert(page, self:gap(8))
    end
    local free = 0
    page:resetLayout()
    free = self.h - page:getSize().h
    local spring = self.spring_after -- a screen can put the spare height after its child n (question screens: after the
    self.spring_after = nil           -- picture, so the question sits on its answers)
    local stretch = self.stretch -- or a screen's own span inside its card takes it (Xếp câu: the answer slot sits on the chips)
    self.stretch = nil
    local center = self.center -- or the content sits in the middle of the room above the buttons (explanations, results:
    self.center = nil           -- no long empty band under a short card, review 2/12)
    if bottom then
        free = free - bottom:getSize().h - Size.padding.large
        local grow = spring and children[spring + 1] -- the card after the picture takes the spare height, its content centred
        if free > 0 and center then -- center = n: after child n (a lesson's progress bar stays under the title)
            table.insert(page, 3 + 2 * (center == true and 0 or center), VerticalSpan:new{ width = math.floor(free / 2) })
            table.insert(page, VerticalSpan:new{ width = free - math.floor(free / 2) })
        elseif free > 0 and stretch then
            stretch.width = stretch.width + free
            for _, c in ipairs(children) do if c[1] and c[1].resetLayout then c[1]:resetLayout() end end
            page:resetLayout()
        elseif free > 0 and grow and grow[1] and grow[1].resetLayout then
            table.insert(grow[1], 1, VerticalSpan:new{ width = math.floor(free / 2) })
            table.insert(grow[1], VerticalSpan:new{ width = free - math.floor(free / 2) })
            grow[1]:resetLayout()
            page:resetLayout()
        elseif free > 0 then
            if spring and spring < #children then table.insert(page, 2 + 2 * spring + 1, VerticalSpan:new{ width = free })
            else table.insert(page, VerticalSpan:new{ width = free }) end
        end
        table.insert(page, bottom)
        page:resetLayout()
    elseif center and free > 0 then -- no buttons: the content in the middle of the room under the title (or child n)
        table.insert(page, 3 + 2 * (center == true and 0 or center), VerticalSpan:new{ width = math.floor(free / 2) })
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
            self:text(it[1], 30, { bold = true, align = "center", width = w - Size.line.thin }),
            self:text(it[2], 14, { align = "center", width = w - Size.line.thin, color = GRAY }),
        }, "center"))
    end
    return self:card({ row }, { pad = px(10) })
end

function Journey:bar(ratio, width, height)
    return ProgressWidget:new{ width = width or self.inner_w, height = height or px(6), percentage = math.max(0, math.min(1, ratio)),
        fillcolor = Blitbuffer.COLOR_BLACK, bgcolor = Blitbuffer.COLOR_GRAY_B, bordersize = 0, radius = px(3), margin_h = 0, margin_v = 0 } -- as Trang chủ's
end

-- A boss fight's state as two small panels in the picture's top corners (the art stays visible between them):
-- the boss's HP on the left, the hearts left on the right.
function Journey:bossHud(hp, hp_max, hearts, hearts_max)
    local w = px(120)
    local function side(label, cur, max)
        cur = math.max(0, cur)
        return FrameContainer:new{ bordersize = Size.border.thin, color = Blitbuffer.COLOR_BLACK, radius = px(14), padding = px(4),
            padding_left = px(10), padding_right = px(10), background = Blitbuffer.COLOR_WHITE, vgroup({ -- a white corner pill, outlined:
                self:text(string.format("%s  %d/%d", label, cur, max), 14, { bold = true, width = w }), -- no white block at night (review 2/12)
                VerticalSpan:new{ width = px(3) },
                ProgressWidget:new{ width = w, height = px(4), percentage = math.max(0, math.min(1, cur / math.max(1, max))),
                    fillcolor = Blitbuffer.COLOR_BLACK, bgcolor = Blitbuffer.COLOR_GRAY_D, bordersize = 0, radius = px(2), margin_h = 0, margin_v = 0 } }) }
    end
    local l, r = side("Boss", hp, hp_max), side("Tim", hearts, hearts_max)
    local gap = self.card_w - 2 * Size.border.thin - 2 * px(10) - l:getSize().w - r:getSize().w
    return hgroup({ l, HorizontalSpan:new{ width = gap }, r })
end

-- The last answer's note ("✓ Đúng" bold, then "· word = meaning" gray), at the top of the question card, not on the picture;
-- with tap, a "›" that shows the last sentence again.
function Journey:note(flash, tap)
    local f = Font:getFace("cfont", 18) -- the answers' size; the verdict bold, the rest gray
    local h, r
    for k, line in ipairs(flash) do -- the longest version that fits whole: never "…" inside a rule (review 2/12)
        local head, rest = line:match("^(.-)(  ·  .*)$")
        h = TextWidget:new{ text = head or line, face = f, bold = true, max_width = self.inner_w }
        r = TextWidget:new{ text = (rest or "") .. (tap and "  ›" or ""), face = f, fgcolor = GRAY, max_width = math.max(1, self.inner_w - h:getSize().w) }
        if TextWidget:new{ text = (rest or "") .. (tap and "  ›" or ""), face = f }:getSize().w <= self.inner_w - h:getSize().w or k == #flash then break end
    end
    local t = hgroup({ h, r })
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
    local function cell(m) -- one mission, a 52-high tap area: ○ to do (› when a tap starts it), ✓ done in gray (review 2/12)
        if not m then return HorizontalSpan:new{ width = col_w } end
        local act = not m.done and go[m.id]
        local t = self:text((m.done and "✓  " or "○  ") .. m.text .. (act and "  ›" or ""), 16,
            { width = col_w, color = m.done and GRAY or nil })
        local box = LeftContainer:new{ dimen = Geom:new{ w = col_w, h = math.max(px(52), t:getSize().h) }, t } -- 52: a 9 mm target
        return act and Tap:new{ callback = act, box } or box
    end
    local done = 0
    for _, m in ipairs(ms) do if m.done then done = done + 1 end end
    local n = Streak.current() -- the streak (shared by the games) and the missions in one card
    local fs = px(28)
    local flame = self:art("icons/flame.png", fs, fs) or self:art("streak/flame.png", fs, fs) -- a line icon, as the nav bar's
    local right = string.format("Nhiệm vụ %d/%d%s", done, #ms, done == #ms and string.format("  ·  +%d", L.XP.missions) or "")
    local rw = TextWidget:new{ text = right, face = Font:getFace("cfont", 15), padding = 0 }:getSize().w + px(4)
    return vgroup({
        hgroup({ flame or HorizontalSpan:new{ width = fs }, HorizontalSpan:new{ width = px(8) },
            self:text(n > 0 and string.format("%d ngày liên tiếp", n) or "Bắt đầu chuỗi ngày!", 16,
                { bold = true, width = self.inner_w - fs - px(8) - rw }),
            self:text(right, 15, { color = GRAY, width = rw, align = "right" }) }),
        self:gap(4),
        hgroup({ cell(ms[1]), HorizontalSpan:new{ width = px(16) }, cell(ms[2]) }, "top"),
        self:rule(self.inner_w),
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
        local tw = TextWidget:new{ text = label, face = Font:getFace("cfont", 18), bold = state ~= "later", padding = 0,
            fgcolor = dark and Blitbuffer.COLOR_WHITE or (state == "later" and GRAY or nil) }
        local h = tw:getSize().h + 2 * px(7)
        return FrameContainer:new{ bordersize = border, color = EDGE, radius = math.floor(h / 2), padding = 0,
            background = dark and Blitbuffer.COLOR_BLACK or (state == "done" and Blitbuffer.COLOR_GRAY_E or Blitbuffer.COLOR_WHITE),
            CenterContainer:new{ dimen = Geom:new{ w = width - 2 * border, h = h - 2 * border }, tw } }
    end
    local function hit(n, width) -- the pill drawn as it is, its tap area 48 high (review 2/12: 80 px was small to hit)
        return CenterContainer:new{ dimen = Geom:new{ w = width, h = math.max(px(48), n:getSize().h) }, n }
    end
    for j, ls in ipairs(lessons) do
        local state = L.lesson_done(st, ls) and "done" or (j == k and "next" or "later")
        local n = hit(node(state == "done" and "✓" or tostring(j), w, state), w)
        table.insert(row, state == "next" and Tap:new{ callback = function() self:startLesson() end, n } or n)
        table.insert(row, HorizontalSpan:new{ width = sep })
    end
    local passed = st.passed[m.id]
    local t = hit(node(passed and stars(passed) or "Boss", test_w, passed and "done" or (k == nil and "next" or "later")), test_w)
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
        text = string.format("Đánh boss vượt chặng: %d câu, đúng %d câu là qua.\nTừ đúng ôn lại sau 4 ngày, từ sai ôn ngày mai.",
            n, L.need(n, L.SKIP_PASS)),
        ok_text = "Làm bài", cancel_text = "Để sau", ok_callback = function() self:startTest(ci, true) end,
    })
end

