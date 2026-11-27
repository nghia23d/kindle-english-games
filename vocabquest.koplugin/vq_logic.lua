-- Hành Trình Từ Vựng: learning logic with no KOReader dependencies (tested by test_logic.lua).
-- Words are learned in context, then reviewed with spaced repetition (Leitner boxes); every stop ends with a test.
local L = {}

L.INTERVALS = { 1, 3, 7, 14, 30, 60 } -- days until the next review, by box 1..6
L.MASTERED = 5                        -- box from which a word counts as mastered
L.REVIEW_CAP = 40                     -- reviews per session at most (the rest wait for the next session)
L.TEST_SIZE, L.TEST_PASS = 20, 0.8
L.GOALS = { 5, 10, 15, 20 }
L.XP = { learn = 5, right = 10, wrong = 2, goal = 30, test = 100, star = 50 }
L.RANKS = { { 0, "Tân binh" }, { 300, "Lữ khách" }, { 1000, "Nhà thám hiểm" }, { 2500, "Hiệp sĩ chữ" },
    { 5000, "Học giả" }, { 9000, "Đại sư ngôn từ" }, { 15000, "Huyền thoại" } }

---- days ------------------------------------------------------------------------------------------------
-- Local calendar day number (noon avoids DST edges), so "today" flips at local midnight.
function L.day(t)
    local d = os.date("*t", t)
    return math.floor(os.time{ year = d.year, month = d.month, day = d.day, hour = 12 } / 86400)
end

---- state -----------------------------------------------------------------------------------------------
-- st is the saved table: { words = { [w] = { b, d, n, x } }, streak, best, last, xp, answers, rights, ach = {}, stamps = {},
--   tests = {}, goal, today = { day, learned, done }, current }
function L.fresh()
    return { words = {}, streak = 0, best = 0, last = nil, xp = 0, answers = 0, rights = 0, sessions = 0,
        ach = {}, stamps = {}, tests = {}, goal = 10, today = { day = -1, learned = 0, done = false }, current = 1 }
end

local function today_rec(st, today)
    if st.today.day ~= today then st.today = { day = today, learned = 0, done = false } end
    return st.today
end

-- First activity of a day moves the streak. Returns the gap in days since the last study day (nil on first ever).
function L.touch(st, today)
    if st.last == today then return 0 end
    local gap = st.last and (today - st.last) or nil
    st.streak = (gap == 1) and st.streak + 1 or 1
    st.best = math.max(st.best or 0, st.streak)
    st.last = today
    return gap
end

function L.rank(xp)
    local cur, nxt = L.RANKS[1], nil
    for i, r in ipairs(L.RANKS) do
        if xp >= r[1] then cur, nxt = r, L.RANKS[i + 1] end
    end
    return cur[2], cur[1], nxt and nxt[1] or nil, nxt and nxt[2] or nil
end

---- destinations ----------------------------------------------------------------------------------------
-- data: { { id, name, words = { card... } }, ... }
function L.unlocked(st, data, i) return i == 1 or st.stamps[data[i - 1].id] ~= nil end

function L.dest_progress(st, dest)
    local learned, mastered = 0, 0
    for _, c in ipairs(dest.words) do
        local w = st.words[c.w]
        if w then
            learned = learned + 1
            if w.b >= L.MASTERED then mastered = mastered + 1 end
        end
    end
    return learned, mastered, #dest.words
end

-- The stop new words come from: the chosen one if it still has new words, else the first unlocked stop that has some.
function L.current(st, data)
    local function has_new(i) local l, _, n = L.dest_progress(st, data[i]); return l < n end
    if data[st.current] and L.unlocked(st, data, st.current) and has_new(st.current) then return st.current end
    for i = 1, #data do
        if L.unlocked(st, data, i) and has_new(i) then return i end
    end
    for i = 1, #data do -- nothing new to learn anywhere open: the stop whose test is still waiting
        if L.unlocked(st, data, i) and not st.stamps[data[i].id] then return i end
    end
    return st.current
end

function L.totals(st)
    local learned, mastered = 0, 0
    for _, w in pairs(st.words) do
        learned = learned + 1
        if w.b >= L.MASTERED then mastered = mastered + 1 end
    end
    return learned, mastered
end

---- questions --------------------------------------------------------------------------------------------
local function shuffle(t, rng)
    for i = #t, 2, -1 do local j = rng(i); t[i], t[j] = t[j], t[i] end
    return t
end

-- Vietnamese meanings of other words (same part of speech first) as wrong options for a "meaning" question.
local function meaning_options(card, dest, all, rng)
    local opts, seen = { card.vi }, { [card.vi] = true }
    local function take(pool, same_pos)
        local idx = {}
        for i = 1, #pool do idx[i] = i end
        shuffle(idx, rng)
        for _, i in ipairs(idx) do
            local c = pool[i]
            if #opts >= 4 then return end
            if c.w ~= card.w and not seen[c.vi] and (not same_pos or c.pos == card.pos) then
                seen[c.vi] = true
                table.insert(opts, c.vi)
            end
        end
    end
    take(dest.words, true); take(dest.words, false); take(all, false)
    return opts
