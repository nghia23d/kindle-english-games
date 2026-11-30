-- Luyện đọc: short IELTS/TOEFL-style reading passages (vq_reading.lua), each with 5 questions (True/False/Not Given,
-- main idea, which paragraph, completion, paraphrase, word in context), every answer explained with its evidence, and
-- the Vietnamese translation at the end. Progress: st.reading[id] = { best, n, d }.
local C = require("vq_ui_common")
local Blitbuffer = C.Blitbuffer
local FrameContainer = C.FrameContainer
local HorizontalGroup = C.HorizontalGroup
local InfoMessage = C.InfoMessage
local Size = C.Size
local UIManager = C.UIManager
local L = C.L
local Streak = C.Streak
local GRAY = C.GRAY
local px = C.px
local thousands = C.thousands
local answer_fonts = C.answer_fonts
local Tap = C.Tap
local Journey = C.Journey

local R = {}

-- The next passage to read: the first one not read yet, in order (B1 first), else the one with the lowest score.
function R.next(st, list)
    local done = st.reading or {}
    local worst
    for _, r in ipairs(list) do
        local s = done[r.id]
        if not s then return r end
        if not worst or s.best / s.n < done[worst.id].best / done[worst.id].n then worst = r end
    end
    return worst
end

-- Store a finished passage; the best score stays.
function R.finish(st, r, right, total, today)
    st.reading = st.reading or {}
    local s = st.reading[r.id]
    if not s or right >= s.best then st.reading[r.id] = { best = right, n = total, d = today } else s.d = today end
end

local LEVEL_VI = { B1 = "B1", B2 = "B2", ["B2+"] = "B2+ (IELTS 6–6.5)", C1 = "C1" }

