-- Đề thi thử: IELTS Academic Reading mock tests (data: vq_mock.lua, built by build_mock.py): 3 long
-- passages over several pages, 40 questions, 60 minutes, no answers shown until the end; then a band estimate and a
-- review of every question with its evidence. Progress: st.mock[id] = { best (band), n, last (right answers) }.
local C = require("vq_ui_common")
local UIManager = require("ui/uimanager")
local InfoMessage = require("ui/widget/infomessage")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local FrameContainer = require("ui/widget/container/framecontainer")
local Blitbuffer = require("ffi/blitbuffer")
local Journey = C.Journey
local GRAY = C.GRAY
local Tap = C.Tap
local px = C.px

local M = {}
M.MINUTES = 60

-- IELTS Academic Reading: right answers (of 40) to band
local BANDS = { { 39, 9 }, { 37, 8.5 }, { 35, 8 }, { 33, 7.5 }, { 30, 7 }, { 27, 6.5 }, { 23, 6 }, { 19, 5.5 }, { 15, 5 },
    { 13, 4.5 }, { 10, 4 }, { 8, 3.5 }, { 6, 3 }, { 4, 2.5 } }
function M.band(right)
    for _, b in ipairs(BANDS) do if right >= b[1] then return b[2] end end
    return 2
end
local function band_s(b) return (b % 1 == 0) and string.format("%d.0", b) or string.format("%.1f", b) end