end

-- kind: "meaning" (pick the Vietnamese meaning of the bold word in ex2), "cloze_vi" (fill the blank, Vietnamese shown),
-- "cloze" (fill the blank, English only). Returns { kind, card, text, hint, options, answer }.
function L.question(card, kind, dest, all, rng)
    rng = rng or math.random
    local q = { kind = kind, card = card }
    local opts
    if kind == "meaning" then
        q.text, q.hint = card.ex2, nil
        opts = meaning_options(card, dest, all, rng)
    else
        q.text = card.cz
        q.hint = kind == "cloze_vi" and card.cz_vi or nil
        opts = { card.cz_a, card.cz_o[1], card.cz_o[2], card.cz_o[3] }
    end
    local right = opts[1]
    shuffle(opts, rng)
    for i, o in ipairs(opts) do if o == right then q.answer = i end end
    q.options = opts
    return q
end

-- Review question kind by box: fresh words get the Vietnamese hint, well-known ones are English only.
function L.review_kind(box, rng)
    rng = rng or math.random
    if box <= 1 then return "cloze_vi" end
    if box == 2 then return rng(2) == 1 and "meaning" or "cloze_vi" end
    return rng(2) == 1 and "meaning" or "cloze"
end

---- sessions ---------------------------------------------------------------------------------------------
-- index: headword -> { card, dest } for every word in the data.
function L.index(data)
    local idx, all = {}, {}
    for _, d in ipairs(data) do
        for _, c in ipairs(d.words) do
            idx[c.w] = { card = c, dest = d }
            table.insert(all, c)
        end
    end
    return idx, all
end

function L.due(st, today)
    local list = {}
    for w, s in pairs(st.words) do
        if s.d <= today then table.insert(list, w) end
    end
    table.sort(list, function(a, b)
        local x, y = st.words[a], st.words[b]
        if x.d ~= y.d then return x.d < y.d end
        if x.b ~= y.b then return x.b < y.b end
        return a < b
    end)
    return list
end

