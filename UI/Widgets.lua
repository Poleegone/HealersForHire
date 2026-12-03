-- Healers for Hire: a small flat widget kit (no libraries, no Blizzard templates).
local _, H = ...

local W = {}
H.Widgets = W
local T = H.Theme

--------------------------------------------------------------------------------
-- Button: kind "primary" (accent), "ghost" (surface) or "danger"
--------------------------------------------------------------------------------

local function PaintButton(b)
    local kind = b.kind
    local enabled = b:IsEnabled()
    if kind == "primary" then
        local r, g, bl = T.Color("accent")
        local k = (b.hover and enabled) and 1 or 0.85
        b.hfBg:SetColorTexture(r * k, g * k, bl * k, enabled and 1 or 0.35)
        b.label:SetTextColor(T.Color("dark"))
    elseif kind == "danger" then
        local r, g, bl = T.Color("danger")
        b.hfBg:SetColorTexture(r, g, bl, (b.hover and enabled) and 0.32 or 0.18)
        b.label:SetTextColor(r, g, bl, enabled and 1 or 0.4)
    else
        b.hfBg:SetColorTexture(T.Color((b.hover and enabled) and "hover" or "surface2"))
        local r, g, bl = T.Color(b.selected and "accent" or "text")
        b.label:SetTextColor(r, g, bl, enabled and 1 or 0.4)
    end
    T.SetBorderColor(b, b.selected and "accent" or "border")
end

function W.Button(parent, text, kind, width, height, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width or 100, height or 24)
    b.kind = kind or "ghost"
    T.Skin(b, "surface2")
    b.label = T.Text(b, 12, "text")
    b.label:SetPoint("CENTER")
    b.label:SetJustifyH("CENTER")
    b.label:SetText(text or "")
    b:SetScript("OnEnter", function(self)
        self.hover = true
        PaintButton(self)
        if self.tooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(self.tooltip, 1, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function(self)
        self.hover = false
        PaintButton(self)
        GameTooltip_Hide()
    end)
    if onClick then b:SetScript("OnClick", onClick) end
    function b:SetLabel(t) self.label:SetText(t or "") end
    function b:SetActive(enabled)
        self:SetEnabled(enabled and true or false)
        PaintButton(self)
    end
    function b:SetSelected(selected)
        self.selected = selected
        PaintButton(self)
    end
    PaintButton(b)
    return b
end

--------------------------------------------------------------------------------
-- Edit box with placeholder
--------------------------------------------------------------------------------

function W.EditBox(parent, width, height, placeholder, maxBytes)
    local e = CreateFrame("EditBox", nil, parent)
    e:SetSize(width or 140, height or 24)
    e:SetAutoFocus(false)
    e:SetFontObject("ChatFontNormal")
    e:SetTextInsets(8, 8, 0, 0)
    if maxBytes then e:SetMaxBytes(maxBytes) end
    T.Skin(e, "surface")
    e.placeholder = T.Text(e, 12, "faint")
    e.placeholder:SetPoint("LEFT", 8, 0)
    e.placeholder:SetText(placeholder or "")
    local function UpdatePlaceholder(self)
        local text = self:GetText() or ""
        self.placeholder:SetShown(text == "" and not self:HasFocus())
    end
    e:SetScript("OnEditFocusGained", function(self)
        T.SetBorderColor(self, "accent")
        UpdatePlaceholder(self)
    end)
    e:SetScript("OnEditFocusLost", function(self)
        T.SetBorderColor(self, "border")
        UpdatePlaceholder(self)
        if self.onCommit then self.onCommit(self:GetText() or "") end
    end)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        if self.onEnter then self.onEnter(self:GetText() or "") end
    end)
    e:SetScript("OnTextChanged", function(self, user)
        UpdatePlaceholder(self)
        if self.onChange then self.onChange(self:GetText() or "", user) end
    end)
    function e:SetValue(text)
        self:SetText(text or "")
        UpdatePlaceholder(self)
    end
    UpdatePlaceholder(e)
    return e
end

--------------------------------------------------------------------------------
-- Check box
--------------------------------------------------------------------------------

