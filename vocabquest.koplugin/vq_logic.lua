-- Hành Trình Từ Vựng: learning logic with no KOReader dependencies (tested by test_logic.lua).
-- The journey: each of the 54 topics cut in two (Cơ bản = its easier half, Nâng cao = the rest) and each place's everyday
-- words in chặng "Từ thông dụng" of about 25. Every easier chặng comes first, easiest first, never from the same place as
-- the two before and never two "Từ thông dụng" in a row, so the topic changes every day or so. A chặng is a few lessons of
-- about 5 words, then a test that opens the next one. In a lesson each new word is first a question (guess its meaning
-- from a sentence, then see its card), is practised a little later in another sentence, the lesson's words are matched
-- with their meanings, and due reviews are mixed in (spaced repetition, Leitner boxes).
local L = {}

L.INTERVALS = { 1, 4, 10, 25, 60, 150 } -- each box's usual wait in days (the real one comes from FSRS, see L.remember):
                                      -- the memory a word from before FSRS starts with, and the "overdue by its whole wait" jump
L.RETAIN, L.MAX_WAIT = 0.92, 365      -- FSRS: review when the chance to recall falls to 92% (3/12: "đầy đủ, đừng giảm nhiều
                                      -- quá"), and every word at least once a year
L.MASTERED = 5                        -- box from which a word counts as mastered (it survived a 25-day wait)
L.LESSON = 5                          -- new words per lesson
L.MATCH = 4                           -- pairs in the matching game (fewer taps on e-ink)
L.COMMON = 20                         -- words per "Từ thông dụng" chặng: about a day's goal, then its test
L.GOAL = 10                           -- new words a day (the user, 1/12: 20 got hard); more lessons can always follow
L.EASE = { { 150, 5 } }               -- words overdue from earlier days -> a smaller new-word goal that day, to catch up
L.REVIEW_MIN, L.REVIEW_MAX = 5, 10    -- due reviews mixed into one lesson, keeping lessons short
L.REVIEW_SESSION = 25                 -- words in a review-only lesson, each asked once or twice (the user wants more review)
L.REVIEW_TOPUP = 15                   -- fewer due than this: the weakest learned words fill the session (ôn ngẫu nhiên)
L.REVIEW_DAY = 120                    -- part of the daily goal: due reviews, up to this many a day
L.REVIEW_FIRST = 150                  -- this many due (more than a day's worth): review before anything new
L.SKIP_PASS, L.SKIP_SIZE = 0.9, 30    -- a test to skip a chặng's lessons: all its words not learned yet (a chặng has 15-29), 90% to pass
L.SKIP_MIN = 10                       -- ...only while at least this many are left (fewer: the lessons and the real test)
L.TEST_OWN, L.TEST_PASS = 15, 0.8     -- a chặng's test: 10-15 of its words, plus older words
L.XP = { learn = 5, right = 10, wrong = 2, guess = 0, goal = 30, test = 100, star = 50, combo = 5, missions = 50 } -- a wrong guess: no points, no penalty
L.COMBO = 5                           -- every 5 right answers in a row: bonus points
-- a day of the goal is about 1.500 points: Huyền thoại comes near the end of the journey
L.RANKS = { { 0, "Tân binh" }, { 2000, "Lữ khách" }, { 8000, "Nhà thám hiểm" }, { 25000, "Hiệp sĩ chữ" },
    { 60000, "Học giả" }, { 120000, "Đại sư ngôn từ" }, { 220000, "Huyền thoại" } }
local OLD_RANKS = { 0, 300, 1000, 2500, 5000, 9000, 15000 } -- before 27/11/2026 (same points per answer)
L.COMMON_TOPIC = { id = "core", name = "Từ thông dụng", name_up = "TỪ THÔNG DỤNG" }

---- days ------------------------------------------------------------------------------------------------
-- Local day number of the study day (noon avoids DST edges). It starts at 4:00 in the morning, like the streak's
-- (vq_streak): words learned at 23:50 are not due again at 00:20, after no night's sleep.
function L.day(t)
    local d = os.date("*t", (t or os.time()) - 4 * 3600)
    return math.floor(os.time{ year = d.year, month = d.month, day = d.day, hour = 12 } / 86400)
end

---- state -----------------------------------------------------------------------------------------------
-- st is the saved table: { words = { [w] = { b, d, n, x } }, streak, best, last, xp, answers, rights, sessions,
--   ach = {}, passed = { [chặng id] = stars }, today = { day, learned, reviewed, done },
--   retry = { map = chặng id, missed = { { w, kind } } } after a failed test }
-- (stamps, tests, goal and current are left over from the 14-stop version and no longer read.)
function L.fresh()
    return { words = {}, streak = 0, best = 0, last = nil, xp = 0, answers = 0, rights = 0, sessions = 0,
        ach = {}, passed = {}, today = { day = -1, learned = 0, reviewed = 0, done = false }, grammar = {} }
end

-- Saved progress from older versions, run at every start (each step does its work once):
-- a stop of the 14-stop version that was stamped passes its chặng whose words are all learned; the ranks once needed
-- far fewer points, so a learner keeps the rank they had (points raised to its new threshold); a passed chặng whose
-- words changed with an update has its new words reviewed from tomorrow, as after a skip test.
function L.migrate(st, maps, today)
    for _, m in ipairs(maps) do
        if not st.passed[m.id] and st.stamps and st.stamps[m.dest.id] and not m.common and L.next_lesson(st, m) == nil then
            st.passed[m.id] = 1
        end
        if (st.passed[m.id] or 0) > 0 and today then
            for _, c in ipairs(m.words) do
                if not st.words[c.w] then st.words[c.w] = { b = 1, d = today + L.INTERVALS[1], n = 0, x = 0, t = today } end
            end
        end
    end
    if not st.sched2 and today then -- FSRS (3/12/2026) for words learned before: their next review, spread, never sooner
        local OLD = { 1, 3, 7, 14, 30 } -- the waits each due day was set with
        local load = L.loads(st, today)
        for _, s in pairs(st.words) do
            local old = type(s) == "table" and OLD[s.b]
            if old and s.b > 1 and type(s.d) == "number" and not s.lapse and not s.stab then
                -- the day it was last reviewed: its due day less the wait (longer waits before 1/12: then the last answer)
                s.r = math.min(s.d - old, type(s.l) == "number" and s.l or type(s.t) == "number" and s.t or s.d - old)
                local iv = L.interval((L.memory(s, today)))
                local d = math.max(s.d, L.spread(load, s.r + iv, iv, today))
                local o, n = math.max(s.d, today), math.max(d, today)
                if n ~= o then load[o], load[n] = load[o] - 1, (load[n] or 0) + 1 end
                s.d = d
            end
        end
        st.sched2 = true
    end
    if not st.ranks2 then
        for i = #OLD_RANKS, 1, -1 do
            if st.xp >= OLD_RANKS[i] then st.xp = math.max(st.xp, L.RANKS[i][1]); break end
        end
        st.ranks2 = true
    end
end

local function today_rec(st, today)
    -- a day number can step back once (the study day used to start at midnight, now at 4:00): that day goes on
    if st.today.day ~= today and not (type(st.today.day) == "number" and st.today.day > today) then
        local o = st.today -- the finished day, kept 3 weeks for the weekly summary (1/12)
        if type(o.day) == "number" and o.day >= 0 and ((o.learned or 0) + (o.reviewed or 0) > 0 or o.gram or o.chal or o.read) then
            st.hist = st.hist or {}
            table.insert(st.hist, { day = o.day, learned = o.learned or 0, reviewed = o.reviewed or 0, gram = o.gram and true or nil,
                chal = o.chal, read = o.read and true or nil })
            while #st.hist > 21 do table.remove(st.hist, 1) end
        end
        st.today = { day = today, learned = 0, reviewed = 0, done = false }
    end
    st.today.reviewed = st.today.reviewed or 0
    return st.today
end
L.today_rec = today_rec

-- Today's new-word goal, set at the day's first look: L.GOAL, or less while many words are overdue from earlier days
-- (new words on top of a pile of reviews make the pile grow). More lessons are always possible.
function L.goal(st, today)
    local t = today_rec(st, today)
    if not t.goal then
        local overdue = 0
        for _, s in pairs(st.words) do if s.d < today then overdue = overdue + 1 end end
        t.goal, t.overdue = L.GOAL, overdue
        for _, e in ipairs(L.EASE) do
            if overdue >= e[1] then t.goal = e[2]; break end
        end
    end
    return t.goal
end

-- First activity of a day moves the streak. Returns the gap in days since the last study day (nil on first ever).
function L.touch(st, today)
    if st.last and today <= st.last then return 0 end -- the same day (or a step back: see today_rec)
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
-- The senses of a Vietnamese meaning ("rang; nướng lò" -> rang, nướng lò), without notes in brackets; a sense that
-- starts with a word like "sự" or "người" also counts without it ("sự sống sót" and "người sống sót" share "sống sót").
local LEAD = { "sự", "việc", "cái", "người", "được", "bị", "nỗi", "niềm", "cuộc", "điều", "những", "các" }
local function senses(vi)
    local t = {}
    -- notes in brackets go first: they can hold commas ("nội dung giả (video, ảnh) làm bằng AI")
    for part in (vi:find("(", 1, true) and vi:gsub("%b()", "") or vi):gmatch("[^;,]+") do
        local s = part:match("^%s*(.-)%s*$"):lower()
        if s ~= "" then
            t[s] = true
            for _, f in ipairs(LEAD) do
                if s:sub(1, #f + 1) == f .. " " then t[s:sub(#f + 2)] = true; break end
            end
        end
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

-- Words easy to mix up, for cards: a shared sense, a sense that starts another ("lừa" / "lừa gạt") or one named as the
-- other's synonym (heal / recover). Never each other's wrong option, never in one lesson or matching, and the parts of
-- a theme keep them apart.
local function sense_set(c)
    if not c._s then c._s = senses(c.vi) end
    return c._s
end
local function prefix_set(c) -- every sense and each of its first words ("lừa gạt" -> "lừa", "lừa gạt")
    if not c._p then
        c._p = {}
        for x in pairs(sense_set(c)) do
            local i = 0
            repeat
                i = x:find(" ", i + 1, true)
                c._p[i and x:sub(1, i - 1) or x] = true
            until not i
        end
    end
    return c._p
end
local function lower(c)
    if not c._l then c._l = c.w:lower() end
    return c._l
end
local function syn_set(c)
    if not c._y then
        c._y = {}
        for p in (c.syn or ""):gmatch("[^,;]+") do
            local part = p:find("[(*]") and p:gsub("%b()", ""):gsub("%*", "") or p
            local w = part:match("^%s*(.-)%s*$"):lower()
            if w ~= "" then c._y[w] = true end
        end
    end
    return c._y
end
function L.close(a, b)
    local pa, pb = prefix_set(a), prefix_set(b)
    for x in pairs(sense_set(a)) do if pb[x] then return true end end
    for y in pairs(sense_set(b)) do if pa[y] then return true end end
    return syn_set(a)[lower(b)] or syn_set(b)[lower(a)] or false
end

-- Words that look alike (intense / intensive, bare / barely) are also taught in different lessons.
function L.lookalike(a, b)
    a, b = a:lower(), b:lower()
    if #a < 4 or #b < 4 then return false end
    if a:find(b, 1, true) == 1 or b:find(a, 1, true) == 1 then return true end
    return #a >= 5 and #b >= 5 and a:sub(1, 5) == b:sub(1, 5)
end

---- the journey ------------------------------------------------------------------------------------------
local LEVEL = { B1 = 1, B2 = 2, C1 = 3, C2 = 4 }

local function slice(t, i, j)
    local out = {}
    for k = i, j do out[#out + 1] = t[k] end
    return out
end

-- Swap words between groups (lessons, the halves of a topic, the parts of a theme) so that no group holds two that clash
-- (L.close or L.lookalike), where a swap allows it; a swap partner of the same level first, so the groups keep their level.
-- Each word's clashing words (L.close or L.lookalike) among `all`, found through shared keys instead of comparing every
-- pair: a sense against the senses and their first words, a synonym against the headwords, the first 4 letters.
local NONE = {}
local function near_map(all)
    local near, by_p, by_w, by_l = {}, {}, {}, {}
    local function put(by, k, c) local t = by[k]; if not t then t = {}; by[k] = t end; t[#t + 1] = c end
    local function link(a, b) if a ~= b then near[a][b], near[b][a] = true, true end end
    for _, c in ipairs(all) do
        near[c] = {}
        for k in pairs(prefix_set(c)) do put(by_p, k, c) end
        put(by_w, lower(c), c)
        if #c.w >= 4 then put(by_l, lower(c):sub(1, 4), c) end
    end
    for _, a in ipairs(all) do
        for x in pairs(sense_set(a)) do for _, b in ipairs(by_p[x] or NONE) do link(a, b) end end
        for y in pairs(syn_set(a)) do for _, b in ipairs(by_w[y] or NONE) do link(a, b) end end
        local l4 = #a.w >= 4 and by_l[lower(a):sub(1, 4)]
        if l4 and #l4 > 1 then for _, b in ipairs(l4) do if b ~= a and L.lookalike(a.w, b.w) then link(a, b) end end end
    end
    return near
end
L.near_map = near_map -- for the tests

local function spread(groups)
    if #groups < 2 then return groups end
    local all = {}
    for _, g in ipairs(groups) do for _, c in ipairs(g) do all[#all + 1] = c end end
    local near = near_map(all)
    local function bad(g, c, but) -- c clashes with a word of g other than `but`
        if not next(near[c]) then return false end
        for _, x in ipairs(g) do
            if x ~= c and x ~= but and near[c][x] then return true end
        end
        return false
    end
    local function move(a, p, same_lv)
        local g, c = groups[a], groups[a][p]
        for b, h in ipairs(groups) do
            if b ~= a then
                for q, d in ipairs(h) do
                    if (not same_lv or d.lv == c.lv) and not bad(g, d, c) and not bad(h, c, d) then
                        g[p], h[q] = d, c
                        return true
                    end
                end
            end
        end
        return false
    end
    for _ = 1, 2 do
        for a, g in ipairs(groups) do
            for p = 1, #g do
                if bad(g, g[p]) then local _ = move(a, p, true) or move(a, p, false) end
            end
        end
    end
    return groups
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
    -- the last ones may be left with one place only: swap such a chặng with the nearest earlier one that fits
    local function fits(m, i, but)
        for _, j in ipairs({ i - 1, i + 1 }) do
            local n = j == but and out[i] or out[j]
            if n and n ~= m and (n.dest.id == m.dest.id or (n.common and m.common)) then return false end
        end
        return true
    end
    for i = 2, #out do
        if out[i].dest.id == out[i - 1].dest.id then
            for j = i - 2, 1, -1 do
                if fits(out[i], j, i) and fits(out[j], i, j) then out[i], out[j] = out[j], out[i]; break end
            end
        end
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
            if d.topics[tp].id == "ielts" then -- the IELTS words (30/11): parts of about 20, the first half of them easier
                local k = math.max(1, math.floor(#words / 20 + 0.5))
                local parts = {}
                for j = 1, k do parts[j] = slice(words, math.floor((j - 1) * #words / k) + 1, math.floor(j * #words / k)) end
                spread(parts)
                for j = 1, k do
                    local t = d.topics[tp]
                    add(j <= math.ceil(k / 2) and 1 or 2, { id = base .. "." .. j, key = base, base = base, dest = d, half = j <= math.ceil(k / 2) and 1 or 2,
                        topic = { id = t.id, name = k > 1 and (t.name .. " " .. j) or t.name, name_up = k > 1 and (t.name_up .. " " .. j) or t.name_up },
                        words = parts[j] })
                end
                goto next_topic
            end
            local parts = spread({ slice(words, 1, cut), slice(words, cut + 1, #words) }) -- near-synonyms weeks apart
            for h = 1, 2 do
                local part = parts[h]
                if #part > 0 then
                    add(h, { id = base .. "." .. h, key = base .. (h == 2 and ".2" or ""), base = base,
                        dest = d, topic = d.topics[tp], half = h, words = part })
                end
            end
            ::next_topic::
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
        local parts = {}
        for j = 1, k do parts[j] = slice(th.words, math.floor((j - 1) * #th.words / k) + 1, math.floor(j * #th.words / k)) end
        spread(parts) -- near-synonyms of a theme (outstanding, remarkable...) on different days
        for j = 1, k do
            local topic = { id = th.id, name = k > 1 and (th.name .. " " .. j) or th.name,
                name_up = k > 1 and (th.name_up .. " " .. j) or th.name_up }
            local part = parts[j]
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

-- The chặng's words cut into lessons of about L.LESSON words; words easy to mix up go to different lessons.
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
    m.lessons = spread(out)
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

-- Vietnamese meanings of other words as wrong options for a meaning question: the card's vetted near words first
-- (tempting: same scene and field, rated by two models; never right: solved blind by both; vq_cloze.lua), then
-- words of its place with the same part of speech;
-- never one of a word easy to mix up with it (L.close).
local function meaning_options(card, dest, all, rng)
    local opts, seen, src = { card.vi }, { [card.vi] = true }, { [card.vi] = card.w }
    local function take(pool, same_pos, limit)
        local idx = {}
        for i = 1, #pool do idx[i] = i end
        shuffle(idx, rng)
        for _, i in ipairs(idx) do
            local c = pool[i]
            if #opts >= (limit or 4) then return end
            if c.w ~= card.w and not seen[c.vi] and (not same_pos or c.pos == card.pos) and not L.close(c, card) then
                seen[c.vi], src[c.vi] = true, c.w
                table.insert(opts, c.vi)
            end
        end
    end
    take(card.near or {}, false, 4); take(dest.words, true); take(dest.words, false); take(all, false)
    return opts, src
end

-- English words for a "vi2en" question: the word, its near words, then others of its place with the same part of
-- speech and other senses.
local function word_options(card, dest, all, rng)
    local opts, seen = { card.w }, { [card.w] = true }
    local function take(pool, same_pos, limit)
        local idx = {}
        for i = 1, #pool do idx[i] = i end
        shuffle(idx, rng)
        for _, i in ipairs(idx) do
            local c = pool[i]
            if #opts >= (limit or 4) then return end
            if not seen[c.w] and (not same_pos or c.pos == card.pos) and not L.close(c, card) then
                seen[c.w] = true
                table.insert(opts, c.w)
            end
        end
    end
    take(card.near or {}, false, 4); take(dest.words, true); take(all, true); take(all, false)
    return opts
end

-- Better wrong options, when the plugin ships them (vq_cloze.lua): { [headword] = { c1 = { 3 options for cz },
-- c2 = { 3 options for ex2 with its bold word blanked }, near = { headwords }, g = { [option] = Vietnamese gloss },
-- x = { more sentences with the word: { en, vi, o = { 3 wrong options } } } } }.
-- near becomes the cards themselves (card.near); g becomes card.og, read by the feedback's "Các đáp án khác" line.
function L.use_cloze(all, cloze)
    local by = {}
    for _, c in ipairs(all) do by[c.w] = c end
    for _, c in ipairs(all) do
        local d = cloze[c.w]
        if d then
            c.cz_o, c.ex2_o, c.og = d.c1 or c.cz_o, d.c2, d.g
            c.xs = d.x -- more sentences: { en (word in *bold*), vi, o = { 3 wrong options } }, so reviews vary
            if d.near then
                c.near = {}
                for _, w in ipairs(d.near) do if by[w] then c.near[#c.near + 1] = by[w] end end
            end
        end
    end
end

-- kind: "new" (a new word: guess the meaning of the bold word in ex), "meaning" (the same with ex2), "meaning1" (the
-- same with ex again, a review from box 3 on),
-- "vi2en" (the Vietnamese meaning: pick the English word), "cloze2" (fill the blank of ex2, its bold word removed),
-- "cloze" (fill the blank of cz, English only: the translation comes after), "cloze_vi" (the same with the translation
-- shown, kept for old saved steps), "recall" (ex2 with the word in bold, no options: say whether you remember it).
-- "meaning" and "cloze" take their sentence at random from the card's own one and its extra ones (card.xs), so a word
-- is not always met in the same sentence; pick (tests) chooses it: 1 = the card's own, 2.. = card.xs[pick - 1].
-- Returns { kind, card, text, hint, options, answer, x (the extra sentence used, if any) }.
function L.question(card, kind, dest, all, rng, pick)
    rng = rng or math.random
    local q = { kind = kind, card = card }
    if (kind == "meaning" or kind == "cloze") and card.xs then
        local i = pick or rng(#card.xs + 1)
        q.x = card.xs[i - 1]
    end
    if kind == "recall" then
        q.text = card.ex2
        return q
    end
    local opts
    if kind == "new" or kind == "meaning" or kind == "meaning1" then
        q.text = q.x and q.x.en or (kind == "meaning" and card.ex2 or card.ex)
        opts, q.src = meaning_options(card, dest, all, rng) -- src: meaning -> its English word
    elseif kind == "vi2en" then
        q.text = card.vi
        opts = word_options(card, dest, all, rng)
    elseif q.x then
        local answer = q.x.en:match("%*(.-)%*")
        q.text = q.x.en:gsub("%*(.-)%*", "___", 1)
        if q.x.aa then q.text = q.text:gsub("%f[%a]([Aa])n? ___", "%1/an ___", 1) end -- the article would give the answer away
        q.blank = answer
        opts = { answer, q.x.o[1], q.x.o[2], q.x.o[3] }
    elseif kind == "cloze2" and card.ex2_o then
        local answer = card.ex2:match("%*(.-)%*")
        q.text = card.ex2:gsub("%*(.-)%*", "___", 1)
        q.blank = answer
        opts = { answer, card.ex2_o[1], card.ex2_o[2], card.ex2_o[3] }
    else
        if kind == "cloze2" then q.kind = "cloze" end -- no options for the second sentence: the first one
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
-- English word for the meaning) and fill-the-blank. From box 3 on, every other review is the self-rated recall card
-- (one tap, quick: 3/12 "ôn nhanh"); it never moves a word past box 4, so the long waits still need a real answer.
-- real: no recall card (a word asked twice: its first answer moves it, so that one must be a real question).
local KINDS = { "meaning", "cloze", "vi2en", "cloze2" }
function L.review_kind(box, rng, last, real)
    rng = rng or math.random
    if box >= 3 and last ~= "recall" and not real then return "recall" end
    local kinds = {}
    for _, k in ipairs(KINDS) do -- box 1 skips the fill-the-blank its practice used
        if k ~= last and not (box <= 1 and k == "cloze") then kinds[#kinds + 1] = k end
    end
    if box >= 3 and last ~= "meaning1" then kinds[#kinds + 1] = "meaning1" end -- the first example sentence again
    return kinds[rng(#kinds)]
end

-- "Think first": the prompt alone, its options only after a tap, so the word (or its meaning) is recalled before it can
-- be recognised. Questions that ask for the English word: one in three in box 2, two in three in box 3; meaning
-- questions: two in three in box 3; every question from box 4 on, since only such an answer makes a word "đã thuộc"
-- (box 5) or jumps two boxes (see L.answer).
function L.think(box, kind, rng)
    if box < 2 or kind == "recall" then return false end
    if box >= 4 then return true end
    local english = kind == "cloze" or kind == "cloze2" or kind == "vi2en"
    if not english and box < 3 then return false end
    return (rng or math.random)(3) <= ((box >= 3) and 2 or 1)
end

-- A missed word is asked again in another sentence than the one it was missed in.
function L.other_kind(kind)
    return (kind == "cloze" or kind == "cloze_vi") and "vi2en" or "cloze"
end

---- lessons ----------------------------------------------------------------------------------------------
-- Words due by day, the overdue ones counted for today.
function L.loads(st, today)
    local load = {}
    for _, s in pairs(st.words) do
        if type(s) == "table" and type(s.d) == "number" then
            local d = math.max(s.d, today)
            load[d] = (load[d] or 0) + 1
        end
    end
    return load
end

-- The due day for a wait of `days` ending on `want`, so words learned or reviewed together don't all come back on one
-- day (Anki's fuzz and load balance): from a 3-day wait on, up to a tenth earlier or later (at least a day), the day
-- with the fewest words due, the nearest to `want` on a tie. load: L.loads, kept up to date by the caller.
function L.spread(load, want, days, today)
    local f = days >= 3 and math.max(1, math.floor(days / 10 + 0.5)) or 0
    local function n(d) return load[math.max(d, today)] or 0 end
    local best = want
    for k = 1, f do
        if n(want - k) < n(best) then best = want - k end
        if n(want + k) < n(best) then best = want + k end
    end
    return math.min(best, today + L.MAX_WAIT)
end

-- FSRS-4.5 (github.com/open-spaced-repetition, the scheduler Anki uses), default weights: each word has a stability (days
-- until the chance to recall it falls to 90%) and a difficulty (1-10), updated by every graded review.
local W = { 0.4872, 1.4003, 3.7145, 13.8206, 5.1618, 1.2298, 0.8975, 0.031, 1.6474, 0.1367, 1.0461, 2.1072, 0.0793,
    0.3246, 1.587, 0.2272, 2.8755 }
local function fw(i) return W[i + 1] end -- the weights are numbered from 0 in FSRS
local FACTOR = 19 / 81
L.GOOD_START = fw(2) -- a new word known at once: its first stability

-- A word's memory: stability, difficulty, s.r (the day of its last graded review). A word from before FSRS starts from
-- its box's usual wait, harder for every miss.
function L.memory(s, today)
    if type(s.stab) ~= "number" or s.stab <= 0 or type(s.diff) ~= "number" then -- also an odd (hand-edited) record
        s.stab = L.INTERVALS[s.b] or 1
        s.diff = math.min(10, fw(4) + 1.8 * (s.x or 0))
    end
    if type(s.r) ~= "number" then
        s.r = type(s.l) == "number" and s.l or type(s.t) == "number" and s.t or type(s.d) == "number" and s.d - (L.INTERVALS[s.b] or 1) or today
    end
    return s.stab, s.diff
end

-- The highest box a memory may reach: box i + 1 once it lasts L.INTERVALS[i] days (so "đã thuộc", box 5, means a memory
-- of 25+ days, not just many reviews of a word that keeps slipping).
function L.level(stab)
    local top = 1
    for i = 1, #L.INTERVALS - 1 do if stab >= L.INTERVALS[i] then top = i + 1 end end
    return top
end

-- Days until the chance to recall falls to L.RETAIN.
function L.interval(stab)
    return math.max(1, math.min(L.MAX_WAIT, math.floor(stab / FACTOR * (L.RETAIN ^ -2 - 1) + 0.5)))
end

-- A graded review: g = 1 forgot, 2 hard (a self-rated recall card), 3 good (a right answer).
function L.remember(s, g, today)
    local S, D = L.memory(s, today)
    local R = (1 + FACTOR * math.max(0, today - s.r) / S) ^ -0.5
    if g == 1 then
        s.stab = math.min(S, fw(11) * D ^ -fw(12) * ((S + 1) ^ fw(13) - 1) * math.exp(fw(14) * (1 - R)))
    else
        local inc = math.exp(fw(8)) * (11 - D) * S ^ -fw(9) * (math.exp(fw(10) * (1 - R)) - 1)
        s.stab = S * (1 + inc * (g == 2 and fw(15) or 1))
    end
    local dg = g == 2 and 3 or g -- the recall card is "hard" for its wait only: a word never missed doesn't grow harder
    s.diff = math.min(10, math.max(1, fw(7) * fw(4) + (1 - fw(7)) * (D - fw(6) * (dg - 3))))
    s.r = today
end

-- A word's next review after a right answer today: when FSRS expects it at L.RETAIN, spread.
local function reschedule(st, s, today)
    local iv = L.interval(s.stab)
    s.d = L.spread(L.loads(st, today), today + iv, iv, today)
end

function L.due(st, today)
    local list = {}
    for w, s in pairs(st.words) do
        if s.d <= today then table.insert(list, w) end
    end
    table.sort(list, function(a, b) -- weakest words first: when time runs short, strong ones can wait a little
        local x, y = st.words[a], st.words[b] -- (all "đã thuộc" ones alike, so box 6 doesn't wait behind box 5 for ever)
        local xb, yb = math.min(x.b, L.MASTERED), math.min(y.b, L.MASTERED)
        if xb ~= yb then return xb < yb end
        if x.d ~= y.d then return x.d < y.d end
        return a < b
    end)
    return list
end

-- Reviews still part of today's goal: the words due at the day's first look (overdue ones too), up to L.REVIEW_DAY,
-- fixed for the day so the goal line's "ôn x/y" keeps its y. ndue (the words due now) is a cap.
function L.reviews_left(st, today, ndue)
    local t = today_rec(st, today)
    if not t.rgoal then
        local n = 0
        for _, s in pairs(st.words) do if s.d <= today then n = n + 1 end end
        t.rgoal = math.min(t.reviewed + n, L.REVIEW_DAY)
    end
    return math.max(0, math.min(t.rgoal - t.reviewed, ndue))
end

-- Reviews for the next lesson: today's due words spread over the lessons still needed for the day's goal, at most
-- L.REVIEW_MAX (the rest come as review lessons).
function L.review_count(st, today, ndue) -- every due word can be mixed in, overdue ones too (the goal counts today's)
    local t = today_rec(st, today)
    local left = math.max(1, math.ceil((L.goal(st, today) - t.learned) / L.LESSON))
    return math.min(ndue, L.REVIEW_MAX, math.max(L.REVIEW_MIN, math.ceil(ndue / left)))
end

-- The steps of lesson k of chặng m: { type = "new" | "q" | "match", w, kind, words, practice }.
-- Each new word is asked first; it is practised (fill the blank) two new words later, the last two after the matching,
-- so every practice needs a little remembering; reviews come between. Mistakes are added at the end while playing.
function L.lesson_plan(st, m, k, today, rng, idx)
    rng = rng or math.random
    local words = L.lessons(m)[k]
    local new, mine, match = {}, {}, {}
    for _, c in ipairs(words) do
        mine[c.w] = true
        if not st.words[c.w] then new[#new + 1] = c end
    end
    local function fits(c)
        for _, x in ipairs(match) do if L.close(x, c) then return false end end
        return true
    end
    for _, c in ipairs(new) do if #match < L.MATCH and fits(c) then match[#match + 1] = c end end
    for _, c in ipairs(words) do -- already known words of the lesson fill the matching up
        if st.words[c.w] and #match < L.MATCH and fits(c) then match[#match + 1] = c end
    end
    local due = L.due(st, today)
    local want = L.review_count(st, today, #due)
    local reviews = {}
    local function near_new(w) -- a due word easy to mix up with a new word of the lesson waits for the next block
        local e = idx and idx[w]
        if e then for _, c in ipairs(new) do if L.close(e.card, c) then return true end end end
        return false
    end
    for _, w in ipairs(due) do
        if #reviews >= want then break end
        if not mine[w] and not near_new(w) then reviews[#reviews + 1] = w end
    end
    local steps, r = {}, 0
    local function review()
        r = r + 1
        local w = reviews[r]
        if w then
            local s = st.words[w]
            local kind = L.review_kind(s.b, rng, s.k, s.x > 0) -- the quick card only for words never missed
            table.insert(steps, { type = "q", w = w, kind = kind, think = L.think(s.b, kind, rng) })
        end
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
    local words, seen = {}, {}
    for _, w in ipairs(L.due(st, today)) do -- past the day's goal too: overdue words can always be reviewed
        if #words >= L.REVIEW_SESSION then break end
        words[#words + 1], seen[w] = w, true
    end
    if #words < L.REVIEW_TOPUP then -- few or none due: the weakest learned words too, a random few of them
        local pool = {}
        for w, s in pairs(st.words) do if not seen[w] and s.b < L.MASTERED then pool[#pool + 1] = w end end
        table.sort(pool, function(a, b)
            local x, y = st.words[a], st.words[b]
            if x.b ~= y.b then return x.b < y.b end
            if x.x ~= y.x then return x.x > y.x end
            return a < b
        end)
        local top = {}
        for i = 1, math.min(#pool, 2 * (L.REVIEW_TOPUP - #words)) do top[i] = pool[i] end
        shuffle(top, rng)
        for i = 1, math.min(#top, L.REVIEW_TOPUP - #words) do words[#words + 1] = top[i] end
    end
    return L.asks(st, words, rng)
end

-- The questions for a list of words: each once; a weak one (box 1-2 or missed before), and half of the others (all of
-- them with twice), a second time in another kind at least 3 questions later; in a random order (the user, 1/12:
-- "cùng 1 từ 1-2 lần, random"). A familiar word (box 3+, never missed) on its recall-card turn: once, that card.
function L.asks(st, words, rng, twice)
    local steps, again = {}, {}
    for _, w in ipairs(words) do
        local s = st.words[w]
        local quick = not twice and s.b >= 3 and s.x == 0 and s.k ~= "recall" -- a familiar word's turn for the quick card
        local two = not quick and (twice or s.b <= 2 or s.x > 0 or rng(2) == 1)
        local kind = L.review_kind(s.b, rng, s.k, two)
        steps[#steps + 1] = { type = "q", w = w, kind = kind, think = L.think(s.b, kind, rng) }
        if two then
            local k2 = L.review_kind(s.b, rng, kind, true)
            if k2 == kind then k2 = L.other_kind(kind) end
            again[#again + 1] = { type = "q", w = w, kind = k2, again = true }
        end
    end
    local has = {}
    for _, a in ipairs(again) do has[a.w] = true end
    local function order()
        local out = {}
        for i, x in ipairs(steps) do out[i] = x end
        shuffle(out, rng)
        for i = #out, math.max(1, #out - 1), -1 do -- the last two: words asked once, so each second time fits 3+ later
            if has[out[i].w] then
                for j = 1, #out - 2 do
                    if not has[out[j].w] then out[i], out[j] = out[j], out[i]; break end
                end
            end
        end
        for _, a in ipairs(again) do
            local first = 1
            for i, x in ipairs(out) do if x.w == a.w then first = i end end
            local from = math.min(#out + 1, first + 3)
            table.insert(out, from + rng(#out + 2 - from) - 1, a)
        end
        return out
    end
    local function spaced(out)
        local at = {}
        for i, x in ipairs(out) do
            if not x.again then at[x.w] = i elseif i - at[x.w] < 3 then return false end
        end
        return true
    end
    local out = order()
    for _ = 1, 30 do -- every word asked twice (Ôn từ hay quên): the last ones may have no room, another order then
        if spaced(out) then break end
        out = order()
    end
    return out
end

-- "Ôn các từ hay quên" (Sổ tay, 1/12): the words missed most and not yet mastered, each asked twice, at random.
L.WEAK_SESSION = 15
function L.weak_words(st)
    local list = {}
    for w, s in pairs(st.words) do if s.x > 0 and s.b < L.MASTERED then list[#list + 1] = w end end
    table.sort(list, function(a, b)
        local x, y = st.words[a], st.words[b]
        if x.x ~= y.x then return x.x > y.x end
        if x.b ~= y.b then return x.b < y.b end
        return a < b
    end)
    return list
end
function L.weak_plan(st, rng)
    local list, words = L.weak_words(st), {}
    for i = 1, math.min(#list, L.WEAK_SESSION) do words[i] = list[i] end
    return L.asks(st, words, rng or math.random, true)
end

-- The week of `day` (its Monday to `day`): days studied, new words, reviews, the 5 hardest words met, the patterns
-- missed most. Weeks start on Monday (day 0 = Thursday 1 Jan 1970); a past Sunday gives that whole week.
function L.week_of(day) return math.floor((day + 3) / 7) end
function L.week(st, today, G)
    local from = today - (today + 3) % 7
    local days, reviewed = {}, 0
    for _, h in ipairs(st.hist or {}) do
        if h.day >= from and h.day <= today then days[h.day] = true; reviewed = reviewed + (h.reviewed or 0) end
    end
    local t = st.today
    if t.day == today and ((t.learned or 0) + (t.reviewed or 0) > 0 or t.gram or t.chal) then
        days[today] = true; reviewed = reviewed + (t.reviewed or 0)
    end
    local n_days = 0
    for _ in pairs(days) do n_days = n_days + 1 end
    local learned, hard, mastered = 0, {}, 0
    for w, s in pairs(st.words) do
        if (s.t or -1) >= from and s.t <= today then learned = learned + 1 end
        if s.b >= L.MASTERED then mastered = mastered + 1 end
        if s.x > 0 and (s.l or -1) >= from and s.l <= today then hard[#hard + 1] = w end
    end
    table.sort(hard, function(a, b)
        local x, y = st.words[a], st.words[b]
        if x.x ~= y.x then return x.x > y.x end
        return a < b
    end)
    while #hard > 5 do table.remove(hard) end
    local pats = {}
    for _, p in ipairs(G or {}) do
        local g = (st.grammar or {})[p.id]
        local n = 0
        for _ in pairs(g and g.miss or {}) do n = n + 1 end -- a set: question id -> true
        if n > 0 then pats[#pats + 1] = { p = p, n = n } end
    end
    table.sort(pats, function(a, b) return a.n > b.n end)
    while #pats > 2 do table.remove(pats) end
    return { from = from, days = n_days, learned = learned, reviewed = reviewed, mastered = mastered, hard = hard,
        patterns = pats, weak = #L.weak_words(st) }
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

-- "I knew this word already" (or a new word guessed and practised right): known at once, back in about 3 days.
function L.know(st, w, today)
    local s = st.words[w]
    if s then
        s.b = math.max(s.b, 2)
        s.stab, s.diff, s.r = L.GOOD_START, W[5], today
        reschedule(st, s, today)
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

-- Record an answer. A right answer moves a due word up a box (one that isn't due yet, learned today or asked again in a
-- test, keeps its schedule): two boxes, up to box 4, when it was overdue by its whole wait and recalled before seeing the
-- options (think: a "think first" question); none for the first right answer after a miss, which waits its box's
-- interval again; into box 5 ("đã thuộc") only with think. A wrong answer moves the word down two boxes, due tomorrow.
function L.answer(st, w, correct, today, kind, think)
    local s = st.words[w]
    L.score(st, correct)
    if not s then return end
    L.memory(s, today) -- before s.l changes: a word from before FSRS dates its last review from it
    s.n = s.n + 1
    s.k, s.l = kind, today -- the next review asks another way; a test skips words asked today
    if s.d <= today then
        local t = today_rec(st, today)
        t.reviewed = t.reviewed + 1
    end
    if correct then
        if s.d <= today then
            L.remember(s, 3, today)
            if s.lapse then -- just relearned after a miss: the same box once more before moving on
                s.lapse = nil
            else
                local jump = think and s.b >= 2 and today - s.d >= L.INTERVALS[s.b]
                local b = jump and math.max(s.b + 1, math.min(s.b + 2, 4)) or s.b + 1
                local produced = think and (kind == "vi2en" or kind == "cloze" or kind == "cloze2")
                if b >= L.MASTERED and not produced then b = s.b end -- "đã thuộc": the English word recalled first
                s.b = math.max(s.b, math.min(b, L.level(s.stab)))
            end
            reschedule(st, s, today)
        end
    else -- forgotten: asked again tomorrow, two boxes down (a word known for months needn't start from scratch)
        L.remember(s, 1, today)
        s.x = s.x + 1
        s.b = math.max(1, s.b - 2)
        s.d = today + 1
        s.lapse = true
    end
end

-- A self-rated recall card: "remembered" moves the word one box at most and never past box 4, so no word reaches
-- the long waits on the learner's say-so; "not yet" counts as a miss.
function L.recall(st, w, remembered, today)
    local s = st.words[w]
    if not (s and remembered) then return L.answer(st, w, false, today, "recall") end
    L.score(st, true)
    L.memory(s, today)
    s.n, s.k, s.l = s.n + 1, "recall", today
    if s.d <= today then
        today_rec(st, today).reviewed = today_rec(st, today).reviewed + 1
        L.remember(s, 2, today) -- on the learner's say-so: "hard", the wait grows a little
        if s.lapse then s.lapse = nil else s.b = math.max(s.b, math.min(s.b + 1, 4, L.level(s.stab))) end
        reschedule(st, s, today)
    end
end

-- The day's goal: today's new words (L.goal) or nothing left to learn, and the due reviews. +points once a day.
function L.finish_day(st, today, nothing_left, ndue)
    local t = today_rec(st, today)
    if not t.done and (t.learned >= L.goal(st, today) or nothing_left) and L.reviews_left(st, today, ndue or 0) == 0 then
        t.done = true
        st.xp = st.xp + L.XP.goal
        return true
    end
    return false
end

---- tests ------------------------------------------------------------------------------------------------
-- A chặng's test asks most of its words (at least 10, at most 15; the most missed first) and older words on top, 30% as
-- many as its own; only its own words count for passing.
function L.test_own(m) return math.min(#m.words, L.TEST_OWN, math.max(10, math.ceil(#m.words * 0.6))) end
function L.test_size(m) local own = L.test_own(m); return own + math.floor(own * 0.3 + 0.5) end

-- The chặng's words (L.test_own, the ones missed most first) and older words the learner is weakest at (30% as many),
-- so a test also checks what was learned days ago; fill-the-blank, meaning and English-for-the-meaning in turn.
-- idx: headword -> { card, dest } for the older words. skip: a test to skip the chặng asks only its words not learned
-- yet (L.skip_size of them).
function L.skip_size(st, m)
    local n = 0
    for _, c in ipairs(m.words) do if not st.words[c.w] then n = n + 1 end end
    return math.min(n, L.SKIP_SIZE)
end
function L.can_skip(st, m) return L.skip_size(st, m) >= L.SKIP_MIN end

L.BIG_EVERY = 10 -- every 10th chặng's boss is a Boss lớn: older words asked again, and every one of them counts
L.BIG_OLD = 15
function L.is_big(pos) return pos ~= nil and pos % L.BIG_EVERY == 0 end
-- Older words on top of a chặng boss's own words: 30% as many, 2% more every 10 chặng (harder as the journey goes);
-- a Boss lớn asks L.BIG_OLD of them.
function L.older_count(own, pos)
    if L.is_big(pos) then return math.min(30, L.BIG_OLD + math.floor(pos / 10) - 1) end -- 15, 16, 17… one more each Boss lớn
    return math.floor(own * (0.3 + 0.02 * math.floor((pos or 0) / 10)) + 0.5)
end

-- How many questions the chặng's test will ask: its own words, and older words on top (as L.test_questions picks them).
function L.test_counts(st, m, idx, today, pos)
    local own, here, older = L.test_own(m), {}, 0
    for _, c in ipairs(m.words) do here[c.w] = true end
    for w, s in pairs(st.words) do
        if idx[w] and not here[w] and not (today and s.l == today) then older = older + 1 end
    end
    return own, math.min(older, L.older_count(own, pos))
end

function L.test_questions(st, m, all, rng, idx, today, skip, pos)
    rng = rng or math.random
    local own = skip and L.skip_size(st, m) or L.test_own(m)
    local mine, older = {}, {}
    local here = {}
    for _, c in ipairs(m.words) do
        here[c.w] = true
        if not (skip and st.words[c.w]) then
            mine[#mine + 1] = { c = c, dest = m.dest, key = ((st.words[c.w] or {}).x or 0) * 1000 + rng(999) }
        end
    end
    local ws = {}
    for w in pairs(st.words) do ws[#ws + 1] = w end
    table.sort(ws) -- a fixed order before the random draws below
    for _, w in ipairs(ws) do -- the error rate with chance, due words first: not the same few words every test
        local s = st.words[w]
        local e = idx and idx[w]
        if e and not here[w] and not (today and s.l == today) then
            older[#older + 1] = { c = e.card, dest = e.dest, key = 1000 * s.x / (s.n + 1) + rng(600) + (s.d <= (today or 0) and 300 or 0) }
        end
    end
    table.sort(mine, function(a, b) return a.key > b.key end)
    table.sort(older, function(a, b) return a.key > b.key end)
    local n_old = skip and 0 or math.min(#older, L.older_count(own, pos))
    local pick = {}
    for i = 1, math.min(own, #mine) do pick[#pick + 1] = mine[i] end
    for i = 1, n_old do pick[#pick + 1] = older[i] end
    local qs = {}
    for i, x in ipairs(pick) do
        local s = st.words[x.c.w]
        local kind = KINDS[(i % #KINDS) + 1]
        if s and kind == s.k then kind = KINDS[((i + 1) % #KINDS) + 1] end -- not the way it was last asked
        local q = L.question(x.c, kind, x.dest, all, rng)
        q.think = s and L.think(s.b, q.kind, rng) or nil
        table.insert(qs, q)
    end
    shuffle(qs, rng)
    return qs
end

-- A test taken to skip a chặng's lessons: at L.SKIP_PASS the chặng is passed. Its words answered right count as known
-- (box 2, back in about 3 days); the ones answered wrong, and any not asked, come back tomorrow (box 1).
-- asked: { [word] = true (right) | false (wrong) }. Returns the stars, or 0.
function L.finish_skip(st, m, right, total, today, asked)
    if right < L.need(total, L.SKIP_PASS) then return 0 end
    asked = asked or {}
    local load = L.loads(st, today)
    for _, c in ipairs(m.words) do
        if not st.words[c.w] then
            local b = asked[c.w] and 2 or 1
            local s = { b = b, n = 0, x = asked[c.w] == false and 1 or 0, t = today }
            if b == 2 then s.stab, s.diff, s.r = L.GOOD_START, W[5], today end
            local iv = b == 2 and L.interval(s.stab) or 1
            s.d = L.spread(load, today + iv, iv, today)
            load[s.d] = (load[s.d] or 0) + 1
            st.words[c.w] = s
        end
    end
    return (L.finish_test(st, m, right, total, L.SKIP_PASS))
end

-- Right answers needed to pass: the share `pass` of `total`, rounded to the nearest (80% of 9 questions is 7, not 8).
function L.need(total, pass) return math.max(1, math.floor((pass or L.TEST_PASS) * total + 0.5)) end

-- Stars by the number of mistakes: none = 3, one (or up to 10%) = 2, the pass mark = 1.
function L.stars(right, total, pass)
    local miss = total - right
    if right < L.need(total, pass) then return 0 end
    if miss <= 0 then return 3 end
    return miss <= math.max(1, math.floor(total * 0.1)) and 2 or 1
end

-- Store a finished test. Returns the stars and whether this run passed the chặng for the first time.
function L.finish_test(st, m, right, total, pass)
    local stars = L.stars(right, math.max(1, total), pass)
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
    { "answers_500", "Chăm chỉ", "Trả lời 1.000 câu", "badge/reviews", function(st) return st.answers >= 1000 end },
    { "answers_3000", "Kiên trì", "Trả lời 10.000 câu", "badge/reviews", function(st) return st.answers >= 10000 end },
    { "perfect", "Hoàn hảo", "Làm đúng hết một bài từ 10 câu trở lên", "badge/perfect",
        function(_, c) return (c.session_total or 0) >= 10 and c.session_right == c.session_total end },
    { "night_owl", "Cú đêm", "Học sau 10 giờ tối", "badge/owl", function(_, c) return c.hour and (c.hour >= 22 or c.hour < 4) end },
    { "early_bird", "Chim dậy sớm", "Học lúc 4–7 giờ sáng", "badge/bird", function(_, c) return c.hour and c.hour >= 4 and c.hour < 7 end },
    { "comeback", "Trở lại", "Quay lại học sau 3 ngày nghỉ", "badge/comeback", function(_, c) return c.gap and c.gap >= 4 end },
    { "test_3star", "Thủ khoa", "Đạt 3 sao khi đánh boss chặng", "badge/test", function(st) for _, s in pairs(st.passed) do if s >= 3 then return true end end return false end },
    { "stamps_3", "Khởi hành", "Qua 5 chặng", "badge/traveler", function(st) return passed(st) >= 5 end },
    { "stamps_7", "Đường dài", "Qua 30 chặng", "badge/traveler", function(st) return passed(st) >= 30 end },
    { "stamps_all", "Về đích", "Đi hết hành trình", "badge/globe", function(st, c) return passed(st) >= c.nmaps end },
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

-- Lower case without Vietnamese marks ("Tiến bộ" -> "tien bo"): a search matches typed with or without accents.
local FOLD = {}
for base, chars in pairs({ a = "aàáảãạăằắẳẵặâầấẩẫậAÀÁẢÃẠĂẰẮẲẴẶÂẦẤẨẪẬ", e = "eèéẻẽẹêềếểễệEÈÉẺẼẸÊỀẾỂỄỆ", i = "iìíỉĩịIÌÍỈĨỊ",
        o = "oòóỏõọôồốổỗộơờớởỡợOÒÓỎÕỌÔỒỐỔỖỘƠỜỚỞỠỢ", u = "uùúủũụưừứửữựUÙÚỦŨỤƯỪỨỬỮỰ", y = "yỳýỷỹỵYỲÝỶỸỴ", d = "dđDĐ" }) do
    for ch in chars:gmatch("[\1-\127\194-\244][\128-\191]*") do FOLD[ch] = base end
end
function L.fold(s)
    return (s:gsub("[\1-\127\194-\244][\128-\191]*", function(ch) return FOLD[ch] or ch:lower() end))
end

---- Mẫu câu: grammar patterns, each a short lesson and a boss fight on its questions --------------------------------
L.GRAMMAR_GAPS = { 3, 10, 30, 90 } -- days until a won pattern's short refight, by box 1..4
L.WARMUP = 3                       -- the pattern's easiest questions, answered before the fight (a miss costs no heart)
L.FIGHT = 10                       -- questions in a first fight (the next easiest after the warm-up)
L.REFIGHT = 5                      -- questions in a refight
L.HEARTS = 3                       -- mistakes that lose a grammar fight

-- A pattern opens once the chặng before it (its `after`) is passed; it never blocks the vocabulary path.
function L.pattern_open(st, maps, p) -- one already met stays open when new patterns move the schedule (30/11)
    return L.current(st, maps) > p.after or st.passed[maps[#maps].id] ~= nil or (st.grammar or {})[p.id] ~= nil
end

-- The one pattern the home screen suggests: a refight that is due, else the first open pattern not won yet.
function L.grammar_next(st, maps, G, today)
    local g = st.grammar or {}
    for _, p in ipairs(G) do
        local s = g[p.id]
        if s and (s.stars or 0) > 0 and s.d and s.d <= today then return p, true end
    end
    for _, p in ipairs(G) do
        if L.pattern_open(st, maps, p) and ((g[p.id] or {}).stars or 0) == 0 then return p, false end
    end
end

-- The questions of a fight: first fight = the warm-up (the pattern's own plain warm-up questions, else its easiest)
-- and the next ones, easy to hard; refight = a few, those missed before first, in a random order.
function L.fight_plan(st, p, refight, rng)
    rng = rng or math.random
    local qs = p.qs
    if not refight then
        local warm, fight = {}, {}
        for i, q in ipairs(p.warm or {}) do if i <= L.WARMUP then table.insert(warm, q) end end
        for _, q in ipairs(qs) do
            if #warm < L.WARMUP and not p.warm then table.insert(warm, q) elseif #fight < L.FIGHT then table.insert(fight, q) end
        end
        return warm, fight
    end
    local missed = ((st.grammar or {})[p.id] or {}).miss or {}
    local size = L.refight_size(st, p)
    local pool = {}
    for _, q in ipairs(qs) do table.insert(pool, { q = q, w = (missed[q.id] and 0 or 1) + rng() }) end
    table.sort(pool, function(a, b) return a.w < b.w end)
    local fight = {}
    for i = 1, math.min(size, #pool) do fight[i] = pool[i].q end
    return {}, fight
end

-- A refight grows with the pattern's box: 5, 7, 9, then 10 questions.
function L.refight_size(st, p)
    local b = (((st.grammar or {})[p.id] or {}).b or 1)
    return math.min(L.FIGHT, L.REFIGHT + 2 * (b - 1))
end

-- Stars of a won fight: no mistake and no hint = 3, at most one mistake = 2, else 1.
function L.fight_stars(misses, hints)
    if misses == 0 and hints == 0 then return 3 end
    return misses <= 1 and 2 or 1
end

-- Store a finished grammar fight. won: the boss was beaten; missed: question ids answered wrong. Returns whether
-- this was the pattern's first win. A won pattern comes back for a refight after 3, 10, 30 and 90 days; a lost refight
-- comes back the next day.
function L.grammar_finish(st, p, won, stars, missed, today)
    st.grammar = st.grammar or {}
    local s = st.grammar[p.id] or { stars = 0, tries = 0, miss = {} }
    st.grammar[p.id] = s
    s.tries = s.tries + 1
    s.miss = s.miss or {}
    for _, id in ipairs(missed) do s.miss[id] = true end
    local first = won and (s.stars or 0) == 0
    if won then
        if stars > s.stars then
            if s.stars == 0 then st.xp = st.xp + L.XP.test end
            st.xp = st.xp + L.XP.star * (stars - s.stars)
            s.stars = stars
        end
        s.b = s.b and math.min(s.b + 1, #L.GRAMMAR_GAPS) or 1
        s.d = today + L.GRAMMAR_GAPS[s.b]
    elseif s.stars > 0 then
        s.b, s.d = 1, today + 1
    end
    return first
end

---- Nhiệm vụ hôm nay and Thử thách ngày ------------------------------------------------------------------------------
L.CHALLENGE = 5        -- questions in the daily challenge
L.CHALLENGE_REVIEW = 2 -- of them, from won Mẫu câu patterns (when there are any)
-- the daily challenge grows along the journey: 5 questions, one more every 40 chặng (9 at most)
function L.challenge_size(pos) return math.min(9, L.CHALLENGE + math.floor((pos or 0) / 40)) end

-- The level band of the daily challenge, from how far the journey is: B1 first, C2 near the end.
function L.challenge_level(pos, nmaps)
    local r = pos / math.max(1, nmaps)
    return r < 0.35 and "B1" or r < 0.65 and "B2" or r < 0.85 and "C1" or "C2"
end

-- The daily challenge: questions of the band not asked before (the band starts over once all are asked), and a
-- couple from won patterns to keep them fresh.
function L.challenge_plan(st, pool, G, level, rng, n)
    rng = rng or math.random
    n = n or L.CHALLENGE
    st.chal_seen = st.chal_seen or {}
    local fresh = {}
    for _, q in ipairs(pool) do if q.level == level and not st.chal_seen[q.id] then table.insert(fresh, q) end end
    local review = {}
    for _, p in ipairs(G or {}) do
        if (((st.grammar or {})[p.id] or {}).stars or 0) > 0 then for _, q in ipairs(p.qs) do table.insert(review, q) end end
    end
    local n_review = math.min(#review, L.CHALLENGE_REVIEW)
    if #fresh < n - n_review then -- the band is used up: it starts over
        for _, q in ipairs(pool) do if q.level == level then st.chal_seen[q.id] = nil end end
        fresh = {}
        for _, q in ipairs(pool) do if q.level == level then table.insert(fresh, q) end end
    end
    local out = {}
    for _ = 1, math.min(#fresh, n - n_review) do table.insert(out, table.remove(fresh, rng(#fresh))) end
    for _ = 1, n_review do table.insert(out, table.remove(review, rng(#review))) end
    for _, q in ipairs(out) do st.chal_seen[q.id] = true end
    return out
end

-- Today's missions, in a fixed order: the due reviews, the new words, a Mẫu câu fight (when one is open), the daily
-- challenge. left: reviews still due today; goal: today's new words.
function L.missions(st, today, left, goal, grammar_open)
    local t = L.today_rec(st, today)
    local rv = t.reviewed + left
    local ms = {
        { id = "review", done = left == 0, text = rv == 0 and "Không có từ cần ôn" or string.format("Ôn từ đến hạn %d/%d", t.reviewed, rv) },
        { id = "new", done = t.learned >= goal, text = string.format("Học từ mới %d/%d", math.min(t.learned, goal), goal) },
    }
    if grammar_open then table.insert(ms, { id = "grammar", done = t.gram == true, text = "Một trận Mẫu câu" }) end
    table.insert(ms, { id = "challenge", done = t.chal ~= nil,
        text = t.chal and string.format("Thử thách ngày %d/%d", t.chal, t.chal_n or L.CHALLENGE) or "Thử thách ngày" })
    return ms
end

-- All of today's missions done: the bonus, once a day. Returns whether it was paid now.
function L.missions_bonus(st, today, ms)
    local t = L.today_rec(st, today)
    if t.mbonus then return false end
    for _, x in ipairs(ms) do if not x.done then return false end end
    t.mbonus = true
    st.xp = st.xp + L.XP.missions
    return true
end

return L