-- The list: each passage with its level and topic, ✓ and the best score once read; the next one suggested on top.
function Journey:showReading(page)
    local list = self.R or {}
    if #list == 0 then return UIManager:show(InfoMessage:new{ text = "Chưa có bài đọc.", timeout = 3 }) end
    local done = self.st.reading or {}
    local per = 6
    local pages = math.max(1, math.ceil(#list / per))
    local nxt = R.next(self.st, list)
    if not page then -- the page of the suggested passage
        for i, r in ipairs(list) do if r == nxt then page = math.ceil(i / per) end end
    end
    page = math.max(1, math.min(page or 1, pages))
    local rows = {}
    for i = (page - 1) * per + 1, math.min(#list, page * per) do
        local r = list[i]
        local s = done[r.id]
        table.insert(rows, { rich = true, font_size = 18,
            text = string.format("%s   *%s*  ·  %s  ·  %s", s and string.format("✓ %d/%d", s.best, s.n) or (r == nxt and "●" or "○"),
                r.title, r.level, r.topic),
            callback = function() self:startReading(r) end })
    end
    local read = 0
    for _ in pairs(done) do read = read + 1 end
    local function go(label, p) return { text = label, font_size = 19, callback = function() if p ~= page then self:showReading(p) end end } end
    local top = {}
    if #(self.MK or {}) > 0 then -- Bài luyện | Đề thi thử
        top = { self:tabs({ { text = "Bài luyện", active = true, callback = function() end }, { text = "Đề thi thử", callback = function() self:showMocks() end } }, 46, 17) }
    end
    self:render("Luyện đọc", string.format("Đã đọc %d/%d bài  ·  trang %d/%d", read, #list, page, pages), function() self:showHome() end, {
        top[1] or self:gap(0),
        self:card({ self:text("Bài ngắn kiểu IELTS/TOEFL: đọc lướt tìm ý, tìm chi tiết, đoán nghĩa từ. Mỗi bài 5 câu, câu nào cũng có "
            .. "giải thích và dẫn chứng; cuối bài có bản dịch.", 16, { color = GRAY }) }),
        self:list(rows, 64),
    }, self:buttons({ go("‹  Trước", math.max(1, page - 1)), go("Sau  ›", math.min(pages, page + 1)),
        { text = "Đọc bài tiếp  ›", font_size = 19, primary = true, callback = function() self:startReading(nxt) end } }, 3, 56))
end

function Journey:startReading(r)
    local today = L.day()
    L.touch(self.st, today)
    Streak.touch()
    self.read = { r = r, i = 0, right = 0, total = 0, xp0 = self.st.xp }
    self:readPassage()
end

-- The passage on one screen, paragraphs lettered A, B, C…; from a question, back to it.
function Journey:readPassage(back)
    local f = self.read
    local r = f.r
    local function screen(size)
        local body = {
            self:text(string.format("%s  ·  %s", LEVEL_VI[r.level] or r.level, r.topic), 14, { color = GRAY }),
            self:gap(4),
            self:text(r.title, 24, { bold = true, serif = true }),
        }
        for k, para in ipairs(r.paras) do
            table.insert(body, self:gap(10))
            table.insert(body, self:rich(string.format("*%s*   %s", string.char(64 + k), para), size, nil, { serif = true }))
        end
        local bottom = self:buttons({
            { text = "Từ khó", font_size = 19, callback = self:unlocked(function()
                local t = {}
                for _, g in ipairs(r.glossary or {}) do t[#t + 1] = g.w .. " = " .. g.vi end
                UIManager:show(InfoMessage:new{ text = "Từ khó trong bài:\n\n" .. table.concat(t, "\n") })
            end) },
            back and { text = "‹  Quay lại câu hỏi", font_size = 19, primary = true, callback = self:unlocked(function() self:readQuestion() end) }
                or { text = "Làm câu hỏi  ›", font_size = 20, primary = true, callback = self:unlocked(function() self:readQuestion(1) end) },
        }, 2, 60)
        self.pending_lookup = r.title .. " " .. table.concat(r.paras, " ") -- hold: look up its words
        return self:render("Luyện đọc", back and string.format("Câu %d/%d", f.i, #r.qs) or "Đọc kỹ rồi làm 5 câu hỏi",
            function() self:quitReading() end, { self:card(body) }, bottom)
    end
    for size = 18, 15, -1 do -- the largest size at which the passage fits
        if screen(size) >= 0 or size == 15 then break end
    end
    self:lockTaps(0.4)
end

function Journey:quitReading()
    if self.read and self.read.i > #self.read.r.qs then self.read = nil; return self:showHome() end
    UIManager:show(C.ConfirmBox:new{ text = "Dừng bài đọc?\nLần sau sẽ làm lại từ đầu.", ok_text = "Dừng", cancel_text = "Tiếp tục",
        ok_callback = function() self.read = nil; self:showHome() end })
end

-- One question: its kind and number, "Xem bài đọc" to look back, the options (TRUE / FALSE / NOT GIVEN in one row).
function Journey:readQuestion(i)
    local f = self.read
    if i then f.i = i end
    local q = f.r.qs[f.i]
    if not q then return self:finishReading() end
    local back = self:chip("Xem bài đọc  ›", 15)
    local head = HorizontalGroup:new{ align = "center",
        self:text(string.format("Câu %d/%d  ·  %s", f.i, #f.r.qs, q.kind), 15, { color = GRAY, width = self.inner_w - back:getSize().w }),
        Tap:new{ callback = function() if not self.answer_lock then self:readPassage(true) end end, back },
    }
    local labels, rows = {}, {}
    local tfng = #q.options == 3
    for n, opt in ipairs(q.options) do labels[n] = tfng and opt or (string.char(64 + n) .. ".  " .. opt) end
    local per_row = tfng and 3 or 2
    local fsizes = answer_fonts(self, labels, 20, 18)
    if not tfng then -- an option too long for two lines in half the width (a whole sentence): one option per row
        local maxw = math.floor((self.card_w - px(10)) / 2) - 2 * px(14)
        for _, l in ipairs(labels) do
            if C.TextWidget:new{ text = l, face = C.Font:getFace("cfont", 18) }:getSize().w > 1.8 * maxw then per_row = 1 end
        end
    end
    for n in ipairs(q.options) do
        rows[n] = { text = labels[n], align = not tfng and "left" or nil, font_size = per_row == 1 and 18 or (tfng and 19 or fsizes[n]),
            font_bold = tfng, callback = self:unlocked(function() self:readAnswer(n) end) }
    end
    self.pending_lookup = q.q .. " " .. table.concat(q.options, " ") -- hold: look up its words
    self:render("Luyện đọc", f.r.title, function() self:quitReading() end, {
        self:card({ head, self:gap(10), self:text(q.q, #q.q > 160 and 20 or 22, { serif = true }) }),
    }, self:buttons(rows, per_row, per_row == 1 and 64 or 78))
    self:lockTaps()
end

function Journey:readAnswer(n)
    local f, st = self.read, self.st
    local q = f.r.qs[f.i]
    local ok = n == q.answer
    f.total, f.right = f.total + 1, f.right + (ok and 1 or 0)
    st.xp = st.xp + (ok and L.XP.right or L.XP.wrong)
    st.answers, st.rights = (st.answers or 0) + 1, (st.rights or 0) + (ok and 1 or 0)
    self:saveSoon()
    self:readExplain(n)
end

-- Every answer explained: the verdict, the evidence from the passage in a light box, then why (and the other options).
function Journey:readExplain(n)
    local f = self.read
    local q = f.r.qs[f.i]
    local ok = n == q.answer
    local why = (q.explain or ""):gsub("\nDẫn chứng:[^\n]*", "")
    local last = f.i >= #f.r.qs
    local function screen(tight) -- a long one: 1 without the repeated question, 2 smaller text, 3 without the evidence (it is in the passage)
        local size, g = tight >= 2 and 16 or 17, tight >= 2 and 8 or 12
        local body = {
            self:verdict(ok and "✓  Đúng rồi!" or "✗  Chưa đúng",
                not ok and ("Bạn chọn: " .. q.options[n] .. "   ·   Đáp án: " .. q.options[q.answer]) or ("Đáp án: " .. q.options[q.answer])),
            self:gap(g), self:rule(),
        }
        if tight < 1 then
            table.insert(body, self:gap(g))
            table.insert(body, self:text(q.q, 18, { bold = true, serif = true }))
        end
        if q.evidence and q.evidence ~= "" and tight < 3 then
            table.insert(body, self:gap(10))
            table.insert(body, FrameContainer:new{ bordersize = 0, radius = px(10), padding = px(10), background = Blitbuffer.COLOR_GRAY_E,
                C.vgroup({ self:text("Dẫn chứng trong bài", 13, { bold = true, color = GRAY, width = self.inner_w - 2 * px(10), bg = Blitbuffer.COLOR_GRAY_E }), self:gap(2),
                    self:text("“" .. q.evidence .. "”", size, { width = self.inner_w - 2 * px(10), serif = true, bg = Blitbuffer.COLOR_GRAY_E }) }) })
        end
        table.insert(body, self:gap(g))
        table.insert(body, self:sections(why .. ((q.more or "") ~= "" and ("\n" .. q.more) or ""), size))
        self.pending_lookup = q.q .. " " .. (q.evidence or "") .. " " .. table.concat(q.options, " ") -- hold: look up its words
        return self:render("Luyện đọc", string.format("Câu %d/%d", f.i, #f.r.qs), function() self:quitReading() end, { self:card(body) },
            self:buttons({
                { text = "Xem bài đọc", font_size = 19, callback = self:unlocked(function() self:readPassage(true) end) },
                { text = last and "Xem kết quả  ›" or "Câu tiếp  ›", font_size = 20, primary = true,
                    callback = self:unlocked(function() self:readQuestion(f.i + 1) end) },
            }, 2, 60))
    end
    for tight = 0, 3 do if screen(tight) >= 0 then break end end
    self:lockTaps()
end

function Journey:finishReading()
    local f, st = self.read, self.st
    local today = L.day()
    f.i = #f.r.qs + 1
    R.finish(st, f.r, f.right, f.total, today)
    L.today_rec(st, today).read = true
    self:save()
    local nxt = R.next(st, self.R)
    local note = f.right == f.total and "Đúng hết! Đọc lại bản dịch để học cách diễn đạt."
        or f.right >= f.total - 1 and "Tốt lắm! Xem lại câu sai và bản dịch nhé."
        or "Đọc bản dịch, rồi đọc lại bài tiếng Anh một lần nữa: lần sau sẽ dễ hơn."
    self:render("Kết quả bài đọc", f.r.title, function() self.read = nil; self:showHome() end, {
        self:stats({ { string.format("%d/%d", f.right, f.total), "câu đúng" }, { "+" .. thousands(st.xp - f.xp0), "điểm" },
            { tostring((Streak.current())), "ngày liên tiếp" } }),
        self:card({ self:text(note, 18, { align = "center" }) }),
    }, self:buttons({
        { text = "Xem bản dịch", font_size = 19, callback = self:unlocked(function() self:readTranslation() end) },
        { text = "Bài tiếp  ›", font_size = 20, primary = true, callback = self:unlocked(function() self:startReading(nxt) end) },
        { text = "Về trang chính", font_size = 19, callback = self:unlocked(function() self.read = nil; self:showHome() end) },
    }, 2, 60), "flashui")
    self:lockTaps(0.8)
end

-- The Vietnamese translation, paragraph by paragraph (after the questions, so it doesn't give answers away).
function Journey:readTranslation()
    local r = self.read.r
    local function screen(size)
        local body = { self:text(r.title, 20, { bold = true }) }
        for k, vi in ipairs(r.vi or {}) do
            table.insert(body, self:gap(10))
            table.insert(body, self:rich(string.format("*%s*   %s", string.char(64 + k), vi), size))
        end
        self.pending_lookup = table.concat(r.paras, " ") -- hold: look up its words
        return self:render("Bản dịch", r.title, function() self:finishReading() end, { self:card(body) },
            self:buttons({ { text = "‹  Quay lại kết quả", font_size = 19, callback = self:unlocked(function() self:finishReading() end) } }, 1, 58))
    end
    for size = 18, 15, -1 do
        if screen(size) >= 0 or size == 15 then break end
    end
end

return R
