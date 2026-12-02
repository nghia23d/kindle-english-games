-- Hành Trình Tiếng Anh: Mẫu câu (grammar patterns). Each pattern is a one-screen lesson, a warm-up on its easiest
-- questions (a miss costs no heart, every answer is explained), then a fight with its boss; won patterns come back as
-- short refights (L.GRAMMAR_GAPS). The patterns and questions are in vq_grammar.lua (build_grammar.py).
local C = require("vq_ui_common")
local Blitbuffer = C.Blitbuffer
local CenterContainer = C.CenterContainer
local Geom = C.Geom
local ConfirmBox = C.ConfirmBox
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
local stars = C.stars
local Tap = C.Tap
local Journey = C.Journey
local kind_label = C.kind_label

-- Sổ tay, section MẪU CÂU: every pattern in journey order, with its stars, or the chặng that opens it.
function Journey:showPatterns(page)
    -- One row per pattern (30/11, "khó xài"): its Vietnamese name in serif, the level and English name in gray, where it
    -- stands on the right (stars once won, "mới", "khóa" until its chặng); the page number in the subtitle.
    local G, g = self.G or {}, self.st.grammar or {}
    local today = L.day()
    local won = 0
    for _, p in ipairs(G) do if ((g[p.id] or {}).stars or 0) > 0 then won = won + 1 end end
    local function screen(per)
        local pages = math.max(1, math.ceil(#G / per))
        local pg = math.max(1, math.min(page or 1, pages))
        local rows = {}
        for i = (pg - 1) * per + 1, math.min(#G, pg * per) do
            local p = G[i]
            local s = g[p.id] or {}
            local open = L.pattern_open(self.st, self.maps, p)
            local sub, right = p.level .. "  ·  " .. p.name_en, nil
            if not open then
                sub, right = string.format("%s  ·  mở sau chặng %d", p.level, p.after), "khóa"
            elseif (s.stars or 0) > 0 then
                right = stars(s.stars)
                if s.d and s.d <= today then sub = sub .. "  ·  đến hạn ôn" end
            else
                right = (s.tries or 0) > 0 and "đánh lại" or "mới"
            end
            table.insert(rows, { title = p.name, text = p.name, sub = sub, right = right, callback = function()
                if open then return self:showLesson(p) end
                UIManager:show(InfoMessage:new{ text = string.format("Thắng boss chặng %d để mở mẫu câu này nhé!", p.after), timeout = 3 })
            end })
        end
        if #rows == 0 then table.insert(rows, { text = "Chưa có mẫu câu nào.", font_size = 19, callback = function() end }) end
        local top = self:tabs({
            { text = "Từ vựng", callback = function() self:showNotebook(1) end },
            { text = "Mẫu câu", active = true, callback = function() self:showPatterns(pg) end },
        }, 46, 17)
        local function go(label, p) return { text = label, font_size = 19, callback = function() if p ~= pg then self:showPatterns(p) end end } end
        return self:render("Sổ tay", string.format("Mẫu câu  ·  đã thắng %d/%d", won, #G),
            function() self:showHome() end, { top, self:list(rows, 58) }, self:pager(pg, pages, function(p) self:showPatterns(p) end))
    end
    for per = 10, 4, -1 do if screen(per) >= 0 then break end end
end

-- The lesson: formula, when to use it, three examples, the usual mistake; then the warm-up (or, for a refight or after
-- a lost fight, the fight straight away).
function Journey:showLesson(p, refight)
    local st = self.st
    local s = (st.grammar or {})[p.id] or {}
    refight = refight or (s.stars or 0) > 0
    local les = p.lesson
    local function label(t) return self:text(t, 14, { bold = true, color = GRAY }) end
    local body = {
        self:text(string.format("%s  ·  %s  ·  Boss: %s", p.name_en, p.level, p.boss_name), 15, { color = GRAY }),
        self:gap(12),
        label("Công thức"), self:gap(2),
        self:text(les.formula, 23, { bold = true }),
        self:gap(14),
        label("Dùng khi"), self:gap(2),
        self:text(les.use, 18),
        self:gap(14),
        label("Ví dụ"), self:gap(4),
    }
    for _, e in ipairs(les.examples) do
        table.insert(body, self:rich(e.en, 19, nil, { serif = true }))
        table.insert(body, self:text(e.vi, 16, { color = GRAY }))
        table.insert(body, self:gap(8))
    end
    table.insert(body, self:gap(6))
    table.insert(body, label("Lỗi hay gặp"))
    table.insert(body, self:gap(4))
    local bad, good = les.mistake:match("^Sai:%s*(.-)%s*Đúng:%s*(.+)$")
    if bad then -- "Sai: … Đúng: …" as two marked lines
        table.insert(body, self:text("✗  " .. bad:gsub("[%.;]%s*$", ""), 17))
        table.insert(body, self:text("✓  " .. good, 17))
    else
        table.insert(body, self:text(les.mistake, 17))
    end
    local start = refight and string.format("Đánh boss  ·  %d câu  ›", math.min(L.refight_size(st, p), #p.qs))
        or string.format("Khởi động %d câu  ›", math.min(L.WARMUP, #p.qs))
    self:render("Bài học mẫu câu", p.name,
        function() self:showPatterns() end, { self:card(body) }, self:buttons({
            p.deep and { text = "Học kỹ hơn", font_size = 19, callback = self:unlocked(function() self:showDeep(p, refight, 1) end) }
                or { text = "Trang chính", font_size = 19, callback = self:unlocked(function() self:showHome() end) },
            { text = start, font_size = 20, primary = true, callback = self:unlocked(function() self:startFight(p, refight) end) },
        }, 2, 60))
    self:lockTaps(0.8)
end

-- Học kỹ hơn: the pattern's other uses, pairs that are easy to confuse (✓ right / ✗ wrong, and why), more examples.
-- One page when it fits, else two (uses and pairs | examples).
function Journey:showDeep(p, refight, page)
    local d = p.deep
    local function label(t) return self:text(t, 14, { bold = true, color = GRAY }) end
    local function part(which)
        local t = {}
        -- page 1: the uses and two "Đừng nhầm" pairs; page 2: the other pairs and the examples (review 4: density)
        local from, to = which == 2 and 3 or 1, which == 1 and 2 or #(d.pairs or {})
        if which ~= 2 then
            for _, x in ipairs({ label("Các cách dùng"), self:gap(4) }) do table.insert(t, x) end
            for _, r in ipairs(d.rules or {}) do table.insert(t, self:rich("•  " .. r, 17)); table.insert(t, self:gap(4)) end
            table.insert(t, self:gap(10))
        end
        if from <= to then
            for _, x in ipairs({ label("Đừng nhầm"), self:gap(4) }) do table.insert(t, x) end
            for i = from, to do
                local pr = d.pairs[i]
                table.insert(t, self:text("✓  " .. pr.ok, 17))
                table.insert(t, self:text("✗  " .. pr.bad, 17, { color = GRAY }))
                table.insert(t, self:rich(pr.note, 17, nil, { color = GRAY })) -- notes may mark words in *bold*
                table.insert(t, self:gap(8))
            end
        end
        if which ~= 1 then
            if which == nil then table.insert(t, self:gap(6)) end
            for _, x in ipairs({ label("Thêm ví dụ"), self:gap(4) }) do table.insert(t, x) end
            for _, e in ipairs(d.examples or {}) do
                table.insert(t, self:rich(e.en, 18, nil, { serif = true }))
                table.insert(t, self:text(e.vi, 15, { color = GRAY }))
                table.insert(t, self:gap(6))
            end
        end
        return t
    end
    local start = { text = refight and "Đánh boss  ›" or "Khởi động  ›", font_size = 20, primary = true,
        callback = self:unlocked(function() self:startFight(p, refight) end) }
    local back = { text = "‹  Bài học", font_size = 19, callback = self:unlocked(function() self:showLesson(p, refight) end) }
    local head = { self:text(string.format("%s  ·  %s", p.name_en, p.level), 15, { color = GRAY }), self:gap(10) }
    local function screen(which, buttons)
        local body = {}
        for _, x in ipairs(head) do table.insert(body, x) end
        for _, x in ipairs(part(which)) do table.insert(body, x) end
        return self:render("Học kỹ hơn", p.name, function() self:showLesson(p, refight) end, { self:card(body) },
            self:buttons(buttons, 2, 60))
    end
    if page == 1 and #(d.pairs or {}) <= 2 and screen(nil, { back, start }) >= 0 then return self:lockTaps(0.6) end
    if page == 1 then
        screen(1, { back, { text = "Thêm ví dụ  ›", font_size = 20, primary = true,
            callback = self:unlocked(function() self:showDeep(p, refight, 2) end) } })
    else
        screen(2, { { text = "‹  Trang trước", font_size = 19, callback = self:unlocked(function() self:showDeep(p, refight, 1) end) }, start })
    end
    self:lockTaps(0.6)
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
    local builds = p.build or {}
    if refight then -- a refight opens with one sentence to build: recall, not just recognition
        if #builds > 0 then table.insert(steps, { build = builds[math.random(#builds)], warm = true }) end
    else
        for _, b in ipairs(builds) do table.insert(steps, { build = b, warm = true }) end
    end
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
    self.fight = { challenge = true, level = level, p = { name = "Trình độ " .. level, boss = today % 10 + 1 }, steps = steps,
        i = 0, hp = 0, hp_max = 0, hearts = L.HEARTS, misses = 0, hints = 0, missed = {}, right = 0, total = 0, xp0 = self.st.xp }
    self:nextFight()
end

function Journey:nextFight()
    local f = self.fight
    if f.hearts <= 0 then return self:finishFight(false) end
    f.i = f.i + 1
    local step = f.steps[f.i]
    if step and not step.warm and (f.warm_miss or 0) > 0 and not f.more_done and f.p.more then
        f.more_done = true -- a missed warm-up: "Luyện thêm", 3 more practice questions before the boss
        for k = #f.p.more, 1, -1 do table.insert(f.steps, f.i, { q = shown(f.p.more[k]), warm = true, more = true }) end
        step = f.steps[f.i]
    end
    if not step then return self:finishFight(true) end
    f.hinted = false
    if step.build then return self:buildQuestion(step) end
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
    local bw = self.card_w - 2 * Size.border.thin
    local flash, last = f.flash, f.last
    f.flash, f.last = nil, nil
    local tap = flash and last and function() -- the question just answered right, explained in full
        UIManager:show(InfoMessage:new{ text = last.explain .. (last.more ~= "" and ("\n\n" .. last.more) or "") })
    end
    local warm_n, same_n, same_at = 0, 0, 0 -- the warm-up steps; the steps of this one's kind (khởi động / luyện thêm)
    for k, s in ipairs(f.steps) do
        if s.warm then warm_n = warm_n + 1 end
        if s.warm and not s.build and (s.more or false) == (step.more or false) then
            same_n = same_n + 1
            if k <= f.i then same_at = same_at + 1 end
        end
    end
    local label = f.challenge and string.format("Thử thách %d/%d  ·  %s  ·  %s", f.i, #f.steps, src.level and "Mở rộng" or "Ôn mẫu câu", kind_label(src.kind))
        or step.warm and string.format("%s %d/%d  ·  sai không mất tim", step.more and "Luyện thêm" or "Khởi động", same_at, same_n)
        or string.format("%s  ·  câu %d/%d", kind_label(src.kind), f.i - warm_n, #f.steps - warm_n)
    local head
    if f.hinted then -- the hint is shown in the card, under the sentence: nothing covers the question (review 2/12)
        head = self:text(label .. "  ·  đã xem gợi ý", 15, { color = GRAY })
    else
        local hint = self:chip("Gợi ý: nghĩa câu  ›", 15, { tall = true })
        head = HorizontalGroup:new{ align = "center",
            self:text(label, 15, { color = GRAY, width = self.inner_w - hint:getSize().w }),
            Tap:new{ callback = function() if not self.answer_lock then self:fightHint(step) end end, -- a 48-high tap area
                CenterContainer:new{ dimen = Geom:new{ w = hint:getSize().w, h = math.max(px(48), hint:getSize().h) }, hint } },
        }
    end
    local size = #src.q > 260 and 18 or (#src.q > 170 and 21 or (#src.q > 110 and 24 or 26))
    local text = src.kind == "TÌM LỖI SAI" and self:rich((src.q:gsub("_(.-)_", "*%1*")), size, nil, { serif = true })
        or self:text(src.q, size, { serif = true })
    local labels, rows = {}, {}
    for n, opt in ipairs(q.options) do labels[n] = opt end
    local per_row = 2 -- options too long for two lines in half the width (whole sentences): one per row
    local maxw = math.floor((self.card_w - px(10)) / 2) - 2 * px(14)
    for _, l in ipairs(labels) do
        if not C.two_lines(l, maxw) then per_row = 1 end
    end
    for n in ipairs(q.options) do
        rows[n] = { text = labels[n], align = "left", font_size = 19, font_bold = false,
            callback = self:unlocked(function() self:onFight(step, n) end) }
    end
    local pic = #src.q > 200 and 0.2 or (per_row == 1 and 0.6 or 1) * self.layout.pic -- a passage, or one option a row, needs the room
    self.pending_lookup = src.q .. " " .. table.concat(q.options or {}, " ") -- hold: look up its words
    self.spring_after = 1 -- the spare height under the boss: the question stays by its answers (review 2/12)
    self:render(f.challenge and "Thử thách ngày" or step.warm and "Khởi động" or "Đánh boss mẫu câu", f.p.name, function() self:quitFight() end, {
        self:card({ self:picture(nil, math.floor(bw * pic), nil, nil, nil, nil, nil,
            not step.warm and self:bossHud(f.hp, f.hp_max, f.hearts, L.HEARTS) or nil, f.p.boss) }, { pad = 0 }), -- a framed card as the word boss's: the HUD in its corners (review 2/12: one boss layout)
        self:card(flash and { self:note(flash, tap), self:gap(8), head, self:gap(10), text } or { head, self:gap(10), text,
            f.hinted and self:gap(8) or nil, f.hinted and self:text("Nghĩa: " .. (src.dich ~= "" and src.dich or "(câu này chưa có bản dịch)"),
                17, { color = GRAY }) or nil }),
    }, self:buttons(rows, per_row, per_row == 1 and 64 or 78))
    self:lockTaps()
end

-- GỢI Ý: the sentence's meaning (the right option hidden), shown in the question's card; a right answer after it still
-- hits, but the fight's 3 stars need no hint.
function Journey:fightHint(step)
    local f = self.fight
    if not f.hinted then f.hinted, f.hints = true, f.hints + 1 end
    self:fightQuestion(step)
end

function Journey:onFight(step, choice)
    local f, st = self.fight, self.st
    local q = step.q
    local right = choice == q.answer
    f.total, f.right = f.total + 1, f.right + (right and 1 or 0)
    st.xp = st.xp + (right and L.XP.right or L.XP.wrong)
    st.answers, st.rights = (st.answers or 0) + 1, (st.rights or 0) + (right and 1 or 0)
    self:saveSoon()
    if step.warm and not right then f.warm_miss = (f.warm_miss or 0) + 1 end
    if step.warm then -- the warm-up and the daily challenge: every answer explained, no heart lost
        return self:fightExplain(step, choice, right and "Đúng rồi!" or (f.challenge and "Chưa đúng  ·  đọc giải thích nhé"
            or "Chưa đúng  ·  khởi động không mất tim"))
    end
    if right then
        f.hp = f.hp - 1
        local why = q.src.why ~= "" and q.src.why or nil
        local head = "✓ Câu trước đúng" -- the HUD shows the boss −1: room for the rule, whole
        f.flash = why and { head .. "  ·  " .. why, head } or { head }
        f.last = q.src
        return self:nextFight()
    end
    f.hearts, f.misses = f.hearts - 1, f.misses + 1
    table.insert(f.missed, q.src.id)
    self:fightExplain(step, choice, f.hearts > 0 and "Chưa đúng  ·  −1 tim" or "Chưa đúng  ·  hết tim")
end

-- Xếp câu: the Vietnamese sentence; tap the English chunks in order (the last one can be taken back). Done when all
-- are placed; a wrong order costs no heart, the right sentence and why come next.
function Journey:buildQuestion(step)
    local f, b = self.fight, step.build
    if not step.order then -- shuffled once, never already in order
        local idx = {}
        for k = 1, #b.chunks do idx[k] = k end
        repeat C.shuffle(idx) until #idx < 2 or (function() for k = 1, #idx do if idx[k] ~= k then return true end end end)()
        step.order, step.placed = idx, {}
    end
    local used, built = {}, {}
    for _, k in ipairs(step.placed) do used[k] = true; built[#built + 1] = b.chunks[k] end
    local n, at = 0, 0
    for k, s in ipairs(f.steps) do if s.build then n = n + 1; if k <= f.i then at = at + 1 end end end
    local w = self.inner_w - 2 * px(12)
    local body = {
        self:text(string.format("Xếp câu %d/%d  ·  sai không mất tim", at, n), 15, { color = GRAY }),
        self:gap(8),
        self:text("Viết câu này bằng tiếng Anh:", 15, { color = GRAY }),
        self:text(b.vi, 21, { bold = true }),
        self:gap(12), -- takes the spare height (render: self.stretch), so the slot sits right above the chips (review 6)
        FrameContainer:new{ bordersize = 0, radius = px(10), padding = px(12), background = Blitbuffer.COLOR_GRAY_E,
            self:text(#built > 0 and table.concat(built, " ") or "Chạm các cụm bên dưới theo đúng thứ tự", 21,
                { width = w, color = #built == 0 and GRAY or nil, serif = #built > 0, bg = Blitbuffer.COLOR_GRAY_E }) },
    }
    local rows = {}
    for _, k in ipairs(step.order) do
        if not used[k] then
            table.insert(rows, { text = b.chunks[k], font_size = 19, font_bold = false, callback = self:unlocked(function() self:onBuild(step, k) end) })
        end
    end
    local bottom = C.vgroup({
        #rows > 0 and self:buttons(rows, 2, 60) or self:gap(1),
        self:gap(10),
        self:buttons({ { text = "‹  Bỏ cụm cuối", font_size = 18, enabled = #step.placed > 0,
            callback = self:unlocked(function() table.remove(step.placed); self:buildQuestion(step) end) } }, 1, 52),
    })
    -- the answer slot right under the sentence; the card sits on the chunks, the spare height above it (review 2/12)
    -- Xếp câu: the sentence only, no picture; its card sits on the chunks (part of the bottom), the spare height above it
    local bw = self.card_w - 2 * Size.border.thin -- the boss on top, as every fight question (review 2/12: no empty half);
    local function show(share) -- a long sentence with many chunks: a smaller boss, or none
        return self:render("Khởi động", f.p.name, function() self:quitFight() end,
            share > 0 and { self:card({ self:picture(nil, math.floor(bw * self.layout.pic * share), nil, nil, nil, nil, nil, nil, f.p.boss) },
                { pad = 0 }) } or {},
            C.vgroup({ self:card(body), self:gap(8), bottom }), -- the sentence's card on the chunks, nothing between them
            #step.placed > 0 and "ui" or nil) -- a chunk placed: a quick redraw (as the match's taps), the first one clean
    end
    if show(1) < 0 and show(0.6) < 0 then show(0) end
    self:lockTaps(0.3)
end

function Journey:onBuild(step, k)
    table.insert(step.placed, k)
    local b = step.build
    if #step.placed < #b.chunks then return self:buildQuestion(step) end
    local f, st = self.fight, self.st
    local t = {}
    for _, i in ipairs(step.placed) do t[#t + 1] = b.chunks[i] end
    local mine = table.concat(t, " ")
    local ok = mine == table.concat(b.chunks, " ") -- the same words in the same order (two equal chunks may swap)
    f.total, f.right = f.total + 1, f.right + (ok and 1 or 0)
    st.xp = st.xp + (ok and L.XP.right or L.XP.wrong)
    if not ok then f.warm_miss = (f.warm_miss or 0) + 1 end
    self:saveSoon()
    self.center = true
    self:render("Khởi động", f.p.name, function() self:quitFight() end, {
        self:card({
            self:verdict(ok and "✓  Đúng rồi!" or "✗  Chưa đúng  ·  xếp câu không mất tim", not ok and ("Câu của bạn: " .. mine) or nil),
            self:gap(12), self:rule(), self:gap(12),
            self:text("Câu đúng", 13, { bold = true, color = GRAY }), self:gap(2),
            self:text(b.en, 22, { bold = true, serif = true }), -- the sentence to keep, as big as a question's
            self:gap(4),
            self:text(b.vi, 16, { color = GRAY }),
            self:gap(12),
            self:sections(b.explain or "", 17),
        }),
    }, self:buttons({ { text = "Tiếp tục  ›", primary = true, callback = self:unlocked(function() self:nextFight() end) } }, 1, 60))
    self:lockTaps()
end

-- After a wrong answer (and every warm-up answer): the verdict, the question with the right answer in it, then the
-- explanation in sections (Vì sao đúng, Dịch, Các đáp án khác), each under its own small label.
function Journey:fightExplain(step, choice, verdict)
    local q, src = step.q, step.q.src
    local right = q.options[q.answer]
    local recap = src.kind == "TÌM LỖI SAI" and src.q:gsub("_(.-)_", "*%1*")
        or src.q:gsub("__+", function() return "*" .. right:gsub("%*", "") .. "*" end, 1)
    local others, rest = {}, {}
    for line in (src.more .. "\n"):gmatch("(.-)\n") do
        if line ~= "" then table.insert(line:find("^Các đáp án khác:") and others or rest, line) end
    end
    local more = #rest > 0 and table.concat(rest, "\n")
    local ok = choice == q.answer
    local go = { text = "Tiếp tục  ›", primary = true, callback = self:unlocked(function() self:nextFight() end) }
    local function screen(inline) -- inline: the tips and examples in the card, when they fit (no empty half screen, review 2/12)
        local body = {
            self:verdict((ok and "✓  " or "✗  ") .. verdict, not ok and ("Bạn chọn: " .. q.options[choice] .. "   ·   Đáp án: " .. right) or nil),
            self:gap(12), self:rule(), self:gap(12),
            self:rich(recap, 22, nil, { serif = true }),
            self:gap(12),
            self:sections(src.explain .. (#others > 0 and ("\n" .. table.concat(others, "\n")) or ""), 17),
        }
        if inline then table.insert(body, self:gap(10)); table.insert(body, self:sections(more, 17)) end
        self.pending_lookup = (src.q or "") .. " " .. table.concat(src.options or {}, " ") -- hold: look up its words (each try:
        self.center = true                                                                -- a render uses it up)
        return self:render(self.fight.challenge and "Thử thách ngày" or step.warm and "Khởi động" or "Đánh boss mẫu câu", self.fight.p.name,
            function() self:quitFight() end, { self:card(body) }, self:buttons((inline or not more) and { go } or {
                { text = "Mẹo & ví dụ", callback = self:unlocked(function() UIManager:show(InfoMessage:new{ text = more }) end) },
                go,
            }, (inline or not more) and 1 or 2, 60)) -- no tips: no button that only says so
    end
    if not (more and screen(true) >= 0) then screen(false) end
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
    local bw = self.card_w - 2 * Size.border.thin
    local function screen(ph) -- ph: the boss picture's height (the spare height goes to it, review 2/12)
    local cards = {
        self:pictureCard(self:picture(nil, ph, nil, nil, nil, nil, nil, nil, p.boss),
            won and ("Thắng boss!  " .. stars(got)) or "Chưa thắng boss", p.name .. "  ·  Boss: " .. p.boss_name),
        self:stats({ { string.format("%d/%d", f.right, f.total), won and "câu đúng" or "câu đúng · hết tim" }, { "+" .. thousands(st.xp - f.xp0), "điểm" },
            { tostring((Streak.current())), "ngày liên tiếp" } }),
        self:card({ self:text(note, 18, { align = "center" }) }),
    }
    for i, a in ipairs(new_ach or {}) do
        if i > 1 then break end
        table.insert(cards, self:card({ self:text("★  Thành tích mới: " .. a[2], 19, { bold = true, align = "center" }) }))
    end
    local rows = won and {
        { text = "Về trang chính", font_size = 19, callback = function() self:showHome() end },
        { text = "Mẫu câu khác  ›", font_size = 19, primary = true, callback = function() self:showPatterns() end }, -- the next step leads
    } or {
        { text = "Về trang chính", font_size = 19, callback = function() self:showHome() end },
        { text = "Đọc lại bài học  ›", font_size = 19, primary = true, callback = function() self:showLesson(p, (s.stars or 0) > 0) end },
    }
    for _, b in ipairs(rows) do b.callback = self:unlocked(b.callback) end
    return self:render(won and "Thắng trận mẫu câu" or "Thua trận mẫu câu", nil, function() self:showHome() end, cards,
        self:buttons(rows, 2, 60))
    end
    local ph = math.floor(bw * 0.3)
    local free = screen(ph)
    if free > 0 then screen(ph + math.min(free, math.floor(bw * 0.3))) end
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
    local bw = self.card_w - 2 * Size.border.thin
    local note = (first and "Xong nhiệm vụ Thử thách ngày! " or "")
        .. (f.right == f.total and "Đúng hết, giỏi lắm!" or "Câu sai đã có giải thích; mai có 5 câu mới.")
    local function screen(ph) -- ph: the boss picture's height (the spare height goes to it, review 2/12)
    local cards = {
        self:pictureCard(self:picture(nil, ph, nil, nil, nil, nil, nil, nil, f.p.boss),
            f.right == f.total and "Đúng hết!" or string.format("Đúng %d/%d câu", f.right, f.total), f.p.name),
        self:stats({ { string.format("%d/%d", f.right, f.total), "câu đúng" }, { "+" .. thousands(st.xp - f.xp0), "điểm" },
            { tostring((Streak.current())), "ngày liên tiếp" } }),
        self:card({ self:text(note, 19, { align = "center" }) }),
    }
    for i, a in ipairs(new_ach or {}) do
        if i > 1 then break end
        table.insert(cards, self:card({ self:text("★  Thành tích mới: " .. a[2], 19, { bold = true, align = "center" }) }))
    end
    local rows = {
        { text = "Thêm 5 câu nữa", font_size = 19, callback = function() self:startChallenge() end },
        { text = "Về trang chính  ›", font_size = 19, primary = true, callback = function() self:showHome() end },
    }
    for _, b in ipairs(rows) do b.callback = self:unlocked(b.callback) end
    return self:render("Thử thách ngày", f.level and ("Trình độ " .. f.level) or nil, function() self:showHome() end, cards, self:buttons(rows, 2, 60))
    end
    local ph = math.floor(bw * 0.3)
    local free = screen(ph)
    if free > 0 then screen(ph + math.min(free, math.floor(bw * 0.3))) end
    self:lockTaps(0.8)
end
