-- Healers for Hire: the main window. Header with tabs (Browse, My Post, Contracts,
-- Pact Record) and a gear for Settings; pages are built the first time they open.
local _, H = ...

local UI = {}
H.UI = UI
UI.pages = {}
UI.order = {}
UI.MIN_W, UI.MIN_H = 900, 560

local T, W = H.Theme, H.Widgets
local frame, content, tabs, current

function UI:RegisterPage(key, spec)
    spec.key = key
    self.pages[key] = spec
    if spec.tab then table.insert(self.order, spec) end
    table.sort(self.order, function(a, b) return (a.order or 99) < (b.order or 99) end)
end

local function SavePosition()
    if not frame or not H.db then return end
    local point, _, relPoint, x, y = frame:GetPoint()
    H.db.settings.window = { point = point, relPoint = relPoint, x = x, y = y,
        w = frame:GetWidth(), h = frame:GetHeight() }
end

local function TabLabel(spec)
    if spec.key == "contracts" and (H.unread or 0) > 0 then
        return ("%s  %s"):format(spec.label, T.Colorize("(" .. H.unread .. ")", "warning"))
    end
    return spec.label
end

function UI:Build()
    if frame then return end
    T.RefreshAccent()
    local saved = H.db.settings.window or {}
    frame = CreateFrame("Frame", "HealersForHireFrame", UIParent)
    -- Every page is laid out to fit at MIN_W x MIN_H; larger sizes only add room.
    frame:SetSize(math.max(UI.MIN_W, saved.w or 960), math.max(UI.MIN_H, saved.h or 600))
    frame:SetPoint(saved.point or "CENTER", UIParent, saved.relPoint or "CENTER", saved.x or 0, saved.y or 0)
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:SetResizable(true)
    if frame.SetResizeBounds then frame:SetResizeBounds(UI.MIN_W, UI.MIN_H, 1600, 1000)
    elseif frame.SetMinResize then frame:SetMinResize(UI.MIN_W, UI.MIN_H) end
    frame:EnableMouse(true)
    frame:SetScale(H.db.settings.scale or 1)
    T.Skin(frame, "bg")
    frame:Hide()
    table.insert(UISpecialFrames, "HealersForHireFrame")

    -- Header (drag handle)
    local header = CreateFrame("Frame", nil, frame)
    header:SetPoint("TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(44)
    T.Skin(header, "surface", false)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function() frame:StartMoving() end)
    header:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        SavePosition()
    end)
    local line = T.Divider(header)
    line:SetPoint("BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT")

    local icon = header:CreateTexture(nil, "ARTWORK")
    icon:SetSize(24, 24)
    icon:SetPoint("LEFT", 12, 0)
    icon:SetTexture(T.ICON)
    local title = T.Text(header, 14, "accent")
    title:SetPoint("LEFT", icon, "RIGHT", 10, 0)
    title:SetText("HEALERS FOR HIRE")
    frame.title = title

    local close = W.Button(header, "x", "ghost", 26, 26, function() frame:Hide() end)
    close:SetPoint("RIGHT", -9, 0)
    local gear = W.Button(header, "Settings", "ghost", 76, 26, function() UI:Open("settings") end)
    gear:SetPoint("RIGHT", close, "LEFT", -6, 0)
    frame.gear = gear

    tabs = {}
    local previous
    for i = #UI.order, 1, -1 do
        local spec = UI.order[i]
        local b = W.Button(header, spec.label, "ghost", spec.tabWidth or 96, 26, function() UI:Open(spec.key) end)
        if previous then b:SetPoint("RIGHT", previous, "LEFT", -4, 0) else b:SetPoint("RIGHT", gear, "LEFT", -16, 0) end
        previous = b
        tabs[spec.key] = b
    end

    -- Content and footer
    content = CreateFrame("Frame", nil, frame)
    content:SetPoint("TOPLEFT", 12, -56)
    content:SetPoint("BOTTOMRIGHT", -12, 32)

    local footer = T.Text(frame, 11, "dim")
    footer:SetPoint("BOTTOMLEFT", 14, 10)
    footer:SetText(H.RMT_WARNING)
    frame.status = T.Text(frame, 11, "dim")
    frame.status:SetPoint("BOTTOMRIGHT", -28, 10)
    frame.status:SetJustifyH("RIGHT")
    footer:SetPoint("RIGHT", frame.status, "LEFT", -16, 0) -- truncates rather than overlaps

    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -2, 2)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
        frame:StopMovingOrSizing()
        SavePosition()
        if current and current.Refresh then current:Refresh() end
    end)

    frame:SetScript("OnShow", function()
        if H.Community then H.Community:RefreshPresence() end
        UI:RefreshChrome()
    end)
    frame:SetScript("OnHide", SavePosition)
    UI.frame = frame