function W.Check(parent, label, onChange)
    local c = CreateFrame("Button", nil, parent)
    c:SetSize(18, 18)
    T.Skin(c, "surface")
    c.fill = c:CreateTexture(nil, "ARTWORK")
    c.fill:SetPoint("TOPLEFT", 4, -4)
    c.fill:SetPoint("BOTTOMRIGHT", -4, 4)
    c.fill:SetColorTexture(T.Color("accent"))
    c.label = T.Text(c, 12, "text")
    c.label:SetPoint("LEFT", c, "RIGHT", 8, 0)
    c.label:SetText(label or "")
    c:SetHitRectInsets(0, -((label and #label or 0) * 7 + 8), 0, 0)
    c.checked = false
    function c:SetChecked(v)
        self.checked = v and true or false
        self.fill:SetShown(self.checked)
    end
    function c:GetChecked() return self.checked end
    c:SetScript("OnClick", function(self)
        self:SetChecked(not self.checked)
        if onChange then onChange(self.checked) end
    end)
    c:SetScript("OnEnter", function(self) T.SetBorderColor(self, "accent") end)
    c:SetScript("OnLeave", function(self) T.SetBorderColor(self, "border") end)
    c:SetChecked(false)
    return c
end

--------------------------------------------------------------------------------
-- Segmented control: options = { { key, label }, ... }
--------------------------------------------------------------------------------

function W.Segmented(parent, options, onSelect, segmentWidth, height)
    local s = CreateFrame("Frame", nil, parent)
    s.buttons = {}
    segmentWidth = segmentWidth or 90
    s:SetSize(segmentWidth * #options + (#options - 1) * 4, height or 24)
    for i, option in ipairs(options) do
        local b = W.Button(s, option.label, "ghost", segmentWidth, height or 24, function()
            s:Select(option.key)
            if onSelect then onSelect(option.key) end
        end)
        b:SetPoint("LEFT", (i - 1) * (segmentWidth + 4), 0)
        b.key = option.key
        s.buttons[#s.buttons + 1] = b
    end
    function s:Select(key)
        self.value = key
        for _, b in ipairs(self.buttons) do b:SetSelected(b.key == key) end
    end
    return s
end

--------------------------------------------------------------------------------
-- Dropdown (one shared menu frame)
--------------------------------------------------------------------------------

local menu
local MENU_ROWS = 12

local function BuildMenu()
    menu = CreateFrame("Frame", "HealersForHireMenu", UIParent)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    menu:EnableMouseWheel(true)
    T.Skin(menu, "surface2")
    menu.rows = {}
    menu.offset = 0
    for i = 1, MENU_ROWS do
        local row = CreateFrame("Button", nil, menu)
        row:SetHeight(22)
        row:SetPoint("TOPLEFT", 1, -1 - (i - 1) * 22)
        row:SetPoint("TOPRIGHT", -1, -1 - (i - 1) * 22)
        row.hl = row:CreateTexture(nil, "BACKGROUND")
        row.hl:SetAllPoints()
        row.hl:SetColorTexture(T.Color("hover"))
        row.hl:Hide()
        row.text = T.Text(row, 12, "text")
        row.text:SetPoint("LEFT", 8, 0)
        row.text:SetPoint("RIGHT", -8, 0)
        row:SetScript("OnEnter", function(self) self.hl:Show() end)
        row:SetScript("OnLeave", function(self) self.hl:Hide() end)
        row:SetScript("OnClick", function(self)
            local owner, item = menu.owner, self.item
            menu:Hide()
            if owner and item then
                owner:SetValue(item.key, item.label)
                if owner.onSelect then owner.onSelect(item.key, item) end
            end
        end)
        menu.rows[i] = row
    end
    menu:SetScript("OnMouseWheel", function(self, delta)
        self.offset = math.max(0, math.min(#self.items - MENU_ROWS, self.offset - delta))
        self:Paint()
    end)
    function menu:Paint()
        for i, row in ipairs(self.rows) do
            local item = self.items[i + self.offset]
            row.item = item
            if item then
                row.text:SetText(item.label)
                local selected = self.owner and self.owner.value == item.key
                row.text:SetTextColor(T.Color(selected and "accent" or "text"))
                row:Show()
            else
                row:Hide()
            end
        end
    end
    menu:Hide()
    table.insert(UISpecialFrames, "HealersForHireMenu")
end

function W.Dropdown(parent, width, getItems, onSelect, placeholder)
    local d = W.Button(parent, placeholder or "Select", "ghost", width or 160, 24)
    d.label:ClearAllPoints()
    d.label:SetPoint("LEFT", 8, 0)
    d.label:SetPoint("RIGHT", -20, 0)
    d.label:SetJustifyH("LEFT")
    d.arrow = T.Text(d, 10, "dim")
    d.arrow:SetPoint("RIGHT", -8, 0)
    d.arrow:SetText("v")
    d.onSelect = onSelect
    d.getItems = getItems
    function d:SetValue(key, label)
        self.value = key
        if not label then
            for _, item in ipairs(self.getItems()) do
                if item.key == key then label = item.label end
            end
        end
        self:SetLabel(label or placeholder or "Select")
    end
    d:SetScript("OnClick", function(self)
        if not menu then BuildMenu() end
        if menu:IsShown() and menu.owner == self then
            menu:Hide()
            return
        end
        menu.owner = self
        menu.items = self.getItems()
        menu.offset = 0
        menu:SetSize(math.max(self:GetWidth(), 160), math.min(#menu.items, MENU_ROWS) * 22 + 2)
        menu:ClearAllPoints()
        menu:SetPoint("TOPLEFT", self, "BOTTOMLEFT", 0, -2)
        menu:Paint()
        menu:Show()
    end)
    return d
end

--------------------------------------------------------------------------------
-- Progress bar
--------------------------------------------------------------------------------

function W.Progress(parent, width, height)
    local p = CreateFrame("Frame", nil, parent)
    p:SetSize(width or 200, height or 10)
    T.Skin(p, "surface", false)
    p.fill = p:CreateTexture(nil, "ARTWORK")
    p.fill:SetPoint("TOPLEFT")
    p.fill:SetPoint("BOTTOMLEFT")
    p.fill:SetColorTexture(T.Color("accent"))
    function p:SetProgress(fraction, colorKey)
        fraction = math.max(0, math.min(1, fraction or 0))
        self.fill:SetWidth(math.max(0.001, (self:GetWidth() or 1) * fraction))
        self.fill:SetColorTexture(T.Color(colorKey or (fraction >= 1 and "success" or "accent")))
    end
    return p
end

--------------------------------------------------------------------------------
-- Status dot
--------------------------------------------------------------------------------

function W.Dot(parent, size)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetSize(size or 8, size or 8)
    t:SetTexture(T.WHITE)
    if parent.CreateMaskTexture then
        local mask = parent:CreateMaskTexture()
        mask:SetTexture(T.CIRCLE_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(t)
        t:AddMaskTexture(mask)
    end
    function t:SetState(online)
        if online == true then self:SetVertexColor(T.Color("success"))
        elseif online == false then self:SetVertexColor(T.Color("faint"))
        else self:SetVertexColor(T.Color("dim")) end
    end
    return t
end

--------------------------------------------------------------------------------
-- Item slot: icon, quality border, tooltip; shift-click links it in chat
--------------------------------------------------------------------------------

local QUALITY = {
    [0] = { 0.62, 0.62, 0.62 }, [1] = { 1, 1, 1 }, [2] = { 0.12, 1, 0 }, [3] = { 0, 0.44, 0.87 },
    [4] = { 0.64, 0.21, 0.93 }, [5] = { 1, 0.5, 0 },
}

function W.ItemSlot(parent, size)
    local s = CreateFrame("Button", nil, parent)
    s:SetSize(size or 30, size or 30)
    T.Skin(s, "surface")
    s.icon = s:CreateTexture(nil, "ARTWORK")
    s.icon:SetPoint("TOPLEFT", 2, -2)
    s.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    s.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    s.badge = T.Text(s, 10, "warning")
    s.badge:SetPoint("BOTTOMRIGHT", -1, 1)
    s:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    function s:SetItem(itemID, mark)
        self.itemID = itemID
        local _, _, quality, icon = H.ItemInfo(itemID)
        self.icon:SetTexture(icon)
        local q = QUALITY[quality or 1] or QUALITY[1]
        if self.hfBorder then
            for _, t in ipairs(self.hfBorder) do t:SetColorTexture(q[1], q[2], q[3], 1) end
        end
        if mark == "contested" then
            self.badge:SetText("!")
            T.SetBorderColor(self, "warning")
        elseif mark == "mine" then
            self.badge:SetText("")
            T.SetBorderColor(self, "accent")
        else
            self.badge:SetText("")
        end
    end
    s:SetScript("OnEnter", function(self)
        if not self.itemID then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if GameTooltip.SetItemByID then GameTooltip:SetItemByID(self.itemID)
        else GameTooltip:SetHyperlink("item:" .. self.itemID) end
        if self.extra then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(self.extra, 1, 0.82, 0.3, true)
        end
        GameTooltip:Show()
    end)
    s:SetScript("OnLeave", GameTooltip_Hide)
    s:SetScript("OnClick", function(self, button)
        if button == "RightButton" and self.onRemove then
            self.onRemove(self.itemID)
            return
        end
        if IsShiftKeyDown and IsShiftKeyDown() and self.itemID then
            local _, link = H.ItemInfo(self.itemID)
            if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
        end
    end)
    return s
end

--------------------------------------------------------------------------------
-- Virtual list: only visible rows exist; mouse wheel scrolls.
-- create(row) builds a row's contents, update(row, data, index) fills it.
--------------------------------------------------------------------------------

function W.List(parent, rowHeight, create, update)
    local list = CreateFrame("Frame", nil, parent)
    list.rowHeight = rowHeight
    list.rows = {}
    list.data = {}
    list.offset = 0
    list:EnableMouseWheel(true)
    list.bar = list:CreateTexture(nil, "OVERLAY")
    list.bar:SetWidth(3)
    list.bar:SetColorTexture(T.Color("border"))

    function list:Visible()
        return math.max(1, math.floor((self:GetHeight() or rowHeight) / rowHeight))
    end

    function list:Refresh()
        local visible = self:Visible()
        self.offset = math.max(0, math.min(self.offset, #self.data - visible))
        for i = 1, visible do
            local row = self.rows[i]
            if not row then
                row = CreateFrame("Button", nil, self)
                row:SetHeight(rowHeight)
                row:SetPoint("TOPLEFT", 0, -(i - 1) * rowHeight)
                row:SetPoint("TOPRIGHT", -6, -(i - 1) * rowHeight)
                create(row)
                self.rows[i] = row
            end
            local data = self.data[i + self.offset]
            if data then
                update(row, data, i + self.offset)
                row:Show()
            else
                row:Hide()
            end
        end
        for i = visible + 1, #self.rows do self.rows[i]:Hide() end
        local total = #self.data
        if total > visible then
            local height = self:GetHeight() or 0
            local barHeight = math.max(20, height * visible / total)
            self.bar:SetHeight(barHeight)
            self.bar:ClearAllPoints()
            self.bar:SetPoint("TOPRIGHT", 0, -(height - barHeight) * self.offset / (total - visible))
            self.bar:Show()
        else
            self.bar:Hide()
        end
    end

    function list:SetData(data)
        self.data = data or {}
        self:Refresh()
    end

    list:SetScript("OnMouseWheel", function(self, delta)
        self.offset = self.offset - delta * 2
        self:Refresh()
    end)
    list:SetScript("OnSizeChanged", function(self) self:Refresh() end)
    return list
end

--------------------------------------------------------------------------------
-- Empty state: a centred title and a line of help
--------------------------------------------------------------------------------

function W.Empty(parent, title, body)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(360, 80)
    f.title = T.Text(f, 14, "text")
    f.title:SetPoint("TOP")
    f.title:SetJustifyH("CENTER")
    f.title:SetText(title or "")
    f.body = T.Text(f, 12, "dim")
    f.body:SetPoint("TOP", f.title, "BOTTOM", 0, -8)
    f.body:SetWidth(360)
    f.body:SetWordWrap(true)
    f.body:SetJustifyH("CENTER")
    f.body:SetText(body or "")
    function f:Set(t, b)
        self.title:SetText(t or "")
        self.body:SetText(b or "")
    end
    return f
end

-- A labelled section header with a divider underneath.
function W.Header(parent, text)
    local fs = T.Text(parent, 11, "dim")
    fs:SetText(text and text:upper() or "")
    return fs
end

--------------------------------------------------------------------------------
-- Scroll area: clips its content and scrolls it with the mouse wheel. Build the
-- content on area.canvas, then call area:SetContentHeight(height).
--------------------------------------------------------------------------------

function W.ScrollArea(parent)
    local area = CreateFrame("Frame", nil, parent)
    area:SetClipsChildren(true)
    area:EnableMouseWheel(true)
    local canvas = CreateFrame("Frame", nil, area)
    canvas:SetPoint("TOPLEFT")
    canvas:SetPoint("TOPRIGHT")
    canvas:SetHeight(1)
    area.canvas = canvas
    area.scroll, area.contentHeight = 0, 0
    area.bar = area:CreateTexture(nil, "OVERLAY")
    area.bar:SetWidth(3)
    area.bar:SetColorTexture(T.Color("border"))

    local function Apply(self)
        local height = self:GetHeight() or 0
        local maxScroll = math.max(0, self.contentHeight - height)
        self.scroll = math.max(0, math.min(maxScroll, self.scroll))
        canvas:ClearAllPoints()
        canvas:SetPoint("TOPLEFT", 0, self.scroll)
        canvas:SetPoint("TOPRIGHT", 0, self.scroll)
        if maxScroll > 0 and height > 0 then
            local barHeight = math.max(20, height * height / self.contentHeight)
            self.bar:SetHeight(barHeight)
            self.bar:ClearAllPoints()
            self.bar:SetPoint("TOPRIGHT", -1, -(height - barHeight) * self.scroll / maxScroll)
            self.bar:Show()
        else
            self.bar:Hide()
        end
    end

    function area:SetContentHeight(h)
        self.contentHeight = math.max(0, h or 0)
        canvas:SetHeight(math.max(1, self.contentHeight))
        Apply(self)
    end

    function area:ResetScroll()
        self.scroll = 0
        Apply(self)
    end

    area:SetScript("OnMouseWheel", function(self, delta)
        self.scroll = self.scroll - delta * 40
        Apply(self)
    end)
    area:SetScript("OnSizeChanged", Apply)
    return area
end
