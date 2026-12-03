-- Healers for Hire: the first-run introduction (/h4h welcome shows it again).
local _, H = ...

local Welcome = {}
H.Welcome = Welcome

local frame

local SECTIONS = {
    { "Hire a healer", "Browse lists healers with their prices, queue and ratings. Book one, choose who pays "
        .. "(you, an even split or custom shares) and add items to your wishlist. Payment is upfront, by trade." },
    { "Sell your healing", "Priests, Druids, Paladins and Shamans fill in My Post and press Advertise. Each click sends "
        .. "one message to the next destination: the community, Services, then LookingForGroup." },
    { "Wishlists and the loot pact", "Everyone on a run sees every wishlist. Wishers Need; items wished by several "
        .. "players are rolled between them. Breaking the pact can be posted to the Pact Record." },
    { "Join the community", "Listings, receipts and ratings live in the \"Healers for Hire\" community (channels "
        .. "#listings and #ledger). Ask a member for an invite link: the addon can't join for you." },
    { "Gold only", "Selling services for real money breaks Blizzard's Terms of Use, so posts mentioning it are refused. "
        .. "The addon never trades, rolls, invites or posts for you without a click." },
}

local function Build()
    local T, W = H.Theme, H.Widgets
    frame = CreateFrame("Frame", "HealersForHireWelcome", UIParent)
    frame:SetSize(560, 470)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("FULLSCREEN_DIALOG")
    frame:EnableMouse(true)
    T.Skin(frame, "bg")
    table.insert(UISpecialFrames, "HealersForHireWelcome")

    local icon = frame:CreateTexture(nil, "ARTWORK")
    icon:SetSize(32, 32)
    icon:SetPoint("TOPLEFT", 20, -18)
    icon:SetTexture(T.ICON)
    local title = T.Text(frame, 18, "accent")
    title:SetPoint("LEFT", icon, "RIGHT", 12, 0)
    title:SetText("Welcome to Healers for Hire")

    local y = -66
    for _, section in ipairs(SECTIONS) do
        local head = T.Text(frame, 13, "text")
        head:SetPoint("TOPLEFT", 20, y)
        head:SetText(section[1])
        local body = T.Text(frame, 12, "dim")
        body:SetPoint("TOPLEFT", 20, y - 18)
        body:SetWidth(520)
        body:SetWordWrap(true)
        body:SetText(section[2])
        y = y - 18 - (body:GetStringHeight() or 30) - 14
    end
    -- Tall enough for every section plus the button row, whatever the text wraps to.
    frame:SetHeight(math.max(420, -y + 64))

    local ok = W.Button(frame, "Got it", "primary", 120, 28, function()
        H.db.welcomeSeen = true
        frame:Hide()
    end)
    ok:SetPoint("BOTTOMRIGHT", -20, 16)
    local settings = W.Button(frame, "Community settings", "ghost", 150, 28, function()
        H.db.welcomeSeen = true
        frame:Hide()
        H.UI:Open("settings")
    end)
    settings:SetPoint("RIGHT", ok, "LEFT", -8, 0)
end

function Welcome:Show()
    if not H.db then return end
    if not frame then Build() end
    frame:Show()
end
