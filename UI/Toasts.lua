-- Healers for Hire: notifications. Each channel is a setting: toasts, sound, the
-- minimap badge and a local chat line (only you see it).
--
-- H:Notify({ title, text, buttons = { { label, fn } }, sticky, kind })
local _, H = ...

local Toasts = {}
H.Toasts = Toasts

local MAX = 4
local active = {}
local pool = {}
Toasts.log = {} -- the last notifications, newest last (also read by the test harness)

local function Layout()
    for i, toast in ipairs(active) do
        toast:ClearAllPoints()
        toast:SetPoint("TOP", UIParent, "TOP", 0, -120 - (i - 1) * 96)
    end
end

local function Dismiss(toast)
    for i, t in ipairs(active) do
        if t == toast then table.remove(active, i) break end
    end
    toast:Hide()
    toast.token = nil
    table.insert(pool, toast)
    Layout()
end

local function Build()
    local T, W = H.Theme, H.Widgets
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetSize(360, 88) -- two lines of text, then the button row (never overlapping)
    f:SetFrameStrata("DIALOG")
    f:EnableMouse(true)
    T.Skin(f, "surface2")
    f.edge = f:CreateTexture(nil, "ARTWORK")
    f.edge:SetPoint("TOPLEFT")
    f.edge:SetPoint("BOTTOMLEFT")
    f.edge:SetWidth(3)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(28, 28)
    f.icon:SetPoint("TOPLEFT", 12, -10)
    f.icon:SetTexture(T.ICON)
    f.title = T.Text(f, 12, "accent")
    f.title:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 10, 0)
    f.title:SetPoint("RIGHT", -28, 0)
    f.text = T.Text(f, 11, "text")
    f.text:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -3)
    f.text:SetPoint("RIGHT", -12, 0)
    f.text:SetWordWrap(true)
    f.text:SetHeight(28)
    if f.text.SetMaxLines then f.text:SetMaxLines(2) end
    f.text:SetJustifyV("TOP")
    f.close = W.Button(f, "x", "ghost", 18, 18, function() Dismiss(f) end)
    f.close:SetPoint("TOPRIGHT", -6, -6)
    f.buttons = {}
    for i = 1, 2 do
        local b = W.Button(f, "", i == 1 and "primary" or "ghost", 84, 20)
        b:SetPoint("BOTTOMRIGHT", -10 - (2 - i) * 90, 8)
        f.buttons[i] = b
    end
    return f
end

function Toasts:Show(opts)
    local T = H.Theme
    T.RefreshAccent()
    while #active >= MAX do Dismiss(active[#active]) end
    local f = table.remove(pool) or Build()
    f.edge:SetColorTexture(T.Color("accent"))
    f.title:SetText(opts.title or H.TITLE)
    f.text:SetText(opts.text or "")
    local buttons = opts.buttons or {}
    for i, b in ipairs(f.buttons) do
        local spec = buttons[i]
        if spec then
            b:SetLabel(spec.label)
            b:SetScript("OnClick", function()
                Dismiss(f)
                spec.fn()
            end)
            b:Show()
        else
            b:Hide()
        end
    end
    -- Two buttons: first is the primary action on the right.
    if buttons[2] then
        f.buttons[1]:ClearAllPoints()
        f.buttons[1]:SetPoint("BOTTOMRIGHT", -10, 8)
        f.buttons[2]:ClearAllPoints()
        f.buttons[2]:SetPoint("RIGHT", f.buttons[1], "LEFT", -6, 0)
    elseif buttons[1] then
        f.buttons[1]:ClearAllPoints()
        f.buttons[1]:SetPoint("BOTTOMRIGHT", -10, 8)
    end
    table.insert(active, 1, f)
    Layout()
    f:Show()
    local token = {}
    f.token = token
    C_Timer.After(opts.sticky and 90 or 15, function()
        if f.token == token then Dismiss(f) end
    end)
end

function H:Notify(opts)
    local s = H.db and H.db.settings or {}
    table.insert(Toasts.log, opts)
    while #Toasts.log > 50 do table.remove(Toasts.log, 1) end
    if s.notifyToast then pcall(Toasts.Show, Toasts, opts) end
    if s.notifySound and PlaySound then
        pcall(PlaySound, (SOUNDKIT and SOUNDKIT.TELL_MESSAGE) or 3081, "Master")
    end
    if s.notifyChat then
        H.Print(("%s: %s |cff9aa3ad(/h4h)|r"):format(opts.title or "", opts.text or ""))
    end
    H:Fire("BADGE_CHANGED")
end
