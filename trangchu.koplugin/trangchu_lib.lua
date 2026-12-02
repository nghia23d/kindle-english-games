-- Trang chủ: the parts without widgets (books on disk and their names, what KOReader knows about a book, the English
-- game's progress, Vietnamese dates), apart from the screen so they can be tested in plain Lua.
local M = {}

-- Amazon's own formats (bought books carry DRM, KOReader can't open them; the Kindle reader does) and side files.
M.SKIP_EXT = { kfx = true, azw = true, azw4 = true, azw1 = true, ["kfx-zip"] = true, apnx = true, mbp = true, mbs = true,
    phl = true, ea = true, tal = true, partial = true, sh = true, lua = true, json = true, log = true }
-- When KOReader's DocumentRegistry is not there (tests): the formats it opens.
M.BOOK_EXT = { epub = true, pdf = true, mobi = true, azw3 = true, prc = true, fb2 = true, fbz = true, cbz = true,
    djvu = true, docx = true, rtf = true, txt = true, html = true, htm = true, odt = true, xps = true, chm = true, doc = true }
-- Folders that hold no books of the user's (a home folder set to /mnt/us would otherwise list KOReader's own files).
M.SKIP_DIR = { koreader = true, extensions = true, system = true, dictionaries = true, fonts = true, screensavers = true,
    audible = true, voice = true, kindle = true, ["$RECYCLE.BIN"] = true }
M.MAX_DEPTH, M.MAX_FILES = 4, 3000 -- shortcut: a deeper or bigger library is cut there; raise if a user has more
M.REVIEW_DAY, M.GOAL = 120, 10      -- the game's daily review cap and new-word goal (vq_logic L.REVIEW_DAY, L.GOAL)

function M.ext(path) return (path:match("%.([^./]+)$") or ""):lower() end

-- A book KOReader can open. has_provider: DocumentRegistry's check, when running in KOReader.
function M.is_book(path, has_provider)
    local name = path:match("([^/]+)$") or path
    if name:sub(1, 1) == "." or M.SKIP_EXT[M.ext(name)] or name == "My Clippings.txt" then return false end
    if has_provider then return has_provider(path) == true end
    return M.BOOK_EXT[M.ext(name)] == true
end

