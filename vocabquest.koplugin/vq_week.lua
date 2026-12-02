-- Tổng kết tuần and "Ôn các từ hay quên" (1/12): the week at a glance (days studied, new words, reviews, mastered, the 5
-- hardest words, the patterns missed most), shown once at the start of a new week for the week before and any time
-- from Thành tích; and a review of the words missed most, each asked twice.
local C = require("vq_ui_common")
local L = require("vq_logic")
local UIManager = require("ui/uimanager")
local InfoMessage = require("vq_note") -- the game's own message (review 2/12)
local Journey = C.Journey
local GRAY = C.GRAY

function Journey:startWeakReview()
    local steps = L.weak_plan(self.st, math.random)
    if #steps == 0 then
        return UIManager:show(InfoMessage:new{ text = "Chưa có từ nào bạn hay quên. Giỏi lắm!", timeout = 3 })
    end
    self:begin("review", L.current(self.st, self.maps), steps)
end

-- The week of `day` (default: this week so far); last = the summary of the week just finished.
function Journey:showWeek(last)
    local st, today = self.st, self:today()
    local day = last and (today - (today + 3) % 7 - 1) or today
    local w = L.week(st, day, self.G)
    local note = w.days >= 7 and "Tuần hoàn hảo: ngày nào cũng học!"
        or w.days >= 5 and "Rất đều đặn. Giữ nhịp này là tiến bộ chắc chắn."
        or w.days >= 3 and "Khá tốt. Thêm vài ngày ôn ngắn nữa là trọn vẹn."
        or "Tuần bận? Mỗi ngày 10 phút ôn từ đến hạn là đủ giữ nhịp."
    local body = {
        self:stats({ { string.format("%d/7", w.days), "ngày học" }, { tostring(w.learned), "từ mới" },
            { tostring(w.reviewed), "lượt ôn" }, { tostring(w.mastered), "đã thuộc" } }),
        self:card({ self:text(note, 18, { align = "center" }) }),
    }
    if #w.hard > 0 then
        local rows = {}
        for _, x in ipairs(w.hard) do
            local e = self.idx[x]
            local s = st.words[x]
            rows[#rows + 1] = { title = x, text = x, sub = e and e.card.vi or "", right = string.format("sai %d lần", s.x),
                callback = function() self:showWord(x) end }
        end
        table.insert(body, self:text("Từ khó nhất tuần", 14, { bold = true, color = GRAY }))
        table.insert(body, self:list(rows, 60))
    end
    if #w.patterns > 0 then
        local rows = {}
        for _, x in ipairs(w.patterns) do
            rows[#rows + 1] = { title = x.p.name, text = x.p.name, sub = x.p.level .. "  ·  " .. x.p.name_en,
                right = string.format("sai %d câu", x.n), callback = function() self:showLesson(x.p) end }
        end
        table.insert(body, self:text("Mẫu câu hay sai", 14, { bold = true, color = GRAY }))
        table.insert(body, self:list(rows, 60))
    end
    local bottom = { { text = "Về trang chính", font_size = 19, callback = function() self:showHome() end } }
    if w.weak > 0 then
        table.insert(bottom, { text = string.format("Ôn từ hay quên  ·  %d từ  ›", math.min(w.weak, L.WEAK_SESSION)), font_size = 19,
            primary = true, callback = function() self:startWeakReview() end })
    end
    -- a long week (two lists) may not fit: the patterns go first, then the hard words list shrinks to 3
    for tight = 0, 2 do
        local b = body
        if tight >= 1 and #w.patterns > 0 then b = { body[1], body[2], body[3], body[4] } end
        if tight >= 2 and #w.hard > 3 then
            local rows = {}
            for i = 1, 3 do local x = w.hard[i]; rows[i] = { title = x, text = x, sub = self.idx[x] and self.idx[x].card.vi or "",
                right = string.format("sai %d lần", st.words[x].x), callback = function() self:showWord(x) end } end
            b = { body[1], body[2], body[3], self:list(rows, 60) }
        end
        self.center = true -- the week in the middle of the room above its buttons (review 2/12)
        if self:render("Tổng kết tuần", last and "Tuần vừa qua" or "Tuần này, từ thứ Hai", function() self:showHome() end, b,
            self:buttons(bottom, #bottom, 60), last and "flashui" or nil) >= 0 then break end
    end
end

-- Once a week: the first time the home opens in a new week, the week before (if it had any study) comes first.
function Journey:weekDue()
    local st, today = self.st, self:today()
    local wk = L.week_of(today)
    if st.week_seen == nil then st.week_seen = wk; return false end -- first run: from next week on
    if st.week_seen >= wk then return false end
    st.week_seen = wk
    local prev = today - (today + 3) % 7 - 1
    for _, h in ipairs(st.hist or {}) do if h.day <= prev and h.day > prev - 7 then return true end end
    return false
end
