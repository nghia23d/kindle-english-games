-- Hành Trình Tiếng Anh: Mẫu câu (grammar patterns). Each pattern is a one-screen lesson, a warm-up on its easiest
-- questions (a miss costs no heart, every answer is explained), then a fight with its boss; won patterns come back as
-- short refights (L.GRAMMAR_GAPS). The patterns and questions are in vq_grammar.lua (build_grammar.py).
local C = require("vq_ui_common")
local ConfirmBox = C.ConfirmBox
local HorizontalGroup = C.HorizontalGroup
local InfoMessage = C.InfoMessage
local Size = C.Size
local UIManager = C.UIManager
local L = C.L
local Streak = C.Streak
local GRAY = C.GRAY
local px = C.px
local thousands = C.thousands
local stars = C.stars
local answer_fonts = C.answer_fonts
local Tap = C.Tap
local Journey = C.Journey

-- Sổ tay, section MẪU CÂU: every pattern in journey order, with its stars, or the chặng that opens it.
function Journey:showPatterns(page)
    local G, g = self.G or {}, self.st.grammar or {}
    local today = L.day()
    local per = 7
    local pages = math.max(1, math.ceil(#G / per))
    page = math.max(1, math.min(page or 1, pages))
    local rows = {}
    for i = (page - 1) * per + 1, math.min(#G, page * per) do
        local p = G[i]
        local s = g[p.id] or {}
        local open = L.pattern_open(self.st, self.maps, p)
        local text
        if not open then
            text = string.format("○   %s  ·  mở khóa sau chặng %d", p.name, p.after)
        elseif (s.stars or 0) > 0 then
            text = string.format("%s   %s%s", stars(s.stars), p.name, s.d and s.d <= today and "  ·  đến hạn ôn" or "")
        else
            text = string.format("●   %s  ·  %s", p.name, (s.tries or 0) > 0 and "đánh lại" or "mới")
        end
        table.insert(rows, { text = text, align = "left", font_size = 19, callback = function()
            if open then return self:showLesson(p) end
            UIManager:show(InfoMessage:new{ text = string.format("Thắng boss chặng %d để mở mẫu câu này nhé!", p.after), timeout = 3 })
        end })
    end
    if #rows == 0 then table.insert(rows, { text = "Chưa có mẫu câu nào.", font_size = 19, callback = function() end }) end
    local top = {
        { text = "TỪ VỰNG", callback = function() self:showNotebook(1) end },
        { text = "[ MẪU CÂU ]", callback = function() self:showPatterns(page) end },
    }
    local function go(label, p) return { text = label, font_size = 19, callback = function() if p ~= page then self:showPatterns(p) end end } end
    local won = 0
    for _, p in ipairs(G) do if ((g[p.id] or {}).stars or 0) > 0 then won = won + 1 end end
    self:render(string.format("Sổ tay  ·  Mẫu câu đã thắng: %d/%d", won, #G), string.format("Trang %d/%d  ·  bạn đang ở chặng %d  ·  cứ 6 chặng mở 1 mẫu mới", page, pages, L.current(self.st, self.maps)),
        function() self:showHome() end, { self:buttons(top, 2, 52), self:buttons(rows, 1, 56) },
        self:buttons({ go("◀  TRƯỚC", math.max(1, page - 1)), go("SAU  ▶", math.min(pages, page + 1)),
            { text = "VỀ TRANG CHÍNH", font_size = 19, callback = function() self:showHome() end } }, 3, 52))
end

-- The lesson: formula, when to use it, three examples, the usual mistake; then the warm-up (or, for a refight or after
-- a lost fight, the fight straight away).
function Journey:showLesson(p, refight)
    local st = self.st
    local s = (st.grammar or {})[p.id] or {}
    refight = refight or (s.stars or 0) > 0
    local les = p.lesson
    local body = {
        self:text(string.format("%s  ·  %s  ·  Boss: %s", p.name_en, p.level, p.boss_name), 15, { bold = true, color = GRAY }),
        self:gap(8),
        self:text("CÔNG THỨC", 14, { bold = true, color = GRAY }),
        self:text(les.formula, 24, { bold = true }),
        self:gap(8),
        self:text("DÙNG KHI", 14, { bold = true, color = GRAY }),
        self:text(les.use, 18),
        self:gap(8),
        self:text("VÍ DỤ", 14, { bold = true, color = GRAY }),
    }
    for _, e in ipairs(les.examples) do
        table.insert(body, self:rich(e.en, 19))
        table.insert(body, self:text(e.vi, 16, { color = GRAY }))
        table.insert(body, self:gap(4))
    end
    table.insert(body, self:gap(4))
    table.insert(body, self:text("LỖI HAY GẶP", 14, { bold = true, color = GRAY }))
    table.insert(body, self:text(les.mistake, 17))
    local start = refight and string.format("ĐÁNH BOSS  ·  %d CÂU  ▶", math.min(L.refight_size(st, p), #p.qs))
        or string.format("KHỞI ĐỘNG %d CÂU  ▶", math.min(L.WARMUP, #p.qs))
    self:render("Bài học mẫu câu", p.name,
        function() self:showPatterns() end, { self:card(body, { thin = true }) }, self:buttons({
            { text = start, font_size = 22, callback = self:unlocked(function() self:startFight(p, refight) end) },
            { text = "VỀ TRANG CHÍNH", font_size = 19, callback = self:unlocked(function() self:showHome() end) },
        }, 1, 64), "flashui")
    self:lockTaps(0.8)
end

-- A copy of a question with its options in a new order (the right one is not always A).
local function shown(q)
    local order = {}
    for i = 1, #q.options do order[i] = i end
    for i = #order, 2, -1 do local j = math.random(i); order[i], order[j] = order[j], order[i] end
    local c = { src = q, options = {} }
    for n, i in ipairs(order) do
        c.options[n] = q.options[i]
        if i == q.answer then c.answer = n end
    end
    return c
end

function Journey:startFight(p, refight)
    local today = L.day()
    L.touch(self.st, today)
    Streak.touch()
    local warm, fight = L.fight_plan(self.st, p, refight)
    local steps = {}
    for _, q in ipairs(warm) do table.insert(steps, { q = shown(q), warm = true }) end
    for _, q in ipairs(fight) do table.insert(steps, { q = shown(q) }) end
    self.fight = { p = p, refight = refight, steps = steps, i = 0, hp = #fight, hp_max = #fight, hearts = L.HEARTS,
        misses = 0, hints = 0, missed = {}, right = 0, total = 0, xp0 = self.st.xp }
    self:nextFight()
end

-- Thử thách ngày: 5 questions of the learner's level band (and from won patterns), each explained after its answer; no
-- hearts. Done once counts for today's mission; more can always be played.
function Journey:startChallenge()
    local today = L.day()
    L.touch(self.st, today)
    Streak.touch()
    local level = L.challenge_level(L.current(self.st, self.maps), #self.maps)
    local steps = {}
    local pos = L.current(self.st, self.maps)
    for _, q in ipairs(L.challenge_plan(self.st, self.CH or {}, self.G, level, nil, L.challenge_size(pos))) do
        table.insert(steps, { q = shown(q), warm = true })
    end
    if #steps == 0 then return UIManager:show(InfoMessage:new{ text = "Chưa có câu thử thách.", timeout = 3 }) end
    self.fight = { challenge = true, level = level, p = { name = "Thử thách ngày  ·  " .. level, boss = today % 10 + 1 }, steps = steps,
        i = 0, hp = 0, hp_max = 0, hearts = L.HEARTS, misses = 0, hints = 0, missed = {}, right = 0, total = 0, xp0 = self.st.xp }
    self:nextFight()
end

function Journey:nextFight()
    local f = self.fight
    if f.hearts <= 0 then return self:finishFight(false) end
    f.i = f.i + 1
    local step = f.steps[f.i]
    if not step then return self:finishFight(true) end
    f.hinted = false
    self:fightQuestion(step)
end

function Journey:quitFight()
    UIManager:show(ConfirmBox:new{ text = "Dừng trận đấu?\nLần sau sẽ đánh lại từ đầu.", ok_text = "Dừng", cancel_text = "Tiếp tục",
        ok_callback = function() self.fight = nil; self:save(); self:showHome() end })
end

-- One question: the boss (HP and hearts; in the warm-up a note instead), the question with its kind and GỢI Ý, 2 x 2.
function Journey:fightQuestion(step)
    local f, q = self.fight, step.q
    local src = q.src
    local bw = self.card_w - 2 * Size.border.thick
    local flash, last = f.flash, f.last
    f.flash, f.last = nil, nil
    local tap = flash and last and function() -- the question just answered right, explained in full
        UIManager:show(InfoMessage:new{ text = last.explain .. (last.more ~= "" and ("\n\n" .. last.more) or "") })
    end
    local warm_n = 0
    for _, s in ipairs(f.steps) do if s.warm then warm_n = warm_n + 1 end end
    local label = f.challenge and string.format("THỬ THÁCH %d/%d  ·  %s  ·  %s", f.i, #f.steps, src.level and "MỞ RỘNG" or "ÔN MẪU CÂU", src.kind)
        or step.warm and string.format("KHỞI ĐỘNG %d/%d", f.i, warm_n)
        or string.format("%s  ·  CÂU %d/%d", src.kind, f.i - warm_n, #f.steps - warm_n)
    local hint = self:chip("GỢI Ý: NGHĨA CÂU  ›", 16)
    local head = HorizontalGroup:new{ align = "center",
        self:text(label, 15, { bold = true, color = GRAY, width = self.inner_w - hint:getSize().w }),
        Tap:new{ callback = function() if not self.answer_lock then self:fightHint(src) end end, hint },
    }
    local size = #src.q > 260 and 18 or (#src.q > 170 and 21 or (#src.q > 110 and 24 or 26))
    local text = src.kind == "TÌM LỖI SAI" and self:rich((src.q:gsub("_(.-)_", "*%1*")), size) or self:text(src.q, size)
    local labels, rows = {}, {}
    for n, opt in ipairs(q.options) do labels[n] = string.char(64 + n) .. ".  " .. opt end
    local fsizes = answer_fonts(self, labels, 20, 18)
    for n in ipairs(q.options) do
        rows[n] = { text = labels[n], align = "left", font_size = fsizes[n], callback = self:unlocked(function() self:onFight(step, n) end) }
    end
    local pic = #src.q > 200 and 0.2 or self.layout.pic -- a reading passage needs the room
    self:render(f.challenge and "Thử thách ngày" or step.warm and "Khởi động" or "Đánh boss mẫu câu", f.p.name, function() self:quitFight() end, {
        self:card({ self:picture(nil, math.floor(bw * pic), f.challenge and "THỬ THÁCH NGÀY  ·  CÓ GIẢI THÍCH SAU MỖI CÂU"
            or step.warm and "KHỞI ĐỘNG  ·  SAI KHÔNG MẤT TIM" or nil, nil, nil, flash, tap,
            not step.warm and self:bossHud(f.hp, f.hp_max, f.hearts, L.HEARTS) or nil, f.p.boss) }, { pad = 0 }),
        self:card({ head, self:gap(6), text }),
    }, self:buttons(rows, 2, 78))
    self:lockTaps()
end

-- GỢI Ý: the sentence's meaning (the right option hidden); a right answer after it still hits, but the fight's 3 stars
-- need no hint.
function Journey:fightHint(src)
    local f = self.fight
    if not f.hinted then f.hinted, f.hints = true, f.hints + 1 end
    UIManager:show(InfoMessage:new{ text = "Nghĩa của câu:\n" .. (src.dich ~= "" and src.dich or "(câu này chưa có bản dịch)")
        .. "\n\n(Đã xem gợi ý: đúng vẫn đánh trúng boss, nhưng trận này không còn 3 sao.)" })
end

function Journey:onFight(step, choice)
    local f, st = self.fight, self.st
    local q = step.q
    local right = choice == q.answer
    f.total, f.right = f.total + 1, f.right + (right and 1 or 0)
    st.xp = st.xp + (right and L.XP.right or L.XP.wrong)
    st.answers, st.rights = (st.answers or 0) + 1, (st.rights or 0) + (right and 1 or 0)
    self:saveSoon()
    if step.warm then -- the warm-up and the daily challenge: every answer explained, no heart lost
        return self:fightExplain(step, choice, right and "ĐÚNG RỒI!" or (f.challenge and "CHƯA ĐÚNG  ·  ĐỌC GIẢI THÍCH NHÉ"
            or "CHƯA ĐÚNG  ·  KHỞI ĐỘNG KHÔNG MẤT TIM"))
    end
    if right then
        f.hp = f.hp - 1
        local why = q.src.why ~= "" and q.src.why or nil
        local head = "✓ CÂU TRƯỚC ĐÚNG  ·  BOSS −1"
        f.flash = why and { head .. "  ·  " .. why, head } or { head }
        f.last = q.src
        return self:nextFight()
    end
    f.hearts, f.misses = f.hearts - 1, f.misses + 1
    table.insert(f.missed, q.src.id)
    self:fightExplain(step, choice, f.hearts > 0 and "SAI RỒI  ·  BẠN −1 TIM" or "SAI RỒI  ·  HẾT TIM")
end

-- After a wrong answer (and every warm-up answer): the question with the right answer in it, why, and the translation.
-- The question filled in, then each line of the explanation ("Vì sao đúng", "Dịch") as its own paragraph.
local function explained(self, recap, explain)
    local t = { self:rich(recap, 19) }
    for line in (explain .. "\n"):gmatch("(.-)\n") do
        if line ~= "" then table.insert(t, self:gap(10)); table.insert(t, self:text(line, 18)) end
    end
    return t
end

function Journey:fightExplain(step, choice, verdict)
    local q, src = step.q, step.q.src
    local right = q.options[q.answer]
    local recap = src.kind == "TÌM LỖI SAI" and src.q:gsub("_(.-)_", "*%1*")
        or src.q:gsub("__+", function() return "*" .. right:gsub("%*", "") .. "*" end, 1)
    local top = { self:text(verdict, 24, { bold = true, align = "center" }) }
    if choice ~= q.answer then
        table.insert(top, self:text("Bạn chọn: " .. q.options[choice] .. "   ·   Đáp án: " .. right, 18, { align = "center" }))
    end
    local others, rest = {}, {}
    for line in (src.more .. "\n"):gmatch("(.-)\n") do
        if line ~= "" then table.insert(line:find("^Các đáp án khác:") and others or rest, line) end
    end
    local more = #rest > 0 and table.concat(rest, "\n")
    self:render(self.fight.challenge and "Thử thách ngày" or step.warm and "Khởi động" or "Đánh boss mẫu câu", self.fight.p.name,
        function() self:quitFight() end, {
            self:card(top, { invert = true, pad = px(10) }),
            self:card(explained(self, recap, src.explain .. (#others > 0 and ("\n" .. table.concat(others, "\n")) or "")), { thin = true }),
        }, self:buttons({
            { text = "MẸO & VÍ DỤ", font_size = 20, callback = self:unlocked(function()
                UIManager:show(InfoMessage:new{ text = more or "Câu này không có mẹo thêm." }) end) },
            { text = "TIẾP TỤC  ▶", font_size = 22, callback = self:unlocked(function() self:nextFight() end) },
        }, 2, 72))
    self:lockTaps()
end

function Journey:finishFight(won)
    local f, st = self.fight, self.st
    local p = f.p
    local today = L.day()
    if f.challenge then return self:finishChallenge() end
    L.today_rec(st, today).gram = true -- today's Mẫu câu mission
    local got = won and L.fight_stars(f.misses, f.hints) or 0
    local first = L.grammar_finish(st, p, won, got, f.missed, today)
    local new_ach = self:achievementsNow(f)
    self.fight = nil
    self:save()
    local s = st.grammar[p.id]
    local note
    if won then
        local why_stars = got == 3 and "" or (f.misses == 0 and "Chưa 3 sao vì đã xem gợi ý. "
            or string.format("%d sao vì sai %d câu. ", got, f.misses))
        note = (first and "Bạn đã nắm mẫu câu này! " or "") .. why_stars
            .. string.format("Mẫu câu này sẽ quay lại để ôn sau %d ngày.", s.d - today)
    else
        note = "Hết tim! Đọc lại bài học, nhất là phần công thức, rồi đánh lại nhé."
    end
    local bw = self.card_w - 2 * Size.border.thick
    local cards = {
        self:card({ self:picture(nil, math.floor(bw * 0.3), won and ("THẮNG BOSS!  " .. stars(got)) or "CHƯA THẮNG BOSS", nil, nil, nil, nil, nil, p.boss) },
            { pad = 0 }),
        self:stats({ { string.format("%d/%d", f.right, f.total), won and "câu đúng" or "câu đúng · hết tim" }, { "+" .. thousands(st.xp - f.xp0), "điểm" },
            { tostring((Streak.current())), "ngày liên tiếp" } }),
        self:card({ self:text(p.name .. "  ·  Boss: " .. p.boss_name, 19, { bold = true, align = "center" }), self:gap(6),
            self:text(note, 18, { align = "center" }) }, { thin = true }),
    }
    for i, a in ipairs(new_ach or {}) do
        if i > 1 then break end
        table.insert(cards, self:card({ self:text("THÀNH TÍCH MỚI: " .. a[2], 19, { bold = true, align = "center" }) }, { thin = true }))
    end
    local rows = won and {
        { text = "MẪU CÂU KHÁC", font_size = 21, callback = function() self:showPatterns() end },
        { text = "VỀ TRANG CHÍNH", font_size = 21, callback = function() self:showHome() end },
    } or {
        { text = "ĐỌC LẠI BÀI HỌC  ▶", font_size = 21, callback = function() self:showLesson(p, (s.stars or 0) > 0) end },
        { text = "VỀ TRANG CHÍNH", font_size = 21, callback = function() self:showHome() end },
    }
    for _, b in ipairs(rows) do b.callback = self:unlocked(b.callback) end
    self:render(won and "Thắng trận mẫu câu" or "Thua trận mẫu câu", nil, function() self:showHome() end, cards,
        self:buttons(rows, 1, 64), "flashui")
    self:lockTaps(0.8)
end

function Journey:finishChallenge()
    local f, st = self.fight, self.st
    local today = L.day()
    local t = L.today_rec(st, today)
    local first = t.chal == nil
    if (t.chal or -1) < f.right then t.chal, t.chal_n = f.right, f.total end
    local new_ach = self:achievementsNow(f)
    self.fight = nil
    self:save()
    local bw = self.card_w - 2 * Size.border.thick
    local note = (first and "Xong nhiệm vụ Thử thách ngày! " or "")
        .. (f.right == f.total and "Đúng hết, giỏi lắm!" or "Câu sai đã có giải thích; mai có 5 câu mới.")
    local cards = {
        self:card({ self:picture(nil, math.floor(bw * 0.3), string.format("THỬ THÁCH NGÀY  ·  %d/%d", f.right, f.total), nil, nil, nil, nil, nil,
            f.p.boss) }, { pad = 0 }),
        self:stats({ { string.format("%d/%d", f.right, f.total), "câu đúng" }, { "+" .. thousands(st.xp - f.xp0), "điểm" },
            { tostring((Streak.current())), "ngày liên tiếp" } }),
        self:card({ self:text(note, 19, { align = "center" }) }, { thin = true }),
    }
    for i, a in ipairs(new_ach or {}) do
        if i > 1 then break end
        table.insert(cards, self:card({ self:text("THÀNH TÍCH MỚI: " .. a[2], 19, { bold = true, align = "center" }) }, { thin = true }))
    end
    local rows = {
        { text = "THÊM 5 CÂU NỮA  ▶", font_size = 21, callback = function() self:startChallenge() end },
        { text = "VỀ TRANG CHÍNH", font_size = 21, callback = function() self:showHome() end },
    }
    for _, b in ipairs(rows) do b.callback = self:unlocked(b.callback) end
    self:render("Thử thách ngày", f.level and ("Cấp " .. f.level) or nil, function() self:showHome() end, cards, self:buttons(rows, 1, 64), "flashui")
    self:lockTaps(0.8)
end
