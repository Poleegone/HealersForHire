-- Healers for Hire: loot guidance during a contract.
--
--   * Group loot: when a roll starts for an item on a contract wishlist, a strip under
--     Blizzard's roll frame says who should Need ("Contested: You, Ana -> wishers
--     Need"). It never clicks Need, Greed or Pass.
--   * Master loot: when the master looter opens a corpse, a panel beside the loot
--     window says who each wishlisted item belongs to; a contested item gets a
--     "Call roll" button that sends one party line (the click sends it). The looter
--     still hands out items through Blizzard's own menu.
local _, H = ...

local LootBanner = {}
H.LootBanner = LootBanner

local banners = {}            -- [rollID] = frame
local pool = {}
local KIND_COLOR = {
    mine = { 0.29, 0.87, 0.50 }, other = { 0.49, 0.78, 1.00 }, contested = { 0.95, 0.76, 0.31 },
}

local function ActiveMembers()
    local c = H.Wishlist.ActiveContract()
    if not c then return nil end
    return H.Contracts:MemberList(c), c
end

local function RollFrame(rollID)
    for i = 1, (NUM_GROUP_LOOT_FRAMES or 4) do
        local frame = _G["GroupLootFrame" .. i]
        if frame and frame.rollID == rollID and frame:IsShown() then return frame end
    end
    local container = _G.GroupLootContainer
    if container and container.rollFrames then
        for _, frame in pairs(container.rollFrames) do
            if frame.rollID == rollID then return frame end
        end
    end
end

local function NewBanner()
    local f = table.remove(pool)
    if f then return f end
    f = CreateFrame("Frame", nil, UIParent)
    f:SetSize(300, 22)
    f:SetFrameStrata("HIGH")
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints()
    f.bg:SetColorTexture(0.06, 0.07, 0.08, 0.92)
    f.edge = f:CreateTexture(nil, "ARTWORK")
    f.edge:SetPoint("TOPLEFT")
    f.edge:SetPoint("BOTTOMLEFT")
    f.edge:SetWidth(3)
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.text:SetPoint("LEFT", 8, 0)
    f.text:SetPoint("RIGHT", -6, 0)
    f.text:SetJustifyH("LEFT")
    return f
end

local function Release(rollID)
    local f = banners[rollID]
    if not f then return end
    banners[rollID] = nil
    f:Hide()
    f:ClearAllPoints()
    table.insert(pool, f)
end

-- The banner text and kind for an item, or nil (not wishlisted / no contract).
function LootBanner.TextFor(itemID)
    local members = ActiveMembers()
    if not members then return nil end
    return H.Wishlist.Advice(itemID, members, H.me)
end

function LootBanner:Show(rollID, rollTime)
    local link = GetLootRollItemLink and H.Try(GetLootRollItemLink, rollID)
    local item = link and H.Wishlist.ItemID(link)
    if not item then return end
    local text, kind = LootBanner.TextFor(item)
    if not text then return end
    local f = NewBanner()
    banners[rollID] = f
    local color = KIND_COLOR[kind] or KIND_COLOR.other
    f.edge:SetColorTexture(color[1], color[2], color[3], 1)
    f.text:SetText(("|cff%02x%02x%02x%s|r"):format(color[1] * 255, color[2] * 255, color[3] * 255, text))
    local anchor = RollFrame(rollID)
    f:ClearAllPoints()
    if anchor then
        f:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 4, -2)
        f:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", -4, -2)
    else
        f:SetPoint("TOP", UIParent, "TOP", 0, -220)
        f.text:SetText(f.text:GetText() .. "  " .. (H.ItemName(item)))
    end
    f:Show()
    C_Timer.After(math.max(5, (tonumber(rollTime) or 60000) / 1000), function()
        if banners[rollID] == f then Release(rollID) end
    end)
end

H:On("START_LOOT_ROLL", function(rollID, rollTime)
    if H.IsSecret(rollID) then return end
    -- Blizzard's roll frame is laid out on the same event; place the strip a moment later.
    C_Timer.After(0.1, function() LootBanner:Show(rollID, rollTime) end)
end)

