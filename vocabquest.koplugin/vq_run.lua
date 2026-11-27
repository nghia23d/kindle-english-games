-- Hành Trình Từ Vựng: lessons, reviews, tests and their results (questions, cards, feedback, matching).
local C = require("vq_ui_common")
local Blitbuffer = C.Blitbuffer
local CenterContainer = C.CenterContainer
local ConfirmBox = C.ConfirmBox
local Font = C.Font
local FrameContainer = C.FrameContainer
local Geom = C.Geom
local HorizontalSpan = C.HorizontalSpan
local InfoMessage = C.InfoMessage
local Size = C.Size
local TextBoxWidget = C.TextBoxWidget
local TextWidget = C.TextWidget
local UIManager = C.UIManager
local VerticalGroup = C.VerticalGroup
local VerticalSpan = C.VerticalSpan
local L = C.L
local Streak = C.Streak
local POS_VI = C.POS_VI
local POS_UP = C.POS_UP
local KIND = C.KIND
local HALF = C.HALF
local GRAY = C.GRAY
local px = C.px
local thousands = C.thousands
local stars = C.stars
local shuffle = C.shuffle
local answer_fonts = C.answer_fonts
local Tap = C.Tap
local Journey = C.Journey
local vgroup = C.vgroup
local hgroup = C.hgroup

---- lessons and tests ---------------------------------------------------------------------------------------------

-- run = { kind = "lesson" | "review" | "retry" | "test", map, lesson, steps, i, right, total, combo, learned,
--   guesses, guessed (new words guessed right), missed (test), xp0, requeued, flash, match }
function Journey:begin(kind, i, steps, lesson, skip, extra)
    self.gap_days = L.touch(self.st, self:today())
    Streak.touch()
    L.today_rec(self.st, self:today()).last = kind
    self.run = { today = self:today(), kind = kind, map = i, lesson = lesson, steps = steps, i = 0, right = 0, total = 0, combo = 0, learned = 0,
        guesses = 0, guessed = 0, missed = {}, xp0 = self.st.xp, requeued = {}, skip = skip, asked = {}, here = 0, here_right = 0,
        confirmed = {}, unconfirmed = {} }
    for k, v in pairs(extra or {}) do self.run[k] = v end
    self:nextStep()
end

function Journey:startLesson()
    local ci = L.current(self.st, self.maps)
    local m = self.maps[ci]
    local k = L.next_lesson(self.st, m)
    if not k then return self:startTest(ci) end
    self:begin("lesson", ci, L.lesson_plan(self.st, m, k, self:today(), nil, self.idx), k)
end

function Journey:startReview()
    self:begin("review", L.current(self.st, self.maps), L.review_plan(self.st, self:today()))
end

function Journey:startRetry()
    self:begin("retry", L.current(self.st, self.maps), L.retry_plan(self.st))
end

-- The chặng test is a boss fight: every right answer on a word of the chặng hits the boss; a wrong one costs a heart
-- (older words never do). Hearts are the mistakes the pass mark allows, plus one: the last one lost, the fight is lost.
function Journey:startTest(i, skip)
    local steps, own = {}, 0
    local big = not skip and L.is_big(i) -- a Boss lớn: the older words count too
    for j, q in ipairs(L.test_questions(self.st, self.maps[i], self.all, nil, self.idx, self:today(), skip, i)) do
        steps[j] = { type = "q", q = q, w = q.card.w, think = q.think }
        if big or self.idx[q.card.w].map == i then own = own + 1 end
    end
    local hearts = own - L.need(own, skip and L.SKIP_PASS or nil) + 1
    self:begin("test", i, steps, nil, skip, { own = own, hearts_max = hearts, big = big })
    if big and not self.st.tip_big then -- said once
        self.st.tip_big = true
        UIManager:show(InfoMessage:new{ text = string.format("BOSS LỚN (mỗi %d chặng): hỏi lại cả từ cũ của các chặng trước. "
            .. "Câu nào sai cũng mất tim. Bạn có %d tim.", L.BIG_EVERY, hearts) })
    end
    if not self.st.tip_boss then -- said once
        self.st.tip_boss = true
        UIManager:show(InfoMessage:new{ text = string.format("Đánh boss chặng: mỗi câu đúng về từ của chặng là một đòn vào boss. "
            .. "Bạn có %d tim: mỗi câu sai về từ của chặng mất 1 tim, hết tim là thua. Từ đã học trước không mất tim.", hearts) })
    end
end

