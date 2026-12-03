-- Healers for Hire: Settings (the gear in the window, also listed in the game's AddOns settings).
local _, H = ...

local T, W = H.Theme, H.Widgets

local SCALES = {
    { key = 0.8, label = "80%" }, { key = 0.9, label = "90%" }, { key = 1, label = "100%" },
    { key = 1.1, label = "110%" }, { key = 1.2, label = "120%" },
}

local function S() return H.db.settings end

local function Build(parent)
    local page = CreateFrame("Frame", nil, parent)

    ------------------------------------------------------------------ left column
    local left = CreateFrame("Frame", nil, page)
    left:SetPoint("TOPLEFT")
    left:SetPoint("BOTTOMLEFT")
    left:SetWidth(420)

    local y = 0
    local function Header(text, frame)
        local h = W.Header(frame or left, text)
        h:SetPoint("TOPLEFT", 0, y)
        y = y - 18
        return h
    end

    Header("Community")
    page.communityStatus = T.Text(left, 12, "text")
    page.communityStatus:SetPoint("TOPLEFT", 0, y)
    page.communityStatus:SetWidth(420)
    page.communityStatus:SetWordWrap(true)
    y = y - 36
    page.club = W.Dropdown(left, 260, function()
        local items = { { key = "", label = "Find by name: " .. (S().communityName or "") } }
        for _, club in ipairs(H.Community:Clubs()) do items[#items + 1] = { key = tostring(club.clubId), label = club.name } end
        return items
    end, function(key)
        S().clubId = key ~= "" and key or nil
        H.Community:Refresh()
        page:Refresh()
    end, "Choose a community")
    page.club:SetPoint("TOPLEFT", 0, y)
    page.refresh = W.Button(left, "Refresh", "ghost", 80, 24, function()
        H.Community:Refresh()
        page:Refresh()
    end)
    page.refresh:SetPoint("LEFT", page.club, "RIGHT", 8, 0)
    y = y - 34

    local function StreamBox(label, field)
        local fs = T.Text(left, 12, "dim")
        fs:SetPoint("TOPLEFT", 0, y - 5)
        fs:SetText(label)
        local e = W.EditBox(left, 140, 22, field == "listingsStream" and "listings" or "ledger", 30)
        e:SetPoint("TOPLEFT", 130, y)
        e.onCommit = function(text)
            text = H.Clean(text, 30):gsub("^#", "")
            if text ~= "" then S()[field] = text end
            H.Community:Refresh()
            page:Refresh()
        end
        y = y - 28
        return e
    end
    page.listingsStream = StreamBox("Adverts channel  #", "listingsStream")
    page.ledgerStream = StreamBox("Ledger channel  #", "ledgerStream")

    local help = T.Text(left, 11, "faint")
    help:SetPoint("TOPLEFT", 0, y)
    help:SetWidth(420)
    help:SetWordWrap(true)
    help:SetText("Join the community with an invite link from a member. Its owner creates two channels once, "
        .. "named listings and ledger. The addon never joins or creates communities for you.")
    y = y - 50

    Header("Notifications")
    local function Check(label, field, onChange)
        local c = W.Check(left, label, function(v)
            S()[field] = v
            if onChange then onChange(v) end
        end)
        c:SetPoint("TOPLEFT", 0, y)
        c.field = field
        y = y - 26
        return c
    end
    page.checks = {
        Check("Toasts on screen", "notifyToast"),
        Check("Sound", "notifySound"),
        Check("Badge on the minimap button", "notifyBadge", function() H:Fire("BADGE_CHANGED") end),
        Check("A chat line only you see", "notifyChat"),
    }
    y = y - 8
    Header("Contracts")
    table.insert(page.checks, Check("Party receipt when I confirm a payment (healer)", "partyReceipts"))
    table.insert(page.checks, Check("Block players who break the loot pact in my contracts", "autoBlock"))
    table.insert(page.checks, Check("Show my own listing in Browse", "showOwnListing",
        function() H:Fire("LISTINGS_CHANGED") end))

    ------------------------------------------------------------------ right column
    local right = CreateFrame("Frame", nil, page)
    right:SetPoint("TOPLEFT", left, "TOPRIGHT", 30, 0)
    right:SetPoint("BOTTOMRIGHT")
    y = 0
    Header("Window", right)
    page.scale = W.Segmented(right, SCALES, function(key)
        S().scale = key
        if H.UI.frame then H.UI.frame:SetScale(key) end
    end, 56, 24)
    page.scale:SetPoint("TOPLEFT", 0, y)
    y = y - 34
    page.minimap = W.Check(right, "Minimap button", function(v)
        S().minimapHide = not v
        if H.Minimap then H.Minimap:Update() end
    end)
    page.minimap:SetPoint("TOPLEFT", 0, y)
    y = y - 34

    Header("Advert cooldowns (seconds, minimum 90 and 30)", right)
    local function Cooldown(label, field, minimum)
        local fs = T.Text(right, 12, "dim")
        fs:SetPoint("TOPLEFT", 0, y - 5)
        fs:SetText(label)
        local e = W.EditBox(right, 70, 22, tostring(minimum), 5)
        e:SetPoint("TOPLEFT", 190, y)
        e.onCommit = function(text)
            S()[field] = math.max(minimum, tonumber(text) or minimum)
            e:SetValue(tostring(S()[field]))
        end
        y = y - 28
        return e
    end
    page.cdChannel = Cooldown("Per destination", "cooldownChannel", 90)
    page.cdGlobal = Cooldown("Between any two adverts", "cooldownGlobal", 30)
    y = y - 8

    Header("Block list", right)
    local blockBox = CreateFrame("Frame", nil, right)
    blockBox:SetPoint("TOPLEFT", 0, y)
    blockBox:SetPoint("BOTTOMRIGHT")
    T.Skin(blockBox, "surface")
    page.blocks = W.List(blockBox, 30, function(row)
        row.name = T.Text(row, 12, "text")
        row.name:SetPoint("LEFT", 10, 0)
        row.reason = T.Text(row, 11, "faint")
        row.reason:SetPoint("LEFT", row.name, "RIGHT", 8, 0)
        row.unblock = W.Button(row, "Unblock", "ghost", 70, 22)
        row.unblock:SetPoint("RIGHT", -6, 0)
    end, function(row, entry)
        row.name:SetText(H.Short(entry.name))
        row.reason:SetText(entry.reason or "")
        row.unblock:SetScript("OnClick", function()
            H:Unblock(entry.name)
            page:Refresh()
        end)
    end)
    page.blocks:SetPoint("TOPLEFT", 1, -1)
    page.blocks:SetPoint("BOTTOMRIGHT", -1, 1)
    page.blocksEmpty = T.Text(blockBox, 11, "faint")
    page.blocksEmpty:SetPoint("CENTER")
    page.blocksEmpty:SetText("Nobody blocked.")

    function page:Refresh()
        local club = H.Community:Club()
        local listings, ledger = H.Community:IsReady("listings"), H.Community:IsReady("ledger")
        if club then
            self.communityStatus:SetText(("%s  -  #%s %s, #%s %s"):format(club.name,
                S().listingsStream, listings and T.Colorize("found", "success") or T.Colorize("missing", "danger"),
                S().ledgerStream, ledger and T.Colorize("found", "success") or T.Colorize("missing", "danger")))
        else
            self.communityStatus:SetText(T.Colorize("You're not in the Healers for Hire community yet.", "warning"))
        end
        self.club:SetValue(S().clubId and tostring(S().clubId) or "",
            S().clubId and nil or ("Find by name: " .. (S().communityName or "")))
        if not self.listingsStream:HasFocus() then self.listingsStream:SetValue(S().listingsStream) end
        if not self.ledgerStream:HasFocus() then self.ledgerStream:SetValue(S().ledgerStream) end
        for _, c in ipairs(self.checks) do c:SetChecked(S()[c.field]) end
        self.scale:Select(S().scale or 1)
        self.minimap:SetChecked(not S().minimapHide)
        if not self.cdChannel:HasFocus() then self.cdChannel:SetValue(tostring(S().cooldownChannel)) end
        if not self.cdGlobal:HasFocus() then self.cdGlobal:SetValue(tostring(S().cooldownGlobal)) end
        local blocks = {}
        for _, entry in pairs(H.db.blocks) do blocks[#blocks + 1] = entry end
        table.sort(blocks, function(a, b) return (a.at or 0) > (b.at or 0) end)
        self.blocks:SetData(blocks)
        self.blocksEmpty:SetShown(#blocks == 0)
    end

    return page
end

H.UI:RegisterPage("settings", { label = "Settings", tab = false, build = Build })

-- An entry in the game's Settings > AddOns that opens this page.
H:Listen("LOGIN", function()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then return end
    local panel = CreateFrame("Frame")
    local text = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("TOPLEFT", 16, -16)
    text:SetText("Healers for Hire settings live in its own window.")
    local open = H.Widgets.Button(panel, "Open settings", "primary", 160, 26, function()
        local blizzard = _G.SettingsPanel
        if blizzard and blizzard.Hide then pcall(blizzard.Hide, blizzard) end
        H.UI:Open("settings")
    end)
    open:SetPoint("TOPLEFT", 16, -44)
    local ok, category = pcall(Settings.RegisterCanvasLayoutCategory, panel, H.TITLE)
    if ok and category then pcall(Settings.RegisterAddOnCategory, category) end
end)