H:On("CANCEL_LOOT_ROLL", function(rollID)
    if not H.IsSecret(rollID) then Release(rollID) end
end)

--------------------------------------------------------------------------------
-- Master loot panel
--------------------------------------------------------------------------------

local panel

local function IsMasterLooter()
    local get = (C_PartyInfo and C_PartyInfo.GetLootMethod) or GetLootMethod
    if not get then return false end
    local ok, method, partyMaster = pcall(get)
    if not ok or H.IsSecret(method) or H.IsSecret(partyMaster) then return false end
    local name = H.Violations.LootMethod()
    return (name == "master" or name == "masterlooter") and partyMaster == 0
end

local function BuildPanel()
    local T = H.Theme
    panel = CreateFrame("Frame", "HealersForHireMasterLoot", UIParent)
    panel:SetSize(300, 40)
    panel:SetFrameStrata("HIGH")
    T.Skin(panel, "bg")
    panel.title = T.Text(panel, 12, "accent")
    panel.title:SetPoint("TOPLEFT", 10, -8)
    panel.title:SetText("Healers for Hire - wishlists")
    panel.rows = {}
    panel:Hide()
end

local function Row(i)
    local row = panel.rows[i]
    if row then return row end
    local T = H.Theme
    row = CreateFrame("Frame", nil, panel)
    row:SetSize(280, 34)
    row:SetPoint("TOPLEFT", 10, -26 - (i - 1) * 36)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(28, 28)
    row.icon:SetPoint("LEFT")
    row.text = T.Text(row, 11, "text")
    row.text:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
    row.text:SetPoint("RIGHT", -70, 0)
    row.text:SetJustifyH("LEFT")
    row.call = H.Widgets.Button(row, "Call roll", "ghost", 64, 22)
    row.call:SetPoint("RIGHT")
    panel.rows[i] = row
    return row
end

function LootBanner:ShowMasterLoot()
    if not IsMasterLooter() then return end
    local members, c = ActiveMembers()
    if not members then return end
    if not panel then BuildPanel() end
    local shown = 0
    for slot = 1, (GetNumLootItems and GetNumLootItems() or 0) do
        local link = GetLootSlotLink and H.Try(GetLootSlotLink, slot)
        local item = link and H.Wishlist.ItemID(link)
        local entry = item and H.Wishlist.Tally(members)[item]
        if entry then
            shown = shown + 1
            local row = Row(shown)
            local _, _, _, icon = H.ItemInfo(item)
            row.icon:SetTexture(icon)
            local names = {}
            for _, n in ipairs(entry.wishers) do names[#names + 1] = H.Short(n) end
            if entry.contested then
                row.text:SetText("|cfff2c14eContested:|r " .. table.concat(names, ", "))
                row.call:Show()
                row.call:SetScript("OnClick", function()
                    H.SendChat(("%s Roll for %s: %s - /roll"):format(H.TAG, link, table.concat(names, ", ")), "PARTY")
                end)
            else
                row.text:SetText("Give to |cff4ade80" .. names[1] .. "|r (sole wisher)")
                row.call:Hide()
            end
            row:Show()
        end
    end
    for i = shown + 1, #panel.rows do panel.rows[i]:Hide() end
    if shown == 0 then
        panel:Hide()
        return
    end
    panel:SetHeight(32 + shown * 36)
    panel:ClearAllPoints()
    local lootFrame = LootFrame
    if lootFrame and lootFrame:IsShown() then
        panel:SetPoint("TOPLEFT", lootFrame, "TOPRIGHT", 8, 0)
    else
        panel:SetPoint("CENTER", UIParent, "CENTER", 260, 80)
    end
    panel:Show()
    return c
end

H:On("LOOT_OPENED", function() C_Timer.After(0.1, function() LootBanner:ShowMasterLoot() end) end)
H:On("LOOT_CLOSED", function() if panel then panel:Hide() end end)