end

function UI:RefreshChrome()
    if not frame then return end
    for key, b in pairs(tabs) do
        b:SetLabel(TabLabel(self.pages[key]))
        b:SetSelected(current and current.key == key)
    end
    frame.gear:SetSelected(current and current.key == "settings")
    local club = H.Community and H.Community:Club()
    frame.status:SetText(club and ("Community: " .. club.name) or T.Colorize("Not in the Healers for Hire community", "warning"))
end

function UI:Open(key, arg)
    if not H.db then return end
    self:Build()
    if not self.pages[key] then key = "browse" end
    local spec = self.pages[key]
    if not spec.frame then
        spec.frame = spec.build(content)
        spec.frame.key = key
        spec.frame:SetAllPoints(content)
    end
    for _, other in pairs(self.pages) do
        if other.frame and other ~= spec then other.frame:Hide() end
    end
    current = spec.frame
    current:Show()
    frame:Show()
    if current.OnOpen then current:OnOpen(arg) end
    if current.Refresh then current:Refresh() end
    self:RefreshChrome()
    if not H.db.welcomeSeen and H.Welcome then H.Welcome:Show() end
end

function UI:Toggle()
    if frame and frame:IsShown() then frame:Hide() else self:Open(current and current.key or "browse") end
end

function UI:IsOpen(key)
    return frame ~= nil and frame:IsShown() and current ~= nil and (not key or current.key == key)
end

-- Refreshes the open page a moment after data changes (several changes, one refresh).
local refreshPending = false
local function RequestRefresh()
    if refreshPending or not frame or not frame:IsShown() then return end
    refreshPending = true
    C_Timer.After(0.2, function()
        refreshPending = false
        if current and current:IsShown() and current.Refresh then current:Refresh() end
        UI:RefreshChrome()
    end)
end
UI.RequestRefresh = RequestRefresh

for _, message in ipairs({ "LISTINGS_CHANGED", "CONTRACTS_CHANGED", "LEDGER_CHANGED", "POST_CHANGED",
    "SOCIAL_CHANGED", "ITEM_INFO", "PRESENCE_CHANGED", "BADGE_CHANGED", "AD_SENT" }) do
    H:Listen(message, RequestRefresh)
end

--------------------------------------------------------------------------------
-- Small dialogs
--------------------------------------------------------------------------------

local dialog

local function Dialog()
    if dialog then return dialog end
    dialog = CreateFrame("Frame", "HealersForHireDialog", UIParent)
    dialog:SetSize(420, 150)
    dialog:SetPoint("CENTER", 0, 120)
    dialog:SetFrameStrata("FULLSCREEN_DIALOG")
    dialog:EnableMouse(true)
    T.Skin(dialog, "surface2")
    dialog.text = T.Text(dialog, 12, "text")
    dialog.text:SetPoint("TOPLEFT", 16, -16)
    dialog.text:SetPoint("TOPRIGHT", -16, -16)
    dialog.text:SetWordWrap(true)
    dialog.box = W.EditBox(dialog, 388, 26, "")
    dialog.box:SetPoint("TOP", 0, -62)
    dialog.yes = W.Button(dialog, "OK", "primary", 100, 26)
    dialog.yes:SetPoint("BOTTOMRIGHT", -16, 14)
    dialog.no = W.Button(dialog, "Cancel", "ghost", 100, 26, function() dialog:Hide() end)
    dialog.no:SetPoint("RIGHT", dialog.yes, "LEFT", -8, 0)
    dialog:Hide()
    table.insert(UISpecialFrames, "HealersForHireDialog")
    return dialog
end

function UI:ShowCopyBox(title, text)
    local d = Dialog()
    d.text:SetText(title)
    d.box:Show()
    d.box:SetValue(text)
    d.box.onEnter = nil
    d.yes:SetLabel("Done")
    d.yes:SetScript("OnClick", function() d:Hide() end)
    d.no:Hide()
    d:Show()
    d.box:SetFocus()
    d.box:HighlightText()
end

-- Asks a question; onYes(text) gets the typed text when withInput is set.
function UI:Confirm(text, onYes, yesLabel, withInput, inputDefault)
    local d = Dialog()
    d.text:SetText(text)
    d.box:SetShown(withInput and true or false)
    d.box:SetValue(inputDefault or "")
    d.yes:SetLabel(yesLabel or "OK")
    d.no:Show()
    local function Go()
        d:Hide()
        onYes(d.box:GetText() or "")
    end
    d.yes:SetScript("OnClick", Go)
    d.box.onEnter = withInput and Go or nil
    d:Show()
end
