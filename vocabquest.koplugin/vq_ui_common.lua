-- Shared by the screens of Hành Trình Từ Vựng (vq_ui, vq_home, vq_run, vq_pages and main): KOReader widgets,
-- labels, small helpers, the Tap area and the Journey screen class whose methods those files define.
local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local ButtonTable = require("ui/widget/buttontable")
local CenterContainer = require("ui/widget/container/centercontainer")
local ConfirmBox = require("ui/widget/confirmbox")
local DataStorage = require("datastorage")
local Device = require("device")
local Dispatcher = require("dispatcher")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local ImageWidget = require("ui/widget/imagewidget")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local InputDialog = require("ui/widget/inputdialog")
local LuaSettings = require("luasettings")
local OverlapGroup = require("ui/widget/overlapgroup")
local ProgressWidget = require("ui/widget/progresswidget")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local TitleBar = require("ui/widget/titlebar")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local lfs = require("libs/libkoreader-lfs")
local L = require("vq_logic")
local Streak = require("vq_streak")
local Screen = Device.screen
local POS_VI = { noun = "danh từ", verb = "động từ", adjective = "tính từ", adverb = "trạng từ",
    ["phrasal verb"] = "cụm động từ", idiom = "thành ngữ", collocation = "cụm từ" }
-- upper-case labels are written out: string.upper breaks Vietnamese letters
local POS_UP = { noun = "DANH TỪ", verb = "ĐỘNG TỪ", adjective = "TÍNH TỪ", adverb = "TRẠNG TỪ",
    ["phrasal verb"] = "CỤM ĐỘNG TỪ", idiom = "THÀNH NGỮ", collocation = "CỤM TỪ" }
local KIND = { new = "Từ mới  ·  đoán thử, sai không sao", meaning = "Từ in đậm nghĩa là gì?", meaning1 = "Từ in đậm nghĩa là gì?",
    vi2en = "Chọn từ tiếng Anh có nghĩa này",
    cloze_vi = "Điền từ vào chỗ trống", cloze = "Điền từ vào chỗ trống", cloze2 = "Điền từ vào chỗ trống" }
-- the question kinds in the data are upper case (they are compared too); shown in sentence case
local KIND_LABEL = { ["NGỮ PHÁP"] = "Ngữ pháp", ["TÌM LỖI SAI"] = "Tìm lỗi sai", ["VIẾT LẠI CÂU"] = "Viết lại câu",
    ["HỘI THOẠI"] = "Hội thoại", ["THÀNH NGỮ & CỤM TỪ"] = "Thành ngữ & cụm từ", ["TỪ VỰNG"] = "Từ vựng",
    ["ĐỌC HIỂU"] = "Đọc hiểu", ["ĐỒNG NGHĨA & CẤU TẠO TỪ"] = "Đồng nghĩa & cấu tạo từ" }
local function kind_label(k) return KIND_LABEL[k] or k or "" end
local HALF = { "Cơ bản", "Nâng cao" }
-- The level a chặng's words really are (a "Cơ bản" chặng late in the journey can be mostly B2).
local function level(m) return m.diff < 1.5 and "B1" or m.diff < 2.3 and "B2" or "C1" end
local GRAY = Blitbuffer.COLOR_GRAY_5
local SOFT = Blitbuffer.COLOR_GRAY_9 -- card borders (DESIGN.md: soft lines, white space instead of frames)
local EDGE = Blitbuffer.COLOR_GRAY_7 -- button borders: a little darker, so a tappable thing reads as one
local LINE = Blitbuffer.COLOR_GRAY_D -- separators between list rows
math.randomseed(os.time())
local function px(n) return Screen:scaleBySize(n) end
-- Noto Serif (bundled with KOReader) for titles and English content, like a printed book; Noto Sans if it is missing
local function serif(size, bold)
    return Font:getFace(bold and "NotoSerif-Bold.ttf" or "NotoSerif-Regular.ttf", size) or Font:getFace("cfont", size)
end
local function thousands(n) return (tostring(math.floor(n)):reverse():gsub("(%d%d%d)", "%1."):reverse():gsub("^%.", "")) end
local function stars(n) return n > 0 and (string.rep("★", n) .. string.rep("☆", 3 - n)) or "" end
local function shuffle(t)
    for i = #t, 2, -1 do local j = math.random(i); t[i], t[j] = t[j], t[i] end
    return t
