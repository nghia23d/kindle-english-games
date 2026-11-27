-- Hành Trình Từ Vựng: the home screen and what its big button does next.
local C = require("vq_ui_common")
local Blitbuffer = C.Blitbuffer
local FrameContainer = C.FrameContainer
local Size = C.Size
local L = C.L
local HALF = C.HALF
local level = C.level
local GRAY = C.GRAY
local px = C.px
local thousands = C.thousands
local Journey = C.Journey
local vgroup = C.vgroup

---- home -----------------------------------------------------------------------------------------------------

-- What the big button does now, in this order: a pile of due reviews; the chặng's test once its words are learned (after
-- a failed test, its missed words first); lessons until the day's new words are learned; the rest of the day's reviews;
-- then more lessons, as many as wanted.
function Journey:nextAction()
    local st, today = self.st, self:today()
    local ci = L.current(st, self.maps)
    local m = self.maps[ci]
    local ndue = #L.due(st, today)
    local left = L.reviews_left(st, today, ndue)
    local finished = st.passed[m.id] ~= nil -- the last chặng is passed: the journey is done
    local k = not finished and L.next_lesson(st, m)
    local t = L.today_rec(st, today)
    local review = { label = string.format("ÔN TẬP  ·  %d TỪ  ▶", math.min(ndue, L.REVIEW_SESSION)),
        action = function() self:startReview() end, review = true }
    if ndue >= L.REVIEW_FIRST and left > 0 then return review end
    if not finished and not k then
        if st.retry and st.retry.map == m.id and #st.retry.missed > 0 then
            return { label = string.format("ÔN LẠI %d TỪ SAI  ▶", #st.retry.missed), action = function() self:startRetry() end, retry = true }
        end
        return { label = "LÀM BÀI KIỂM TRA CHẶNG  ▶", action = function() self:startTest(ci) end, test = true }
    end
    if k and t.learned < L.goal(st, today) then -- lessons and review blocks take turns: no day opens with a wall of reviews
        if t.last == "lesson" and left >= 2 * L.REVIEW_MIN then return review end
        return { label = string.format("HỌC BÀI %d  ▶", k), action = function() self:startLesson() end, k = k }
    end
    if left > 0 then return review end
    if ndue > 0 then -- the day's goal is met but words are overdue: they come before more new words
        return { label = string.format("ÔN THÊM  ·  %d TỪ  ▶", ndue), action = function() self:startReview() end,
            review = true, over = true, k = k }
    end
    if k then
        return { label = string.format("HỌC THÊM  ·  BÀI %d  ▶", k), action = function() self:startLesson() end, k = k }
    end
end

function Journey:showHome()
    self.run = nil
    local st, today = self.st, self:today()
    -- the day's goal can be met outside a lesson (a test's older words, the last reviews): close it here too
    if L.finish_day(st, today, L.totals(st) >= #self.all, #L.due(st, today)) then self:save() end
    local ci = L.current(st, self.maps)
    local m = self.maps[ci]
    local learned, _, total = L.map_progress(st, m)
    local nxt = self:nextAction()
    local rank, lo, hi, next_rank = L.rank(st.xp)
    local due = #L.due(st, today)
    local line = string.format("%s  ·  %s  ·  đã học %d/%d từ", HALF[m.half], level(m), learned, total)
    local sub
    if not nxt then
        sub = string.format("Bạn đã qua cả %d chặng. Tuyệt vời!", #self.maps)
    elseif nxt.over then
        sub = string.format("Xong mục tiêu! Còn %d từ quá hạn: ôn thêm để khỏi quên, hoặc học tiếp.", due)
    elseif nxt.review then
        sub = string.format("Có %d từ đến hạn ôn hôm nay. Ôn xen giữa các bài để nhớ lâu.", L.reviews_left(st, today, due))
    elseif nxt.retry then
        sub = "Ôn lại các từ làm sai, rồi làm lại bài kiểm tra."
    elseif nxt.test then
        local own, old = L.test_counts(st, m, self.idx, today)
        sub = old > 0 and string.format("Bài kiểm tra %d câu: đúng %d/%d câu về từ của chặng là qua.", own + old, L.need(own), own)
            or string.format("Bài kiểm tra %d câu: đúng %d câu là qua chặng.", own, L.need(own))
    else
        local new = 0
        for _, c in ipairs(L.lessons(m)[nxt.k]) do if not st.words[c.w] then new = new + 1 end end
        local rev = L.review_count(st, today, due)
        sub = string.format("Bài %d: %d từ mới%s", nxt.k, new, rev > 0 and string.format(", ôn lại %d từ cũ", rev) or "")
        local goal, t = L.goal(st, today), L.today_rec(st, today)
        if goal < L.GOAL and t.learned < goal then -- say why today's goal is smaller
            sub = string.format("Nhiều từ quá hạn: đề xuất %d từ mới hôm nay. Bài %d: %d từ mới.", goal, nxt.k, new)
        end
    end
    local hero = self:card({
        self:picture(m, math.floor((self.card_w - 2 * Size.border.thick) * self.layout.pic), string.format("CHẶNG %d/%d", ci, #self.maps),
            nil, m.topic.name),
        FrameContainer:new{ bordersize = 0, padding = Size.padding.large, vgroup({
            self:text(line, 18, { bold = true }),
            self:gap(8),
            self:lessonPath(m, L.next_lesson(st, m), ci),
            self:gap(8),
            self:text(sub, 16, { color = GRAY }),
        }) },
    }, { pad = 0 })
    local bottom = vgroup({
        self:dayCard(),
        self:gap(6),
        (nxt and nxt.over and nxt.k) and self:buttons({ -- the day's goal is met: reviewing or learning more, the learner picks
            { text = string.format("ÔN THÊM · %d TỪ  ▶", due), font_size = 21, callback = nxt.action },
            { text = string.format("HỌC THÊM · BÀI %d  ▶", nxt.k), font_size = 21, callback = function() self:startLesson() end },
        }, 2, 66, { invert = true }) or self:buttons({ { text = nxt and nxt.label or "XEM LẠI BẢN ĐỒ", font_size = 23,
            callback = nxt and nxt.action or function() self:showMap() end } }, 1, 66, { invert = true }),
        self:gap(6),
        self:buttons({
            { text = "BẢN ĐỒ", callback = function() self:showMap() end },
            { text = "SỔ TAY", callback = function() self:showNotebook(1) end },
            { text = "THÀNH TÍCH", callback = function() self:showAchievements(1) end },
        }, 3, 56),
        self:gap(6),
        FrameContainer:new{ bordersize = 0, padding = px(4), padding_left = 0, padding_right = 0, radius = Size.radius.window,
            background = Blitbuffer.COLOR_WHITE, vgroup({
                self:text(string.format("%s  ·  %s điểm%s", rank, thousands(st.xp),
                    hi and string.format("  ·  còn %s điểm lên %s", thousands(hi - st.xp), next_rank) or ""), 15, { color = GRAY, width = self.card_w }),
                self:gap(4),
                self:bar(hi and (st.xp - lo) / (hi - lo) or 1, self.card_w, px(10)),
            }) },
    }, "center")
    self:render("Hành Trình Từ Vựng", nil, function() self:onClose() end, { hero }, bottom, "flashui")
    if self.ready then self:askGoal() end -- a new day began while the game was open
end