-- The tests: each with its best band; a short line on what a mock test is.
function Journey:showMocks()
    local T, done = self.MK or {}, self.st.mock or {}
    local rows = {}
    for _, t in ipairs(T) do
        local topics = {}
        for _, p in ipairs(t.passages) do topics[#topics + 1] = p.topic end
        local s = done[t.id]
        rows[#rows + 1] = { title = t.title, text = t.title, sub = table.concat(topics, "  ·  "),
            right = s and ("band " .. band_s(s.best)) or "chưa làm", callback = function() self:startMock(t) end }
    end
    if #rows == 0 then rows[1] = { text = "Chưa có đề thi thử.", font_size = 19, callback = function() end } end
    self:render("Luyện đọc", "Đề thi thử IELTS Reading", function() self:showHome() end, {
        self:tabs({ { text = "Bài luyện", callback = function() self:showReading() end }, { text = "Đề thi thử", active = true, callback = function() end } }, 46, 17),
        self:card({ self:text("Như đề thật: 3 bài dài, 40 câu, 60 phút. Làm xong mới xem đáp án, có điểm band ước lượng và "
            .. "giải thích từng câu. Giữ ngón tay trên màn hình để tra từ.", 16, { color = GRAY }) }),
        self:list(rows, 64),
    })
end

function Journey:startMock(t)
    C.L.touch(self.st, C.L.day())
    self.mock = { t = t, p = 1, page = 1, ans = {}, start = os.time(), pages = {} }
    self:mockPassage()
end

-- Minutes left; 0 once the time is up (the test is then handed in at the next tap).
function Journey:mockLeft()
    return math.max(0, M.MINUTES * 60 - (os.time() - self.mock.start))
end

local function qnum(t, p, i) -- the question's number in the test (1–40)
    local n = i
    for k = 1, p - 1 do n = n + #t.passages[k].qs end
    return n
end

-- A passage over as many pages as it needs, each page filled: a page holds runs of sentences { k (paragraph), text,
-- first (the paragraph starts here: its letter) }; a long paragraph goes on over the next page ("tiếp"). Pages are
-- measured once, the first time the passage is shown.
function Journey:mockPassage(page)
    local m = self.mock
    if self:mockLeft() == 0 then return self:finishMock(true) end
    local p = m.t.passages[m.p]
    m.page = page or m.page or 1
    local SIZE = 17
    local function seg(r) return self:rich(string.format("*%s*   %s", string.char(64 + r.k) .. (r.first and "" or " (tiếp)"), r.text), SIZE, nil, { serif = true }) end
    local function screen(runs, pg, n)
        local body = { self:text(string.format("Bài %d  ·  %s  ·  %s", m.p, p.level, p.topic), 14, { color = GRAY }), self:gap(4),
            self:text(p.title, 22, { bold = true, serif = true }) }
        local words = {}
        for _, r in ipairs(runs) do
            table.insert(body, self:gap(10)); table.insert(body, seg(r)); words[#words + 1] = r.text
        end
        local nav = {
            { text = "‹  Trang", font_size = 18, callback = self:unlocked(function() if pg > 1 then self:mockPassage(pg - 1) end end) },
            { text = "Trang  ›", font_size = 18, callback = self:unlocked(function() if pg < n then self:mockPassage(pg + 1) end end) },
            { text = "Câu hỏi  ›", font_size = 19, primary = true, callback = self:unlocked(function() self:mockQuestion(m.i or 1) end) },
        }
        self.pending_lookup = p.title .. " " .. table.concat(words, " ") -- hold: look up its words
        return self:render("Đề thi thử  ·  " .. m.t.title, string.format("Bài %d/%d  ·  trang %d/%d  ·  còn %d phút", m.p, #m.t.passages,
            pg, n or 1, math.ceil(self:mockLeft() / 60)), function() self:quitMock() end, { self:card(body) }, self:buttons(nav, 3, 56))
    end
    local pages = m.pages[m.p]
    if not pages then
        pages = {}
        local room = screen({}, 1, 1) -- the height left for the text on an empty page
        local cur, used = {}, 0
        local gap = self:gap(10):getSize().h
        local function close_page() if #cur > 0 then pages[#pages + 1] = cur end; cur, used = {}, 0 end
        for k, para in ipairs(p.paras) do
            local sents = {}
            for s1 in (para .. " "):gmatch("(.-[.!?][\"”']?)%s+") do sents[#sents + 1] = s1 end
            if #sents == 0 then sents = { para } end
            local i, first = 1, true
            while i <= #sents do
                local take, h = 0, 0
                for j = i, #sents do -- as many sentences of this paragraph as still fit on the page
                    local hh = seg({ k = k, first = first, text = table.concat(sents, " ", i, j) }):getSize().h + gap
                    if used + hh > room then break end
                    take, h = j - i + 1, hh
                end
                if take == 0 then
                    if #cur == 0 then take, h = 1, 0 else close_page() end -- one sentence taller than a page: alone
                end
                if take > 0 then
                    cur[#cur + 1] = { k = k, first = first, text = table.concat(sents, " ", i, i + take - 1) }
                    used, i, first = used + h, i + take, false
                end
            end
        end
        close_page()
        m.pages[m.p] = pages
    end
    m.page = math.max(1, math.min(m.page, #pages))
    screen(pages[m.page], m.page, #pages)
    self:lockTaps(0.4)
end

-- One question: tap an option to answer and go on (the choice is kept and can be changed by coming back).
function Journey:mockQuestion(i)
    local m = self.mock
    if self:mockLeft() == 0 then return self:finishMock(true) end
    local p = m.t.passages[m.p]
    m.i = math.max(1, math.min(i or m.i or 1, #p.qs))
    local q = p.qs[m.i]
    local n = qnum(m.t, m.p, m.i)
    local back = self:chip("Xem bài đọc  ›", 15)
    local head = HorizontalGroup:new{ align = "center",
        self:text(string.format("Câu %d/40  ·  %s", n, q.kind), 15, { color = GRAY, width = self.inner_w - back:getSize().w }),
        Tap:new{ callback = function() if not self.answer_lock then self:mockPassage() end end, back },
    }
    local tfng = #q.options == 3
    local labels, rows = {}, {}
    for k, opt in ipairs(q.options) do labels[k] = tfng and opt or (string.char(64 + k) .. ".  " .. opt) end
    local per_row = tfng and 3 or 2
    local fsizes = C.answer_fonts(self, labels, 20, 18)
    if not tfng then
        local maxw = math.floor((self.card_w - px(10)) / 2) - 2 * px(14)
        for _, l in ipairs(labels) do
            if C.TextWidget:new{ text = l, face = C.Font:getFace("cfont", 18) }:getSize().w > 1.8 * maxw then per_row = 1 end
        end
    end
    local chosen = m.ans[n]
    for k in ipairs(q.options) do
        rows[k] = { text = labels[k], align = not tfng and "left" or nil, font_size = per_row == 1 and 18 or (tfng and 19 or fsizes[k]),
            font_bold = tfng or chosen == k, primary = chosen == k, callback = self:unlocked(function() self:mockAnswer(k) end) }
    end
    local nav = self:buttons({
        { text = "‹  Câu trước", font_size = 17, callback = self:unlocked(function() self:mockStep(-1) end) },
        { text = n == 40 and "Nộp bài" or "Câu sau  ›", font_size = 17, callback = self:unlocked(function() self:mockStep(1) end) },
    }, 2, 48)
    self.pending_lookup = q.q .. " " .. table.concat(q.options, " ") -- hold: look up its words
    self:render("Đề thi thử  ·  " .. m.t.title, string.format("Bài %d/%d  ·  đã làm %d/40  ·  còn %d phút", m.p, #m.t.passages,
        self:mockCount(), math.ceil(self:mockLeft() / 60)), function() self:quitMock() end, {
        self:card({ head, self:gap(10), self:text(q.q, #q.q > 160 and 20 or 22, { serif = true }) }),
        nav,
    }, self:buttons(rows, per_row, per_row == 1 and 64 or 78))
    self:lockTaps()
end

function Journey:mockCount()
    local k = 0
    for _ in pairs(self.mock.ans) do k = k + 1 end
    return k
end

function Journey:mockAnswer(k)
    local m = self.mock
    m.ans[qnum(m.t, m.p, m.i)] = k
    self:mockStep(1)
end

-- The next or previous question, across passages (a new passage opens on its first page); after 40, hand it in.
function Journey:mockStep(d)
    local m = self.mock
    local p = m.t.passages[m.p]
    local i = m.i + d
    if i < 1 then
        if m.p == 1 then return self:mockQuestion(1) end
        m.p, m.page = m.p - 1, 1
        return self:mockQuestion(#m.t.passages[m.p].qs)
    end
    if i > #p.qs then
        if m.p == #m.t.passages then return self:askFinishMock() end
        m.p, m.page, m.i = m.p + 1, 1, 1
        return self:mockPassage(1)
    end
    self:mockQuestion(i)
end

function Journey:askFinishMock()
    local left = 40 - self:mockCount()
    if left == 0 then return self:finishMock() end
    UIManager:show(C.ConfirmBox:new{ text = string.format("Còn %d câu chưa làm. Nộp bài luôn?", left), ok_text = "Nộp bài",
        cancel_text = "Làm tiếp", ok_callback = function() self:finishMock() end })
end

function Journey:quitMock()
    UIManager:show(C.ConfirmBox:new{ text = "Dừng đề thi thử?\nBài làm sẽ không được lưu.", ok_text = "Dừng", cancel_text = "Làm tiếp",
        ok_callback = function() self.mock = nil; self:showMocks() end })
end

-- The result: right answers, the band, each passage's score, the time used; then the review.
function Journey:finishMock(timeout)
    local m = self.mock
    if m.done then return self:showMockResult() end
    local right, by = 0, {}
    for p, ps in ipairs(m.t.passages) do
        by[p] = 0
        for i, q in ipairs(ps.qs) do
            if m.ans[qnum(m.t, p, i)] == q.answer then right, by[p] = right + 1, by[p] + 1 end
        end
    end
    m.done, m.right, m.by, m.used = true, right, by, math.min(M.MINUTES * 60, os.time() - m.start)
    local st = self.st
    st.mock = st.mock or {}
    local s = st.mock[m.t.id] or { best = 0, n = 0 }
    local b = M.band(right)
    st.mock[m.t.id] = { best = math.max(s.best, b), n = s.n + 1, last = right }
    st.xp = st.xp + right * C.L.XP.right
    self:save()
    if timeout then UIManager:show(InfoMessage:new{ text = "Hết giờ! Bài đã được nộp.", timeout = 3 }) end
    self:showMockResult()
end

function Journey:showMockResult()
    local m = self.mock
    local b = M.band(m.right)
    local note = b >= 7 and "Rất tốt! Mức này đủ cho hầu hết yêu cầu du học."
        or b >= 6.5 and "Đạt mục tiêu 6.5. Xem lại câu sai để giữ vững nhé."
        or b >= 5.5 and "Sắp tới rồi. Xem lại từng câu sai: đọc dẫn chứng, tìm từ đã diễn đạt lại."
        or "Hãy luyện thêm bài ngắn, rồi làm lại đề này sau vài ngày."
    local rows = {}
    for p, ps in ipairs(m.t.passages) do
        rows[#rows + 1] = { title = string.format("Bài %d: %s", p, ps.title), text = ps.title, sub = ps.level .. "  ·  " .. ps.topic,
            right = string.format("%d/%d", m.by[p], #ps.qs), callback = function() self:mockReview(qnum(m.t, p, 1)) end }
    end
    self:render("Kết quả đề thi thử", m.t.title, function() self.mock = nil; self:showMocks() end, {
        self:stats({ { string.format("%d/40", m.right), "câu đúng" }, { band_s(b), "band ước lượng" },
            { string.format("%d", math.ceil(m.used / 60)), "phút" } }),
        self:card({ self:text(note, 18, { align = "center" }) }),
        self:list(rows, 64),
    }, self:buttons({
        { text = "Về danh sách đề", font_size = 19, callback = function() self.mock = nil; self:showMocks() end },
        { text = "Xem lại đáp án  ›", font_size = 19, primary = true, callback = function() self:mockReview(1) end },
    }, 2, 60), "flashui")
end

-- The review of question n (1–40): the verdict, the question, the evidence, why; previous / next.
function Journey:mockReview(n)
    local m = self.mock
    n = math.max(1, math.min(n, 40))
    local p, i = 1, n
    while i > #m.t.passages[p].qs do i = i - #m.t.passages[p].qs; p = p + 1 end
    local q = m.t.passages[p].qs[i]
    local mine = m.ans[n]
    local ok = mine == q.answer
    local why = (q.explain or ""):gsub("\nDẫn chứng:[^\n]*", "")
    local function screen(tight)
        local size = tight >= 1 and 16 or 17
        local body = {
            self:verdict(ok and "✓  Đúng" or (mine and "✗  Sai" or "○  Chưa làm"),
                (mine and not ok) and ("Bạn chọn: " .. q.options[mine] .. "   ·   Đáp án: " .. q.options[q.answer]) or ("Đáp án: " .. q.options[q.answer])),
            self:gap(10), self:rule(), self:gap(10),
            self:text(string.format("Câu %d  ·  %s", n, q.kind), 14, { color = GRAY }),
            self:text(q.q, 18, { bold = true, serif = true }),
        }
        if q.evidence ~= "" and tight < 2 then
            table.insert(body, self:gap(10))
            table.insert(body, FrameContainer:new{ bordersize = 0, radius = px(10), padding = px(10), background = Blitbuffer.COLOR_GRAY_E,
                C.vgroup({ self:text("Dẫn chứng trong bài", 13, { bold = true, color = GRAY, width = self.inner_w - 2 * px(10), bg = Blitbuffer.COLOR_GRAY_E }),
                    self:gap(2), self:text("“" .. q.evidence .. "”", size, { width = self.inner_w - 2 * px(10), serif = true, bg = Blitbuffer.COLOR_GRAY_E }) }) })
        end
        table.insert(body, self:gap(10))
        table.insert(body, self:sections(why .. ((q.more or "") ~= "" and ("\n" .. q.more) or ""), size))
        self.pending_lookup = q.q .. " " .. (q.evidence or "") .. " " .. table.concat(q.options, " ") -- hold: look up its words
        return self:render("Xem lại đáp án", string.format("%s  ·  câu %d/40", m.t.title, n), function() self:showMockResult() end,
            { self:card(body) }, self:buttons({
                { text = "‹  Câu trước", font_size = 18, callback = self:unlocked(function() self:mockReview(n - 1) end) },
                { text = "Kết quả", font_size = 18, callback = self:unlocked(function() self:showMockResult() end) },
                { text = "Câu sau  ›", font_size = 18, primary = true, callback = self:unlocked(function() self:mockReview(n + 1) end) },
            }, 3, 56))
    end
    for tight = 0, 2 do if screen(tight) >= 0 then break end end
    self:lockTaps()
end

return M
