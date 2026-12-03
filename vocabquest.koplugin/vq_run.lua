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
local EDGE = C.EDGE
local px = C.px
local thousands = C.thousands
local stars = C.stars
local shuffle = C.shuffle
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
        UIManager:show(InfoMessage:new{ text = string.format("Boss lớn (mỗi %d chặng): hỏi lại cả từ cũ của các chặng trước. "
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
    return self:bar((r.i - 1) / #r.steps, self.card_w) -- 6, as every bar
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
    if step.type == "card" then return self:showCard(e.card, { verdict = "Từ sai khi đánh boss", ex_label = "Ví dụ" }) end
    local q = step.q or L.question(e.card, step.type == "new" and "new" or step.kind, e.dest, self.all)
    q.think = step.think
    if step.confirm then q.label = "Xác nhận từ đã biết  ·  " .. KIND[q.kind] end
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
    local head = hit and "✓ Boss −1" or (r.combo >= 3 and string.format("✓ %d câu đúng liền", r.combo) or "✓ Đúng")
    if not hit then head = head .. string.format("  +%d", L.XP.right + (bonus and L.XP.combo or 0)) end -- a hit: room for the meaning
    r.flash = { c and string.format("%s  ·  %s = %s", head, c.w, c.vi) or head,
        c and string.format("%s  ·  %s = %s", head, c.w, (c.vi:match("^[^;,]+") or c.vi):gsub("%s+$", "")) or head, head }
end

-- The sentence of a question with the answer in bold, and its translation.
local function filled(q)
    if q.x then return q.x.en, q.x.vi end
    if q.kind == "new" or q.kind == "meaning1" then return q.card.ex, q.card.ex_vi end
    if q.kind == "meaning" or q.kind == "recall" then return q.card.ex2, q.card.ex2_vi end
    if q.kind == "vi2en" or q.kind == "cloze2" then return q.card.ex2, q.card.ex2_vi end
    return (q.card.cz:gsub("___", "*" .. q.card.cz_a:gsub("%%", "%%%%") .. "*", 1)), q.card.cz_vi
end

-- The question part of the screen: the word's chặng picture (with the last answer's note on it) and a card.
function Journey:questionScreen(q, body, bottom)
    local r = self.run
    local m = self.maps[self.idx[q.card.w].map]
    local h = math.floor((self.card_w - 2 * Size.border.thin) * self.layout.pic)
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
        UIManager:show(InfoMessage:new{ text = "Mẹo: trả lời đúng thì chạm dòng ✓ … › để xem lại câu vừa làm và bản dịch.", timeout = 4 })
    end
    if flash then table.insert(body, 1, self:gap(8)); table.insert(body, 1, self:note(flash, tap)) end
    self.pending_lookup = (q.kind == "vi2en" and "" or (q.text or "")) .. " " .. ((q.kind == "meaning" or q.kind == "meaning1" or q.kind == "new") and "" or table.concat(q.options or {}, " ")) -- hold: look up its words
    self.spring_after = 2 -- the spare height under the picture: the question stays by its answers (review 2/12)
    self:render(self:runTitle(), nil, function() self:quitRun() end, {
        self:progress(),
        self:card({ self:picture(m, h, nil, nil, nil, nil, nil,
            r.kind == "test" and r.hearts_max and self:bossHud(r.own - r.here_right, r.own, hearts(r), r.hearts_max)) }, { pad = 0 }),
        self:card(body),
    }, bottom)
    self:lockTaps()
end

-- "Think first": the question without its options, so the word is recalled before it can be recognised; one tap shows
-- the options.
local THINK = { vi2en = "Nghĩ ra từ tiếng Anh, rồi xem các lựa chọn", cloze = "Nghĩ ra từ cần điền, rồi xem các lựa chọn",
    cloze2 = "Nghĩ ra từ cần điền, rồi xem các lựa chọn", meaning = "Nghĩ ra nghĩa từ in đậm, rồi xem các lựa chọn",
    meaning1 = "Nghĩ ra nghĩa từ in đậm, rồi xem các lựa chọn" }

-- One question: the sentence and four answers in 2 x 2 (a "think first" question: the options after a tap).
function Journey:showQuestion(q)
    local labels = {}
    for n, opt in ipairs(q.options) do labels[n] = opt end
    local rows = {}
    for n in ipairs(q.options) do -- always 2 x 2, one font size for all four
        rows[n] = { text = labels[n], align = "left", font_size = 19, font_bold = false, callback = self:unlocked(function() self:onAnswer(q, n) end) }
    end
    local hidden = q.think and not q.revealed and THINK[q.kind]
    local body = {
        self:text((self.run and self.run.kind == "test" and not self.run.big and self.idx[q.card.w].map ~= self.run.map and "Ôn từ cũ · không mất tim  ·  " or "")
            .. (hidden and (q.label and ("Xác nhận từ đã biết  ·  " .. hidden) or hidden) or q.label or KIND[q.kind]), 15,
            { bold = true, color = GRAY }),
        self:gap(6),
    }
    if q.kind == "vi2en" then -- the meaning, its part of speech and a sentence using it, in Vietnamese
        table.insert(body, self:text(q.text, 30, { bold = true }))
        table.insert(body, self:text(POS_VI[q.card.pos] or q.card.pos or "", 17, { color = GRAY }))
        table.insert(body, self:gap(8))
        table.insert(body, self:text(q.card.ex2_vi, 19, { color = GRAY }))
    else
        table.insert(body, self:rich(q.text, 30, nil, { serif = true }))
    end
    if q.hint then
        table.insert(body, self:gap(10))
        table.insert(body, self:text(q.hint, 19, { color = GRAY }))
    end
    self:questionScreen(q, body, hidden and self:buttons({ { text = "Xem các lựa chọn  ›", font_size = 19,
        callback = self:unlocked(function() q.revealed = true; self:showQuestion(q) end) } }, 1, 64) or self:buttons(rows, 2, 78))
end

-- A word known for a while: remember its meaning first, then check it; no options to guess from.
function Journey:showRecall(q, shown)
    local c = q.card
    local body = {
        self:text(shown and "Nghĩa của từ in đậm" or "Bạn còn nhớ nghĩa từ in đậm?", 15, { bold = true, color = GRAY }),
        self:gap(6),
        self:rich(q.text, 26, nil, { serif = true }),
    }
    if shown then
        table.insert(body, self:gap(10))
        table.insert(body, self:text(c.vi, 25, { bold = true }))
        table.insert(body, self:text(c.ex2_vi, 17, { color = GRAY }))
    end
    local bottom = shown and self:buttons({
        { text = "Chưa nhớ", callback = self:unlocked(function() self:onRecall(q, false) end) },
        { text = "Nhớ rồi  ✓", primary = true, callback = self:unlocked(function() self:onRecall(q, true) end) },
    }, 2, 64) or self:buttons({ { text = "Xem nghĩa  ›", callback = self:unlocked(function() self:showRecall(q, true) end) } }, 1, 64) -- action pills, as everywhere (review 2/12)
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
        r.easy = r.easy or {}
        r.easy[q.card.w] = right or nil
        self:saveSoon()
        return self:showCard(q.card, {
            verdict = right and string.format("✓  Đúng rồi!  +%d", L.XP.right) or "Từ mới  ·  ghi nhớ nhé",
            sub = not right and ("Bạn đoán: " .. q.options[choice]) or nil, known = right,
        })
    end
    L.answer(st, q.card.w, right, today, q.kind, q.think)
    r.last_q = right and q or nil
    if r.kind == "test" and (r.big or self.idx[q.card.w].map == r.map) then -- the pass mark: the chặng's words (all, Boss lớn)
        r.here, r.here_right = r.here + 1, r.here_right + (right and 1 or 0)
        r.asked[q.card.w] = right
    end
    if step.practice and right and r.easy and r.easy[q.card.w] then r.easy[q.card.w] = "practised" end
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
-- comes back in about 3 days instead of tomorrow.
function Journey:knowWord(c)
    local r = self.run
    for j = #r.steps, r.i + 1, -1 do
        if r.steps[j].practice and r.steps[j].w == c.w then table.remove(r.steps, j) end
    end
    table.insert(r.steps, { type = "q", w = c.w, kind = "cloze2", think = true, confirm = true })
    r.flash = { "✓ Đã biết  ·  xác nhận 1 câu cuối bài" } -- on the next question's picture: the tap visibly did something
    self:nextStep()
end


-- Largest bold size (from `size` down to `min`) at which `str` fits on one line of the content width.
function Journey:oneLine(str, size, min)
    while size > min and TextWidget:new{ text = str, face = C.serif(size, true) }:getSize().w > self.inner_w do -- the word, in serif bold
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
    local word = {}
    if o.verdict then -- the answer's verdict on top of the word's card
        word = { self:verdict(o.verdict, o.sub), self:gap(10), self:rule(), self:gap(10) }
    end
    for _, x in ipairs({
        self:text(string.format("%s  ·  %s%s", c.lv or "", POS_VI[c.pos] or c.pos or "", m and ("  ·  " .. m.topic.name) or ""),
            15, { color = GRAY }),
        self:gap(2),
        self:text(c.w, self:oneLine(c.w, Y.word, 26), { bold = true, serif = true }),
        self:text(c.ipa or "", 19, { color = GRAY }),
        self:gap(4),
        self:text(c.vi, Y.vi, { bold = true }),
    }) do table.insert(word, x) end
    table.insert(children, self:card(word))
    local ex = {
        self:text(o.ex_label or (o.notebook and "Ví dụ" or "Trong câu vừa rồi"), 14, { color = GRAY }), -- labels regular: fewer bolds (review 2/12)
        self:gap(4),
        self:rich(c.ex, Y.ex, nil, { serif = true }),
        self:gap(2),
        self:text(c.ex_vi, Y.ex_vi, { color = GRAY }),
    }
    local ex1 = { ex[1], ex[2], ex[3], ex[4], ex[5] } -- the first example alone: when both don't fit
    if o.notebook then
        for _, x in ipairs({ self:gap(12), self:rich(c.ex2, Y.ex, nil, { serif = true }), self:gap(2), self:text(c.ex2_vi, Y.ex_vi, { color = GRAY }) }) do
            table.insert(ex, x)
        end
    end
    table.insert(children, self:card(ex))
    local ex_at = #children
    local more = {}
    local notes = { { "Hay đi với:", c.col }, { "Đồng nghĩa:", c.syn }, { "Mẹo:", c.tip } }
    for _, f in ipairs(notes) do
        if f[2] and f[2] ~= "" then
            if #more > 0 then table.insert(more, self:gap(6)) end
            table.insert(more, self:rich(f[1] .. " " .. f[2]:gsub("%*", ""), Y.note)) -- label regular: fewer bolds (review 2/12)
        end
    end
    if #more > 0 then table.insert(children, self:card(more)) end
    if o.notebook then
        local back = function() self:showNotebook(o.notebook.page, o.notebook.tab) end
        local function show()
            self.pending_lookup = c.w .. " " .. c.ex .. " " .. (c.ex2 or "") -- hold: look up its words (each render uses it up)
            return self:render("Sổ tay", nil, back, children, self:buttons({ { text = "‹  Quay lại sổ tay", callback = back } }, 1, 62))
        end
        if show() < 0 then children[ex_at] = self:card(ex1); show() end -- a long word: its second example left out
        return
    end
    local row = { { text = "Tiếp tục  ›", font_size = 21, primary = true, callback = self:unlocked(function() self:nextStep() end) } }
    if o.known then
        table.insert(row, 1, { text = "Đã biết từ này", font_size = 19, callback = self:unlocked(function() self:knowWord(c) end) })
    end
    self.pending_lookup = c.w .. " " .. c.ex .. " " .. (c.ex2 or "") -- hold: look up its words
    self:render(self:runTitle(), nil, function() self:quitRun() end, children, self:buttons(row, #row, 64))
    self:lockTaps()
end

-- After a wrong answer: the right answer in its sentence, with the translation.
function Journey:showFeedback(q, choice)
    local c = q.card
    local sentence, sentence_vi = filled(q)
    local other, other_vi = c.ex2, c.ex2_vi -- a second sentence with the word
    if sentence == c.ex2 then other, other_vi = c.ex, c.ex_vi end
    local s = self.st.words[c.w]
    local often = s and s.x >= 3 and string.format("Bạn đã sai từ này %d lần: nó nằm trong Sổ tay › Hay quên.", s.x)
    local others = {} -- what each other option means, so the learner sees why it doesn't fit
    for i, o in ipairs(q.options) do
        if i ~= q.answer then
            local e, g = self.idx[o], c.og and c.og[o]
            local mean = e and e.card.vi or g or (q.src and q.src[o]) or nil -- a meaning option: its English word
            if mean then table.insert(others, o .. " = " .. mean) end
        end
    end
    local word = {
        self:verdict("✗  Chưa đúng", "Bạn chọn: " .. q.options[choice] .. "   ·   Đáp án: " .. q.options[q.answer]
            .. (often and ("\n" .. often) or "")),
        self:gap(10), self:rule(), self:gap(10),
        self:text(c.w, self:oneLine(c.w, 32, 24), { bold = true, serif = true }),
        self:text((c.ipa or "") .. "   ·   " .. (POS_VI[c.pos] or c.pos or ""), 17, { color = GRAY }),
        self:gap(4),
        self:text(c.vi, 22, { bold = true }),
    }
    local function ex(second) -- the sentence; the other options; a second example when there is room
        local t = {
            self:text("Trong câu này", 14, { bold = true, color = GRAY }),
            self:gap(4),
            self:rich(sentence, 21, nil, { serif = true }),
            self:gap(4),
            self:text(sentence_vi or "", 17, { color = GRAY }),
        }
        if #others > 0 then
            for _, x in ipairs({ self:gap(12), self:text("Các đáp án khác", 14, { bold = true, color = GRAY }), self:gap(4),
                self:text(table.concat(others, "  ·  "), 16) }) do table.insert(t, x) end
        end
        if second then
            for _, x in ipairs({ self:gap(12), self:text("Ví dụ khác", 14, { bold = true, color = GRAY }), self:gap(4),
                self:rich(other, 19, nil, { serif = true }), self:text(other_vi, 16, { color = GRAY }) }) do table.insert(t, x) end
        end
        return t
    end
    local bottom = self:buttons({ { text = "Tiếp tục  ›", font_size = 21, primary = true,
        callback = self:unlocked(function() self:nextStep() end) } }, 1, 64)
    self.pending_lookup = sentence .. " " .. (other or "") .. " " .. table.concat(q.options or {}, " ") -- hold: look up its words
    if self:render(self:runTitle(), nil, function() self:quitRun() end, { self:progress(), self:card(word), self:card(ex(true)) },
            bottom) < 0 then -- a long one: without the second example
        self.pending_lookup = sentence .. " " .. (other or "") -- hold: look up its words
        self:render(self:runTitle(), nil, function() self:quitRun() end, { self:progress(), self:card(word), self:card(ex(false)) },
            bottom)
    end
    self:lockTaps()
end

-- Matching: the lesson's words on the left, their meanings (shuffled) on the right; tap one of each to pair them.
-- Once all are paired, the rows show each word next to its meaning.
function Journey:showMatch(step)
    local r = self.run
    local mt = r.match
    -- e-ink: the first and the last screen of a match clean up ("partial", REAGL); the taps between redraw with "ui",
    -- which doesn't wait for the previous refresh to finish (REAGL does: quick taps piled up, the user 2/12 "giật")
    local fresh = not mt or mt.step ~= step
    if fresh then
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
    local function tile(side, i, th)
        local w = side == "L" and mt.left[i] or mt.right[i]
        local done = side == "L" and mt.done_l[i] or (side == "R" and mt.done_r[i])
        local picked = mt.pick and mt.pick.side == side and mt.pick.i == i
        local border = picked and px(4) or (done and 0 or Size.border.thin) -- picked: a thick black frame (a black fill turns white in night mode)
        local pad = px(8)
        local iw, ih = cw - 2 * (pad + border), th - 2 * (pad + border)
        local label = TextBoxWidget:new{ text = side == "L" and w or self.idx[w].card.vi, width = iw, alignment = "center",
            face = side == "L" and C.serif(18, true) or Font:getFace("cfont", 18),
            fgcolor = (done and not mt.complete) and GRAY or nil,
            bgcolor = done and Blitbuffer.COLOR_GRAY_E or nil } -- the tile's own fill
        local f = FrameContainer:new{ width = cw, height = th, bordersize = border, color = picked and Blitbuffer.COLOR_BLACK or EDGE, radius = px(12), padding = pad,
            background = done and Blitbuffer.COLOR_GRAY_E or Blitbuffer.COLOR_WHITE,
            CenterContainer:new{ dimen = Geom:new{ w = iw, h = ih }, label } }
        if done or mt.complete then return f end
        return Tap:new{ callback = self:unlocked(function() self:onTile(side, i) end), f }
    end
    if r.flash and not mt.note then mt.note = r.flash[2] or r.flash[1] end -- the last answer's note, not lost
    r.flash = nil
    local function screen(th)
    local grid = VerticalGroup:new{ align = "left" }
    for i = 1, #mt.left do
        if i > 1 then table.insert(grid, VerticalSpan:new{ width = px(8) }) end
        table.insert(grid, hgroup({ tile("L", i, th), HorizontalSpan:new{ width = sep }, tile("R", i, th) }, "top"))
    end
    local head = self:card({
        self:text("Ghép từ với nghĩa", 14, { bold = true, color = GRAY }),
        self:gap(4),
        self:text(mt.complete and "Đọc lại các cặp một lượt rồi đi tiếp." or "Chạm nghĩa của từ đang viền đậm (chạm từ khác để đổi).", 17,
            { color = mt.complete and nil or GRAY }),
        mt.note and self:gap(4) or nil,
        mt.note and self:text(mt.note, 19, { bold = true }) or nil, -- no note yet: no empty line
    })
    if mt.complete then -- the tiles stay at the bottom, as the answers of every question (review 2/12); the button under them
        grid = VerticalGroup:new{ align = "left", grid, VerticalSpan:new{ width = px(10) }, self:buttons({ { text = "Tiếp tục  ›",
            primary = true, callback = self:unlocked(function() r.match = nil; self:nextStep() end) } }, 1, 64) }
    end
    return self:render(self:runTitle(), nil, function() self:quitRun() end, { self:progress(), head }, grid,
        (not fresh and not mt.complete) and "ui" or nil)
    end
    -- the tiles take the spare height (bigger to tap, no empty band, user 2/12), less a note's line kept for later: a
    -- note appearing must not move the tiles
    local base = px(self.layout.tile)
    local function fit() -- worked out once a match (again with the button, or when a longer note no longer fits)
        local free = screen(base)
        local keep = mt.note and 0 or self:text("✓", 19, { bold = true }):getSize().h + px(4)
        mt.extra, mt.extra_done = math.max(0, math.min(base, math.floor((free - keep) / #mt.left))), mt.complete or false
        if mt.extra > 0 then screen(base + mt.extra) end
    end
    if mt.extra == nil or mt.extra_done ~= (mt.complete or false) or screen(base + mt.extra) < 0 then fit() end -- else: one render a tap
    self:lockTaps(mt.complete and 0.6 or 0.25) -- a double tap must not pair twice (short: the next tap comes quickly)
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
            mt.note = right and string.format("✓ Ghép đúng hết!  +%d", L.XP.right)
                or string.format("✓ Xong!  Sai %d lần, lần sau sẽ tốt hơn.", mt.mistakes)
            self:save()
        end
    else
        mt.mistakes = mt.mistakes + 1
        L.miss(self.st, lw)
        mt.note = "✗  " .. lw .. " không có nghĩa là “" .. self.idx[rw].card.vi .. "”"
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
    for w, v in pairs(r.easy or {}) do -- guessed and practised right, no slip in the matching either: known at once,
        local s = st.words[w]          -- its first review in about 3 days (3/12)
        if v == "practised" and s and s.x == 0 and s.b == 1 and s.d > today then L.know(st, w, today) end
    end
    local ndue = #L.due(st, today)
    local goal = L.finish_day(st, today, L.totals(st) >= #self.all, ndue)
    local new_ach = self:achievementsNow()
    self:save()
    local titles = { review = "Ôn tập xong!", retry = "Ôn xong từ sai!" }
    local labels = { review = "Ôn tập xong", retry = "Ôn xong, đánh lại boss nhé" }
    local third = r.kind == "lesson" and { tostring(r.learned), "từ mới" } or { tostring(r.total), "câu đã ôn" }
    local buttons = {}
    local k = L.next_lesson(st, m)
    if r.kind == "lesson" and k and r.guesses >= 4 and r.guessed >= r.guesses - 1 and r.right >= 0.9 * r.total
        and not st.passed[m.id] and L.can_skip(st, m) then -- most new words guessed, nearly all the rest right
        table.insert(buttons, { text = "Thấy dễ? đánh boss vượt chặng", font_size = 21, callback = function() self:testNode(r.map, k) end })
    end
    self:showResult({
        title = titles[r.kind] or string.format("Xong bài %d!", r.lesson),
        map = m, label = labels[r.kind] or string.format("Hoàn thành bài %d/%d", r.lesson, #L.lessons(m)),
        stats = { { "+" .. thousands(st.xp - r.xp0), "điểm" },
            { string.format("%d%%", r.total > 0 and math.floor(100 * r.right / r.total + 0.5) or 100), "câu đúng" },
            third, { tostring((Streak.current())), "ngày liên tiếp" } },
        goal = { text = goal and string.format("✓ Xong mục tiêu hôm nay!  +%d điểm thưởng", L.XP.goal) or self:goalLine(),
            ratio = self:dayProgress() },
        achievements = new_ach, buttons = buttons,
        note = (#r.confirmed > 0 or #r.unconfirmed > 0) and ( -- the "Đã biết" words, confirmed at the end
            (#r.confirmed > 0 and string.format("Đã xác nhận: %s (ôn lại sau khoảng 3 ngày). ", table.concat(r.confirmed, ", ")) or "")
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
        note = got > 0 and ("Từ đúng ôn lại sau khoảng 3 ngày, từ sai ôn ngày mai." -- the title already says "Vượt chặng"
                .. (nxt and string.format("\nMở chặng %d: %s.", r.map + 1, nxt.topic.name) or ""))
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
        map = m, label = got > 0 and string.format("%s chặng %d!  %s", r.skip and "Vượt" or (r.big and "Thắng boss lớn" or "Thắng boss"), r.map, stars(got))
            or (r.skip and "Chưa vượt được" or "Chưa thắng boss"),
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
    local h = math.floor((self.card_w - 2 * Size.border.thin) * 480 / 1188)
    table.insert(cards, self:pictureCard(self:picture(o.map, h), o.label, o.map.topic.name))
    table.insert(cards, self:stats(o.stats))
    if o.goal then
        table.insert(cards, self:card({ self:text(o.goal.text, 19, { bold = true }), self:gap(8), self:bar(o.goal.ratio) }))
    end
    if o.note then table.insert(cards, self:card({ self:text(o.note, 18, { align = "center" }) })) end
    for i, a in ipairs(o.achievements or {}) do
        if i > 3 then break end
        local pic = self:art(a[4] .. ".png", px(90), px(90))
        table.insert(cards, self:card({ hgroup({
            pic or HorizontalSpan:new{ width = 0 }, HorizontalSpan:new{ width = px(14) },
            vgroup({ self:text("Thành tích mới!", 14, { bold = true, color = GRAY, width = self.inner_w - px(104) }),
                self:text(a[2], 22, { bold = true, width = self.inner_w - px(104) }),
                self:text(a[3], 16, { width = self.inner_w - px(104) }) }),
        }) }))
    end
    local rows = {}
    for _, b in ipairs(o.buttons or {}) do table.insert(rows, b) end
    local nxt = o.go_on ~= false and self:nextAction()
    if nxt then
        local moved = nxt.k and not nxt.review and o.map and self.maps[L.current(self.st, self.maps)] ~= o.map -- a new chặng opened
        table.insert(rows, { text = (nxt.k and not nxt.review) and (moved and string.format("Sang chặng %d  ·  bài %d  ›",
                L.current(self.st, self.maps), nxt.k) or string.format("Học tiếp  ·  bài %d  ›", nxt.k)) or nxt.label,
            font_size = 20, callback = nxt.action })
    end
    table.insert(rows, { text = "Về trang chính", font_size = 19, callback = function() self:showHome() end })
    rows[1].primary = true -- the next step is the main action
    for _, b in ipairs(rows) do b.callback = self:unlocked(b.callback) end -- the last answer's double tap lands here
    if #rows == 2 then rows = { rows[2], rows[1] } end -- side by side: the main action on the right (review 2/12)
    local function show() -- the result in the middle of the room above its buttons, as the explanations (review 2/12)
        self.center = true
        return self:render(o.title, nil, function() self:showHome() end, cards, self:buttons(rows, #rows == 2 and 2 or 1, 60))
    end
    while show() < 0 and #cards > 2 do
        table.remove(cards) -- too many new achievements for one screen: the achievements screen lists them all anyway
    end
    self:lockTaps(0.8)
end

