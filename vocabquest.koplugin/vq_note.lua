-- A message in the game's own style (review 2/12): KOReader's InfoMessage has a thick black frame that covers the page
-- and turns white in night mode. Same use: Note:new{ text = …, timeout = seconds (optional) }; a tap closes it.
local UIManager = require("ui/uimanager")
local InputContainer = require("ui/widget/container/inputcontainer")
local CenterContainer = require("ui/widget/container/centercontainer")
local FrameContainer = require("ui/widget/container/framecontainer")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local GestureRange = require("ui/gesturerange")
local Button = require("ui/widget/button")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local Size = require("ui/size")
local Blitbuffer = require("ffi/blitbuffer")
local Geom = require("ui/geometry")
local Font = require("ui/font")
local Device = require("device")
local Screen = Device.screen

local function px(n) return Screen:scaleBySize(n) end

local Note = InputContainer:extend{ kind = "Note", text = "", timeout = nil }

function Note:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self.ges_events = { TapClose = { GestureRange:new{ ges = "tap", range = self.dimen } } }
    local low = self.low or self.ok_text -- a question (ok_text, ok_callback, cancel_text) sits low too, with two pills
    local w = low and Screen:getWidth() - 2 * px(16) or math.floor(Screen:getWidth() * 0.86) -- low: as wide as the cards
    local inner = w - 2 * (px(20) + px(1))
    local body = TextBoxWidget:new{ text = self.text, face = Font:getFace("cfont", 18), width = inner }
    if low then -- the welcome: the way out is said, not guessed
        local ok = TextWidget:new{ text = "Đã hiểu  ›", face = Font:getFace("cfont", 18), bold = true }
        if self.ok_text then -- the game's ConfirmBox (review 7: KOReader's has a thick frame that turns white at night)
            local pad, bw = Size.padding.button, math.floor((inner - px(12)) / 2)
            local function pill(text, primary, cb)
                local border = primary and 0 or Size.border.thin
                local btn = Button:new{ text = text, width = bw, height = px(56) - 2 * (pad + border), padding = pad, padding_h = px(6),
                    bordersize = border, radius = math.floor(px(56) / 2), text_font_size = 18, text_font_bold = primary, show_parent = self,
                    background = primary and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_WHITE,
                    callback = function() self:dismiss(); if cb then cb() end end }
                if primary then btn.label_widget.fgcolor = Blitbuffer.COLOR_WHITE else btn.frame.color = Blitbuffer.COLOR_GRAY_7 end
                return btn
            end
            ok = HorizontalGroup:new{ pill(self.cancel_text or "Để sau", false, self.cancel_callback), HorizontalSpan:new{ width = px(12) },
                pill(self.ok_text, true, self.ok_callback) }
        end
        -- shortcut: at least px(256) tall so it covers the home below the picture whole (no card edge peeks out); tied to
        -- the game home's layout, upgrade if the welcome ever shows over another screen
        local gap = math.max(px(12), px(256) - 2 * px(21) - body:getSize().h - ok:getSize().h)
        body = VerticalGroup:new{ align = "right", body, VerticalSpan:new{ width = gap }, ok }
    end
    local box = FrameContainer:new{ bordersize = px(1), color = Blitbuffer.COLOR_GRAY_7,
        radius = px(12), padding = px(20), background = Blitbuffer.COLOR_WHITE, body } -- the cards' radius
    if low then -- near the bottom, above the nav bar, so the picture above stays in view; a container's dimen.y
        local h = box:getSize().h -- is ignored when painting, hence the spacer
        self[1] = VerticalGroup:new{ VerticalSpan:new{ width = self.dimen.h - h - px(86) }, -- bottom on the nav bar: covers the main pill whole
            CenterContainer:new{ dimen = Geom:new{ w = self.dimen.w, h = h }, box } }
    else
        self[1] = CenterContainer:new{ dimen = self.dimen, box }
    end
    if self.timeout then UIManager:scheduleIn(self.timeout, function() self:dismiss() end) end
end

function Note:dismiss()
    if self.gone then return end
    self.gone = true
    UIManager:close(self, "ui")
    if self.dismiss_callback then self.dismiss_callback() end
end

function Note:onTapClose() self:dismiss(); return true end

return Note
