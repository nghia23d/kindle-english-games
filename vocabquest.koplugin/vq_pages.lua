-- Hành Trình Từ Vựng: the map, the achievements and the notebook (Sổ tay).
local C = require("vq_ui_common")
local ConfirmBox = C.ConfirmBox
local Font = C.Font
local HorizontalGroup = C.HorizontalGroup
local HorizontalSpan = C.HorizontalSpan
local InfoMessage = C.InfoMessage
local InputDialog = C.InputDialog
local Size = C.Size
local TextWidget = C.TextWidget
local UIManager = C.UIManager
local VerticalGroup = C.VerticalGroup
local VerticalSpan = C.VerticalSpan
local L = C.L
local HALF = C.HALF
local level = C.level
local GRAY = C.GRAY
local px = C.px
local stars = C.stars
local Tap = C.Tap
local Journey = C.Journey
local vgroup = C.vgroup
local hgroup = C.hgroup

---- map, achievements, notebook --------------------------------------------------------------------------------

function Journey:showMap(page)
    local per = 5
    local cur = L.current(self.st, self.maps)
    local pages = math.ceil(#self.maps / per)
    page = math.max(1, math.min(page or math.ceil(cur / per), pages))
    local rows = {}
    for i = (page - 1) * per + 1, math.min(#self.maps, page * per) do
        local m = self.maps[i]
        local open = L.unlocked(self.st, self.maps, i)
        local passed = self.st.passed[m.id]
        local learned, _, total = L.map_progress(self.st, m)
        local status = not open and "Chưa mở  ·  thắng boss chặng trước để mở" or passed and ("Đã qua  " .. stars(passed))
            or string.format("Đang học  ·  %d/%d từ", learned, total)
        local ps = px(72)
        local tw = self.inner_w - ps - px(14)
        local pic = self:mapArt("thumb/", m, open and "" or "_off", ps, ps)
        local row = Tap:new{
            callback = function()
                if not open then
                    UIManager:show(InfoMessage:new{ text = "Thắng boss của chặng trước để mở chặng này nhé!", timeout = 3 })
                elseif not passed then
                    self:showHome()
                else
                    UIManager:show(ConfirmBox:new{ text = string.format(passed >= 3 and "Đánh lại boss chặng %d?"
                        or "Đánh lại boss chặng %d để lấy thêm sao?", i),
                        ok_text = "Làm bài", cancel_text = "Để sau", ok_callback = function() self:startTest(i) end })
                end
            end,
            self:card({ hgroup({
                pic or HorizontalSpan:new{ width = ps }, HorizontalSpan:new{ width = px(14) },
                vgroup({
                    self:text(string.format("%d. %s", i, m.topic.name), 21, { bold = true, width = tw, color = not open and GRAY or nil }),
                    self:text(string.format("%s  ·  %s  ·  %s  ·  %d từ", HALF[m.half], level(m), m.common and "từ thông dụng" or m.dest.name, total),
                        15, { width = tw, color = GRAY }),
                    self:gap(4),
                    self:text(status, 16, { bold = i == cur, width = tw, color = i ~= cur and GRAY or nil }),
                }),
            }) }, { strong = i == cur, pad = px(10) }),
        }
        table.insert(rows, row)
    end
    local here = math.ceil(cur / per)
    local function go(label, p) -- every button keeps its place; one that can't go anywhere does nothing
        return { text = label, font_size = 18, callback = function() if p ~= page then self:showMap(p) end end }
    end
    local hard = #self.maps -- the first Nâng cao chặng
    for i, m in ipairs(self.maps) do if m.half == 2 then hard = i; break end end
    local nav = { go("«  5", math.max(1, page - 5)), go("Trước", math.max(1, page - 1)), go("Sau", math.min(pages, page + 1)),
        go("5  »", math.min(pages, page + 5)), -- one button jumps to the other half of the journey
        page * per < hard and go("Nâng cao", math.ceil(hard / per)) or go("Cơ bản", 1), go("Đang học", here),
        { text = "Về trang chính", font_size = 18, callback = function() self:showHome() end } }
    local done = 0
    for _, s in pairs(self.st.passed) do if s > 0 then done = done + 1 end end
    self:render(string.format("Bản đồ  ·  trang %d/%d", page, pages), string.format("Đã qua %d/%d chặng", done, #self.maps),
        function() self:showHome() end, rows, self:buttons(nav, 4, 54))
end

function Journey:showAchievements(page)
    local per, cols = 9, 3
    local items, got = {}, 0
    for i, a in ipairs(self.ach_list) do
        local has = self.st.ach[a[1]] ~= nil
        if has then got = got + 1 end
        items[i] = { a[4] .. (has and ".png" or "_off.png"), a[2], a[3] }
    end
    local pages = math.ceil(#items / per)
    page = math.max(1, math.min(page or 1, pages))
    local gpad = px(6)
    local cw = math.floor((self.card_w - 2 * (gpad + Size.border.thin)) / cols)
    local grid = VerticalGroup:new{ align = "left" }
    local row
    for i = (page - 1) * per + 1, math.min(#items, page * per) do
        if (i - 1) % cols == 0 then row = HorizontalGroup:new{ align = "top" }; table.insert(grid, row); table.insert(grid, self:gap(10)) end
        local it = items[i]
        table.insert(row, vgroup({
            self:art(it[1], px(110), px(110)) or VerticalSpan:new{ width = px(110) },
            self:text(it[2], 16, { bold = true, align = "center", width = cw - px(8) }),
            self:text(it[3], 13, { align = "center", width = cw - px(8), color = GRAY }),
        }, "center"))
        table.insert(row, HorizontalSpan:new{ width = px(8) })
    end
    local nav = {}
    if page > 1 then table.insert(nav, { text = "‹  Trước", callback = function() self:showAchievements(page - 1) end }) end
    if page < pages then table.insert(nav, { text = "Sau  ›", callback = function() self:showAchievements(page + 1) end }) end
    table.insert(nav, { text = "Về trang chính", callback = function() self:showHome() end })
    self:render(string.format("Thành tích  ·  %d/%d", got, #items), string.format("Trang %d/%d", page, pages),
        function() self:showHome() end, { self:card({ grid }, { pad = gpad, align = "center" }) },
        self:buttons(nav, #nav, 58))
end

-- A chặng's topic for the notebook's filter: a theme's parts ("Thân thể & thể chất 1", "… 2") are one topic.
local function topic(m) return (m.topic.name:gsub("%s+%d+$", "")) end

-- Sổ tay, section TỪ VỰNG: learned words, tap one to see its card. tab "all": in journey order; "new": the latest
-- learned first; "weak": the ones missed most. self.nb keeps a topic and a search (while KOReader runs) across pages.
function Journey:showNotebook(page, tab)
    local f = self.nb or {}
    self.nb, f.tab = f, tab or f.tab or "all"
    tab = f.tab
    local q = f.q and L.fold(f.q)
    local list, any = {}, false
    for _, m in ipairs(self.maps) do
        for _, c in ipairs(m.words) do
            local s = self.st.words[c.w]
            any = any or s ~= nil
            if s and (not f.topic or topic(m) == f.topic) and (tab ~= "weak" or (s.x > 0 and s.b < L.MASTERED))
                and (not q or L.fold(c.w):find(q, 1, true) or L.fold(c.vi):find(q, 1, true)) then
                table.insert(list, { c = c, s = s, n = #list })
            end
        end
    end
    if not any then
        UIManager:show(InfoMessage:new{ text = "Sổ tay còn trống. Học bài đầu tiên nào!", timeout = 3 })
        return
    end
    if tab == "new" then -- the latest learned first
        table.sort(list, function(a, b) if (a.s.t or 0) ~= (b.s.t or 0) then return (a.s.t or 0) > (b.s.t or 0) end return a.n > b.n end)
    elseif tab == "weak" then
        table.sort(list, function(a, b) if a.s.x ~= b.s.x then return a.s.x > b.s.x end return a.s.b < b.s.b end)
    end
    local per = 6 -- with two rows of tabs and two of page buttons (« 10 jumps 10 pages)
    local pages = math.max(1, math.ceil(#list / per))
    local face, max_w = Font:getFace("cfont", 19), self.card_w - 2 * Size.border.thin - px(32)
    page = math.max(1, math.min(page or 1, pages))
    local rows = {}
    for i = (page - 1) * per + 1, math.min(#list, page * per) do
        local e = list[i]
        local dots = string.rep("●", e.s.b) .. string.rep("○", #L.INTERVALS - e.s.b)
        local vi = e.c.vi
        local function row() return string.format("%s   %s — %s", dots, e.c.w, vi) end -- measured in bold: a little room spare
        local function too_long() return TextWidget:new{ text = row(), face = face, bold = true }:getSize().w > max_w end
        if too_long() then -- one line: the first sense, then cut letter by letter with "…"
            local base = (vi:match("^[^;,]+") or vi):gsub("%s+$", "")
            vi = base
            while too_long() and #base > 1 do
                base = base:gsub("[\1-\127\194-\244][\128-\191]*$", ""):gsub("[%s,;]+$", "")
                vi = base .. "…"
            end
        end
        table.insert(rows, { text = string.format("%s   *%s* — %s", dots, e.c.w, vi), rich = true, font_size = 19,
            callback = function() self:showCard(e.c, { notebook = { page = page, tab = tab } }) end })
    end
    if #rows == 0 then
        table.insert(rows, (f.topic or f.q) and { text = "Không có từ nào khớp. Chạm để bỏ lọc.", font_size = 19,
                callback = function() f.topic, f.q = nil, nil; self:showNotebook(1, tab) end }
            or { text = "Chưa có từ nào bạn hay quên. Giỏi lắm!", font_size = 19, callback = function() end })
    end
    -- Từ vựng | Mẫu câu as tabs, then the two filters (✓ when set); below, which words: all, new, often missed
    local top = self:buttons({
        { text = "Từ vựng", primary = true, font_size = 17, callback = function() self:showNotebook(1, tab) end },
        { text = "Mẫu câu", plain = true, font_bold = false, font_size = 17, callback = function() self:showPatterns() end },
        { text = f.topic and "Chủ đề ✓" or "Chủ đề", font_size = 17, font_bold = f.topic and true or false, callback = function() self:showTopics(1) end },
        { text = f.q and "Tìm ✓" or "Tìm từ", font_size = 17, font_bold = f.q and true or false, callback = function() self:askSearch() end },
    }, 4, 48, { gap = px(6) })
    local tabs = self:tabs({
        { text = "Tất cả", active = tab == "all", callback = function() self:showNotebook(1, "all") end },
        { text = "Mới học", active = tab == "new", callback = function() self:showNotebook(1, "new") end },
        { text = "Hay quên", active = tab == "weak", callback = function() self:showNotebook(1, "weak") end },
    }, 44, 16)
    local function go(label, p) -- every button keeps its place; one that can't go anywhere does nothing
        return { text = label, font_size = 19, callback = function() if p ~= page then self:showNotebook(p, tab) end end }
    end
    local nav = { go("«  10", math.max(1, page - 10)), go("‹  Trước", math.max(1, page - 1)), go("Sau  ›", math.min(pages, page + 1)),
        go("10  »", math.min(pages, page + 10)) }
    if f.topic or f.q then -- one tap clears the topic and the search
        table.insert(nav, { text = "✕  Bỏ lọc", font_size = 19, callback = function() f.topic, f.q = nil, nil; self:showNotebook(1, tab) end })
    end
    table.insert(nav, { text = "Về trang chính", font_size = 19, callback = function() self:showHome() end })
    local sub = { string.format("Trang %d/%d", page, pages) }
    if f.topic then table.insert(sub, f.topic) end
    if f.q then table.insert(sub, "“" .. f.q .. "”") end
    if #sub == 1 then table.insert(sub, "● = mức nhớ, 5 ● là đã thuộc") end
    local learned, mastered = L.totals(self.st)
    self:render(string.format("Sổ tay  ·  %d từ  ·  %d từ đã thuộc", learned, mastered), table.concat(sub, "  ·  "),
        function() self:showHome() end, { top, tabs, self:list(rows, 58) },
        self:buttons(nav, 4, 52))
end

-- The topics that have learned words, with how many: pick one to see only its words (or all of them again).
function Journey:showTopics(page)
    local f = self.nb or {}
    self.nb = f
    local order, count = {}, {}
    for _, m in ipairs(self.maps) do
        for _, c in ipairs(m.words) do
            if self.st.words[c.w] then
                local t = topic(m)
                if not count[t] then count[t] = 0; table.insert(order, t) end
                count[t] = count[t] + 1
            end
        end
    end
    local entries = { { text = (f.topic and "" or "✓  ") .. "Tất cả chủ đề", topic = false } }
    for _, t in ipairs(order) do
        table.insert(entries, { text = string.format("%s%s  ·  %d từ", f.topic == t and "✓  " or "", t, count[t]), topic = t })
    end
    local per = 8
    local pages = math.max(1, math.ceil(#entries / per))
    page = math.max(1, math.min(page or 1, pages))
    local rows = {}
    for i = (page - 1) * per + 1, math.min(#entries, page * per) do
        local e = entries[i]
        table.insert(rows, { text = e.text, font_size = 19, font_bold = f.topic == e.topic or (not f.topic and e.topic == false),
            callback = function() f.topic = e.topic or nil; self:showNotebook(1, f.tab) end })
    end
    local function go(label, p) return { text = label, font_size = 19, callback = function() if p ~= page then self:showTopics(p) end end } end
    self:render("Sổ tay  ·  Chọn chủ đề", string.format("Trang %d/%d", page, pages), function() self:showNotebook(1, f.tab) end,
        { self:list(rows, 58) }, self:buttons({ go("‹  Trước", math.max(1, page - 1)), go("Sau  ›", math.min(pages, page + 1)),
            { text = "Quay lại", font_size = 19, primary = true, callback = function() self:showNotebook(1, f.tab) end } }, 3, 54))
end

-- Search the notebook: an English word or a Vietnamese meaning, accents optional; it runs on Tìm, not on every key.
function Journey:askSearch()
    local f = self.nb or {}
    self.nb = f
    local dlg
    dlg = InputDialog:new{
        title = "Tìm trong Sổ tay", input = f.q or "", input_hint = "Từ tiếng Anh hoặc nghĩa tiếng Việt",
        buttons = { {
            { text = "Hủy", id = "close", callback = function() UIManager:close(dlg) end },
            { text = "Bỏ tìm", callback = function() UIManager:close(dlg); f.q = nil; self:showNotebook(1, f.tab) end },
            { text = "Tìm", is_enter_default = true, callback = function()
                local t = dlg:getInputText():match("^%s*(.-)%s*$")
                UIManager:close(dlg)
                f.q = t ~= "" and t or nil
                self:showNotebook(1, f.tab)
            end },
        } },
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

