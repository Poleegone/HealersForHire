-- Healers for Hire: visual tokens. Flat dark panels, 1px borders, one accent colour
-- taken from the player's class (Priest white gets a warm tint so it reads as an accent).
local _, H = ...

local T = {}
H.Theme = T

T.WHITE = "Interface\\Buttons\\WHITE8X8"
T.CIRCLE_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
T.STAR = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1"
T.ICON = "Interface\\AddOns\\Healers\\Media\\Icon"

T.colors = {
    bg = { 0.059, 0.067, 0.082, 0.96 },
    surface = { 0.090, 0.102, 0.125, 1 },
    surface2 = { 0.118, 0.133, 0.165, 1 },
    hover = { 0.150, 0.168, 0.205, 1 },
    border = { 0.165, 0.184, 0.220, 1 },
    text = { 0.902, 0.910, 0.922, 1 },
    dim = { 0.604, 0.639, 0.678, 1 },
    faint = { 0.40, 0.43, 0.47, 1 },
    success = { 0.290, 0.871, 0.502, 1 },
    warning = { 0.949, 0.757, 0.306, 1 },
    danger = { 0.973, 0.443, 0.443, 1 },
    info = { 0.49, 0.78, 1.00, 1 },
    dark = { 0.059, 0.067, 0.082, 1 },
}

function T.RefreshAccent()
    local r, g, b = 0.949, 0.757, 0.306
    local class = H.myClass
    if class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class] then
        r, g, b = H.ClassColor(class)
        if class == "PRIEST" then r, g, b = 1.0, 0.93, 0.80 end
    end
    T.colors.accent = { r, g, b, 1 }
    T.colors.accentSoft = { r, g, b, 0.18 }
end
T.RefreshAccent()

function T.Color(key)
    local c = T.colors[key] or T.colors.text
    return c[1], c[2], c[3], c[4] or 1
end

function T.Hex(key)
    local r, g, b = T.Color(key)
    return ("%02x%02x%02x"):format(r * 255, g * 255, b * 255)
end

function T.Colorize(text, key)
    return "|cff" .. T.Hex(key) .. tostring(text) .. "|r"
end

-- Background plus a 1px border. colorKey defaults to "surface"; border=false skips it.
function T.Skin(frame, colorKey, border, alpha)
    if not frame.hfBg then
        frame.hfBg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
        frame.hfBg:SetAllPoints()
    end
    local r, g, b, a = T.Color(colorKey or "surface")
    frame.hfBg:SetColorTexture(r, g, b, alpha or a)
    if border ~= false and not frame.hfBorder then
        frame.hfBorder = {}
        local br, bg, bb = T.Color("border")
        local function Line(p1, p2, horizontal)
            local t = frame:CreateTexture(nil, "BORDER")
            t:SetColorTexture(br, bg, bb, 1)
            t:SetPoint(p1)
            t:SetPoint(p2)
            if horizontal then t:SetHeight(1) else t:SetWidth(1) end
            table.insert(frame.hfBorder, t)
        end
        Line("TOPLEFT", "TOPRIGHT", true)
        Line("BOTTOMLEFT", "BOTTOMRIGHT", true)
        Line("TOPLEFT", "BOTTOMLEFT", false)
        Line("TOPRIGHT", "BOTTOMRIGHT", false)
    end
    return frame
end

function T.SetBorderColor(frame, key)
    if not frame.hfBorder then return end
    local r, g, b, a = T.Color(key or "border")
    for _, t in ipairs(frame.hfBorder) do t:SetColorTexture(r, g, b, a) end
end

function T.Text(parent, size, colorKey, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY", "GameFontHighlight")
    fs:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", size or 12, "")
    fs:SetTextColor(T.Color(colorKey or "text"))
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    return fs
end

function T.Divider(parent)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetColorTexture(T.Color("border"))
    t:SetHeight(1)
    return t
end

-- Status words and their colours, shared by every page.
T.STATUS = {
    available = { "Available", "success" },
    busy = { "Busy", "warning" },
    away = { "Away", "dim" },
}

T.STATE = {
    requested = { "Requested", "info" },
    accepted = { "Accepted", "accent" },
    queued = { "Queued", "warning" },
    ready = { "Ready", "success" },
    started = { "Started", "success" },
    completed = { "Completed", "dim" },
    declined = { "Declined", "danger" },
    cancelled = { "Cancelled", "danger" },
}