-- Every book under root (sub-folders up to MAX_DEPTH deep, at most MAX_FILES), in folder order.
function M.scan(root, lfs, has_provider)
    local out = {}
    local function walk(dir, depth)
        if depth > M.MAX_DEPTH or #out >= M.MAX_FILES then return end
        local ok, iter, state = pcall(lfs.dir, dir)
        if not ok or not iter then return end
        local subdirs, files = {}, {}
        for name in iter, state do
            if name ~= "." and name ~= ".." and name:sub(1, 1) ~= "." then
                local path = dir .. "/" .. name
                local mode = lfs.attributes(path, "mode")
                if mode == "directory" then
                    if not name:match("%.sdr$") and not M.SKIP_DIR[name:lower()] and not M.SKIP_DIR[name] then subdirs[#subdirs + 1] = path end
                elseif mode == "file" and M.is_book(path, has_provider) then
                    files[#files + 1] = path
                end
            end
        end
        table.sort(files)
        for _, f in ipairs(files) do
            if #out >= M.MAX_FILES then return end
            out[#out + 1] = f
        end
        table.sort(subdirs)
        for _, d in ipairs(subdirs) do walk(d, depth + 1) end
    end
    walk((root:gsub("/+$", "")), 1)
    return out
end

-- A book's name from its file: no folder, no extension, underscores as spaces.
function M.name_of(path)
    local n = (path:match("([^/]+)$") or path):gsub("%.[^.]+$", ""):gsub("_+", " "):gsub("%s+", " ")
    return (n:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Vietnamese without accents, lower case: "Đồng Tiền" -> "dong tien" (search with or without accents).
local FOLD = {}
for base, chars in pairs({ a = "aàáảãạăằắẳẵặâầấẩẫậAÀÁẢÃẠĂẰẮẲẴẶÂẦẤẨẪẬ", e = "eèéẻẽẹêềếểễệEÈÉẺẼẸÊỀẾỂỄỆ", i = "iìíỉĩịIÌÍỈĨỊ",
        o = "oòóỏõọôồốổỗộơờớởỡợOÒÓỎÕỌÔỒỐỔỖỘƠỜỚỞỠỢ", u = "uùúủũụưừứửữựUÙÚỦŨỤƯỪỨỬỮỰ", y = "yỳýỷỹỵYỲÝỶỸỴ", d = "dđDĐ" }) do
    for ch in chars:gmatch("[\1-\127\194-\244][\128-\191]*") do FOLD[ch] = base end
end
function M.fold(s)
    return (tostring(s or ""):gsub("[\1-\127\194-\244][\128-\191]*", function(ch) return FOLD[ch] or ch:lower() end))
end

-- Does any of the texts contain the query (accents and case ignored)?
function M.matches(query, ...)
    local q = M.fold(query):gsub("^%s+", ""):gsub("%s+$", "")
    if q == "" then return true end
    for i = 1, select("#", ...) do -- a text can be nil (no title known)
        local t = select(i, ...)
        if t and M.fold(t):find(q, 1, true) then return true end
    end
    return false
end

function M.sort_by_name(paths)
    local key = {}
    for _, p in ipairs(paths) do key[p] = M.fold(M.name_of(p)) end
    table.sort(paths, function(a, b) if key[a] ~= key[b] then return key[a] < key[b] end return a < b end)
    return paths
end

---- dates and the English game ------------------------------------------------------------------------------
local DAYS = { "Chủ nhật", "Thứ Hai", "Thứ Ba", "Thứ Tư", "Thứ Năm", "Thứ Sáu", "Thứ Bảy" }
function M.date_vi(t)
    local d = os.date("*t", t)
    return string.format("%s, %d tháng %d", DAYS[d.wday], d.day, d.month)
end

-- The small letterspaced line over a headline: "THỨ BẢY · 28 THÁNG 11" with thin spaces between the letters.
local DAYS_UP = { "CHỦ NHẬT", "THỨ HAI", "THỨ BA", "THỨ TƯ", "THỨ NĂM", "THỨ SÁU", "THỨ BẢY" } -- string.upper breaks Vietnamese
function M.date_caps(t)
    local d = os.date("*t", t)
    return M.spaced(string.format("%s · %d THÁNG %d", DAYS_UP[d.wday], d.day, d.month))
end
function M.spaced(s)
    local out = {}
    for ch in s:gmatch("[\1-\127\194-\244][\128-\191]*") do out[#out + 1] = ch == " " and "\u{2009}\u{2009}" or ch end
    return table.concat(out, "\u{2009}")
end

function M.greeting(t)
    local h = os.date("*t", t).hour
    return (h >= 4 and h < 11) and "Chào buổi sáng" or (h >= 11 and h < 13) and "Chào buổi trưa"
        or (h >= 13 and h < 18) and "Chào buổi chiều" or "Chào buổi tối"
end

-- The games' study day: it starts at 4:00 (same as vq_streak S.day and vq_logic L.day).
function M.day(t)
    local d = os.date("*t", (t or os.time()) - 4 * 3600)
    return math.floor(os.time{ year = d.year, month = d.month, day = d.day, hour = 12 } / 86400)
end

-- Days in a row of English study (G_reader_settings "english_streak", written by the game), 0 once broken.
function M.streak(rec, t)
    if type(rec) ~= "table" or type(rec.last) ~= "number" or rec.last < M.day(t) - 1 then return 0 end
    return tonumber(rec.streak) or 0
end

-- Today's progress from the game's saved state (vocabquest.lua "state"): words learned in all, new words today and
-- the day's goal, words due for review (up to the game's daily cap).
function M.game_status(st, t)
    if type(st) ~= "table" or type(st.words) ~= "table" then return nil end
    local today, total, due = M.day(t), 0, 0
    for _, s in pairs(st.words) do
        total = total + 1
        if type(s) == "table" and type(s.d) == "number" and s.d <= today then due = due + 1 end
    end
    local td = (type(st.today) == "table" and st.today.day == today) and st.today or {}
    return { total = total, due = math.min(due, M.REVIEW_DAY), learned = tonumber(td.learned) or 0,
        goal = tonumber(td.goal) or M.GOAL, done = td.done == true }
end

function M.game_line(gs)
    if not gs or gs.total == 0 then return "Mỗi ngày 10 từ mới và ôn từ cũ." end -- one line: the streak goes under it
    if gs.done or (gs.learned >= gs.goal and gs.due == 0) then
        return string.format("Xong mục tiêu hôm nay  ·  đã học %d từ", gs.total)
    end
    local line = gs.learned >= gs.goal and string.format("Đủ %d từ mới hôm nay", gs.learned)
        or string.format("Hôm nay %d/%d từ mới", gs.learned, gs.goal)
    return gs.due > 0 and (line .. string.format("  ·  %d từ cần ôn", gs.due)) or line
end

---- what KOReader knows about a book ---------------------------------------------------------------------------
-- A book's description as plain text: its HTML tags and common entities gone, the first 80 words at most (only a few
-- lines are shown), nil when empty.
function M.plain(html)
    local t = html:gsub("<[^>]+>", " "):gsub("&nbsp;", " "):gsub("&amp;", "&"):gsub("&quot;", '"'):gsub("&#39;", "'")
        :gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("%s+", " ")
    local words = {}
    for w in t:gmatch("%S+") do words[#words + 1] = w; if #words >= 80 then break end end
    return #words > 0 and table.concat(words, " ") or nil
end

-- coverbrowser's database of titles, authors and covers (only when that plugin is enabled).
function M.bim()
    if M._bim == nil then
        local ok, bim = pcall(require, "bookinfomanager")
        M._bim = ok and type(bim) == "table" and bim or false
    end
    return M._bim or nil
end

-- { path, title, authors, percent (0..1) or nil, status ("reading", "complete", "abandoned"; nil = never opened),
-- pages or nil, cover (a blitbuffer) or nil, known (coverbrowser has looked at it) }. Every source is optional.
function M.book(path, with_cover)
    local b = { path = path, title = M.name_of(path) }
    local bim = M.bim()
    if bim then
        local ok, bi = pcall(bim.getBookInfo, bim, path, with_cover)
        if ok and type(bi) == "table" then
            if type(bi.title) == "string" and bi.title ~= "" then b.title = bi.title end
            if type(bi.authors) == "string" and bi.authors ~= "" then b.authors = bi.authors:gsub("\n", ", ") end
            if with_cover and bi.has_cover and not bi.ignore_cover then b.cover = bi.cover_bb end
            b.known = bi.cover_fetched == "Y"
            b.bi = bi
            if type(bi.description) == "string" then b.description = M.plain(bi.description) end
        end
    end
    local ok, BL = pcall(require, "ui/widget/booklist")
    if ok and type(BL) == "table" and BL.getBookInfo then
        local ok2, info = pcall(BL.getBookInfo, path)
        if ok2 and type(info) == "table" and info.been_opened then
            b.percent, b.status, b.pages = tonumber(info.percent_finished), info.status, tonumber(info.pages)
            if not b.authors or b.title == M.name_of(path) then -- no coverbrowser: the book's own settings know its title
                local ok3, ds = pcall(BL.getDocSettings, path)
                local props = ok3 and ds and ds.readSetting and ds:readSetting("doc_props")
                if type(props) == "table" then
                    if type(props.title) == "string" and props.title ~= "" then b.title = props.title end
                    if not b.authors and type(props.authors) == "string" and props.authors ~= "" then b.authors = props.authors:gsub("\n", ", ") end
                end
            end
        end
    end
    return b
end

-- Is the cached cover smaller than w x h? (coverbrowser keeps one thumbnail per book, as big as its first request:
-- a list's tiny one, scaled up for a big cover, looks blurred.)
function M.cover_too_small(b, w, h)
    local bim = M.bim()
    if not (bim and b.cover and b.bi and bim.isCachedCoverInvalid) then return false end
    local ok, bad = pcall(bim.isCachedCoverInvalid, b.bi, { max_cover_w = w, max_cover_h = h })
    return ok and bad == true
end

-- Ask coverbrowser to read the covers of books it hasn't seen (in the background). Returns true if it started.
function M.fetch_covers(paths, w, h)
    local bim = M.bim()
    if not bim or #paths == 0 then return false end
    local todo = {}
    for _, p in ipairs(paths) do
        todo[#todo + 1] = { filepath = p, cover_specs = { max_cover_w = w, max_cover_h = h } }
    end
    local ok, started = pcall(bim.extractInBackground, bim, todo)
    return ok and started ~= false
end

-- The books opened lately, newest first (KOReader's history), only the ones still on the Kindle.
function M.recent(lfs)
    local ok, RH = pcall(require, "readhistory")
    if not ok or type(RH) ~= "table" then return {} end
    if RH.reload then pcall(RH.reload, RH) end
    local out, seen, times = {}, {}, {}
    for _, h in ipairs(RH.hist or {}) do
        local f = h.file
        if type(f) == "string" and not seen[f] and h.select_enabled ~= false and not M.SKIP_EXT[M.ext(f)]
            and lfs.attributes(f, "mode") == "file" then
            seen[f] = true
            out[#out + 1] = f
            times[f] = tonumber(h.time) -- when it was last opened (os.time), for "đọc lần cuối"
        end
    end
    return out, times
end

return M
