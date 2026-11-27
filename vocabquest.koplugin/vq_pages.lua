-- Hành Trình Từ Vựng: the map, the achievements and the notebook (Sổ tay).
local C = require("vq_ui_common")
local ConfirmBox = C.ConfirmBox
local Font = C.Font
local HorizontalGroup = C.HorizontalGroup
local HorizontalSpan = C.HorizontalSpan
local InfoMessage = C.InfoMessage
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
        local status = not open and "KHÓA  ·  qua chặng trước để mở" or passed and ("ĐÃ QUA  " .. stars(passed))
            or string.format("ĐANG HỌC  ·  %d/%d từ", learned, total)
        local ps = px(72)
        local tw = self.inner_w - ps - px(14)
        local pic = self:mapArt("thumb/", m, open and "" or "_off", ps, ps)
        local row = Tap:new{
            callback = function()
                if not open then
                    UIManager:show(InfoMessage:new{ text = "Qua bài kiểm tra của chặng trước để mở chặng này nhé!", timeout = 3 })
                elseif not passed then
                    self:showHome()
                else
                    UIManager:show(ConfirmBox:new{ text = string.format(passed >= 3 and "Làm lại bài kiểm tra chặng %d?"
                        or "Làm lại bài kiểm tra chặng %d để lấy thêm sao?", i),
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
                    self:text(status, 16, { bold = true, width = tw }),
                }),
            }) }, { thin = i ~= cur, pad = px(8) }),
        }
        table.insert(rows, row)
    end
    local here = math.ceil(cur / per)
    local function go(label, p) -- every button keeps its place; one that can't go anywhere does nothing
        return { text = label, font_size = 18, callback = function() if p ~= page then self:showMap(p) end end }
    end
    local hard = #self.maps -- the first Nâng cao chặng
    for i, m in ipairs(self.maps) do if m.half == 2 then hard = i; break end end
    local nav = { go("«  5", math.max(1, page - 5)), go("TRƯỚC", math.max(1, page - 1)), go("SAU", math.min(pages, page + 1)),
        go("5  »", math.min(pages, page + 5)), -- one button jumps to the other half of the journey
        page * per < hard and go("NÂNG CAO", math.ceil(hard / per)) or go("CƠ BẢN", 1), go("ĐANG HỌC", here),
        { text = "VỀ TRANG CHÍNH", font_size = 18, callback = function() self:showHome() end } }
    local done = 0
    for _, s in pairs(self.st.passed) do if s > 0 then done = done + 1 end end
    self:render(string.format("Bản đồ  ·  trang %d/%d", page, pages), string.format("Đã qua %d/%d chặng", done, #self.maps),
        function() self:showHome() end, rows, self:buttons(nav, 4, 52))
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
    if page > 1 then table.insert(nav, { text = "◀  TRƯỚC", callback = function() self:showAchievements(page - 1) end }) end
    if page < pages then table.insert(nav, { text = "SAU  ▶", callback = function() self:showAchievements(page + 1) end }) end
    table.insert(nav, { text = "VỀ TRANG CHÍNH", callback = function() self:showHome() end })
    self:render(string.format("Thành tích  ·  %d/%d", got, #items), string.format("Trang %d/%d", page, pages),
        function() self:showHome() end, { self:card({ grid }, { thin = true, pad = gpad, align = "center" }) },
        self:buttons(nav, #nav, 56))
end

-- Learned words; tap one to see its card. tab "all": in journey order; "weak": the ones missed most, to look at again.
function Journey:showNotebook(page, tab)
    tab = tab or "all"
    local list = {}
    for _, m in ipairs(self.maps) do
        for _, c in ipairs(m.words) do
            local s = self.st.words[c.w]
            if s and (tab ~= "weak" or (s.x > 0 and s.b < L.MASTERED)) then table.insert(list, { c = c, s = s, n = #list }) end
        end
    end
    if tab == "new" then -- the latest learned first
        table.sort(list, function(a, b) if (a.s.t or 0) ~= (b.s.t or 0) then return (a.s.t or 0) > (b.s.t or 0) end return a.n > b.n end)
    elseif tab == "weak" then
        table.sort(list, function(a, b) if a.s.x ~= b.s.x then return a.s.x > b.s.x end return a.s.b < b.s.b end)
    end
    if #list == 0 and tab == "all" then
        UIManager:show(InfoMessage:new{ text = "Sổ tay còn trống. Học bài đầu tiên nào!", timeout = 3 })
        return
    end
    local per = 7 -- with two rows of page buttons (« 10 jumps 10 pages)
    local pages = math.max(1, math.ceil(#list / per))
    local face, max_w = Font:getFace("cfont", 19), self.card_w - 2 * Size.border.thick - 2 * Size.padding.large - px(16)
    page = math.max(1, math.min(page or 1, pages))
    local rows = {}
    for i = (page - 1) * per + 1, math.min(#list, page * per) do
        local e = list[i]
        local dots = string.rep("●", e.s.b) .. string.rep("○", #L.INTERVALS - e.s.b)
        local vi = e.c.vi
        local function row() return string.format("%s   %s — %s", dots, e.c.w, vi) end
        local function too_long() return TextWidget:new{ text = row(), face = face, bold = true }:getSize().w > max_w end
        if too_long() then -- one line: the first sense, then cut letter by letter with "…"
            local base = (vi:match("^[^;,]+") or vi):gsub("%s+$", "")
            vi = base
            while too_long() and #base > 1 do
                base = base:gsub("[\1-\127\194-\244][\128-\191]*$", ""):gsub("[%s,;]+$", "")
                vi = base .. "…"
            end
        end
        table.insert(rows, { text = row(), align = "left", font_size = 19,
            callback = function() self:showCard(e.c, { notebook = { page = page, tab = tab } }) end })
    end
    if #rows == 0 then
        table.insert(rows, { text = "Chưa có từ nào bạn hay quên. Giỏi lắm!", font_size = 19, callback = function() end })
    end
    local tabs = {
        { text = tab == "all" and "[ TẤT CẢ ]" or "TẤT CẢ", callback = function() self:showNotebook(1, "all") end },
        { text = tab == "new" and "[ MỚI HỌC ]" or "MỚI HỌC", callback = function() self:showNotebook(1, "new") end },
        { text = tab == "weak" and "[ HAY QUÊN ]" or "HAY QUÊN", callback = function() self:showNotebook(1, "weak") end },
    }
    local function go(label, p) -- every button keeps its place; one that can't go anywhere does nothing
        return { text = label, font_size = 19, callback = function() if p ~= page then self:showNotebook(p, tab) end end }
    end
    local nav = { go("«  10", math.max(1, page - 10)), go("◀  TRƯỚC", math.max(1, page - 1)), go("SAU  ▶", math.min(pages, page + 1)),
        go("10  »", math.min(pages, page + 10)), { text = "VỀ TRANG CHÍNH", font_size = 19, callback = function() self:showHome() end } }
    local learned, mastered = L.totals(self.st)
    self:render(string.format("Sổ tay  ·  %d từ  ·  %d từ đã thuộc", learned, mastered),
        string.format("Trang %d/%d  ·  ● = mức độ nhớ", page, pages),
        function() self:showHome() end, { self:buttons(tabs, 3, 52), self:buttons(rows, 1, 48) }, self:buttons(nav, 4, 52))
end