end
-- Font sizes for the four answer buttons, all rendered at the same size: the largest size (from `size` down to `min`)
-- at which every label fits on one line; if some label is longer, everything is `min` and those long labels get
-- `min + 1`, which KOReader's button steps down once to `min` while wrapping them on 2 lines.
local function answer_fonts(self, texts, size, min)
    -- the width inside one of two answer pills (Journey:buttons: a gap of px(10), padding_h px(14), a thin border)
    local max_w = math.floor((self.card_w - px(10)) / 2) - 2 * (px(14) + Size.border.thin)
    local function width(t, s) return TextWidget:new{ text = t, face = Font:getFace("cfont", s), bold = false }:getSize().w end
    for s = size, min, -1 do
        local fits = true
        for _, t in ipairs(texts) do
            if width(t, s) > max_w then fits = false; break end
        end
        if fits then
            local out = {}
            for i = 1, #texts do out[i] = s end
            return out
        end
    end
    local out = {}
    for i, t in ipairs(texts) do out[i] = width(t, min) > max_w and min + 1 or min end
    return out
end
-- A tappable area around any widget (rows with pictures and the matching tiles, which ButtonTable can't hold).
local Tap = InputContainer:extend{ callback = nil }
function Tap:init()
    self.ges_events = { TapSelect = { GestureRange:new{ ges = "tap", range = function() return self.dimen end } } }
end
function Tap:onTapSelect()
    if self.callback then self.callback() end
    return true
end
local Journey = InputContainer:extend{
    covers_fullscreen = true,
    path = nil, -- plugin folder, for art
    -- one fixed layout for every screen of a kind (sizes chosen so the longest content still fits; see test_vq_ui.lua):
    -- word card text sizes, the picture's height on question screens (share of its width), matching tile height
    layout = { word = 38, vi = 25, ex = 22, ex_vi = 17, note = 17, pic = 480 / 1188, tile = 96 }, -- pic: the pictures' shape
}

local function vgroup(children, align)
    local g = VerticalGroup:new{ align = align or "left" }
    for _, c in ipairs(children) do table.insert(g, c) end
    return g
end

local function hgroup(children, align)
    local g = HorizontalGroup:new{ align = align or "center" }
    for _, c in ipairs(children) do table.insert(g, c) end
    return g
end

return {
    Blitbuffer = Blitbuffer,
    Button = Button,
    ButtonTable = ButtonTable,
    CenterContainer = CenterContainer,
    ConfirmBox = ConfirmBox,
    DataStorage = DataStorage,
    Device = Device,
    Dispatcher = Dispatcher,
    Font = Font,
    FrameContainer = FrameContainer,
    Geom = Geom,
    GestureRange = GestureRange,
    HorizontalGroup = HorizontalGroup,
    HorizontalSpan = HorizontalSpan,
    ImageWidget = ImageWidget,
    InfoMessage = InfoMessage,
    InputContainer = InputContainer,
    InputDialog = InputDialog,
    LuaSettings = LuaSettings,
    OverlapGroup = OverlapGroup,
    ProgressWidget = ProgressWidget,
    Size = Size,
    TextBoxWidget = TextBoxWidget,
    TextWidget = TextWidget,
    TitleBar = TitleBar,
    UIManager = UIManager,
    VerticalGroup = VerticalGroup,
    VerticalSpan = VerticalSpan,
    WidgetContainer = WidgetContainer,
    lfs = lfs,
    L = L,
    Streak = Streak,
    Screen = Screen,
    POS_VI = POS_VI,
    POS_UP = POS_UP,
    KIND = KIND,
    HALF = HALF,
    kind_label = kind_label,
    level = level,
    GRAY = GRAY,
    SOFT = SOFT,
    EDGE = EDGE,
    LINE = LINE,
    px = px,
    serif = serif,
    thousands = thousands,
    stars = stars,
    shuffle = shuffle,
    answer_fonts = answer_fonts,
    Tap = Tap,
    Journey = Journey,
    vgroup = vgroup,
    hgroup = hgroup,
}
