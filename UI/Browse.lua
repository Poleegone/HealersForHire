-- Healers for Hire: Browse. Filters on top, healers on the left, details on the right.
--
-- Layout fits at the window's minimum size (UI.MIN_W x UI.MIN_H): text that shares a
-- line with something else is anchored to it and truncates instead of overlapping,
-- and the detail pane scrolls.
local _, H = ...

local T, W = H.Theme, H.Widgets

local SORTS = {
    { key = "recommended", label = "Recommended" },
    { key = "price", label = "Lowest price" },
    { key = "rating", label = "Best rated" },
    { key = "newest", label = "Newest" },
}

local SOURCE_LABEL = { community = "#listings", Services = "Services", LookingForGroup = "LookingForGroup",
    guild = "guild", channel = "chat" }

local LIST_WIDTH = 340
local BUTTON_BAR = 54 -- height kept free at the bottom of the detail pane for its buttons

local function DungeonItems(includeAll)
    local items = {}
    if includeAll then items[1] = { key = "", label = "All dungeons" } end
    for _, d in ipairs(H.DUNGEONS) do
        items[#items + 1] = { key = d.key, label = ("%s (%d-%d)"):format(d.name, d.min, d.max) }
    end
    return items
end

local function PriceChips(listing, max)
    local list = {}
    for key, offer in pairs(listing.offers or {}) do
        local d = H.Dungeon(key)
        if d then list[#list + 1] = { order = d.order, text = d.short .. " " .. H.FormatPrice(offer.price, offer.unit) } end
    end
    table.sort(list, function(a, b) return a.order < b.order end)
    local parts = {}
    for i = 1, math.min(#list, max or 3) do parts[i] = list[i].text end
    local text = table.concat(parts, "  -  ")
    if #list > (max or 3) then text = text .. ("  +%d"):format(#list - (max or 3)) end
    return text
end

local function StatusText(listing, short)
    local status = listing.status or (listing.detailsAt and "available") or nil
    if not status then return T.Colorize("Advert only", "dim") end
    local s = T.STATUS[status] or T.STATUS.available
    local text = T.Colorize(s[1], s[2])
    if status == "busy" and listing.nextFree then
        text = text .. T.Colorize((short and " ~" or " - next ~") .. H.Clock(listing.nextFree), "dim")
    end
    return text
end

local function RatingText(name)
    local stats = H.Ratings:Stats(name)
    local text = T.Colorize("+" .. stats.up, "success") .. T.Colorize(" / ", "dim") .. T.Colorize("-" .. stats.down, "danger")
    if stats.violations > 0 then text = text .. T.Colorize(("  %d pact"):format(stats.violations), "danger") end
    return text
end

local function Whisper(name)
    local send = (ChatFrameUtil and ChatFrameUtil.SendTell) or ChatFrame_SendTell
    if send then pcall(send, H.Short(name)) end
end

local function Build(parent)
    local page = CreateFrame("Frame", nil, parent)
    page.filters = { sort = "recommended" }

    ------------------------------------------------------------------ filters
    local bar = CreateFrame("Frame", nil, page)
    bar:SetPoint("TOPLEFT")
    bar:SetPoint("TOPRIGHT")
    bar:SetHeight(26)

    page.dungeon = W.Dropdown(bar, 180, function() return DungeonItems(true) end, function(key)
        page.filters.dungeon = key ~= "" and key or nil
        page:Refresh()
    end, "All dungeons")
    page.dungeon:SetPoint("LEFT")

    page.maxPrice = W.EditBox(bar, 80, 24, "Max gold", 8)
    page.maxPrice:SetPoint("LEFT", page.dungeon, "RIGHT", 8, 0)
    page.maxPrice.onChange = function(text)
        page.filters.maxPrice = H.ParseGold(text)
        page:Refresh()
    end

    page.search = W.EditBox(bar, 140, 24, "Search", 40)
    page.search:SetPoint("LEFT", page.maxPrice, "RIGHT", 8, 0)
    page.search.onChange = function(text)
        page.filters.search = H.Clean(text, 40)
        page:Refresh()
    end

    -- Each toggle starts where the previous toggle's label ends.
    local function Toggle(label, field, previous)
        local c = W.Check(bar, label, function(v)
            page.filters[field] = v or nil
            page:Refresh()
        end)
        if previous.label then c:SetPoint("LEFT", previous.label, "RIGHT", 16, 0)
        else c:SetPoint("LEFT", previous, "RIGHT", 14, 0) end
        return c
    end
    page.online = Toggle("Online", "onlineOnly", page.search)
    page.available = Toggle("Available", "availableOnly", page.online)
    page.favorites = Toggle("Favorites", "favoritesOnly", page.available)

    page.sort = W.Dropdown(bar, 140, function() return SORTS end, function(key)
        page.filters.sort = key
        page:Refresh()
    end)
    page.sort:SetPoint("RIGHT")
    page.sort:SetValue("recommended")

    ------------------------------------------------------------------ list
    local listBox = CreateFrame("Frame", nil, page)
    listBox:SetPoint("TOPLEFT", 0, -36)
    listBox:SetPoint("BOTTOMLEFT")
    listBox:SetWidth(LIST_WIDTH)
    T.Skin(listBox, "surface")

    page.list = W.List(listBox, 54, function(row)
        row.hl = row:CreateTexture(nil, "BACKGROUND")
        row.hl:SetAllPoints()
        row.hl:SetColorTexture(T.Color("hover"))
        row.hl:Hide()
        row.sel = row:CreateTexture(nil, "ARTWORK")
        row.sel:SetPoint("TOPLEFT")
        row.sel:SetPoint("BOTTOMLEFT")
        row.sel:SetWidth(3)
        row.sel:SetColorTexture(T.Color("accent"))
        row.dot = W.Dot(row, 8)
        row.dot:SetPoint("TOPLEFT", 12, -13)
        row.star = row:CreateTexture(nil, "ARTWORK")
        row.star:SetSize(12, 12)
        row.star:SetTexture(T.STAR)
        row.star:SetPoint("LEFT", row.dot, "RIGHT", 6, 0)
        -- Line 1: name and spec (truncates) | rating (fixed width, right)
        row.rating = T.Text(row, 11, "text")
        row.rating:SetPoint("TOPRIGHT", -10, -10)
        row.rating:SetWidth(100)
        row.rating:SetJustifyH("RIGHT")
        row.name = T.Text(row, 13, "text")
        row.name:SetPoint("LEFT", row.star, "RIGHT", 4, 0)
        row.name:SetPoint("RIGHT", row.rating, "LEFT", -8, 0)
        -- Line 2: prices (truncates) | status (fixed width, right)
        row.status = T.Text(row, 11, "text")
        row.status:SetPoint("TOPRIGHT", -10, -31)
        row.status:SetWidth(110)
        row.status:SetJustifyH("RIGHT")
        row.prices = T.Text(row, 11, "dim")
        row.prices:SetPoint("TOPLEFT", 12, -31)
        row.prices:SetPoint("RIGHT", row.status, "LEFT", -8, 0)
        local line = T.Divider(row)
        line:SetPoint("BOTTOMLEFT", 8, 0)
        line:SetPoint("BOTTOMRIGHT", -8, 0)
        row:SetScript("OnEnter", function(self) self.hl:Show() end)
        row:SetScript("OnLeave", function(self) self.hl:Hide() end)
        row:SetScript("OnClick", function(self)
            page.selected = self.listing.key
            H.Market:RequestDetails(self.listing.name)
            page:Refresh()
        end)
    end, function(row, listing)
        row.listing = listing
        row.sel:SetShown(page.selected == listing.key)
        row.dot:SetState(H.Market:IsOnline(listing.name))
        row.star:SetShown(H:IsFavorite(listing.name))
        local spec = ("%s%s"):format(listing.spec or "", listing.level and (" " .. listing.level) or "")
        row.name:SetText(H.ClassColored(H.Short(listing.name), listing.classFile)
            .. (listing.isMine and T.Colorize(" (you)", "faint") or "") .. "  " .. T.Colorize(spec, "dim"))
        row.rating:SetText(RatingText(listing.name))
        row.prices:SetText(PriceChips(listing, 3))
        row.status:SetText(StatusText(listing, true))
    end)
    page.list:SetPoint("TOPLEFT", 1, -1)
    page.list:SetPoint("BOTTOMRIGHT", -1, 1)

    page.empty = W.Empty(listBox, "No healers listed yet",
        "Healers appear here when they advertise in the Healers for Hire community, Services or LookingForGroup.")
    page.empty:SetPoint("CENTER")
    page.empty:SetWidth(LIST_WIDTH - 40)
    page.empty.body:SetWidth(LIST_WIDTH - 40)

    ------------------------------------------------------------------ detail
    local detail = CreateFrame("Frame", nil, page)
    detail:SetPoint("TOPLEFT", listBox, "TOPRIGHT", 12, 0)
    detail:SetPoint("BOTTOMRIGHT")
    T.Skin(detail, "surface")
    page.detail = detail

    local area = W.ScrollArea(detail)
    area:SetPoint("TOPLEFT", 1, -1)
    area:SetPoint("BOTTOMRIGHT", -1, BUTTON_BAR)
    local canvas = area.canvas
    local buttonLine = T.Divider(detail)
    buttonLine:SetPoint("BOTTOMLEFT", 8, BUTTON_BAR)
    buttonLine:SetPoint("BOTTOMRIGHT", -8, BUTTON_BAR)

    detail.lines, detail.slots, detail.used, detail.slotsUsed = {}, {}, 0, 0

    detail.placeholder = W.Empty(detail, "Pick a healer", "Their prices, queue, loot rule and current wishlists show here.")
    detail.placeholder:SetPoint("CENTER")

    local function Line(size, color)
        detail.used = detail.used + 1
        local fs = detail.lines[detail.used]
        if not fs then
            fs = T.Text(canvas, size, color)
            detail.lines[detail.used] = fs
        end
        fs:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", size or 12, "")
        fs:SetTextColor(T.Color(color or "text"))
        fs:SetWordWrap(true)
        fs:ClearAllPoints()
        fs:Show()
        return fs
    end

    local function Slot()
        detail.slotsUsed = detail.slotsUsed + 1
        local s = detail.slots[detail.slotsUsed]
        if not s then
            s = W.ItemSlot(canvas, 26)
            detail.slots[detail.slotsUsed] = s
        end
        s:ClearAllPoints()
        s:Show()
        return s
    end

    -- Buttons: Block and NeedRoll on the left, Favorite / Whisper / Book on the right.
    detail.book = W.Button(detail, "Book", "primary", 110, 28, function()
        local listing = page.selectedListing
        if not listing then return end
        if listing.isMine then H.UI:Open("post") else H.BookDialog:Open(listing) end
    end)
    detail.book:SetPoint("BOTTOMRIGHT", -14, 13)
    detail.whisper = W.Button(detail, "Whisper", "ghost", 84, 28, function()
        if page.selectedListing then Whisper(page.selectedListing.name) end
    end)
    detail.whisper:SetPoint("RIGHT", detail.book, "LEFT", -8, 0)
    detail.favorite = W.Button(detail, "Favorite", "ghost", 84, 28, function()
        if page.selectedListing then H:ToggleFavorite(page.selectedListing.name) end
    end)
    detail.favorite:SetPoint("RIGHT", detail.whisper, "LEFT", -8, 0)
    detail.block = W.Button(detail, "Block", "danger", 64, 28, function()
        local listing = page.selectedListing
        if not listing then return end
        H.UI:Confirm(("Block %s? They disappear from your lists and their requests are ignored."):format(H.Short(listing.name)),
            function()
                H:Block(listing.name, "blocked from Browse")
                page.selected = nil
                page:Refresh()
            end, "Block")
    end)
    detail.block:SetPoint("BOTTOMLEFT", 14, 13)
    detail.needroll = W.Button(detail, "Loot in NeedRoll", "ghost", 112, 28, function()
        local listing = page.selectedListing
        local key = page.filters.dungeon
        if not key and listing then for k in pairs(listing.offers or {}) do key = k break end end
        if key and NeedRoll_ShowLoot and not NeedRoll_ShowLoot(H.DungeonName(key)) then
            H.Print("NeedRoll doesn't know " .. H.DungeonName(key) .. ".")
        end
    end)
    detail.needroll:SetPoint("LEFT", detail.block, "RIGHT", 8, 0)
    detail.needroll.tooltip = "Opens the dungeon's loot list in NeedRoll, so you can shift-click items into your wishlist."

    function page:ShowDetail(listing)
        detail.used, detail.slotsUsed = 0, 0
        for _, fs in ipairs(detail.lines) do fs:Hide() end
        for _, s in ipairs(detail.slots) do s:Hide() end
        local hasListing = listing ~= nil
        detail.placeholder:SetShown(not hasListing)
        area:SetShown(hasListing)
        for _, b in ipairs({ detail.book, detail.whisper, detail.favorite, detail.block }) do b:SetShown(hasListing) end
        detail.needroll:SetShown(hasListing and NeedRoll_ShowLoot ~= nil)
        if not listing then return end
        if page.shownKey ~= listing.key then
            page.shownKey = listing.key
            area:ResetScroll()
        end

        local width = (detail:GetWidth() or 460) - 32
        local y = -14
        local function Place(fs, gap)
            fs:SetPoint("TOPLEFT", 14, y)
            fs:SetWidth(width)
            y = y - (fs:GetStringHeight() or 14) - (gap or 6)
        end

        local name = Line(16, "text")
        name:SetText(H.ClassColored(H.Short(listing.name), listing.classFile) .. "  " ..
            T.Colorize(("%s %s %s"):format(listing.spec or "", H.ClassName(listing.classFile), listing.level or ""), "dim"))
        Place(name, 4)

        local stats = H.Ratings:Stats(listing.name)
        local meta = Line(12, "text")
        meta:SetText(table.concat({ StatusText(listing), RatingText(listing.name),
            T.Colorize(("%d runs (unverified)"):format(stats.runs), "dim") }, T.Colorize("   |   ", "faint")))
        Place(meta, 4)

        local sources = {}
        for source in pairs(listing.sources or {}) do sources[#sources + 1] = SOURCE_LABEL[source] or source end
        table.sort(sources)
        local seen = Line(11, "dim")
        if listing.isMine then
            seen:SetText("This is your own listing, built from My Post, as other players see it.")
        else
            seen:SetText(("Seen in %s, %s%s"):format(table.concat(sources, ", "), H.Ago(listing.lastAd),
                listing.detailsAt and "" or " - asking for details..."))
        end
        Place(seen, 10)

        if listing.tagline and listing.tagline ~= "" then
            local tag = Line(12, "text")
            tag:SetText('"' .. listing.tagline .. '"')
            Place(tag, 10)
        end

        local function Section(text)
            local h = Line(11, "dim")
            h:SetText(text:upper())
            Place(h, 6)
        end

        Section("Prices")
        local offers = {}
        for key, offer in pairs(listing.offers or {}) do
            local d = H.Dungeon(key)
            if d then offers[#offers + 1] = { d = d, offer = offer } end
        end
        table.sort(offers, function(a, b) return a.d.order < b.d.order end)
        for _, o in ipairs(offers) do
            local fs = Line(12, "text")
            local unit = H.UNIT_BY_KEY[o.offer.unit] or H.UNIT_BY_KEY.run
            local price = o.offer.unit == "offer" and "make an offer" or (H.FormatGold(o.offer.price) .. " " .. unit.label)
            local minutes = o.offer.minutes and T.Colorize(("  ~%d min"):format(o.offer.minutes), "faint") or ""
            fs:SetText(("%s  %s%s"):format(o.d.name, T.Colorize(price, "accent"), minutes))
            Place(fs, 3)
        end
        y = y - 8

        Section("Loot")
        local loot = Line(12, "text")
        loot:SetText("The healer wishlists and rolls like buyers. Wishers Need; contested items are rolled between wishers."
            .. (listing.mlRequired and T.Colorize(" Master Loot required.", "warning") or ""))
        Place(loot, 10)

        Section("Queue")
        local queue = Line(12, "text")
        if (listing.status or "available") == "busy" or (listing.queue or 0) > 0 then
            queue:SetText(("%d queued%s"):format(listing.queue or 0,
                listing.nextFree and (", next free ~" .. H.Clock(listing.nextFree)) or ""))
        elseif listing.status == "away" then
            queue:SetText("Away - not taking bookings right now.")
        else
            queue:SetText("Free now.")
        end
        Place(queue, 10)

        if stats.violations > 0 then
            local warn = Line(12, "danger")
            warn:SetText(("%d loot pact record%s - see the Pact Record tab."):format(stats.violations,
                stats.violations == 1 and "" or "s"))
            Place(warn, 10)
        end

        if #(listing.wishlists or {}) > 0 then
            Section("Current wishlists")
            for _, wl in ipairs(listing.wishlists) do
                local head = Line(12, "text")
                local state = T.STATE[wl.state] or { wl.state, "dim" }
                head:SetText(H.DungeonName(wl.dungeon) .. "  " .. T.Colorize(state[1], state[2]))
                Place(head, 4)
                local tally = H.Wishlist.Tally(wl.members)
                for _, m in ipairs(wl.members) do
                    local who = Line(11, "dim")
                    who:SetWordWrap(false)
                    who:SetText(H.Short(m.name))
                    who:SetPoint("TOPLEFT", 14, y - 7)
                    who:SetWidth(90)
                    -- Slots wrap onto extra rows rather than running off the pane.
                    local perRow = math.max(1, math.floor((width - 100) / 30))
                    for i, item in ipairs(m.wish) do
                        local col, rowIndex = (i - 1) % perRow, math.floor((i - 1) / perRow)
                        local s = Slot()
                        s:SetPoint("TOPLEFT", 110 + col * 30, y - rowIndex * 30)
                        s:SetItem(item, tally[item] and tally[item].contested and "contested" or nil)
                        s.extra = tally[item] and tally[item].contested and "Contested - wishers Need-roll for it." or nil
                    end
                    y = y - math.max(1, math.ceil(#m.wish / perRow)) * 30
                end
                y = y - 6
            end
        end
        area:SetContentHeight(-y + 10)

        detail.favorite:SetLabel(H:IsFavorite(listing.name) and "Unfavorite" or "Favorite")
        if listing.isMine then
            -- Your own post: nothing to book or whisper, but a quick way to edit it.
            detail.whisper:Hide()
            detail.favorite:Hide()
            detail.block:Hide()
            detail.book:SetLabel("Edit My Post")
            detail.book:SetActive(true)
            detail.book.tooltip = "This is your own listing, as other players see it (Settings can hide it)."
            return
        end
        detail.book:SetLabel("Book")
        local bookable = listing.status ~= "away" and next(listing.offers or {}) ~= nil
        detail.book:SetActive(bookable)
        detail.book.tooltip = (not listing.detailsAt) and "Details haven't arrived yet; the booking uses the advert's prices." or nil
    end

    function page:Refresh()
        local data = H.Market:Query(self.filters)
        self.list:SetData(data)
        self.empty:SetShown(#data == 0)
        local hasAny = next(H.Market.listings) ~= nil or H.Market:SelfListing() ~= nil
        if hasAny and #data == 0 then
            self.empty:Set("No matches", "No healer fits these filters right now.")
        elseif not hasAny then
            self.empty:Set("No healers listed yet",
                "Healers appear here when they advertise in the Healers for Hire community, Services or LookingForGroup.")
        end
        local selected = self.selected and H.Market:Get(self.selected)
        if not selected or H:IsBlocked(selected.name) then selected = nil end
        self.selectedListing = selected
        self:ShowDetail(selected)
        -- Ask a few healers on screen for details (Market rate-limits this).
        for i = 1, math.min(#data, 4) do
            if not data[i].detailsAt then H.Market:RequestDetails(data[i].name) end
        end
    end

    function page:OnOpen(name)
        if name then
            self.selected = H.Key(name)
            H.Market:RequestDetails(name)
        end
        if H.Community then H.Community:ReadHistory("listings") end
    end

    return page
end

H.UI:RegisterPage("browse", { label = "Browse", tab = true, order = 1, build = Build })
