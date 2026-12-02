-- Trang chủ: the home screen, in the calm editorial style of src/DESIGN.md. Two tabs and a bottom bar:
-- * Trang chủ: today's date, "Đang đọc" with the book read last (a big cover, its progress, Đọc tiếp) and one row for
--   today's English study.
-- * Thư viện: the books as a list (filters, search, pages).
-- * Học tiếng Anh opens the game; Thêm opens a small menu (file browser, history, game update, KOReader's menu).
-- Serif (Noto Serif) for headlines and book titles, sans for the rest; black, grays and white only.
local Blitbuffer = require("ffi/blitbuffer")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local ImageWidget = require("ui/widget/imagewidget")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local InputDialog = require("ui/widget/inputdialog")
local LeftContainer = require("ui/widget/container/leftcontainer")
local LineWidget = require("ui/widget/linewidget")
local OverlapGroup = require("ui/widget/overlapgroup")
local ProgressWidget = require("ui/widget/progresswidget")
local RightContainer = require("ui/widget/container/rightcontainer")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local lfs = require("libs/libkoreader-lfs")
local Lib = require("trangchu_lib")
local Screen = Device.screen

local WHITE, BLACK = Blitbuffer.COLOR_WHITE, Blitbuffer.COLOR_BLACK
local RULE, CHIP, OUTLINE = Blitbuffer.COLOR_GRAY_B, Blitbuffer.COLOR_GRAY_E, Blitbuffer.COLOR_GRAY_9 -- rules at B: seen at night too
local NOCOVER = Blitbuffer.COLOR_GRAY_D -- a book without a cover: a step darker than a chip (review 4)
local MUTED = Blitbuffer.COLOR_GRAY_5                 -- the lightest gray for text that must be read
local INK2 = Blitbuffer.COLOR_GRAY_3                  -- gray text on the gray no-cover tiles (contrast, review 2/12)
local HEAD, TITLE, BODY, SMALL = 30, 26, 18, 15       -- the only type sizes (review 2/12): serif headline, serif titles, sans text, labels
local PILL = 18                                        -- button labels (review 2/12: 16 was small)
local NAV, NAV_OFF = 15, Blitbuffer.COLOR_GRAY_3      -- the bottom bar: larger, and dark enough on e-ink (the user, 1/12: "nhạt")
local function px(n) return Screen:scaleBySize(n) end
local faces = {}
-- kind: "serif", "serifbold" or nil (sans). Noto Serif ships with KOReader; if it can't be found, sans.
local function face(size, kind)
    local key = (kind or "sans") .. size
    if not faces[key] then
        local f
        if kind then
            local ok, r = pcall(Font.getFace, Font, kind == "serifbold" and "NotoSerif-Bold.ttf" or "NotoSerif-Regular.ttf", size)
            f = ok and r or nil
        end
        faces[key] = f or Font:getFace("cfont", size)
    end
    return faces[key]
end
local function line_h(size, kind) return math.floor(1.3 * face(size, kind).size + 0.5) end -- TextBoxWidget's line height
local function vgroup(t, align) local g = VerticalGroup:new{ align = align or "left" } for _, c in ipairs(t) do g[#g + 1] = c end return g end
local function hgroup(t, align) local g = HorizontalGroup:new{ align = align or "center" } for _, c in ipairs(t) do g[#g + 1] = c end return g end
local function vgap(n) return VerticalSpan:new{ width = px(n) } end
local function hgap(n) return HorizontalSpan:new{ width = px(n) } end
local function say(text) UIManager:show(InfoMessage:new{ text = text, timeout = 3 }) end
local function fm()
    local ok, FileManager = pcall(require, "apps/filemanager/filemanager")
    return ok and type(FileManager) == "table" and FileManager.instance or nil
end

-- A tappable area around any widget. Like KOReader's buttons, it flashes (inverts) on tap unless flash_ui is off,
-- so a tap on e-ink is seen to land. `name` lets the tests find it.
local Tap = InputContainer:extend{ callback = nil, name = nil }
function Tap:init()
    self.ges_events = { TapSelect = { GestureRange:new{ ges = "tap", range = function() return self.dimen end } } }
end
function Tap:onTapSelect()
    if not self.callback then return true end
    local d = self.dimen
    if d and UIManager.widgetInvert and not G_reader_settings:isFalse("flash_ui") then
        pcall(function()
            UIManager:widgetInvert(self, d.x, d.y, d.w, d.h)
            UIManager:setDirty(nil, "fast", d)
            UIManager:forceRePaint()
            UIManager:yieldToEPDC()
            UIManager:widgetInvert(self, d.x, d.y, d.w, d.h)
            UIManager:setDirty(nil, "fast", d)
        end)
    end
    self.callback()
    return true
end

local Home = InputContainer:extend{
    covers_fullscreen = true,
    path = nil,          -- this plugin's folder (icons)
}
Home.Tap = Tap

local FILTERS = { { id = "all", text = "Tất cả" }, { id = "reading", text = "Đang đọc" }, { id = "new", text = "Chưa đọc" },
    { id = "done", text = "Đọc xong" } }

function Home:init()
    self.w, self.h = Screen:getWidth(), Screen:getHeight()
    self.m = px(16)                      -- side margin
    self.cw = self.w - 2 * self.m        -- content width
    self.dimen = Geom:new{ x = 0, y = 0, w = self.w, h = self.h }
    self.ges_events = { Swipe = { GestureRange:new{ ges = "swipe", range = function() return self.dimen end } } }
    if Device:hasKeys() then self.key_events = { Close = { { Device.input.group.Back } } } end
    self.tab, self.filter, self.page, self.asked, self.asked_big = self.tab or "home", "all", 1, {}, self.asked_big or {}
    self:load()
    self:render()
    self.shown = true -- from now on a render repaints the screen
end

---- data ------------------------------------------------------------------------------------------------------
function Home:load()
    self.recent, self.read_times = Lib.recent(lfs)
    self.all, self.lists, self.found = nil, {}, nil
    self.current = self.recent[1] and Lib.book(self.recent[1], true) or nil
    local f = fm()
    self.game = f and f.vocabquest or nil
    self.updater = f and f.englishupdate or nil
    self.game_status = nil
    if self.game then
        local ok, st = pcall(function()
            local DataStorage = require("datastorage")
            local LuaSettings = require("luasettings")
            return LuaSettings:open(DataStorage:getSettingsDir() .. "/vocabquest.lua"):readSetting("state")
        end)
        self.game_status = ok and Lib.game_status(st) or nil
    end
    self.streak = Lib.streak(G_reader_settings:readSetting("english_streak"))
end

-- Every book: the ones opened lately first (newest first), then the rest by name.
function Home:allBooks()
    if not self.all then
        local root = G_reader_settings:readSetting("home_dir") or Device.home_dir or "/mnt/us/documents"
        local ok_dr, DR = pcall(require, "document/documentregistry")
        local has = ok_dr and type(DR) == "table" and DR.hasProvider and function(p) return DR:hasProvider(p) end or nil
        local ok, list = pcall(Lib.scan, root, lfs, has)
        local rest, seen, all = Lib.sort_by_name(ok and list or {}), {}, {}
        for _, p in ipairs(self.recent) do all[#all + 1] = p; seen[p] = true end
        for _, p in ipairs(rest) do if not seen[p] then all[#all + 1] = p end end
        self.all = all
    end
    return self.all
end

-- The library's books for the filter (or the search), as paths.
function Home:list()
    if self.query then
        if self.found and self.found.q == self.query then return self.found end
        local out = { q = self.query }
        local bim = Lib.bim()
        local all = self:allBooks()
        for _, p in ipairs(all) do
            local title -- coverbrowser's title and authors too, while that stays quick
            if bim and #all <= 800 then
                local ok, bi = pcall(bim.getBookInfo, bim, p, false)
                title = ok and type(bi) == "table" and ((bi.title or "") .. " " .. (bi.authors or "")) or nil
            end
            if Lib.matches(self.query, Lib.name_of(p), title) then out[#out + 1] = p end
        end
        self.found = out
        return out
    end
    if self.filter == "all" then return self:allBooks() end
    if not self.lists[self.filter] then
        local out = {}
        if self.filter == "new" then -- never opened: no progress kept for it
            for _, p in ipairs(self:allBooks()) do if not Lib.book(p, false).status then out[#out + 1] = p end end
        else -- opened books are in the history
            for _, p in ipairs(self.recent) do
                local st = Lib.book(p, false).status
                if (self.filter == "done") == (st == "complete") then out[#out + 1] = p end
            end
        end
        self.lists[self.filter] = out
    end
    return self.lists[self.filter]
end

---- building blocks ---------------------------------------------------------------------------------------------
function Home:icon(name, size)
    local file = self.path and (self.path .. "/icons/" .. name .. ".png")
    if file and lfs.attributes(file, "mode") == "file" then
        return ImageWidget:new{ file = file, width = size, height = size, scale_factor = 0, original_in_nightmode = false } -- line icons invert with the UI in night mode
    end
    return HorizontalSpan:new{ width = size }
end

function Home:text(str, size, opts)
    opts = opts or {}
    return TextWidget:new{ text = str, face = face(size, opts.serif), bold = opts.bold, fgcolor = opts.color,
        max_width = opts.max_width, padding = 0 }
end

-- Wrapped text, at most opts.lines lines (cut with an ellipsis).
function Home:para(str, size, width, opts)
    opts = opts or {}
    local f = face(size, opts.serif)
    if opts.lines == 1 and (opts.align or "left") == "left" then -- one line: cut with "…"
        return TextWidget:new{ text = str, face = f, bold = opts.bold, fgcolor = opts.color, max_width = width, padding = 0 }
    end
    local tb = TextBoxWidget:new{ text = str, face = f, width = width, bold = opts.bold, fgcolor = opts.color, alignment = opts.align or "left", bgcolor = opts.bg }
    local limit = opts.lines and opts.lines * line_h(size, opts.serif) + px(4)
    if limit and tb:getSize().h > limit then -- too long: cut after a whole word, with "…" (review 4: no "Humankin")
        local words = {}
        for w in str:gmatch("%S+") do words[#words + 1] = w end
        while #words > 1 and tb:getSize().h > limit do -- opts.surname (an author): drop the first names instead, no "…"
            if opts.surname then table.remove(words, 1) else table.remove(words) end
            local t = table.concat(words, " ")
            tb = TextBoxWidget:new{ text = opts.surname and t or (t:gsub("[,:;%-]+$", "")) .. "…", face = f, width = width, bold = opts.bold,
                fgcolor = opts.color, alignment = opts.align or "left", bgcolor = opts.bg }
        end
    end
    if limit and tb:getSize().h > limit then -- one word longer than the lines
        tb = TextBoxWidget:new{ text = str, face = f, width = width, bold = opts.bold, fgcolor = opts.color, alignment = opts.align or "left",
            height = opts.lines * line_h(size, opts.serif), height_overflow_show_ellipsis = true, bgcolor = opts.bg }
    end
    return tb
end

-- A pill, at least px(44) tall. primary: black with white text; chip: light gray (a filter not chosen); else outlined.
-- width: stretch to it (the label centred).
function Home:pill(str, opts)
    opts = opts or {}
    local label = self:text(str, PILL, { bold = opts.bold ~= false, color = opts.primary and WHITE or BLACK })
    local content = opts.icon and hgroup({ self:icon(opts.icon, px(16)), hgap(8), label }) or label
    local padx = px(opts.padx or 20)
    if opts.width then
        content = CenterContainer:new{ dimen = Geom:new{ w = opts.width - 2 * padx, h = content:getSize().h }, content }
    end
    local pv = math.max(px(4), math.floor(((opts.big and px(56) or px(48)) - content:getSize().h) / 2)) -- big: the main actions, 56 as the game's; 48: 9 mm
    local f = FrameContainer:new{
        bordersize = (opts.primary or opts.chip) and 0 or Size.border.thin, color = Blitbuffer.COLOR_DARK_GRAY,
        radius = px(22), padding = pv, padding_left = padx, padding_right = padx,
        background = opts.primary and BLACK or WHITE, content, -- chip: plain text (review 2/12)
    }
    return opts.callback and Tap:new{ callback = opts.callback, name = opts.name, f } or f
end

function Home:rule(w) return LineWidget:new{ dimen = Geom:new{ w = w or self.cw, h = Size.line.thin }, background = RULE } end

function Home:bar(ratio, width)
    return ProgressWidget:new{ width = width, height = px(6), percentage = math.max(0, math.min(1, ratio or 0)),
        fillcolor = BLACK, bordercolor = RULE, bgcolor = RULE, bordersize = 0, margin_h = 0, margin_v = 0, radius = px(2) }
end

function Home:fullRow(w, h)
    return LeftContainer:new{ dimen = Geom:new{ w = self.cw, h = h or w:getSize().h }, w }
end

-- A row with `left` at the left edge and `right` at the right edge of width w.
function Home:spread(left, right, w)
    w = w or self.cw
    return hgroup({ left, HorizontalSpan:new{ width = math.max(0, w - left:getSize().w - right:getSize().w) }, right })
end

-- A headline row: the serif headline, and the search button on the right; ✕ (leave Trang chủ) only on the Trang chủ
-- tab, so it never reads as "close this tab" (review 5).
function Home:headline(str)
    local search = Tap:new{ callback = function()
            if self.more_active and self.more then UIManager:close(self.more); self.more_active = nil; self:render() end -- from Thêm
            self:askSearch()
        end, name = "search",
        CenterContainer:new{ dimen = Geom:new{ w = px(48), h = px(48) }, self:icon("search", px(22)) } } -- 48: a 9 mm target
    local close = Tap:new{ callback = function() self:onClose() end, name = "close", -- always a way back to KOReader
        CenterContainer:new{ dimen = Geom:new{ w = px(48), h = px(48) }, self:icon("close", px(20)) } }
    return self:spread(self:text(str, HEAD, { serif = "serif", max_width = self.cw - px(112) }),
        hgroup({ search, hgap(8), close })) -- ✕ on every tab (review 2/12), apart from the search
end

-- A book's cover fitted in w x h (top aligned), or a plain typeset cover: its title in serif.
function Home:cover(b, w, h, big)
    local iw = math.min(w, math.floor(h * 2 / 3 + 0.5))
    if b.cover then
        -- not disposable: KOReader would free the cover right after scaling it, and the same cover can be drawn twice
        local ok, im = pcall(ImageWidget.new, ImageWidget, { image = b.cover, image_disposable = false,
            width = iw - 2, height = h - 2, stretch_limit_percentage = 10 }) -- one 2:3 size for all (review 5); far off: fitted
        if ok and im then return FrameContainer:new{ bordersize = Size.border.thin, color = OUTLINE, padding = 0, margin = 0, im } end
    end
    local inner = iw - 2 * px(big and 24 or 5)
    local function fit(str) -- a word wider than the tile ("Vasconcelos"): that line a size smaller, never broken inside a word
        for w in (str or ""):gmatch("%S+") do
            if not big and TextWidget:new{ text = w, face = face(SMALL, "serif") }:getSize().w > inner then return SMALL - 2 end
        end
        return SMALL
    end
    local content = big and vgroup({ self:para(b.title, TITLE, inner, { serif = "serif", align = "center", lines = 4, bg = NOCOVER }),
        vgap(12), self:para(b.authors or "", SMALL, inner, { color = INK2, align = "center", lines = 2, surname = true, bg = NOCOVER }) }, "center")
        or vgroup({ self:para(b.title, fit(b.title), inner, { serif = "serif", align = "center", lines = 3, bg = NOCOVER }), vgap(6),
            self:para(b.authors or "", fit(b.authors), inner, { color = INK2, align = "center", lines = 2, bg = NOCOVER, surname = true }) }, "center") -- on the tile's fill: darker than MUTED
    return FrameContainer:new{ bordersize = Size.border.thin, color = OUTLINE, radius = px(4), padding = 0, background = NOCOVER, -- one look, big or small
        CenterContainer:new{ dimen = Geom:new{ w = iw - 2 * Size.border.thin, h = h - 2 * Size.border.thin }, content } }
end

local function percent(b) return math.floor((b.percent or 0) * 100 + 0.5) end

---- Trang chủ -------------------------------------------------------------------------------------------------
-- The book read last: a big cover, and beside it its title, author, progress and Đọc tiếp.
function Home:reading(h)
    local b = self.current
    if not b then -- nothing read yet: a calm note and the way to the books
        local any = #self:allBooks() > 0
        return vgroup({ vgap(24),
            self:para("Chưa có cuốn sách nào đang đọc.", TITLE, self.cw, { serif = "serif" }), vgap(8),
            self:para(any and "Chọn một cuốn trong Thư viện, hoặc mở thư mục sách."
                or "Chép sách EPUB hoặc PDF vào thư mục documents, sách sẽ hiện ở đây. Sách mua của Amazon thì đọc bằng trình đọc Kindle.",
                BODY, self.cw, { color = MUTED, lines = 4 }), vgap(24),
            any and self:pill("Mở Thư viện  ›", { primary = true, big = true, name = "open:library", callback = function() self:switch("library") end })
                or self:pill("Mở thư mục  ›", { primary = true, big = true, name = "open:folder", callback = function() self:onClose() end }),
        })
    end
    local cw = math.min(math.floor(self.cw * 0.55), math.floor(h * 2 / 3))
    local ch = math.min(h, math.floor(cw * 3 / 2))
    local cover = self:cover(b, cw, ch, true)
    if Lib.cover_too_small(b, cw, ch) and not self.asked_big[b.path] then -- a small cached thumbnail: read it again, big
        self.asked_big[b.path] = true
        self:fetchCovers({ b.path }, cw, ch)
    end
    local tw = self.cw - cover:getSize().w - px(24)
    local done = b.status == "complete"
    local when = self.read_times and self.read_times[b.path] -- under the author: when it was last read (the pages are by the bar)
    local ago = when and (Lib.day() - Lib.day(when))
    local top = vgroup({ self:para(b.title, 26, tw, { serif = "serif", lines = 4 }), vgap(6),
        b.authors and self:para(b.authors, PILL, tw, { color = MUTED, lines = 2 }) or vgap(0),
        ago and vgap(12) or vgap(0),
        ago and self:text("Đọc lần cuối " .. (ago <= 0 and "hôm nay" or ago == 1 and "hôm qua" or string.format("%d ngày trước", ago)),
            SMALL, { color = MUTED }) or vgap(0) })
    local pct = self:text(done and "Đã đọc xong" or string.format("%d%%", percent(b)), BODY, { bold = true })
    local pages = (b.pages and b.pages > 0 and not done) and self:text(string.format("Trang %d/%d", math.max(1, math.floor((b.percent or 0) * b.pages + 0.5)), b.pages), SMALL, { color = MUTED }) or nil
    local bottom = vgroup({
        self:spread(pages or self:text(done and "" or "Đã đọc", SMALL, { color = MUTED }), pct, tw), vgap(8),
        self:bar(done and 1 or b.percent or 0, tw), vgap(24),
        self:pill("Đọc tiếp  ›", { primary = true, big = true, width = tw, name = "continue", callback = function() self:openBook(b.path) end }),
    })
    local spare = cover:getSize().h - top:getSize().h - bottom:getSize().h
    local lines = math.min(5, math.floor((spare - px(48)) / line_h(SMALL)))
    if b.description and lines >= 2 then -- the room beside a tall cover: what the book is about (review 2/12: no empty hole)
        local text, h_max = b.description, lines * line_h(SMALL) + px(4) -- whole sentences when they fit: no "…" mid-sentence
        local cut = b.description:match("^(.*[%.!?])%s") -- ASCII marks only: a byte class must not split a UTF-8 letter
        while cut do
            if TextBoxWidget:new{ text = cut, face = face(SMALL), width = tw }:getSize().h <= h_max then text = cut; break end
            cut = cut:match("^(.*[%.!?])%s")
        end
        top = vgroup({ top, vgap(24), self:para(text, SMALL, tw, { color = MUTED, lines = lines }) })
    else -- no description: what the file is, in its place
        local ext = (b.path:match("%.(%w+)$") or ""):upper()
        top = vgroup({ top, vgap(12), self:text(ext .. ((b.pages and b.pages > 0) and string.format("  ·  %d trang", b.pages) or ""), SMALL, { color = MUTED }) })
    end
    -- the progress right under the text, the cover sets the height: what is left over is plain margin at the bottom, not a
    -- hole between the title and its button (review 2/12)
    return hgroup({ cover, hgap(24), vgroup({ top, vgap(32), bottom }) }, "top")
end

-- One row for today's English study: a picture of the journey, the game's name, today's numbers, Vào học.
function Home:englishRow()
    local pic
    local night = Screen.night_mode and self.game.path and lfs.attributes(self.game.path .. "/art_night/thumb", "mode") == "directory"
    local dir = self.game.path and (self.game.path .. (night and "/art_night/thumb" or "/art/thumb")) -- night: the dimmed copies
    if dir then -- a different picture of the journey every day
        local ok, names = pcall(function()
            local t = {}
            for n in lfs.dir(dir) do if n:match("%.png$") and not n:match("_off%.png$") then t[#t + 1] = n end end
            table.sort(t)
            return t
        end)
        if ok and #names > 0 then
            local okw, im = pcall(ImageWidget.new, ImageWidget, { file = dir .. "/" .. names[Lib.day() % #names + 1],
                width = px(56), height = px(56), scale_factor = 0 }) -- a square character, big enough to see (review 2/12)
            pic = okw and im or nil
        end
    end
    local pill = self:pill("Vào học  ›", { big = true, name = "game", callback = function() self:openGame() end })
    local line = Lib.game_line(self.game_status)
    if self.streak > 0 then line = line .. string.format("\n%d ngày liên tiếp", self.streak) end
    local tw = self.cw - (pic and (pic:getSize().w + px(16)) or 0) - pill:getSize().w - px(16)
    local text = vgroup({ self:text("Hành Trình Tiếng Anh", BODY, { serif = "serif", bold = true, max_width = tw }), vgap(4), -- below the book's title
        self:para(line, SMALL, tw, { color = MUTED, lines = 2 }) })
    local left = pic and hgroup({ pic, hgap(16), text }) or text
    return self:spread(left, pill)
end

function Home:homeTab(avail)
    local parts = { self:text(Lib.date_caps(os.time()), SMALL, { color = MUTED }), vgap(4), self:headline("Trang chủ"), vgap(16) }
    local english = self.game and vgroup({ vgap(24), self:rule(), vgap(16), self:englishRow() }) or nil
    local h = avail - vgroup(parts):getSize().h - (english and english:getSize().h or 0) - px(8)
    parts[#parts + 1] = self:reading(h)
    local body = vgroup(parts)
    if english then -- the English row sits just above the bar, the book fills the space above it
        return vgroup({ body, VerticalSpan:new{ width = math.max(0, avail - body:getSize().h - english:getSize().h) }, english })
    end
    return body
end

---- Thư viện ------------------------------------------------------------------------------------------------------
function Home:status(b)
    if b.status == "complete" then return "Đã đọc xong" end
    if b.status then return string.format("Đang đọc  ·  %d%%", percent(b)) end
    return "Chưa đọc"
end

function Home:filters()
    local row = {}
    if self.query then
        row[1] = self:pill(string.format("“%s”  ✕", self.query), { primary = true, name = "clear",
            callback = function() self.query, self.found, self.page = nil, nil, 1; self:render() end })
        row[2] = hgap(16)
        row[3] = self:text(string.format("%d cuốn", #self:list()), BODY, { color = MUTED })
    else
        for i, f in ipairs(FILTERS) do
            local on = self.filter == f.id
            row[#row + 1] = self:pill(f.text, { primary = on, chip = not on, bold = on, padx = 18, name = "filter:" .. f.id,
                callback = function() self.filter, self.page = f.id, 1; self:render() end })
            if i < #FILTERS then row[#row + 1] = hgap(8) end
        end
    end
    return hgroup(row)
end

function Home:row(p, h)
    local b = Lib.book(p, true)
    if not b.known and not b.cover and not self.asked[p] then self.missing[#self.missing + 1] = p end
    local tw_h = h - 2 * px(12)
    local thumb = self:cover(b, math.floor(tw_h * 2 / 3), tw_h)
    local chevron = self:text("›", TITLE, { color = MUTED })
    local tw = self.cw - math.floor(tw_h * 2 / 3) - px(20) - chevron:getSize().w - px(16)
    local text = { self:para(b.title, TITLE, tw, { serif = "serif", lines = 2 }), vgap(4), self:text(self:status(b), SMALL, { color = MUTED }) }
    if b.status and b.status ~= "complete" then text[#text + 1] = vgap(8); text[#text + 1] = self:bar(b.percent, math.floor(tw * 0.5)) end
    local inner = self:spread(hgroup({ CenterContainer:new{ dimen = Geom:new{ w = math.floor(tw_h * 2 / 3), h = tw_h }, thumb }, hgap(20), vgroup(text) }), chevron)
    return Tap:new{ callback = function() self:openBook(p) end, name = "book:" .. p,
        LeftContainer:new{ dimen = Geom:new{ w = self.cw, h = h }, inner } }
end

-- One book of the cover grid (30/11: "ảnh to và rõ ràng hơn"): the cover, its title, how far it is read.
function Home:gridCell(p, w, ch, last)
    local b = Lib.book(p, true)
    if not b.known and not b.cover and not self.asked[p] then self.missing[#self.missing + 1] = p end
    local cv = self:cover(b, w, ch, w >= px(150))
    local cvw = cv:getSize().w -- the text starts at the cover's edge and is as wide (review 2/12)
    local title = self:para(b.title, SMALL, cvw, { serif = "serif", lines = 2 }) -- the cover's width in every column, as book apps do
    local text = { title, VerticalSpan:new{ width = math.max(0, 2 * line_h(SMALL, "serif") - title:getSize().h) }, vgap(2),
        self:text(self:status(b):gsub("^Đang đọc  ·  ", "Đang đọc "), SMALL, { color = MUTED }), vgap(4),
        -- the bar's room in every cell, so all cells are one height and the rows line up
        (b.status and b.status ~= "complete") and self:bar(b.percent, cvw) or VerticalSpan:new{ width = self:bar(0, cvw):getSize().h } }
    local parts = { VerticalSpan:new{ width = math.max(0, ch - cv:getSize().h) }, -- bottoms in line, like books on a shelf
        CenterContainer:new{ dimen = Geom:new{ w = w, h = cv:getSize().h }, cv }, vgap(6),
        hgroup({ HorizontalSpan:new{ width = math.floor((w - cvw) / 2) }, vgroup(text) }, "top") }
    return Tap:new{ callback = function() self:openBook(p) end, name = "book:" .. p,
        LeftContainer:new{ dimen = Geom:new{ w = w, h = ch + self.grid_text_h }, vgroup(parts) } }
end

function Home:pager(n)
    local pages = math.max(1, math.ceil(n / self.per_page))
    if pages <= 1 then return nil end
    local function b(t, p, name)
        return self:pill(t, { padx = 22, big = true, name = name, callback = function() self.page = math.max(1, math.min(pages, p)); self:render() end }) -- the game's size
    end
    return hgroup({ b("‹", self.page - 1, "prev"), hgap(16), self:text(string.format("%d / %d", self.page, pages), BODY, { bold = true }),
        hgap(16), b("›", self.page + 1, "next") })
end

function Home:libraryTab(avail)
    local caps = self.query and "KẾT QUẢ TÌM SÁCH" or string.format("%d CUỐN SÁCH", #self:allBooks())
    local top = vgroup({ self:text(Lib.spaced(caps), SMALL, { color = MUTED }), vgap(4), self:headline("Thư viện"), vgap(16) })
    if self.query or #self:allBooks() > 0 then -- no filters over an empty library
        top = vgroup({ top, self:fullRow(self:filters()), vgap(8) })
    end
    -- a grid of covers between the filters and the pager (kept free on every page, so the grid never moves): 3 a row
    -- when two rows of them fit, else 4 smaller ones
    local space = avail - top:getSize().h - (px(44) + px(16))
    local gap = px(16)
    self.grid_text_h = 2 * line_h(SMALL, "serif") + px(6) + px(2) -- 2 title lines: 3 shrank every cover (review 2/12)
        + self:text("Ag", SMALL):getSize().h + px(4) + px(8)
    -- two rows of covers; 3 a row when they still look like books (at least 1.25 times as tall as wide), else 4
    local rows_n = 2
    local fit = math.floor((space - gap) / 2) - self.grid_text_h
    if fit < px(110) then rows_n, fit = 1, space - self.grid_text_h end
    local cols, cw, ch
    for c = 3, 4 do
        cols, cw = c, math.floor((self.cw - (c - 1) * gap) / c)
        ch = math.min(fit, math.floor(cw * 3 / 2))
        if ch >= cw * 1.25 then break end
    end
    local bw = math.min(cw, math.floor(ch * 2 / 3)) -- a book's width at this height
    self.grid_gap = cols > 1 and math.floor((self.cw - cols * bw) / (cols - 1)) or 0 -- margin to margin, as the tabs and pager
    cw = bw
    self.per_page = cols * rows_n
    local list = self:list()
    local pages = math.max(1, math.ceil(#list / self.per_page))
    self.page = math.max(1, math.min(self.page, pages))
    local parts = { top }
    self.missing = {}
    if #list == 0 then
        local msg = self.query and { "Không tìm thấy sách nào.", string.format("Không có cuốn nào khớp “%s”. Thử gõ ít chữ hơn.", self.query) }
            or self.filter == "reading" and { "Chưa có cuốn nào đang đọc dở." }
            or self.filter == "new" and { "Cuốn nào cũng đã mở đọc rồi." }
            or self.filter == "done" and { "Chưa có cuốn nào đọc xong.", "Đọc hết một cuốn là nó hiện ở đây." }
            or { "Thư viện chưa có sách.", "Chép sách EPUB hoặc PDF vào thư mục documents, sách sẽ hiện ở đây. "
                .. "Sách mua của Amazon thì đọc bằng trình đọc Kindle." }
        parts[#parts + 1] = vgroup({ vgap(24), self:para(msg[1], TITLE, self.cw, { serif = "serif" }), -- a title, then the help (as Trang chủ's)
            msg[2] and vgap(8) or vgap(0), msg[2] and self:para(msg[2], BODY, self.cw, { color = MUTED, lines = 4 }) or vgap(0) })
        if not self.query and self.filter == "all" then -- an empty library: the way to the books folder
            parts[#parts + 1] = vgroup({ vgap(24), self:pill("Mở thư mục  ›", { primary = true, big = true, name = "open:folder", callback = function() self:onClose() end }) })
        end
        return vgroup(parts)
    end
    local first = (self.page - 1) * self.per_page
    for r = 0, rows_n - 1 do
        local row = {}
        for c = 1, cols do
            local i = first + r * cols + c
            if not list[i] then break end
            if c > 1 then row[#row + 1] = HorizontalSpan:new{ width = self.grid_gap } end -- equal gutters, margin to margin
            row[#row + 1] = self:gridCell(list[i], cw, ch, c == cols)
        end
        if #row == 0 then break end
        if r > 0 then parts[#parts + 1] = vgap(16) end
        parts[#parts + 1] = hgroup(row, "top") -- cells differ in height (a progress bar or not): tops in line
    end
    self:fetchCovers(self.missing, self:bigCover()) -- read once, as big as the "Đang đọc" cover: sharp in both places
    local body = vgroup(parts)
    local pager = self:pager(#list)
    if not pager then return body end
    return vgroup({ body, VerticalSpan:new{ width = math.max(px(16), avail - body:getSize().h - pager:getSize().h) },
        self:fullRow(RightContainer:new{ dimen = Geom:new{ w = self.cw, h = pager:getSize().h }, pager }) })
end

---- the bar and the Thêm menu ---------------------------------------------------------------------------------------
function Home:navBar()
    local items = { { "home", "Trang chủ", function() self:switch("home") end, "nav:home" },
        { "library", "Thư viện", function() self:switch("library") end, "nav:library" } }
    if self.game then items[#items + 1] = { "learn", "Học tiếng Anh", function() self:openGame() end, "nav:learn" } end
    items[#items + 1] = { "more", "Thêm", function() self:showMore() end, "nav:more" }
    local w = math.floor(self.w / #items)
    local row = {}
    for _, it in ipairs(items) do
        local on = (self.more_active and "more" or self.tab) == it[1]
        local cell = vgroup({ on and LineWidget:new{ dimen = Geom:new{ w = px(48), h = px(3) }, background = BLACK } -- the open tab, marked
                or VerticalSpan:new{ width = px(3) }, vgap(9), self:icon(on and it[1] or (it[1] .. "_off"), px(28)), vgap(4),
            self:text(it[2], NAV, { bold = on, color = on and BLACK or NAV_OFF }), vgap(8) }, "center") -- the marker on the rule
        row[#row + 1] = Tap:new{ callback = it[3], name = it[4], CenterContainer:new{ dimen = Geom:new{ w = w, h = cell:getSize().h }, cell } }
    end
    return vgroup({ self:rule(self.w), hgroup(row) })
end

-- Thêm: a small menu over the bar's right end. Tap outside it to close it.
local More = InputContainer:extend{ covers_fullscreen = false }
function More:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self.ges_events = { TapOutside = { GestureRange:new{ ges = "tap", range = self.dimen } } }
end
function More:onTapOutside()
    UIManager:close(self, "ui")
    if self.home then self.home.more_active = nil; self.home:render() end -- the bar shows the real tab again
    return true
end

function Home:showMore()
    local items = {}
    if Device.hasFrontlight and Device:hasFrontlight() then -- the light without leaving the home (the user, 2/12)
        local warm = Device.hasNaturalLight and Device:hasNaturalLight()
        items[1] = { "light", warm and "Độ sáng & ánh sáng ấm" or "Độ sáng", function() self:showLight() end, "more:light" }
    end
    items[#items + 1] = { "night", Screen.night_mode and "Tắt chế độ tối" or "Bật chế độ tối", function() self:toggleNight() end, "more:night" }
    items[#items + 1] = { "history", "Lịch sử đọc", function() self:showHistory() end, "more:history" }
    if self.updater then items[#items + 1] = { "update", "Cập nhật phần mềm", function() self:checkUpdate() end, "more:update" } end
    items[#items + 1] = { "settings", "Cài đặt KOReader", function() self:showMenu() end, "more:settings" }
    items[#items + 1] = { "folder", "Thư mục sách (KOReader)", function() self:onClose() end, "more:folder" } -- last: the one that leaves
    local w = self.cw -- a sheet as wide as the page, over the bar (review 2/12)
    local menu = FrameContainer:new{ bordersize = Size.border.thin, color = OUTLINE, radius = px(12), padding = px(8), -- as the cards (review 8)
        background = WHITE, VerticalGroup:new{ align = "left" } }
    local popup = More:new{ home = self }
    self.more_active = true -- the bar shows Thêm as the current tab while the sheet is open
    self:render()
    for i, it in ipairs(items) do
        local cell = hgroup({ self:icon(it[1], px(24)), hgap(16), self:text(it[2], PILL) })
        menu[1][#menu[1] + 1] = Tap:new{ name = it[4], callback = function()
            self.more_active = nil
            UIManager:close(popup, "ui")
            self:render() -- the bar shows the real tab again, under what opens now
            local ok = pcall(it[3])
            if not ok then self:onClose() end -- whatever goes wrong, the way out still works
        end,
            LeftContainer:new{ dimen = Geom:new{ w = w - 2 * (px(8) + Size.border.thin), h = px(56) }, hgroup({ hgap(8), cell }) } }
        if i < #items then menu[1][#menu[1] + 1] = self:rule(w - 2 * (px(8) + Size.border.thin)) end
    end
    -- a page of its own over the tab, the bar below it showing Thêm (review 7: a sheet cut the lines it covered)
    local page = FrameContainer:new{ width = self.w, height = self.h - (self.nav_h or px(80)), padding = 0, bordersize = 0,
        background = WHITE, padding_left = self.m, vgroup({ vgap(24), self:text(Lib.spaced("THÊM"), SMALL, { color = MUTED }), vgap(4),
            self:headline("Tiện ích"), -- what the page holds, not the tab's name; search and ✕ as on every tab (review 2/12)
            vgap(16), menu }) }
    local over = OverlapGroup:new{ dimen = Geom:new{ w = self.w, h = self.h } }
    over[1] = page
    popup[1] = over
    self.more = popup
    UIManager:show(popup, "partial")
end

---- the screen ------------------------------------------------------------------------------------------------------
-- The whole screen. Returns the spare height (< 0: it doesn't fit).
function Home:render()
    local nav = self:navBar()
    self.nav_h = nav:getSize().h
    local avail = self.h - px(24) - px(16) - self.nav_h
    local tab = self.tab == "library" and self:libraryTab(avail) or self:homeTab(avail)
    local body = vgroup({ vgap(24), tab })
    local free = self.h - body:getSize().h - self.nav_h
    local page = vgroup({ FrameContainer:new{ bordersize = 0, padding = 0, padding_left = self.m, padding_right = self.m, body },
        VerticalSpan:new{ width = math.max(0, free) }, nav })
    self[1] = FrameContainer:new{ width = self.w, height = self.h, padding = 0, bordersize = 0, background = WHITE, page }
    if self.shown then UIManager:setDirty(self, "partial") end -- REAGL, as a book's page; KOReader's count flashes (user 2/12)
    self.free = free
    return free
end

function Home:switch(tab)
    if self.tab == tab then return end
    self.tab, self.page = tab, 1
    self:render()
end

---- actions -------------------------------------------------------------------------------------------------------
function Home:refresh()
    self:load()
    self:render()
end

function Home:onSwipe(_, ges)
    local d = ges and ges.direction
    if d == "south" and ges.pos and ges.pos.y < self.h * 0.15 then -- from the top edge down: the light, as on the Kindle (user 2/12)
        self:showLight()
        return true
    end
    if self.tab ~= "library" or (d ~= "west" and d ~= "east") then return false end
    local pages = math.max(1, math.ceil(#self:list() / self.per_page))
    local p = self.page + (d == "west" and 1 or -1)
    if p >= 1 and p <= pages then self.page = p; self:render() end
    return true
end

function Home:askSearch()
    local dlg
    dlg = InputDialog:new{
        title = "Tìm sách", input = self.query or "", input_hint = "Tên sách hoặc tác giả, gõ không dấu cũng được",
        buttons = { {
            { text = "Huỷ", id = "close", callback = function() UIManager:close(dlg) end },
            { text = "Tìm", is_enter_default = true, callback = function()
                local q = dlg:getInputText():gsub("^%s+", ""):gsub("%s+$", "")
                UIManager:close(dlg)
                self.query, self.found, self.page, self.tab = q ~= "" and q or nil, nil, 1, "library"
                self:render()
            end },
        } },
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

function Home:openBook(path)
    self:onClose()
    local f = fm()
    local ok = f and pcall(f.openFile, f, path)
    if not ok then ok = pcall(function() require("apps/reader/readerui"):showReader(path) end) end
    if not ok then say("Không mở được cuốn sách này.") end
end

function Home:openGame()
    local g = self.game
    if not (g and g.onVocabQuestOpen) then return say("Chưa cài game Hành Trình Tiếng Anh.") end
    -- the game tells when it has closed: the numbers then (no checking every 2 s while it is open: battery)
    if not pcall(g.onVocabQuestOpen, g, function() if not self.closed then self:refresh() end end) then
        say("Chưa mở được game, thử lại nhé.")
    end
end

-- KOReader's history and menu open over the home: closing them comes back here, not to the file browser (the user,
-- 2/12: "đá ra ngoài hết"). A book picked from the history opens as from the home (onShowingReader closes it).
function Home:showHistory()
    local f = fm()
    if f and f.history and f.history.onShowHist then pcall(f.history.onShowHist, f.history) end
end

function Home:showMenu()
    local f = fm()
    if f and f.menu and f.menu.onShowMenu then pcall(f.menu.onShowMenu, f.menu) end
end

-- KOReader's night mode, as its own menu does it (DeviceListener: the screen inverted, the setting kept), then the home
-- drawn again for it (its game picture has a night copy).
function Home:toggleNight()
    local ok, Event = pcall(require, "ui/event")
    if not (ok and pcall(function() UIManager:broadcastEvent(Event:new("ToggleNightMode")) end)) then
        return say("Chưa đổi được chế độ tối.")
    end
    self:render()
    UIManager:setDirty("all", "full")
end

-- KOReader's light dialog (brightness, and warmth on the Paperwhite 5) over the home.
function Home:showLight()
    local ok, FL = pcall(require, "ui/widget/frontlightwidget")
    if ok and FL and pcall(function() UIManager:show(FL:new{}) end) then return end
    local oke, Event = pcall(require, "ui/event") -- older KOReader: the device listener shows it
    if not (oke and pcall(function() UIManager:broadcastEvent(Event:new("ShowFlDialog")) end)) then say("Chưa mở được chỉnh độ sáng.") end
end

function Home:checkUpdate()
    local u = self.updater
    if u and u.check then self:whenBackOnTop(); pcall(u.check, u) end
end

-- After the game (or an update check) closes, this screen is on top again: refresh its numbers then.
function Home:whenBackOnTop()
    if self.watching or not UIManager.getTopmostVisibleWidget then return end
    self.watching = true
    local tries = 0 -- the update's dialogs: every 3 s, for 5 minutes at most (battery)
    local function check()
        tries = tries + 1
        if self.closed or tries > 100 then self.watching = false return end
        if UIManager:getTopmostVisibleWidget() == self then
            self.watching = false
            return self:refresh()
        end
        UIManager:scheduleIn(3, check)
    end
    UIManager:scheduleIn(3, check)
end

-- Covers coverbrowser hasn't read yet: read them in the background, then show them (each book is asked once).
function Home:bigCover()
    local cw = math.floor(self.cw * 0.55)
    return cw, math.floor(cw * 3 / 2)
end

function Home:fetchCovers(paths, w, h) -- a new extraction replaces a too small thumbnail (INSERT OR REPLACE)
    if #paths == 0 or not UIManager.getTopmostVisibleWidget then return end
    for _, p in ipairs(paths) do self.asked[p] = true end
    if not Lib.fetch_covers(paths, w, h) then return end
    local bim, tries = Lib.bim(), 0
    local function check()
        tries = tries + 1
        if self.closed or tries > 60 then return end
        local ok, busy = pcall(bim.isExtractingInBackground, bim)
        if ok and busy then return UIManager:scheduleIn(1, check) end
        if UIManager:getTopmostVisibleWidget() == self then self:render() end
    end
    UIManager:scheduleIn(1, check)
end

function Home:onShowingReader() -- a book is opening (from here or the history): this screen goes
    self.closed = true
    if self.more then UIManager:close(self.more) end
    UIManager:close(self)
end

function Home:onClose()
    if self.closed then return true end
    self.closed = true
    if self.more then UIManager:close(self.more, "ui") end
    UIManager:close(self, "ui")
    return true
end

function Home:onCloseWidget() self.closed = true end

return Home