-- Today's plan: due reviews (capped) then new words from the current stop, each new word = learn card + check.
-- Returns a list of steps { type = "learn" | "q", w, kind }.
function L.plan(st, data, today, rng)
    rng = rng or math.random
    local steps = {}
    local due = L.due(st, today)
    for i = 1, math.min(#due, L.REVIEW_CAP) do
        table.insert(steps, { type = "q", w = due[i], kind = L.review_kind(st.words[due[i]].b, rng) })
    end
    local t = today_rec(st, today)
    local want = math.max(0, st.goal - t.learned)
    local dest = data[L.current(st, data)]
    local new = {}
    for _, c in ipairs(dest.words) do
        if #new >= want then break end
        if not st.words[c.w] then table.insert(new, c.w) end
    end
    for _, w in ipairs(new) do
        table.insert(steps, { type = "learn", w = w })
        table.insert(steps, { type = "q", w = w, kind = "meaning", first = true })
    end
    for _, w in ipairs(new) do -- a second look at today's words, in a new sentence
        table.insert(steps, { type = "q", w = w, kind = "cloze_vi", first = true })
    end
    return steps
end

-- A new word becomes known (box 1, due tomorrow) once its learn card has been seen.
function L.learn(st, w, today)
    if st.words[w] then return false end
    st.words[w] = { b = 1, d = today + L.INTERVALS[1], n = 0, x = 0 }
    today_rec(st, today).learned = today_rec(st, today).learned + 1
    st.xp = st.xp + L.XP.learn
    return true
end

-- Record an answer. first: a same-day check of a word learned today (doesn't move its box up).
function L.answer(st, w, correct, today, first)
    local s = st.words[w]
    st.answers = st.answers + 1
    if correct then st.rights = st.rights + 1 end
    st.xp = st.xp + (correct and L.XP.right or L.XP.wrong)
    if not s then return end
    s.n = s.n + 1
    if correct then
        if not first then s.b = math.min(s.b + 1, #L.INTERVALS) end
        s.d = today + L.INTERVALS[s.b]
    else
        s.x = s.x + 1
        s.b = 1
        s.d = today + L.INTERVALS[1]
    end
end

-- Goal reached today (all due reviews done and the day's new words learned, or none left to learn): +XP once per day.
function L.finish_day(st, today, reviews_left, new_left)
    local t = today_rec(st, today)
    if not t.done and reviews_left == 0 and (t.learned >= st.goal or new_left == 0) then
        t.done = true
        st.xp = st.xp + L.XP.goal
        return true
    end
    return false
end

---- tests ------------------------------------------------------------------------------------------------
function L.test_ready(st, dest)
    local learned, _, total = L.dest_progress(st, dest)
    return learned >= total, total - learned
end

function L.test_questions(dest, all, rng)
    rng = rng or math.random
    local words = {}
    for i, c in ipairs(dest.words) do words[i] = c end
    shuffle(words, rng)
    local qs = {}
    for i = 1, math.min(L.TEST_SIZE, #words) do
        table.insert(qs, L.question(words[i], i % 2 == 0 and "meaning" or "cloze", dest, all, rng))
    end
    return qs
end

function L.stars(ratio)
    if ratio >= 0.95 then return 3 elseif ratio >= 0.88 then return 2 elseif ratio >= L.TEST_PASS then return 1 end
    return 0
end

-- Store a finished test. Returns stars, whether this run earned the stamp for the first time.
function L.finish_test(st, dest, right, total)
    local stars = L.stars(right / math.max(1, total))
    local prev = st.tests[dest.id] or 0
    st.tests[dest.id] = math.max(prev, stars)
    local first = stars > 0 and not st.stamps[dest.id]
    if first then st.stamps[dest.id] = true; st.xp = st.xp + L.XP.test end
    if stars > prev then st.xp = st.xp + L.XP.star * (stars - prev) end
    return stars, first
end

---- achievements -----------------------------------------------------------------------------------------
local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
-- { id, name, how, badge, check(st, ctx) } ; ctx = { hour, gap, session_right, session_total, nwords, ndest, best_test }
L.ACHIEVEMENTS = {
    { "first_word", "Bước chân đầu tiên", "Học từ đầu tiên", "first", function(st) return count(st.words) >= 1 end },
    { "words_50", "Sổ tay 50 từ", "Học 50 từ", "words", function(st) return count(st.words) >= 50 end },
    { "words_200", "Kho từ 200", "Học 200 từ", "words", function(st) return count(st.words) >= 200 end },
    { "words_500", "Thư viện 500", "Học 500 từ", "words", function(st) return count(st.words) >= 500 end },
    { "words_1000", "Bách khoa 1000", "Học 1000 từ", "words", function(st) return count(st.words) >= 1000 end },
    { "words_all", "Toàn thư", "Học hết mọi từ trong game", "words", function(st, c) return count(st.words) >= c.nwords end },
    { "master_50", "Nhớ như in", "50 từ thành thạo", "mastery", function(st) return select(2, L.totals(st)) >= 50 end },
    { "master_300", "Bậc thầy ghi nhớ", "300 từ thành thạo", "mastery", function(st) return select(2, L.totals(st)) >= 300 end },
    { "streak_3", "Đốm lửa", "Học 3 ngày liên tiếp", "streak", function(st, c) return math.max(st.best, c.best or 0) >= 3 end },
    { "streak_7", "Lửa bền", "Học 7 ngày liên tiếp", "streak", function(st, c) return math.max(st.best, c.best or 0) >= 7 end },
    { "streak_30", "Ngọn đuốc", "Học 30 ngày liên tiếp", "streak", function(st, c) return math.max(st.best, c.best or 0) >= 30 end },
    { "streak_100", "Lửa thiêng", "Học 100 ngày liên tiếp", "streak", function(st, c) return math.max(st.best, c.best or 0) >= 100 end },
    { "answers_500", "Chăm chỉ", "Trả lời 500 câu", "reviews", function(st) return st.answers >= 500 end },
    { "answers_3000", "Kiên trì", "Trả lời 3000 câu", "reviews", function(st) return st.answers >= 3000 end },
    { "perfect", "Hoàn hảo", "Một buổi học từ 15 câu, không sai câu nào", "perfect",
        function(_, c) return (c.session_total or 0) >= 15 and c.session_right == c.session_total end },
    { "night_owl", "Cú đêm", "Học sau 10 giờ tối", "owl", function(_, c) return c.hour and (c.hour >= 22 or c.hour < 4) end },
    { "early_bird", "Chim sớm", "Học lúc 4–7 giờ sáng", "bird", function(_, c) return c.hour and c.hour >= 4 and c.hour < 7 end },
    { "comeback", "Trở lại", "Quay lại học sau 3 ngày nghỉ", "comeback", function(_, c) return c.gap and c.gap >= 4 end },
    { "test_3star", "Thủ khoa", "Đạt 3 sao một bài kiểm tra", "test", function(st) for _, s in pairs(st.tests) do if s >= 3 then return true end end return false end },
    { "stamps_3", "Lữ khách", "Có 3 con dấu hộ chiếu", "traveler", function(st) return count(st.stamps) >= 3 end },
    { "stamps_7", "Nhà thám hiểm", "Có 7 con dấu hộ chiếu", "traveler", function(st) return count(st.stamps) >= 7 end },
    { "stamps_all", "Công dân toàn cầu", "Có đủ mọi con dấu", "globe", function(st, c) return count(st.stamps) >= c.ndest end },
}

-- Unlock what is newly earned; returns the list of newly unlocked achievements.
function L.check_achievements(st, ctx, today)
    local new = {}
    for _, a in ipairs(L.ACHIEVEMENTS) do
        if not st.ach[a[1]] and a[5](st, ctx) then
            st.ach[a[1]] = today
            table.insert(new, a)
        end
    end
    return new
end

return L
