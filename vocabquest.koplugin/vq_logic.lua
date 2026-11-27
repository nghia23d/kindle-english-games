-- Hành Trình Từ Vựng: learning logic with no KOReader dependencies (tested by test_logic.lua).
-- The journey: each of the 54 topics cut in two (Cơ bản = its easier half, Nâng cao = the rest) and each place's everyday
-- words in chặng "Từ thông dụng" of about 25. Every easier chặng comes first, easiest first, never from the same place as
-- the two before and never two "Từ thông dụng" in a row, so the topic changes every day or so. A chặng is a few lessons of
-- about 5 words, then a test that opens the next one. In a lesson each new word is first a question (guess its meaning
-- from a sentence, then see its card), is practised a little later in another sentence, the lesson's words are matched
-- with their meanings, and due reviews are mixed in (spaced repetition, Leitner boxes).
local L = {}

L.INTERVALS = { 1, 4, 12, 35, 100 }  -- days until the next review, by box 1..5
L.MASTERED = 5                        -- box from which a word counts as mastered (it survived a 35-day wait)
L.LESSON = 5                          -- new words per lesson
L.MATCH = 4                           -- pairs in the matching game (fewer taps on e-ink)
L.COMMON = 25                         -- words per "Từ thông dụng" chặng
L.GOAL = 20                           -- new words a day: the minimum the user asked for, more lessons can follow
L.REVIEW_MIN, L.REVIEW_MAX = 5, 10    -- due reviews mixed into one lesson, keeping lessons short
L.REVIEW_SESSION = 20                 -- reviews in a review-only lesson (20 new words a day need many reviews to stick)
L.REVIEW_DAY = 120                    -- part of the daily goal: due reviews, up to this many a day
L.REVIEW_FIRST = 150                  -- this many due (more than a day's worth): review before anything new
L.SKIP_PASS = 0.9                     -- a test taken to skip a chặng's lessons passes at 90%
L.TEST_SIZE, L.TEST_PASS = 15, 0.8
L.XP = { learn = 5, right = 10, wrong = 2, guess = 0, goal = 30, test = 100, star = 50, combo = 5 } -- a wrong guess: no points, no penalty
L.COMBO = 5                           -- every 5 right answers in a row: bonus points
-- a day of the goal is about 1.500 points: Huyền thoại comes near the end of the journey
L.RANKS = { { 0, "Tân binh" }, { 2000, "Lữ khách" }, { 8000, "Nhà thám hiểm" }, { 25000, "Hiệp sĩ chữ" },
    { 60000, "Học giả" }, { 120000, "Đại sư ngôn từ" }, { 220000, "Huyền thoại" } }
L.COMMON_TOPIC = { id = "core", name = "Từ thông dụng", name_up = "TỪ THÔNG DỤNG" }

---- days ------------------------------------------------------------------------------------------------
-- Local calendar day number (noon avoids DST edges), so "today" flips at local midnight.
function L.day(t)
    local d = os.date("*t", t)
    return math.floor(os.time{ year = d.year, month = d.month, day = d.day, hour = 12 } / 86400)
end

---- state -----------------------------------------------------------------------------------------------
-- st is the saved table: { words = { [w] = { b, d, n, x } }, streak, best, last, xp, answers, rights, sessions,
--   ach = {}, passed = { [chặng id] = stars }, today = { day, learned, reviewed, done },
--   retry = { map = chặng id, missed = { { w, kind } } } after a failed test }
-- (stamps, tests, goal and current are left over from the 14-stop version and no longer read.)
function L.fresh()
    return { words = {}, streak = 0, best = 0, last = nil, xp = 0, answers = 0, rights = 0, sessions = 0,
        ach = {}, passed = {}, today = { day = -1, learned = 0, reviewed = 0, done = false } }
end

-- Saved progress from the 14-stop version: a stop that was stamped passes its chặng whose words are all learned.
function L.migrate(st, maps)
    for _, m in ipairs(maps) do
        if not st.passed[m.id] and st.stamps and st.stamps[m.dest.id] and not m.common and L.next_lesson(st, m) == nil then
            st.passed[m.id] = 1
        end
    end
end

local function today_rec(st, today)
    if st.today.day ~= today then st.today = { day = today, learned = 0, reviewed = 0, done = false } end
    st.today.reviewed = st.today.reviewed or 0
    return st.today
end
L.today_rec = today_rec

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

function L.totals(st)
    local learned, mastered = 0, 0
    for _, w in pairs(st.words) do
        learned = learned + 1
        if w.b >= L.MASTERED then mastered = mastered + 1 end
    end
    return learned, mastered
end

---- meanings ---------------------------------------------------------------------------------------------
-- The senses of a Vietnamese meaning ("rang; nướng lò" -> rang, nướng lò), without notes in brackets.
local function senses(vi)
    local t = {}
    for part in (vi .. ";"):gmatch("([^;,]+)[;,]") do
        local s = part:gsub("%b()", ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
        if s ~= "" then t[s] = true end
    end
    return t
end

-- Two words that share a sense (roasted "rang; nướng lò" and baked "nướng lò") are easy to mix up: they are not taught
-- in the same lesson, not offered as each other's wrong option and not matched together.
function L.overlap(a, b)
    local sa = senses(a)
    for s in pairs(senses(b)) do if sa[s] then return true end end
    return false
end

---- the journey ------------------------------------------------------------------------------------------
local LEVEL = { B1 = 1, B2 = 2, C1 = 3, C2 = 4 }

local function slice(t, i, j)
    local out = {}
    for k = i, j do out[#out + 1] = t[k] end
    return out
end

-- easiest first, avoiding the places of the two chặng before and two "Từ thông dụng" in a row
local function arrange(list)
    table.sort(list, function(x, y) if x.diff ~= y.diff then return x.diff < y.diff end return x.id < y.id end)
    local out, recent, last_common = {}, {}, false
    while #list > 0 do
        local pick
        for pass = 1, 2 do
            for i, m in ipairs(list) do
                if not (last_common and m.common) and (pass == 2 or (m.dest.id ~= recent[1] and m.dest.id ~= recent[2])) then
                    pick = i; break
                end
            end
            if pick then break end
        end
        local m = table.remove(list, pick or 1)
        out[#out + 1] = m
        table.insert(recent, 1, m.dest.id)
        last_common = m.common
    end
    return out
end

-- data: places { id, name, topics = { { id, name, name_up } }, words = { cards, easier first, tp = topic index } }.
-- Returns the chặng list { id, key (picture), base, dest, topic, half, common, diff, words } and the index
-- headword -> { card, dest, map }, and all cards.
-- themes (optional): { list = { { id, name, name_up } }, assign = { [headword] = theme id } } for the everyday words.
function L.build(data, themes)
    local halves = { {}, {} }
    if themes then
        themes.by_id = {}
        for _, th in ipairs(themes.list) do th.words = {}; themes.by_id[th.id] = th end
    end
    local function add(h, m)
        local diff = 0
        for _, c in ipairs(m.words) do diff = diff + (LEVEL[c.lv] or 2) end
        m.diff = diff / #m.words
        table.insert(halves[h], m)
    end
    for _, d in ipairs(data) do
        local order, themed, core = {}, {}, {}
        for _, c in ipairs(d.words) do
            if d.topics[c.tp].id == "core" then
                core[#core + 1] = c
            else
                if not themed[c.tp] then themed[c.tp] = {}; order[#order + 1] = c.tp end
                table.insert(themed[c.tp], c)
            end
        end
        for _, tp in ipairs(order) do
            local words = themed[tp]
            local cut = math.ceil(#words / 2)
            local base = d.id .. "." .. d.topics[tp].id -- pictures: hero/<key>.png, else the topic's, else the place's
            for h = 1, 2 do
                local part = h == 1 and slice(words, 1, cut) or slice(words, cut + 1, #words)
                if #part > 0 then
                    add(h, { id = base .. "." .. h, key = base .. (h == 2 and ".2" or ""), base = base,
                        dest = d, topic = d.topics[tp], half = h, words = part })
                end
            end
        end
        if not themes then -- no theme list: the place's everyday words in chặng of their own
            local k = #core > 0 and math.max(1, math.floor(#core / L.COMMON + 0.5)) or 0
            for j = 1, k do
                local h = j <= math.ceil(k / 2) and 1 or 2
                add(h, { id = d.id .. ".core." .. j, key = d.id, base = d.id, dest = d, topic = L.COMMON_TOPIC, half = h,
                    common = true, words = slice(core, math.floor((j - 1) * #core / k) + 1, math.floor(j * #core / k)) })
            end
        else
            for _, c in ipairs(core) do
                local th = themes.by_id[themes.assign[c.w] or ""] or themes.list[1]
                table.insert(th.words, c)
            end
        end
    end
    -- everyday words by theme ("Thời gian & tần suất"...): easier words first, cut into chặng of about L.COMMON;
    -- a chặng is Cơ bản when most of its words are B1
    for _, th in ipairs(themes and themes.list or {}) do
        table.sort(th.words, function(a, b)
            local x, y = LEVEL[a.lv] or 2, LEVEL[b.lv] or 2
            if x ~= y then return x < y end
            return a.w < b.w
        end)
        local k = #th.words > 0 and math.max(1, math.floor(#th.words / L.COMMON + 0.5)) or 0
        local dest = { id = "theme." .. th.id, name = th.name, words = th.words }
        for j = 1, k do
            local topic = { id = th.id, name = k > 1 and (th.name .. " " .. j) or th.name,
                name_up = k > 1 and (th.name_up .. " " .. j) or th.name_up }
            local part = slice(th.words, math.floor((j - 1) * #th.words / k) + 1, math.floor(j * #th.words / k))
            local b1 = 0
            for _, c in ipairs(part) do if c.lv == "B1" then b1 = b1 + 1 end end
            local h = b1 * 2 >= #part and 1 or 2
            add(h, { id = "theme." .. th.id .. "." .. j, key = "theme." .. th.id .. (j > 1 and ("." .. j) or ""),
                base = "theme." .. th.id, dest = dest, topic = topic, half = h, common = true, part = k > 1 and j or nil,
                words = part })
        end
    end
    local maps = arrange(halves[1])
    for _, m in ipairs(arrange(halves[2])) do maps[#maps + 1] = m end
    local idx, all = {}, {}
    for i, m in ipairs(maps) do
        m.n = i
        for _, c in ipairs(m.words) do
            idx[c.w] = { card = c, dest = m.dest, map = i }
            all[#all + 1] = c
        end
    end
    return maps, idx, all
end

function L.unlocked(st, maps, i) return i == 1 or (st.passed[maps[i - 1].id] or 0) > 0 end

-- The chặng being learned: the first one not passed yet (each opens the next).
function L.current(st, maps)
    for i, m in ipairs(maps) do
        if not st.passed[m.id] then return i end
    end
    return #maps
end

function L.map_progress(st, m)
    local learned, mastered = 0, 0
    for _, c in ipairs(m.words) do
        local w = st.words[c.w]
        if w then
            learned = learned + 1
            if w.b >= L.MASTERED then mastered = mastered + 1 end
        end
    end
    return learned, mastered, #m.words
end

-- The chặng's words cut into lessons of about L.LESSON words; words that share a meaning go to different lessons.
function L.lessons(m)
    if m.lessons then return m.lessons end
    local n = #m.words
    local k = math.max(1, math.floor(n / L.LESSON + 0.5))
    local out, i = {}, 1
    for j = 1, k do
        local ls = {}
        for _ = 1, math.floor(n / k) + (j <= n % k and 1 or 0) do ls[#ls + 1] = m.words[i]; i = i + 1 end
        out[j] = ls
    end
    local function clash(ls, c, but) -- c means the same as a word of lesson ls (other than `but`)
        for _, x in ipairs(ls) do if x ~= c and x ~= but and L.overlap(x.vi, c.vi) then return true end end
        return false
    end
    for a, ls in ipairs(out) do
        for p = 1, #ls do
            local c = ls[p]
            if clash(ls, c) then -- swap it with a word of another lesson that fits here, while c fits there
                local done = false
                for b = 1, #out do
                    if b ~= a then
                        for q, d in ipairs(out[b]) do
                            if not clash(ls, d, c) and not clash(out[b], c, d) then
                                ls[p], out[b][q] = d, c
                                done = true
                                break
                            end
                        end
                    end
                    if done then break end
                end
            end
        end
    end
    m.lessons = out
    return out
end

function L.lesson_done(st, ls)
    for _, c in ipairs(ls) do if not st.words[c.w] then return false end end
    return true
end

-- The next lesson of chặng m to learn, or nil when all its words are learned (its test is next).
function L.next_lesson(st, m)
    for k, ls in ipairs(L.lessons(m)) do
        if not L.lesson_done(st, ls) then return k end
    end
end

---- questions --------------------------------------------------------------------------------------------
local function shuffle(t, rng)
    for i = #t, 2, -1 do local j = rng(i); t[i], t[j] = t[j], t[i] end
    return t
end

-- Vietnamese meanings of other words (same part of speech first) as wrong options for a meaning question,
-- never one that shares a sense with the right meaning.
local function meaning_options(card, dest, all, rng)
    local opts, seen = { card.vi }, { [card.vi] = true }
    local function take(pool, same_pos)
        local idx = {}
        for i = 1, #pool do idx[i] = i end
        shuffle(idx, rng)
        for _, i in ipairs(idx) do
            local c = pool[i]
            if #opts >= 4 then return end
            if c.w ~= card.w and not seen[c.vi] and (not same_pos or c.pos == card.pos) and not L.overlap(c.vi, card.vi) then
                seen[c.vi] = true
                table.insert(opts, c.vi)
            end
        end
    end
    take(dest.words, true); take(dest.words, false); take(all, false)
    return opts
end

-- English words for a "vi2en" question: the word and three others of its place with the same part of speech and other senses.
local function word_options(card, dest, all, rng)
    local opts, seen = { card.w }, { [card.w] = true }
    local function take(pool, same_pos)
        local idx = {}
        for i = 1, #pool do idx[i] = i end
        shuffle(idx, rng)
        for _, i in ipairs(idx) do
            local c = pool[i]
            if #opts >= 4 then return end
            if not seen[c.w] and (not same_pos or c.pos == card.pos) and not L.overlap(c.vi, card.vi) then
                seen[c.w] = true
                table.insert(opts, c.w)
            end
        end
    end
    take(dest.words, true); take(all, true); take(all, false)
    return opts
end

-- kind: "new" (a new word: guess the meaning of the bold word in ex), "meaning" (the same with ex2),
-- "vi2en" (the Vietnamese meaning: pick the English word),
-- "cloze" (fill the blank of cz, English only: the translation comes after), "cloze_vi" (the same with the translation
-- shown, kept for old saved steps), "recall" (ex2 with the word in bold, no options: say whether you remember it).
-- Returns { kind, card, text, hint, options, answer }.
function L.question(card, kind, dest, all, rng)
    rng = rng or math.random
    local q = { kind = kind, card = card }
    if kind == "recall" then
        q.text = card.ex2
        return q
    end
    local opts
    if kind == "new" or kind == "meaning" then
        q.text = kind == "new" and card.ex or card.ex2
        opts = meaning_options(card, dest, all, rng)
    elseif kind == "vi2en" then
        q.text = card.vi
        opts = word_options(card, dest, all, rng)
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

-- Review question kind by box: fill-the-blank for fresh words; then both directions (meaning of the English word,
-- English word for the meaning) and fill-the-blank; a self-rated recall card only in box 3, so a word never reaches
-- the long waits on its own say-so.
local KINDS = { "meaning", "cloze", "vi2en" }
function L.review_kind(box, rng)
    rng = rng or math.random
    if box <= 1 then return "cloze" end
    if box == 3 and rng(4) == 1 then return "recall" end
    return KINDS[rng(3)]
end

-- A missed word is asked again in another sentence than the one it was missed in.
function L.other_kind(kind)
    return (kind == "cloze" or kind == "cloze_vi") and "vi2en" or "cloze"
end

---- lessons ----------------------------------------------------------------------------------------------
function L.due(st, today)
    local list = {}
    for w, s in pairs(st.words) do
        if s.d <= today then table.insert(list, w) end
    end
    table.sort(list, function(a, b) -- weakest words first: when time runs short, strong ones can wait a little
        local x, y = st.words[a], st.words[b]
        if x.b ~= y.b then return x.b < y.b end
        if x.d ~= y.d then return x.d < y.d end
        return a < b
    end)
    return list
end

-- Reviews still part of today's goal: the due words, up to L.REVIEW_DAY a day.
function L.reviews_left(st, today, ndue)
    return math.min(ndue, math.max(0, L.REVIEW_DAY - today_rec(st, today).reviewed))
end

-- Reviews for the next lesson: today's due words spread over the lessons still needed for the day's goal, at most
-- L.REVIEW_MAX (the rest come as review lessons).
function L.review_count(st, today, ndue)
    local t = today_rec(st, today)
    local left = math.max(1, math.ceil((L.GOAL - t.learned) / L.LESSON))
    return math.min(L.reviews_left(st, today, ndue), L.REVIEW_MAX, math.max(L.REVIEW_MIN, math.ceil(ndue / left)))
end

-- The steps of lesson k of chặng m: { type = "new" | "q" | "match", w, kind, words, practice }.
-- Each new word is asked first; it is practised (fill the blank) two new words later, the last two after the matching,
-- so every practice needs a little remembering; reviews come between. Mistakes are added at the end while playing.
function L.lesson_plan(st, m, k, today, rng)
    rng = rng or math.random
    local words = L.lessons(m)[k]
    local new, mine, match = {}, {}, {}
    for _, c in ipairs(words) do
        mine[c.w] = true
        if not st.words[c.w] then new[#new + 1] = c end
    end
    local function fits(c)
        for _, x in ipairs(match) do if L.overlap(x.vi, c.vi) then return false end end
        return true
    end
    for _, c in ipairs(new) do if #match < L.MATCH and fits(c) then match[#match + 1] = c end end
    for _, c in ipairs(words) do -- already known words of the lesson fill the matching up
        if st.words[c.w] and #match < L.MATCH and fits(c) then match[#match + 1] = c end
    end
    local due = L.due(st, today)
    local want = L.review_count(st, today, #due)
    local reviews = {}
    for _, w in ipairs(due) do
        if #reviews >= want then break end
        if not mine[w] then reviews[#reviews + 1] = w end
    end
    local steps, r = {}, 0
    local function review()
        r = r + 1
        local w = reviews[r]
        if w then table.insert(steps, { type = "q", w = w, kind = L.review_kind(st.words[w].b, rng) }) end
    end
    local function practise(c) table.insert(steps, { type = "q", w = c.w, kind = "cloze", practice = true }) end
    for i, c in ipairs(new) do
        table.insert(steps, { type = "new", w = c.w })
        if i >= 3 then practise(new[i - 2]) end
        if i % 2 == 0 then review() end
    end
    if #match >= 3 then
        local ws = {}
        for i, c in ipairs(match) do ws[i] = c.w end
        table.insert(steps, { type = "match", words = ws })
    end
    for j = math.max(1, #new - 1), #new do practise(new[j]); review() end
    while r < #reviews do review() end
    return steps
end

-- A review lesson: due words only, the weakest first.
function L.review_plan(st, today, rng)
    rng = rng or math.random
    local steps = {}
    local n = L.REVIEW_SESSION -- past the day's goal too: overdue words can always be reviewed
    for _, w in ipairs(L.due(st, today)) do
        if #steps >= n then break end
        table.insert(steps, { type = "q", w = w, kind = L.review_kind(st.words[w].b, rng) })
    end
    return steps
end

-- After a failed test: the missed words again, their cards first, then each asked in another sentence than the test's.
function L.retry_plan(st)
    local steps = {}
    for _, x in ipairs(st.retry and st.retry.missed or {}) do table.insert(steps, { type = "card", w = x.w }) end
    for _, x in ipairs(st.retry and st.retry.missed or {}) do
        table.insert(steps, { type = "q", w = x.w, kind = L.other_kind(x.kind) })
    end
    return steps
end

-- A new word becomes known (box 1, due tomorrow) once it has been asked and its card seen.
function L.learn(st, w, today)
    if st.words[w] then return false end
    st.words[w] = { b = 1, d = today + L.INTERVALS[1], n = 0, x = 0, t = today }
    local t = today_rec(st, today)
    t.learned = t.learned + 1
    st.xp = st.xp + L.XP.learn
    return true
end

-- "I knew this word already": it skips its practice and comes back in 4 days to confirm (then 12 days if right).
function L.know(st, w, today)
    local s = st.words[w]
    if s then
        s.b = math.max(s.b, 2)
        s.d = today + L.INTERVALS[s.b]
    end
end

-- A wrong pair in the matching: the word counts as missed (it shows in Sổ tay › Hay quên) without moving its box.
function L.miss(st, w)
    local s = st.words[w]
    if s then s.x = s.x + 1 end
end

-- A guess at a word never seen: points, but not a mistake.
function L.guess(st, right)
    st.answers = st.answers + 1
    st.xp = st.xp + (right and L.XP.right or L.XP.guess)
end

-- Count an answer and its points.
function L.score(st, correct)
    st.answers = st.answers + 1
    if correct then st.rights = st.rights + 1 end
    st.xp = st.xp + (correct and L.XP.right or L.XP.wrong)
end

-- Record an answer. A right answer moves a due word up a box; one that isn't due yet (learned today, asked again in a
-- test) keeps its schedule. A wrong answer moves the word down two boxes, due tomorrow.
function L.answer(st, w, correct, today)
    local s = st.words[w]
    L.score(st, correct)
    if not s then return end
    s.n = s.n + 1
    if s.d <= today then
        local t = today_rec(st, today)
        t.reviewed = t.reviewed + 1
    end
    if correct then
        if s.d <= today then -- remembered after waiting twice its interval (from box 2 on): stronger than its box says
            local jump = s.b >= 2 and today - s.d >= L.INTERVALS[s.b]
            s.b = math.min(s.b + (jump and 2 or 1), #L.INTERVALS)
            s.d = today + L.INTERVALS[s.b]
        end
    else -- forgotten: asked again tomorrow, two boxes down (a word known for months needn't start from scratch)
        s.x = s.x + 1
        s.b = math.max(1, s.b - 2)
        s.d = today + 1
    end
end

-- The day's goal: L.GOAL new words (or nothing left to learn) and the due reviews. +points once a day.
function L.finish_day(st, today, nothing_left, ndue)
    local t = today_rec(st, today)
    if not t.done and (t.learned >= L.GOAL or nothing_left) and L.reviews_left(st, today, ndue or 0) == 0 then
        t.done = true
        st.xp = st.xp + L.XP.goal
        return true
    end
    return false
end

---- tests ------------------------------------------------------------------------------------------------
function L.test_size(m) return math.min(L.TEST_SIZE, math.max(10, math.floor(#m.words * 0.6 + 0.5))) end

-- About 70% words of the chặng (the ones missed most first) and 30% older words the learner is weakest at, so a test
-- also checks what was learned days ago; fill-the-blank, meaning and English-for-the-meaning in turn.
-- idx: headword -> { card, dest } for the older words.
function L.test_questions(st, m, all, rng, idx)
    rng = rng or math.random
    local size = L.test_size(m)
    local mine, older = {}, {}
    local here = {}
    for _, c in ipairs(m.words) do
        here[c.w] = true
        mine[#mine + 1] = { c = c, dest = m.dest, key = ((st.words[c.w] or {}).x or 0) * 1000 + rng(999) }
    end
    for w, s in pairs(st.words) do
        local e = idx and idx[w]
        if e and not here[w] then older[#older + 1] = { c = e.card, dest = e.dest, key = s.x * 1000 - s.b * 100 + rng(99) } end
    end
    table.sort(mine, function(a, b) return a.key > b.key end)
    table.sort(older, function(a, b) return a.key > b.key end)
    local n_old = math.min(#older, math.floor(size * 0.3))
    local pick = {}
    for i = 1, math.min(size - n_old, #mine) do pick[#pick + 1] = mine[i] end
    for i = 1, n_old do pick[#pick + 1] = older[i] end
    local qs = {}
    for i, x in ipairs(pick) do
        table.insert(qs, L.question(x.c, KINDS[(i % 3) + 1], x.dest, all, rng))
    end
    shuffle(qs, rng)
    return qs
end

-- A test taken to skip a chặng's lessons: at L.SKIP_PASS the chặng is passed and its words not learned yet count as
-- known (box 2: back in 4 days to confirm). Returns the stars, or 0.
function L.finish_skip(st, m, right, total, today)
    if right / math.max(1, total) < L.SKIP_PASS then return 0 end
    for _, c in ipairs(m.words) do
        if not st.words[c.w] then st.words[c.w] = { b = 2, d = today + L.INTERVALS[2], n = 0, x = 0, t = today } end
    end
    return (L.finish_test(st, m, right, total))
end

function L.stars(ratio)
    if ratio >= 0.95 then return 3 elseif ratio >= 0.88 then return 2 elseif ratio >= L.TEST_PASS then return 1 end
    return 0
end

-- Store a finished test. Returns the stars and whether this run passed the chặng for the first time.
function L.finish_test(st, m, right, total)
    local stars = L.stars(right / math.max(1, total))
    local prev = st.passed[m.id] or 0
    if stars > prev then
        if prev == 0 then st.xp = st.xp + L.XP.test end
        st.xp = st.xp + L.XP.star * (stars - prev)
        st.passed[m.id] = stars
    end
    return stars, prev == 0 and stars > 0
end

---- achievements -----------------------------------------------------------------------------------------
local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
local function passed(st) local n = 0 for _, s in pairs(st.passed) do if s > 0 then n = n + 1 end end return n end
-- { id, name, how, picture, check(st, ctx) } ; ctx = { hour, gap, session_right, session_total, nwords, nmaps, best }
local BADGES = {
    { "first_word", "Bước chân đầu tiên", "Học từ đầu tiên", "badge/first", function(st) return count(st.words) >= 1 end },
    { "words_50", "Sổ tay 50 từ", "Học 50 từ", "badge/words", function(st) return count(st.words) >= 50 end },
    { "words_200", "Kho từ 200", "Học 200 từ", "badge/words", function(st) return count(st.words) >= 200 end },
    { "words_500", "Thư viện 500", "Học 500 từ", "badge/words", function(st) return count(st.words) >= 500 end },
    { "words_1000", "Bách khoa 1000", "Học 1000 từ", "badge/words", function(st) return count(st.words) >= 1000 end },
    { "words_all", "Toàn thư", "Học hết mọi từ trong game", "badge/words", function(st, c) return count(st.words) >= c.nwords end },
    { "master_50", "Nhớ như in", "Thuộc 50 từ", "badge/mastery", function(st) return select(2, L.totals(st)) >= 50 end },
    { "master_300", "Bậc thầy ghi nhớ", "Thuộc 300 từ", "badge/mastery", function(st) return select(2, L.totals(st)) >= 300 end },
    { "streak_3", "Đốm lửa", "Học 3 ngày liên tiếp", "badge/streak", function(st, c) return math.max(st.best, c.best or 0) >= 3 end },
    { "streak_7", "Lửa bền", "Học 7 ngày liên tiếp", "badge/streak", function(st, c) return math.max(st.best, c.best or 0) >= 7 end },
    { "streak_30", "Ngọn đuốc", "Học 30 ngày liên tiếp", "badge/streak", function(st, c) return math.max(st.best, c.best or 0) >= 30 end },
    { "streak_100", "Lửa thiêng", "Học 100 ngày liên tiếp", "badge/streak", function(st, c) return math.max(st.best, c.best or 0) >= 100 end },
    { "answers_500", "Chăm chỉ", "Trả lời 1000 câu", "badge/reviews", function(st) return st.answers >= 1000 end },
    { "answers_3000", "Kiên trì", "Trả lời 10000 câu", "badge/reviews", function(st) return st.answers >= 10000 end },
    { "perfect", "Hoàn hảo", "Làm một bài không sai câu nào", "badge/perfect",
        function(_, c) return (c.session_total or 0) >= 10 and c.session_right == c.session_total end },
    { "night_owl", "Cú đêm", "Học sau 10 giờ tối", "badge/owl", function(_, c) return c.hour and (c.hour >= 22 or c.hour < 4) end },
    { "early_bird", "Chim sớm", "Học lúc 4–7 giờ sáng", "badge/bird", function(_, c) return c.hour and c.hour >= 4 and c.hour < 7 end },
    { "comeback", "Trở lại", "Quay lại học sau 3 ngày nghỉ", "badge/comeback", function(_, c) return c.gap and c.gap >= 4 end },
    { "test_3star", "Thủ khoa", "Đạt 3 sao một bài kiểm tra", "badge/test", function(st) for _, s in pairs(st.passed) do if s >= 3 then return true end end return false end },
    { "stamps_3", "Khởi hành", "Qua 5 chặng", "badge/traveler", function(st) return passed(st) >= 5 end },
    { "stamps_7", "Đường dài", "Qua 30 chặng", "badge/traveler", function(st) return passed(st) >= 30 end },
    { "stamps_all", "Về đích", "Qua cả hành trình", "badge/globe", function(st, c) return passed(st) >= c.nmaps end },
}

-- Every badge, then one stamp per place: all its Cơ bản chặng passed.
function L.achievements(data, maps)
    local list = {}
    for i, a in ipairs(BADGES) do list[i] = a end
    for _, d in ipairs(data) do
        table.insert(list, { "place_" .. d.id, "Chinh phục " .. d.name, "Qua các chặng Cơ bản ở " .. d.name, "stamp/" .. d.id,
            function(st)
                for _, m in ipairs(maps) do
                    if m.dest == d and m.half == 1 and not st.passed[m.id] then return false end
                end
                return true
            end })
    end
    return list
end

-- Unlock what is newly earned; returns the list of newly unlocked achievements.
function L.check_achievements(st, list, ctx, today)
    local new = {}
    for _, a in ipairs(list) do
        if not st.ach[a[1]] and a[5](st, ctx) then
            st.ach[a[1]] = today
            table.insert(new, a)
        end
    end
    return new
end

return L