-- The words missed in a fight, for its result: the first five, then "…".
local function missed_words(r)
    local t = {}
    for i, m in ipairs(r.missed) do if i <= 5 then t[i] = m.w end end
    return table.concat(t, ", ") .. (#r.missed > 5 and ", …" or "")
end

-- Hearts left in a boss fight (the chặng's own words answered wrong cost one each).
local function hearts(r) return r.hearts_max - (r.here - r.here_right) end

function Journey:runTitle()
    local r = self.run
    if r.kind == "test" then return string.format("%s chặng %d  ·  Câu %d/%d", r.skip and "Vượt" or (r.big and "Boss lớn" or "Boss"), r.map, r.i, #r.steps) end
    if r.kind == "review" then return string.format("Ôn tập  ·  Câu %d/%d", r.i, #r.steps) end
    if r.kind == "retry" then return string.format("Ôn lại từ sai  ·  %d/%d", r.i, #r.steps) end
    return string.format("Bài %d/%d  ·  Câu %d/%d", r.lesson, #L.lessons(self.maps[r.map]), r.i, #r.steps)
end

-- How far into the lesson: a thin bar under the title.
function Journey:progress()
    local r = self.run
    return self:bar((r.i - 1) / #r.steps, self.card_w, px(10))
end

-- A second tap on the slow screen must not land on the next screen's buttons: they ignore taps for a moment.
function Journey:lockTaps(t)
    self.answer_lock = true
    self.lock_id = (self.lock_id or 0) + 1
    local id = self.lock_id
    UIManager:scheduleIn(t or 0.6, function() if self.lock_id == id then self.answer_lock = false end end)
end

function Journey:unlocked(f)
    return function() if not self.answer_lock then f() end end
end

function Journey:quitRun()
    UIManager:show(ConfirmBox:new{
        text = (self.run and self.run.kind == "test") and "Dừng trận đấu?\nLần sau sẽ đánh lại từ đầu."
            or "Dừng bài học?\nTừ đã học và điểm vẫn được giữ.",
        ok_text = "Dừng", cancel_text = "Tiếp tục",
        ok_callback = function() self:save(); self:showHome() end,
    })
end

function Journey:nextStep()
    local r = self.run
    local real = L.day()
    if real ~= r.today and r.touched ~= real then -- a run resumed on a new study day: that day counts for the streak
        r.touched = real
        L.touch(self.st, real)
        Streak.touch()
    end
    if r.kind == "test" and r.hearts_max and hearts(r) <= 0 then return self:finishTest() end -- out of hearts: lost
    r.i = r.i + 1
    local step = r.steps[r.i]
    if not step then
        if r.kind == "test" then return self:finishTest() end
        return self:finishLesson()
    end
    if step.type == "match" then return self:showMatch(step) end
    local e = step.q and { card = step.q.card, dest = self.idx[step.q.card.w].dest } or self.idx[step.w]
    if not e then return self:nextStep() end -- word removed by an update
    if step.type == "card" then return self:showCard(e.card, { verdict = "TỪ SAI KHI ĐÁNH BOSS", ex_label = "VÍ DỤ" }) end
    local q = step.q or L.question(e.card, step.type == "new" and "new" or step.kind, e.dest, self.all)
    q.think = step.think
    if step.confirm then q.label = "XÁC NHẬN TỪ ĐÃ BIẾT  ·  " .. KIND[q.kind] end
    if q.kind == "recall" then return self:showRecall(q) end
    self:showQuestion(q)
end

-- After a graded exercise: the run's counts, the right-answers-in-a-row bonus and the note shown on the next
-- question's picture: what the word means (a right answer shows no screen of its own), or just the streak when the
-- meaning is too long for the picture.
function Journey:graded(right, c)
    local r = self.run
    r.total = r.total + 1
    if not right then
        r.combo, r.flash = 0, nil
        return
    end
    r.right, r.combo = r.right + 1, r.combo + 1
    local bonus = r.combo % L.COMBO == 0
    if bonus then self.st.xp = self.st.xp + L.XP.combo end
    local hit = r.kind == "test" and c and self.idx[c.w] and (r.big or self.idx[c.w].map == r.map) -- a blow to the boss
    local head = hit and "✓ BOSS −1" or (r.combo >= 3 and string.format("✓ %d CÂU ĐÚNG LIỀN", r.combo) or "✓ ĐÚNG")
    if not hit then head = head .. string.format("  +%d", L.XP.right + (bonus and L.XP.combo or 0)) end -- a hit: room for the meaning
    r.flash = { c and string.format("%s  ·  %s = %s", head, c.w, c.vi) or head,
        c and string.format("%s  ·  %s = %s", head, c.w, (c.vi:match("^[^;,]+") or c.vi):gsub("%s+$", "")) or head, head }
end

-- The sentence of a question with the answer in bold, and its translation.
local function filled(q)
    if q.kind == "new" or q.kind == "meaning1" then return q.card.ex, q.card.ex_vi end
    if q.kind == "meaning" or q.kind == "recall" then return q.card.ex2, q.card.ex2_vi end
    if q.kind == "vi2en" or q.kind == "cloze2" then return q.card.ex2, q.card.ex2_vi end
    return (q.card.cz:gsub("___", "*" .. q.card.cz_a:gsub("%%", "%%%%") .. "*", 1)), q.card.cz_vi
end

-- The question part of the screen: the word's chặng picture (with the last answer's note on it) and a card.
function Journey:questionScreen(q, body, bottom)
    local r = self.run
    local m = self.maps[self.idx[q.card.w].map]
    local h = math.floor((self.card_w - 2 * Size.border.thick) * self.layout.pic)
    local flash, last = r.flash, r.last_q
    r.flash, r.last_q = nil, nil
    local tap = flash and last and function() -- the sentence just answered right, in full and translated (note_tap: tests)
        local sentence, vi = filled(last)
        UIManager:show(InfoMessage:new{ text = last.card.w .. " = " .. last.card.vi .. "\n\n" .. sentence:gsub("%*", "")
            .. (vi and vi ~= "" and ("\n" .. vi) or "") })
    end
    self.note_tap = tap
    if tap and not self.st.tip_note then -- said once: the "›" note opens the sentence and its translation
        self.st.tip_note = true
        UIManager:show(InfoMessage:new{ text = "Mẹo: trả lời đúng thì chạm dòng ✓ … › trên tranh để xem lại câu vừa làm và bản dịch.", timeout = 4 })
    end
    self:render(self:runTitle(), nil, function() self:quitRun() end, {
        self:progress(),
        self:card({ self:picture(m, h, r.kind ~= "test" and m.topic.name_up or nil, nil, nil, flash, tap,
            r.kind == "test" and r.hearts_max and self:bossHud(r.own - r.here_right, r.own, hearts(r), r.hearts_max)) }, { pad = 0 }),
        self:card(body),
    }, bottom, self:maybeFlash())
    self:lockTaps()
end

-- "Think first": the question without its options, so the word is recalled before it can be recognised; one tap shows
-- the options.
local THINK = { vi2en = "NGHĨ RA TỪ TIẾNG ANH, RỒI XEM CÁC LỰA CHỌN", cloze = "NGHĨ RA TỪ CẦN ĐIỀN, RỒI XEM CÁC LỰA CHỌN",
    cloze2 = "NGHĨ RA TỪ CẦN ĐIỀN, RỒI XEM CÁC LỰA CHỌN", meaning = "NGHĨ RA NGHĨA TỪ IN ĐẬM, RỒI XEM CÁC LỰA CHỌN",
    meaning1 = "NGHĨ RA NGHĨA TỪ IN ĐẬM, RỒI XEM CÁC LỰA CHỌN" }

-- One question: the sentence and four answers in 2 x 2 (a "think first" question: the options after a tap).
function Journey:showQuestion(q)
    local labels = {}
    for n, opt in ipairs(q.options) do labels[n] = string.char(64 + n) .. ".  " .. opt end
    local fsizes = answer_fonts(self, labels, 20, 18)
    local rows = {}
    for n in ipairs(q.options) do -- always 2 x 2, one font size for all four
        rows[n] = { text = labels[n], align = "left", font_size = fsizes[n], callback = self:unlocked(function() self:onAnswer(q, n) end) }
    end
    local hidden = q.think and not q.revealed and THINK[q.kind]
    local body = {
        self:text((self.run and self.run.kind == "test" and not self.run.big and self.idx[q.card.w].map ~= self.run.map and "ÔN TỪ CŨ · KHÔNG MẤT TIM  ·  " or "")
            .. (hidden and (q.label and ("XÁC NHẬN TỪ ĐÃ BIẾT  ·  " .. hidden) or hidden) or q.label or KIND[q.kind]), 15,
            { bold = true, color = GRAY }),
        self:gap(6),
    }
    if q.kind == "vi2en" then -- the meaning, its part of speech and a sentence using it, in Vietnamese
        table.insert(body, self:text(q.text, 30, { bold = true }))
        table.insert(body, self:text(POS_VI[q.card.pos] or q.card.pos or "", 17, { color = GRAY }))
        table.insert(body, self:gap(8))
        table.insert(body, self:text(q.card.ex2_vi, 19, { color = GRAY }))
    else
        table.insert(body, self:rich(q.text, 30))
    end
    if q.hint then
        table.insert(body, self:gap(10))
        table.insert(body, self:text(q.hint, 19, { color = GRAY }))
    end
    self:questionScreen(q, body, hidden and self:buttons({ { text = "XEM CÁC LỰA CHỌN  ▶", font_size = 23,
        callback = self:unlocked(function() q.revealed = true; self:showQuestion(q) end) } }, 1, 78) or self:buttons(rows, 2, 78))
end

-- A word known for a while: remember its meaning first, then check it; no options to guess from.
function Journey:showRecall(q, shown)
    local c = q.card
    local body = {
        self:text(shown and "NGHĨA CỦA TỪ IN ĐẬM" or "BẠN CÒN NHỚ NGHĨA TỪ IN ĐẬM?", 15, { bold = true, color = GRAY }),
        self:gap(6),
        self:rich(q.text, 26),
    }
    if shown then
        table.insert(body, self:gap(10))
        table.insert(body, self:text(c.vi, 25, { bold = true }))
        table.insert(body, self:text(c.ex2_vi, 17, { color = GRAY }))
    end
    local bottom = shown and self:buttons({
        { text = "CHƯA NHỚ", font_size = 22, callback = self:unlocked(function() self:onRecall(q, false) end) },
        { text = "NHỚ RỒI  ✓", font_size = 22, callback = self:unlocked(function() self:onRecall(q, true) end) },
    }, 2, 78) or self:buttons({ { text = "XEM NGHĨA  ▶", font_size = 23, callback = self:unlocked(function() self:showRecall(q, true) end) } }, 1, 78)
    self:questionScreen(q, body, bottom)
end

function Journey:onRecall(q, remembered)
    local r = self.run
    L.recall(self.st, q.card.w, remembered, self:today())
    r.last_q = remembered and q or nil
    self:graded(remembered, q.card)
    if not remembered and r.kind ~= "test" and not r.requeued[q.card.w] then
        r.requeued[q.card.w] = true
        table.insert(r.steps, { type = "q", w = q.card.w, kind = "cloze" })
    end
    self:saveSoon()
    self:nextStep()
end

function Journey:onAnswer(q, choice)
    local r, st = self.run, self.st
    local today = self:today()
    local right = choice == q.answer
    local step = r.steps[r.i]
    if step.type == "new" then -- a guess at a word never seen: points, and not counted as a mistake
        L.guess(st, right)
        r.guesses, r.guessed = r.guesses + 1, r.guessed + (right and 1 or 0)
        if L.learn(st, q.card.w, today) then r.learned = r.learned + 1 end
        self:saveSoon()
        return self:showCard(q.card, {
            verdict = right and string.format("ĐÚNG RỒI!  +%d", L.XP.right) or "TỪ MỚI  ·  GHI NHỚ NHÉ",
            sub = not right and ("Bạn đoán: " .. q.options[choice]) or nil, known = right,
        })
    end
    L.answer(st, q.card.w, right, today, q.kind, q.think)
    r.last_q = right and q or nil
    if r.kind == "test" and (r.big or self.idx[q.card.w].map == r.map) then -- the pass mark: the chặng's words (all, Boss lớn)
        r.here, r.here_right = r.here + 1, r.here_right + (right and 1 or 0)
        r.asked[q.card.w] = right
    end
    if step.confirm then
        if right then L.know(st, q.card.w, today) end
        table.insert(right and r.confirmed or r.unconfirmed, q.card.w)
    end
    self:graded(right, q.card)
    if not right then
        if r.kind == "test" then
            table.insert(r.missed, { w = q.card.w, kind = q.kind })
        elseif not r.requeued[q.card.w] then -- once more at the end, in another sentence
            r.requeued[q.card.w] = true
            table.insert(r.steps, { type = "q", w = q.card.w, kind = L.other_kind(q.kind) })
        end
    end
    self:saveSoon()
    if not right then return self:showFeedback(q, choice) end
    self:nextStep()
end

-- "I knew this word already": its practice is dropped and one question at the end of the lesson confirms it (one
-- guess may be luck): its second sentence, not seen yet, to fill in, recalled before the options show; right there, it
-- comes back in 4 days instead of tomorrow.
function Journey:knowWord(c)
    local r = self.run
    for j = #r.steps, r.i + 1, -1 do
        if r.steps[j].practice and r.steps[j].w == c.w then table.remove(r.steps, j) end
    end
    table.insert(r.steps, { type = "q", w = c.w, kind = "cloze2", think = true, confirm = true })
    r.flash = { "✓ ĐÃ BIẾT  ·  XÁC NHẬN 1 CÂU CUỐI BÀI" } -- on the next question's picture: the tap visibly did something
    self:nextStep()
end


-- Largest bold size (from `size` down to `min`) at which `str` fits on one line of the content width.
function Journey:oneLine(str, size, min)
    while size > min and TextWidget:new{ text = str, face = Font:getFace("cfont", size), bold = true }:getSize().w > self.inner_w do
        size = size - 1
    end
    return size
end

-- A word's card: the word, its sentence(s) and usage notes. In a lesson (after the question that introduced it) it has
-- the verdict on top and one sentence; in the notebook both sentences and the synonyms.
-- o: { verdict, sub, known (offer "already knew it"), ex_label, notebook = { page, tab } }
function Journey:showCard(c, o)
    local Y = self.layout
    local m = self.idx[c.w] and self.maps[self.idx[c.w].map]
    local children = {}
    if self.run and not o.notebook then
        self.run.flash = nil
        table.insert(children, self:progress())
    end
    if o.verdict then
        local v = { self:text(o.verdict, 24, { bold = true, align = "center" }) }
        if o.sub then table.insert(v, self:text(o.sub, 18, { align = "center" })) end
        table.insert(children, self:card(v, { invert = true, pad = px(10) }))
    end
    table.insert(children, self:card({
        self:text(string.format("%s  ·  %s%s", c.lv or "", POS_UP[c.pos] or "", m and ("  ·  " .. m.topic.name_up) or ""),
            15, { bold = true, color = GRAY }),
        self:gap(2),
        self:text(c.w, self:oneLine(c.w, Y.word, 26), { bold = true }),
        self:text(c.ipa or "", 19, { color = GRAY }),
        self:gap(4),
        self:text(c.vi, Y.vi, { bold = true }),
    }))
    local ex = {
        self:text(o.ex_label or (o.notebook and "VÍ DỤ" or "TRONG CÂU VỪA RỒI"), 15, { bold = true, color = GRAY }),
        self:gap(4),
        self:rich(c.ex, Y.ex),
        self:gap(2),
        self:text(c.ex_vi, Y.ex_vi, { color = GRAY }),
    }
    if o.notebook then
        for _, x in ipairs({ self:gap(12), self:rich(c.ex2, Y.ex), self:gap(2), self:text(c.ex2_vi, Y.ex_vi, { color = GRAY }) }) do
            table.insert(ex, x)
        end
    end
    table.insert(children, self:card(ex, { thin = true }))
    local more = {}
    local notes = { { "Hay đi với:", c.col }, { "Đồng nghĩa:", c.syn }, { "Mẹo:", c.tip } }
    for _, f in ipairs(notes) do
        if f[2] and f[2] ~= "" then
            if #more > 0 then table.insert(more, self:gap(6)) end
            table.insert(more, self:rich("*" .. f[1] .. "* " .. f[2]:gsub("%*", ""), Y.note)) -- label in bold
        end
    end
    if #more > 0 then table.insert(children, self:card(more, { thin = true })) end
    if o.notebook then
        local back = function() self:showNotebook(o.notebook.page, o.notebook.tab) end
        return self:render("Sổ tay", nil, back, children,
            self:buttons({ { text = "◀  QUAY LẠI SỔ TAY", font_size = 23, callback = back } }, 1, 72))
    end
    local row = { { text = "TIẾP TỤC  ▶", font_size = 23, callback = self:unlocked(function() self:nextStep() end) } }
    if o.known then
        table.insert(row, 1, { text = "ĐÃ BIẾT TỪ NÀY", font_size = 21, callback = self:unlocked(function() self:knowWord(c) end) })
    end
    self:render(self:runTitle(), nil, function() self:quitRun() end, children, self:buttons(row, #row, 72), self:maybeFlash())
    self:lockTaps()
end

-- After a wrong answer: the right answer in its sentence, with the translation.
function Journey:showFeedback(q, choice)
    local c = q.card
    local sentence, sentence_vi = filled(q)
    local other, other_vi = c.ex2, c.ex2_vi -- a second sentence with the word
    if sentence == c.ex2 then other, other_vi = c.ex, c.ex_vi end
    local picked = q.options[choice]
    local mixed = self.idx[picked] -- picked another word of the game: say what it means (or which word a picked
    if mixed then picked = picked .. " (" .. mixed.card.vi .. ")" -- meaning belongs to), so the two don't blur
    elseif q.src and q.src[picked] then picked = picked .. " (= " .. q.src[picked] .. ")" end
    local s = self.st.words[c.w]
    local often = s and s.x >= 3 and string.format("Bạn đã sai từ này %d lần: nó nằm trong Sổ tay › Hay quên.", s.x)
    self:render(self:runTitle(), nil, function() self:quitRun() end, {
        self:progress(),
        self:card({
            self:text("CHƯA ĐÚNG", 26, { bold = true, align = "center" }),
            self:text("Bạn chọn: " .. picked .. "   ·   Đáp án: " .. q.options[q.answer], 18, { align = "center" }),
            often and self:text(often, 16, { align = "center" }) or nil,
        }, { invert = true, pad = px(10) }),
        self:card({
            self:text(c.w, 34, { bold = true }),
            self:text((c.ipa or "") .. "   ·   " .. (POS_VI[c.pos] or c.pos or ""), 17, { color = GRAY }),
            self:gap(4),
            self:text(c.vi, 23, { bold = true }),
        }),
        self:card({
            self:text("TRONG CÂU NÀY", 14, { bold = true, color = GRAY }),
            self:gap(4),
            self:rich(sentence, 22),
            self:gap(4),
            self:text(sentence_vi or "", 18, { color = GRAY }),
            self:gap(12),
            self:text("VÍ DỤ KHÁC", 14, { bold = true, color = GRAY }),
            self:gap(4),
            self:rich(other, 19),
            self:text(other_vi, 16, { color = GRAY }),
        }, { thin = true }),
    }, self:buttons({ { text = "TIẾP TỤC  ▶", font_size = 23, callback = self:unlocked(function() self:nextStep() end) } }, 1, 72),
        self:maybeFlash())
    self:lockTaps()
end

-- Matching: the lesson's words on the left, their meanings (shuffled) on the right; tap one of each to pair them.
-- Once all are paired, the rows show each word next to its meaning.
function Journey:showMatch(step)
    local r = self.run
    local mt = r.match
    if not mt or mt.step ~= step then
        local left, right = {}, {}
        for i, w in ipairs(step.words) do left[i], right[i] = w, w end
        shuffle(left)
        repeat shuffle(right) until #right < 3 or (function()
            for i = 1, #right do if right[i] ~= left[i] then return true end end
        end)()
        mt = { step = step, left = left, right = right, done_l = {}, done_r = {}, matched = 0, mistakes = 0 }
        mt.pick = { side = "L", i = 1 } -- the next English word is picked already: one tap per pair on the slow screen
        r.match = mt
    end
    local sep = px(10)
    local cw = math.floor((self.card_w - sep) / 2)
    local th = px(self.layout.tile)
    local function tile(side, i)
        local w = side == "L" and mt.left[i] or mt.right[i]
        local done = side == "L" and mt.done_l[i] or (side == "R" and mt.done_r[i])
        local picked = mt.pick and mt.pick.side == side and mt.pick.i == i
        local border = done and Size.border.thin or Size.border.thick
        local pad = px(8)
        local iw, ih = cw - 2 * (pad + border), th - 2 * (pad + border)
        local label = TextBoxWidget:new{ text = side == "L" and w or self.idx[w].card.vi, width = iw, alignment = "center",
            face = Font:getFace("cfont", side == "L" and 21 or 18), bold = side == "L",
            fgcolor = done and not mt.complete and Blitbuffer.COLOR_GRAY_9 or nil }
        local f = FrameContainer:new{ width = cw, height = th, bordersize = border, radius = Size.radius.window, padding = pad,
            background = Blitbuffer.COLOR_WHITE, invert = picked,
            CenterContainer:new{ dimen = Geom:new{ w = iw, h = ih }, label } }
        if done or mt.complete then return f end
        return Tap:new{ callback = self:unlocked(function() self:onTile(side, i) end), f }
    end
    local grid = VerticalGroup:new{ align = "left" }
    for i = 1, #mt.left do
        if i > 1 then table.insert(grid, VerticalSpan:new{ width = px(8) }) end
        table.insert(grid, hgroup({ tile("L", i), HorizontalSpan:new{ width = sep }, tile("R", i) }, "top"))
    end
    if r.flash and not mt.note then mt.note = r.flash[2] or r.flash[1] end -- the last answer's note, not lost
    local note = mt.note or " "
    r.flash = nil
    local head = self:card({
        self:text("GHÉP TỪ VỚI NGHĨA", 15, { bold = true, color = GRAY }),
        self:gap(4),
        self:text("Chạm nghĩa của từ đang tô đen (chạm từ khác để đổi).", 17, { color = mt.complete and nil or GRAY }),
        self:gap(4),
        self:text(note, 19, { bold = true }),
    }, { invert = mt.complete })
    local bottom = mt.complete and self:buttons({ { text = "TIẾP TỤC  ▶", font_size = 23,
        callback = self:unlocked(function() r.match = nil; self:nextStep() end) } }, 1, 72) or nil
    self:render(self:runTitle(), nil, function() self:quitRun() end, { self:progress(), head, grid }, bottom)
    self:lockTaps(mt.complete and 0.6 or 0.4) -- a double tap must not pair twice
end

function Journey:onTile(side, i)
    local r = self.run
    local mt = r.match
    if not mt.pick or mt.pick.side == side then -- first pick, or a change of mind on the same side
        mt.pick, mt.note = { side = side, i = i }, nil
        return self:showMatch(mt.step)
    end
    local li = side == "L" and i or mt.pick.i
    local ri = side == "R" and i or mt.pick.i
    local lw, rw = mt.left[li], mt.right[ri]
    mt.pick = nil
    if self.idx[lw].card.vi == self.idx[rw].card.vi then -- same meaning counts (two words can share one)
        mt.done_l[li], mt.done_r[ri], mt.matched = true, true, mt.matched + 1
        mt.note = "✓  " .. lw .. " = " .. self.idx[lw].card.vi
        for j = 1, #mt.left do if not mt.done_l[j] then mt.pick = { side = "L", i = j }; break end end
        if mt.matched == #mt.left then
            mt.complete = true
            for j, w in ipairs(mt.step.words) do mt.left[j], mt.right[j] = w, w end -- each word next to its meaning
            local right = mt.mistakes == 0
            L.score(self.st, right)
            self:graded(right)
            r.flash = nil
            mt.note = right and string.format("GHÉP ĐÚNG HẾT!  +%d", L.XP.right)
                or string.format("XONG! Sai %d lần, lần sau sẽ tốt hơn.", mt.mistakes)
            self:save()
        end
    else
        mt.mistakes = mt.mistakes + 1
        L.miss(self.st, lw)
        mt.note = "✗  " .. lw .. " không có nghĩa là «" .. self.idx[rw].card.vi .. "»"
        mt.pick = { side = "L", i = li } -- try that word again
    end
    self:showMatch(mt.step)
end

function Journey:achievementsNow(r) -- r: the run (or a grammar fight) just finished
    r = r or self.run
    return L.check_achievements(self.st, self.ach_list, {
        hour = tonumber(os.date("%H")), gap = self.gap_days, session_right = r.right, session_total = r.total,
        nwords = #self.all, nmaps = #self.maps, best = Streak.get().best }, self:today())
end

function Journey:finishLesson()
    local r, st = self.run, self.st
    local today = self:today()
    local m = self.maps[r.map]
    st.sessions = (st.sessions or 0) + 1
    if r.kind == "retry" then st.retry = nil end
    local ndue = #L.due(st, today)
    local goal = L.finish_day(st, today, L.totals(st) >= #self.all, ndue)
    local new_ach = self:achievementsNow()
    self:save()
    local titles = { review = "Ôn tập xong!", retry = "Ôn xong từ sai!" }
    local labels = { review = "ÔN TẬP XONG", retry = "ÔN XONG, ĐÁNH LẠI BOSS NHÉ" }
    local third = r.kind == "lesson" and { tostring(r.learned), "từ mới" } or { tostring(r.total), "câu đã ôn" }
    local buttons = {}
    local k = L.next_lesson(st, m)
    if r.kind == "lesson" and k and r.guesses >= 4 and r.guessed >= r.guesses - 1 and r.right >= 0.9 * r.total
        and not st.passed[m.id] and L.can_skip(st, m) then -- most new words guessed, nearly all the rest right
        table.insert(buttons, { text = "THẤY DỄ? ĐÁNH BOSS VƯỢT CHẶNG", font_size = 21, callback = function() self:testNode(r.map, k) end })
    end
    self:showResult({
        title = titles[r.kind] or string.format("Xong bài %d!", r.lesson),
        map = m, label = labels[r.kind] or string.format("HOÀN THÀNH BÀI %d/%d", r.lesson, #L.lessons(m)),
        stats = { { "+" .. thousands(st.xp - r.xp0), "điểm" },
            { string.format("%d%%", r.total > 0 and math.floor(100 * r.right / r.total + 0.5) or 100), "câu đúng" },
            third, { tostring((Streak.current())), "ngày liên tiếp" } },
        goal = { text = goal and string.format("✓ Xong mục tiêu hôm nay!  +%d điểm thưởng", L.XP.goal) or self:goalLine(),
            ratio = self:dayProgress() },
        achievements = new_ach, buttons = buttons,
        note = (#r.confirmed > 0 or #r.unconfirmed > 0) and ( -- the "ĐÃ BIẾT" words, confirmed at the end
            (#r.confirmed > 0 and string.format("Đã xác nhận: %s (ôn lại sau 4 ngày). ", table.concat(r.confirmed, ", ")) or "")
            .. (#r.unconfirmed > 0 and string.format("Chưa chắc: %s (ôn lại ngày mai).", table.concat(r.unconfirmed, ", ")) or "")) or nil,
    })
end

function Journey:finishTest()
    local r, st = self.run, self.st
    local m = self.maps[r.map]
    local before = st.passed[m.id] or 0
    local got, first
    if r.skip then -- a test to skip the chặng: no retry lesson if it fails, the lessons are still there
        got = L.finish_skip(st, m, r.here_right, r.own or r.here, self:today(), r.asked)
        first = got > 0
    else
        got, first = L.finish_test(st, m, r.here_right, r.own or r.here) -- a fight lost early: the unasked count as missed
        if got > 0 then
            if st.retry and st.retry.map == m.id then st.retry = nil end
        elseif before == 0 then -- the missed words come back as cards and questions before the next try
            st.retry = { map = m.id, missed = r.missed }
        end
    end
    local today = self:today()
    local goal = L.finish_day(st, today, L.totals(st) >= #self.all, #L.due(st, today))
    local new_ach = self:achievementsNow()
    self:save()
    local nxt = self.maps[r.map + 1]
    local note
    if r.skip then
        note = got > 0 and ("Vượt chặng! Từ bạn trả lời đúng sẽ ôn lại sau 4 ngày, từ trả lời sai thì ôn ngày mai."
                .. (nxt and string.format(" Mở chặng %d: %s.", r.map + 1, nxt.topic.name) or ""))
            or string.format("%sChưa vượt được (cần đúng %d/%d câu). Cứ học từng bài nhé!", hearts(r) <= 0 and "Hết tim! " or "",
                L.need(r.own, L.SKIP_PASS), r.own)
    elseif got == 0 then
        note = before > 0 and ("Chặng này vẫn giữ kỷ lục " .. stars(before) .. ".")
            or string.format("%sCần đúng %d/%d câu về từ của chặng. Từ sai: %s. Ôn lại rồi đánh lại nhé.",
                hearts(r) <= 0 and "Hết tim! " or "", L.need(r.own), r.own, missed_words(r))
    elseif first then
        note = nxt and string.format("Mở chặng %d: %s (%s)", r.map + 1, nxt.topic.name, HALF[nxt.half]) or "Bạn đã đi hết hành trình!"
    else
        note = got > before and "Kỷ lục mới của chặng đã được lưu." or ("Kỷ lục của chặng vẫn là " .. stars(before) .. ".")
    end
    self:showResult({
        title = "Kết quả trận boss",
        map = m, label = got > 0 and string.format("%s CHẶNG %d!  %s", r.skip and "VƯỢT" or (r.big and "THẮNG BOSS LỚN" or "THẮNG BOSS"), r.map, stars(got))
            or (r.skip and "CHƯA VƯỢT ĐƯỢC" or "CHƯA THẮNG BOSS"),
        stats = r.total > r.here and { -- the pass mark counts the chặng's words; older words are shown apart
                { string.format("%d/%d", r.here_right, r.own), "từ của chặng" },
                { string.format("%d/%d", r.right - r.here_right, r.total - r.here), "từ đã học trước" },
                { "+" .. thousands(st.xp - r.xp0), "điểm" } }
            or { { string.format("%d/%d", r.here_right, r.own), "câu đúng" }, { "+" .. thousands(st.xp - r.xp0), "điểm" },
                { tostring((Streak.current())), "ngày liên tiếp" } },
        note = note, achievements = new_ach,
        goal = goal and { text = string.format("✓ Xong mục tiêu hôm nay!  +%d điểm thưởng", L.XP.goal), ratio = 1 } or nil,
    })
end

-- Result of a lesson or test. o: { title, map, label, stats, goal = { text, ratio }, note, achievements, buttons, go_on }
function Journey:showResult(o)
    self.run = nil
    local cards = {}
    local h = math.floor((self.card_w - 2 * Size.border.thick) * 480 / 1188)
    table.insert(cards, self:card({ self:picture(o.map, h, o.label, nil, o.map.topic.name) }, { pad = 0 }))
    table.insert(cards, self:stats(o.stats))
    if o.goal then
        table.insert(cards, self:card({ self:text(o.goal.text, 19, { bold = true }), self:gap(6), self:bar(o.goal.ratio) }, { thin = true }))
    end
    if o.note then table.insert(cards, self:card({ self:text(o.note, 19, { align = "center" }) }, { thin = true })) end
    for i, a in ipairs(o.achievements or {}) do
        if i > 3 then break end
        local pic = self:art(a[4] .. ".png", px(90), px(90))
        table.insert(cards, self:card({ hgroup({
            pic or HorizontalSpan:new{ width = 0 }, HorizontalSpan:new{ width = px(14) },
            vgroup({ self:text("THÀNH TÍCH MỚI!", 14, { bold = true, color = GRAY, width = self.inner_w - px(104) }),
                self:text(a[2], 22, { bold = true, width = self.inner_w - px(104) }),
                self:text(a[3], 16, { width = self.inner_w - px(104) }) }),
        }) }, { thin = true }))
    end
    local rows = {}
    for _, b in ipairs(o.buttons or {}) do table.insert(rows, b) end
    local nxt = o.go_on ~= false and self:nextAction()
    if nxt then
        local moved = nxt.k and not nxt.review and o.map and self.maps[L.current(self.st, self.maps)] ~= o.map -- a new chặng opened
        table.insert(rows, { text = (nxt.k and not nxt.review) and (moved and string.format("SANG CHẶNG %d  ·  BÀI %d  ▶",
                L.current(self.st, self.maps), nxt.k) or string.format("HỌC TIẾP  ·  BÀI %d  ▶", nxt.k)) or nxt.label,
            font_size = 22, callback = nxt.action })
    end
    table.insert(rows, { text = "VỀ TRANG CHÍNH", callback = function() self:showHome() end })
    for _, b in ipairs(rows) do b.callback = self:unlocked(b.callback) end -- the last answer's double tap lands here
    while self:render(o.title, nil, function() self:showHome() end, cards, self:buttons(rows, 1, 64), "flashui") < 0 and #cards > 2 do
        table.remove(cards) -- too many new achievements for one screen: the achievements screen lists them all anyway
    end
    self:lockTaps(0.8)
end

