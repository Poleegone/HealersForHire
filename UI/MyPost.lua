-- Healers for Hire: My Post (healers only). Status, spec, tagline, prices per
-- dungeon, the advert preview and the cycling Advertise button.
local _, H = ...

local T, W = H.Theme, H.Widgets

local STATUSES = {
    { key = "available", label = "Available" },
    { key = "busy", label = "Busy" },
    { key = "away", label = "Away" },
}

local function UnitItems()
    local items = {}
    for _, u in ipairs(H.UNITS) do items[#items + 1] = { key = u.key, label = u.short } end
    return items
end

local function Post() return H.char.post end

local function Changed()
    H:Fire("POST_CHANGED")
end

local function Build(parent)
    local page = CreateFrame("Frame", nil, parent)

    page.empty = W.Empty(page, "Posting is for healers",
        "Priests, Druids, Paladins and Shamans can sell their healing here. Everyone can browse and book on the Browse tab.")
    page.empty:SetPoint("CENTER")

    local body = CreateFrame("Frame", nil, page)
    body:SetAllPoints()
    page.body = body

    ------------------------------------------------------------------ left column
    local left = CreateFrame("Frame", nil, body)
    left:SetPoint("TOPLEFT")
    left:SetPoint("BOTTOMLEFT")
    left:SetWidth(470)

    local y = 0
    local function Label(text, yy, parentFrame)
        local fs = W.Header(parentFrame or left, text)
        fs:SetPoint("TOPLEFT", 0, yy)
        return fs
    end

    Label("Status", y)
    page.status = W.Segmented(left, STATUSES, function(key)
        Post().status = key
        Post().autoBusy = false
        Changed()
    end, 96, 24)
    page.status:SetPoint("TOPLEFT", 0, y - 16)

    Label("Spec", y - 52)
    page.spec = W.Dropdown(left, 150, function()
        local items = {}
        for _, spec in ipairs(H.SPECS[H.myClass or ""] or {}) do items[#items + 1] = { key = spec, label = spec } end
        return items
    end, function(key)
        Post().spec = key
        Changed()
    end, "Spec")
    page.spec:SetPoint("TOPLEFT", 0, y - 68)

    page.ml = W.Check(left, "Require Master Loot on my runs", function(v)
        Post().mlRequired = v
        Changed()
    end)
    page.ml:SetPoint("LEFT", page.spec, "RIGHT", 18, 0)
    page.ml.label:SetTextColor(T.Color("text"))

    Label("Tagline", y - 104)
    page.tagline = W.EditBox(left, 470, 24, "e.g. 0 wipes, fast and chill", 80)
    page.tagline:SetPoint("TOPLEFT", 0, y - 120)
    page.tagline.onChange = function(text, user)
        if not user then return end
        Post().tagline = H.Clean(text, 80)
        page.taglineWarn:SetText(H.HasRMT(text) and H.RMT_WARNING or "")
        Changed()
    end
    page.taglineWarn = T.Text(left, 11, "danger")
    page.taglineWarn:SetPoint("TOPLEFT", 0, y - 148)

    Label("Dungeons and prices (tick the ones you offer)", y - 168)
    for _, column in ipairs({ { "Price", 201 }, { "Charged", 281 }, { "Minutes", 387 } }) do
        local fs = T.Text(left, 10, "faint")
        fs:SetPoint("TOPLEFT", column[2], y - 184)
        fs:SetText(column[1])
    end

    local listBox = CreateFrame("Frame", nil, left)
    listBox:SetPoint("TOPLEFT", 0, y - 198)
    listBox:SetPoint("BOTTOMRIGHT")
    T.Skin(listBox, "surface")

    page.offers = W.List(listBox, 32, function(row)
        row.check = W.Check(row, "", function(v)
            local key = row.dungeon.key
            local offer = Post().offers[key]
            if not offer then
                offer = { price = 0, unit = "run", minutes = 45 }
                Post().offers[key] = offer
            end
            offer.enabled = v
            Changed()
        end)
        row.check:SetPoint("LEFT", 8, 0)
        row.name = T.Text(row, 12, "text")
        row.name:SetPoint("LEFT", row.check, "RIGHT", 8, 0)
        row.name:SetWidth(158) -- ends before the price box at x=200 (truncates long names)
        row.price = W.EditBox(row, 74, 22, "gold", 12)
        row.price:SetPoint("LEFT", 200, 0)
        row.price.onCommit = function(text)
            local offer = Post().offers[row.dungeon.key]
            if offer then
                offer.price = H.ParseGold(text) or offer.price or 0
                row.price:SetValue(H.FormatGold(offer.price))
                Changed()
            end
        end
        row.unit = W.Dropdown(row, 100, UnitItems, function(key)
            local offer = Post().offers[row.dungeon.key]
            if offer then
                offer.unit = key
                Changed()
            end
        end)
        row.unit:SetPoint("LEFT", row.price, "RIGHT", 6, 0)
        row.minutes = W.EditBox(row, 52, 22, "min", 4)
        row.minutes:SetPoint("LEFT", row.unit, "RIGHT", 6, 0)
        row.minutes.tooltip = "About how long a run takes, for queue times."
        row.minutes.onCommit = function(text)
            local offer = Post().offers[row.dungeon.key]
            if offer then
                offer.minutes = math.max(5, math.min(600, tonumber(text) or offer.minutes or 45))
                row.minutes:SetValue(tostring(offer.minutes))
            end
        end
    end, function(row, d)
        row.dungeon = d
        local offer = Post().offers[d.key]
        local enabled = offer ~= nil and offer.enabled ~= false
        row.check:SetChecked(enabled)
        row.name:SetText(("%s %s"):format(d.name, T.Colorize(("%d-%d"):format(d.min, d.max), "faint")))
        row.name:SetTextColor(T.Color(enabled and "text" or "dim"))
        if not row.price:HasFocus() then row.price:SetValue(offer and H.FormatGold(offer.price or 0) or "") end
        row.unit:SetValue(offer and offer.unit or "run")
        if not row.minutes:HasFocus() then row.minutes:SetValue(offer and tostring(offer.minutes or 45) or "") end
        row.price:SetShown(enabled)
        row.unit:SetShown(enabled)
        row.minutes:SetShown(enabled)
    end)
    page.offers:SetPoint("TOPLEFT", 1, -1)
    page.offers:SetPoint("BOTTOMRIGHT", -1, 1)

    ------------------------------------------------------------------ right column
    local right = CreateFrame("Frame", nil, body)
    right:SetPoint("TOPLEFT", left, "TOPRIGHT", 20, 0)
    right:SetPoint("BOTTOMRIGHT")

    Label("Advert preview", 0, right)
    local previewBox = CreateFrame("Frame", nil, right)
    previewBox:SetPoint("TOPLEFT", 0, -16)
    previewBox:SetPoint("TOPRIGHT", 0, -16)
    previewBox:SetHeight(110) -- room for a full 255-byte advert
    T.Skin(previewBox, "surface")
    page.preview = T.Text(previewBox, 12, "text")
    page.preview:SetPoint("TOPLEFT", 10, -10)
    page.preview:SetPoint("TOPRIGHT", -10, -10)
    page.preview:SetWordWrap(true)
    page.preview:SetJustifyV("TOP")
    page.bytes = T.Text(right, 10, "faint") -- on the header line, never over the advert text
    page.bytes:SetPoint("TOPRIGHT", 0, 0)
    page.bytes:SetJustifyH("RIGHT")

    Label("Destinations", -140, right)
    page.destinations = {}
    for i, dest in ipairs(H.Ads.DESTINATIONS) do
        local c = W.Check(right, dest.label, function(v)
            Post().destinations[dest.key] = v
            Changed()
        end)
        c:SetPoint("TOPLEFT", 0, -160 - (i - 1) * 28)
        c.state = T.Text(right, 11, "dim")
        c.state:SetPoint("TOPRIGHT", 0, -162 - (i - 1) * 28)
        c.state:SetJustifyH("RIGHT")
        c.key = dest.key
        page.destinations[i] = c
    end

    page.advertise = W.Button(right, "Advertise", "primary", 280, 34, function()
        H.Ads:Advertise()
        page:Refresh()
    end)
    page.advertise:SetPoint("TOPLEFT", 0, -248)
    page.advertise:SetPoint("TOPRIGHT", 0, -248)

    page.adHint = T.Text(right, 11, "dim")
    page.adHint:SetPoint("TOPLEFT", 0, -294)
    page.adHint:SetPoint("TOPRIGHT", 0, -294)
    page.adHint:SetWordWrap(true)
    page.adHint:SetText("One click sends one message to the destination shown, then the next click goes to the next one. "
        .. "Each destination waits at least 90 seconds; any two adverts are 30 seconds apart. "
        .. "Guildmates with the addon get a hidden copy (at most every 5 minutes). /h4h ad works too.")

    page.queueInfo = T.Text(right, 12, "text")
    page.queueInfo:SetPoint("TOPLEFT", page.adHint, "BOTTOMLEFT", 0, -12)
    page.queueInfo:SetPoint("TOPRIGHT", page.adHint, "BOTTOMRIGHT", 0, -12)
    page.queueInfo:SetWordWrap(true)

    -- Countdown labels tick once a second while the page is open.
    local elapsed = 0
    body:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < 1 then return end
        elapsed = 0
        page:RefreshAdvert()
    end)

    function page:RefreshAdvert()
        local post = Post()
        local text = H.Ads.Build(post)
        self.preview:SetText(text)
        self.bytes:SetText(("%d / %d"):format(#text, H.Ads.MAX_BYTES))
        for _, c in ipairs(self.destinations) do
            c:SetChecked(H.Ads:IsEnabled(c.key))
            local state
            if not H.Ads:IsAvailable(c.key) then
                state = T.Colorize(c.key == "listings" and "community not found" or "channel not joined", "faint")
            else
                local wait = H.Ads:Wait(c.key)
                state = wait > 0 and T.Colorize(("ready in %ds"):format(math.ceil(wait)), "warning")
                    or T.Colorize("ready", "success")
            end
            c.state:SetText(state)
        end
        local problem = H.Ads:Problem()
        local dest, wait = H.Ads:Next()
        if problem then
            self.advertise:SetLabel("Advertise")
            self.advertise:SetActive(false)
            self.advertise.tooltip = problem
        elseif dest then
            self.advertise:SetLabel("Advertise  ->  " .. dest.label)
            self.advertise:SetActive(true)
            self.advertise.tooltip = nil
        elseif wait then
            self.advertise:SetLabel(("Next advert in %ds"):format(math.ceil(wait)))
            self.advertise:SetActive(false)
            self.advertise.tooltip = nil
        else
            self.advertise:SetLabel("No destination available")
            self.advertise:SetActive(false)
            self.advertise.tooltip = "Join the Services or LookingForGroup channel, or the Healers for Hire community."
        end
        local queued, nextFree = H.Contracts:QueueInfo()
        local active = H.Contracts:Active()
        if active then
            self.queueInfo:SetText(("Active: %s with %s. %d queued%s."):format(H.DungeonName(active.dungeon),
                H.Short(active.organizer), queued, nextFree and (", free ~" .. H.Clock(nextFree)) or ""))
        else
            self.queueInfo:SetText(T.Colorize("No active contract. Accepted bookings start here.", "dim"))
        end
    end

    function page:Refresh()
        local isHealer = H:IsHealerClass()
        self.empty:SetShown(not isHealer)
        self.body:SetShown(isHealer)
        if not isHealer then return end
        local post = Post()
        if not post.spec then post.spec = (H.SPECS[H.myClass] or { "Healer" })[1] end
        self.status:Select(post.status or "available")
        self.spec:SetValue(post.spec)
        self.ml:SetChecked(post.mlRequired)
        if not self.tagline:HasFocus() then self.tagline:SetValue(post.tagline or "") end
        self.taglineWarn:SetText(H.HasRMT(post.tagline) and H.RMT_WARNING or "")
        self.offers:SetData(H.DUNGEONS)
        self:RefreshAdvert()
    end

    return page
end

H.UI:RegisterPage("post", { label = "My Post", tab = true, order = 2, build = Build })
