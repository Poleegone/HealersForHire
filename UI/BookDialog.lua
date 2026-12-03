-- Healers for Hire: the Book dialog and the wishlist editor.
--
-- Wishlists take items three ways: shift-click an item link anywhere while the
-- wishlist box has focus (bags, chat, NeedRoll, the Adventure Guide), drag an item
-- from the bags onto the box, or paste links / "item:12345". Right-click removes.
local _, H = ...

local T, W = H.Theme, H.Widgets

local BookDialog = {}
H.BookDialog = BookDialog

--------------------------------------------------------------------------------
-- Wishlist editor (reused by the Contracts page)
--------------------------------------------------------------------------------

local activeEditor

local function CaptureLink(link)
    if activeEditor and activeEditor.box:HasFocus() and type(link) == "string" then
        for _, id in ipairs(H.Wishlist.ItemIDs(link)) do activeEditor:Add(id) end
    end
end

if ChatEdit_InsertLink then hooksecurefunc("ChatEdit_InsertLink", CaptureLink) end
if ChatFrameUtil and ChatFrameUtil.InsertLink then hooksecurefunc(ChatFrameUtil, "InsertLink", CaptureLink) end

function H.WishEditor(parent, width)
    local e = CreateFrame("Frame", nil, parent)
    e:SetSize(width, 64)
    e.items = {}
    e.slots = {}
    e.others = {}      -- [itemID] = { names } wished by others
    e.box = W.EditBox(e, width, 26, "Click here, then shift-click or drag items (or paste links)", 2000)
    e.box:SetPoint("TOPLEFT")
    e.box.onChange = function(text, user)
        if not user then return end
        local ids = H.Wishlist.ItemIDs(text)
        if #ids > 0 then
            for _, id in ipairs(ids) do e:Add(id) end
            e.box:SetValue("")
        end
    end
    e.box:SetScript("OnEditFocusGained", function(self)
        activeEditor = e
        T.SetBorderColor(self, "accent")
        self.placeholder:Hide()
    end)
    local function Drop()
        local kind, id, link = GetCursorInfo()
        if kind == "item" then
            e:Add(tonumber(id) or H.Wishlist.ItemID(link))
            ClearCursor()
        end
    end
    e.box:SetScript("OnReceiveDrag", Drop)
    e.box:SetScript("OnMouseUp", function(self)
        if GetCursorInfo() then Drop() else self:SetFocus() end
    end)
    e.grid = CreateFrame("Frame", nil, e)
    e.grid:SetPoint("TOPLEFT", e.box, "BOTTOMLEFT", 0, -6)
    e.grid:SetPoint("BOTTOMRIGHT")
    e.grid:EnableMouse(true)
    e.grid:SetScript("OnReceiveDrag", Drop)
    e.grid:SetScript("OnMouseUp", Drop)
    e.hint = T.Text(e.grid, 11, "faint")
    e.hint:SetPoint("TOPLEFT", 2, -6)
    e.hint:SetText("No items yet. Right-click an item to remove it.")

    function e:Add(id)
        id = tonumber(id)
        if not id or id <= 0 then return end
        for _, existing in ipairs(self.items) do if existing == id then return end end
        table.insert(self.items, id)
        self:Paint()
        if self.onChange then self.onChange(self.items) end
    end

    function e:Remove(id)
        for i, existing in ipairs(self.items) do
            if existing == id then table.remove(self.items, i) break end
        end
        self:Paint()
        if self.onChange then self.onChange(self.items) end
    end

    function e:SetItems(list)
        self.items = H.CopyList(list)
        self:Paint()
    end

    function e:GetItems() return H.CopyList(self.items) end

    function e:SetOthers(map)
        self.others = map or {}
        self:Paint()
    end

    function e:Paint()
        local perRow = math.max(1, math.floor(width / 32))
        for i, id in ipairs(self.items) do
            local s = self.slots[i]
            if not s then
                s = W.ItemSlot(self.grid, 28)
                s.onRemove = function(itemID) e:Remove(itemID) end
                self.slots[i] = s
            end
            s:ClearAllPoints()
            s:SetPoint("TOPLEFT", ((i - 1) % perRow) * 32, -math.floor((i - 1) / perRow) * 32)
            local others = self.others[id]
            s:SetItem(id, others and "contested" or "mine")
            s.extra = others and ("Also wished by " .. table.concat(others, ", ") .. ": you'll Need-roll against them.")
                or "Right-click to remove."
            s:Show()
        end
        for i = #self.items + 1, #self.slots do self.slots[i]:Hide() end
        self.hint:SetShown(#self.items == 0)
        -- Grow to fit every row of items, so nothing below is covered.
        local rows = math.max(1, math.ceil(#self.items / perRow))
        local height = 32 + rows * 32
        if height ~= self:GetHeight() then
            self:SetHeight(height)
            if self.onResize then self.onResize(height) end
        end
    end

    e:SetScript("OnHide", function() if activeEditor == e then activeEditor = nil end end)
    return e
end

-- Items others already wish for on a healer's open contracts: [itemID] = { names }
local function OthersWishes(listing, dungeon)
    local map = {}
    for _, wl in ipairs(listing and listing.wishlists or {}) do
        if not dungeon or wl.dungeon == dungeon then
            for _, m in ipairs(wl.members) do
                if not H.SameName(m.name, H.me) then
                    for _, id in ipairs(m.wish) do
                        map[id] = map[id] or {}
                        table.insert(map[id], H.Short(m.name))
                    end
                end
            end
        end
    end
    return map
end
BookDialog.OthersWishes = OthersWishes

--------------------------------------------------------------------------------
-- The Book dialog
--------------------------------------------------------------------------------

local dialog

local SPLITS = {
    { key = "self", label = "I'll cover it" },
    { key = "even", label = "Split evenly" },
    { key = "custom", label = "Custom shares" },
}

local function Build()
    local d = CreateFrame("Frame", "HealersForHireBook", UIParent)
    d:SetSize(540, 600)
    d:SetPoint("CENTER", 0, 20)
    d:SetFrameStrata("DIALOG")
    d:SetToplevel(true)
    d:EnableMouse(true)
    d:SetMovable(true)
    d:RegisterForDrag("LeftButton")
    d:SetScript("OnDragStart", d.StartMoving)
    d:SetScript("OnDragStop", d.StopMovingOrSizing)
    d:SetClampedToScreen(true)
    T.Skin(d, "bg")
    table.insert(UISpecialFrames, "HealersForHireBook")

    d.title = T.Text(d, 15, "accent")
    d.title:SetPoint("TOPLEFT", 18, -16)
    local close = W.Button(d, "x", "ghost", 24, 24, function() d:Hide() end)
    close:SetPoint("TOPRIGHT", -10, -10)

    local y = -50
    local function Label(text, yy)
        local fs = W.Header(d, text)
        fs:SetPoint("TOPLEFT", 18, yy)
        return fs
    end

    Label("Dungeon", y)
    d.dungeon = W.Dropdown(d, 300, function()
        local items = {}
        for key in pairs(d.listing and d.listing.offers or {}) do
            local dg = H.Dungeon(key)
            if dg then items[#items + 1] = { key = key, label = dg.name, order = dg.order } end
        end
        table.sort(items, function(a, b) return a.order < b.order end)
        return items
    end, function() d:Update() end, "Choose a dungeon")
    d.dungeon:SetPoint("TOPLEFT", 18, y - 16)

    d.qtyLabel = T.Text(d, 12, "dim")
    d.qtyLabel:SetPoint("LEFT", d.dungeon, "RIGHT", 14, 0)
    d.qty = W.EditBox(d, 60, 24, "1", 6)
    d.qty:SetPoint("LEFT", d.qtyLabel, "RIGHT", 8, 0)
    d.qty.onChange = function() d:Update() end

    y = y - 52
    d.price = T.Text(d, 12, "text")
    d.price:SetPoint("TOPLEFT", 18, y)
    d.price:SetWidth(500)
    d.price:SetWordWrap(true)

    y = y - 34
    Label("Who pays? (upfront, before the run)", y)
    d.split = W.Segmented(d, SPLITS, function() d:Update() end, 120, 24)
    d.split:SetPoint("TOPLEFT", 18, y - 16)

    y = y - 50
    d.contributorRows = {}
    for i = 1, 4 do
        local row = CreateFrame("Frame", nil, d)
        row:SetSize(500, 24)
        row:SetPoint("TOPLEFT", 18, y - (i - 1) * 28)
        row.name = T.Text(row, 12, "text")
        row.name:SetPoint("LEFT")
        row.name:SetWidth(200)
        row.share = W.EditBox(row, 90, 22, "gold", 10)
        row.share:SetPoint("LEFT", 210, 0)
        row.share.onChange = function(_, user) if user then d:Update(true) end end
        row.remove = W.Button(row, "Remove", "ghost", 70, 22, function()
            table.remove(d.contributors, i)
            d:Update()
        end)
        row.remove:SetPoint("LEFT", row.share, "RIGHT", 8, 0)
        d.contributorRows[i] = row
    end
    d.addBox = W.EditBox(d, 160, 24, "Add player by name", 40)
    d.addButton = W.Button(d, "Add", "ghost", 60, 24, function()
        d:AddContributor(d.addBox:GetText())
        d.addBox:SetValue("")
    end)
    d.addBox.onEnter = function(text)
        d:AddContributor(text)
        d.addBox:SetValue("")
    end
    d.addParty = W.Button(d, "Add my party", "ghost", 110, 24, function()
        for _, m in ipairs(H:GroupMembers()) do d:AddContributor(m.name) end
    end)
    d.shares = T.Text(d, 11, "dim")
    d.shares:SetWidth(500)
    d.shares:SetWordWrap(true)

    d.wishLabel = W.Header(d, "Your wishlist (everyone on the run sees it)")
    d.wish = H.WishEditor(d, 504)
    d.wish.onResize = function() d:Update(true) end
    d.noteLabel = W.Header(d, "Note to the healer")
    d.note = W.EditBox(d, 504, 24, "Optional, e.g. 'we have a tank, need a healer at 20:30'", 120)

    d.error = T.Text(d, 11, "danger")
    d.error:SetPoint("BOTTOMLEFT", 18, 22)
    d.error:SetWidth(260) -- ends before the Cancel / Send buttons
    d.error:SetWordWrap(true)
    d.send = W.Button(d, "Send request", "primary", 130, 28, function() d:Send() end)
    d.send:SetPoint("BOTTOMRIGHT", -18, 16)
    d.cancel = W.Button(d, "Cancel", "ghost", 90, 28, function() d:Hide() end)
    d.cancel:SetPoint("RIGHT", d.send, "LEFT", -8, 0)

    function d:AddContributor(name)
        name = H.NormalizeInputName(name or "") or H.FullName(name)
        if not name or H.SameName(name, H.me) or (self.listing and H.SameName(name, self.listing.name)) then return end
        for _, c in ipairs(self.contributors) do if H.SameName(c.name, name) then return end end
        if #self.contributors >= 4 then return end
        table.insert(self.contributors, { name = name })
        if self.split.value == "self" then self.split:Select("even") end
        self:Update()
    end

    -- Recomputes price, total and shares and lays out the lower half.
    function d:Update(keepShares)
        local listing = self.listing
        local key = self.dungeon.value
        local offer = listing and key and listing.offers[key]
        local unit = offer and offer.unit or "run"
        self.qtyLabel:SetShown(unit ~= "run")
        self.qty:SetShown(unit ~= "run")
        if unit == "hour" then self.qtyLabel:SetText("Hours")
        elseif unit == "boss" then self.qtyLabel:SetText("Bosses")
        elseif unit == "offer" then self.qtyLabel:SetText("Your offer (gold)") end

        local total
        if offer then
            local qtyText = self.qty:GetText()
            if unit == "offer" then
                total = H.Contracts.Total(offer, key, 1, H.ParseGold(qtyText))
            else
                total = H.Contracts.Total(offer, key, tonumber(qtyText) or 1)
            end
            local d0 = H.Dungeon(key)
            local priceText = unit == "offer" and "The healer takes offers."
                or (H.FormatGold(offer.price) .. " " .. H.UNIT_BY_KEY[unit].label)
            if unit == "boss" and d0 then priceText = priceText .. (" (up to %d bosses)"):format(d0.bosses) end
            self.price:SetText(priceText .. "    Total: " .. T.Colorize(total and H.FormatGold(total) or "-", "accent")
                .. T.Colorize("  paid upfront", "dim"))
        else
            self.price:SetText(T.Colorize("Choose one of this healer's dungeons.", "dim"))
        end
        self.total = total

        local split = self.split.value or "self"
        local rows = 0
        for i, row in ipairs(self.contributorRows) do
            local c = split ~= "self" and self.contributors[i]
            if c then
                rows = i
                row.name:SetText(H.Short(c.name))
                row.share:SetShown(split == "custom")
                if split == "custom" and not keepShares then row.share:SetValue(c.share and H.FormatGold(c.share) or "") end
                if split == "custom" then c.share = H.ParseGold(row.share:GetText()) or 0 end
                row:Show()
            else
                row:Hide()
            end
        end
        local baseY = -186 - rows * 28
        local showAdd = split ~= "self"
        self.addBox:SetShown(showAdd)
        self.addButton:SetShown(showAdd)
        self.addParty:SetShown(showAdd)
        if showAdd then
            self.addBox:ClearAllPoints()
            self.addBox:SetPoint("TOPLEFT", 18, baseY)
            self.addButton:SetPoint("LEFT", self.addBox, "RIGHT", 6, 0)
            self.addParty:SetPoint("LEFT", self.addButton, "RIGHT", 6, 0)
            baseY = baseY - 30
        end
        -- Shares summary
        local summary = ""
        if total then
            local organizerShare, shares = H.Contracts.Shares(total, #self.contributors > 0 and split or "self",
                split == "self" and {} or self.contributors)
            if organizerShare then
                local parts = { "You " .. H.FormatGold(organizerShare) }
                if split ~= "self" then
                    for i, c in ipairs(self.contributors) do parts[#parts + 1] = H.Short(c.name) .. " " .. H.FormatGold(shares[i] or 0) end
                end
                summary = table.concat(parts, "   ")
                if split ~= "self" and #self.contributors > 0 then
                    summary = summary .. T.Colorize("\nPlayers you add get a chip-in card. If they decline or don't have the addon, their share falls back to you.", "faint")
                end
            else
                summary = T.Colorize("The custom shares add up to more than the total.", "danger")
            end
        end
        self.shares:SetText(summary)
        self.shares:ClearAllPoints()
        self.shares:SetPoint("TOPLEFT", 18, baseY)
        baseY = baseY - math.max(16, self.shares:GetStringHeight() or 16) - 12

        self.wishLabel:ClearAllPoints()
        self.wishLabel:SetPoint("TOPLEFT", 18, baseY)
        self.wish:ClearAllPoints()
        self.wish:SetPoint("TOPLEFT", 18, baseY - 16)
        self.wish:SetOthers(OthersWishes(listing, key))
        local noteY = baseY - 16 - (self.wish:GetHeight() or 64) - 12
        self.noteLabel:ClearAllPoints()
        self.noteLabel:SetPoint("TOPLEFT", 18, noteY)
        self.note:ClearAllPoints()
        self.note:SetPoint("TOPLEFT", 18, noteY - 16)
        self:SetHeight(math.max(480, -(noteY - 16) + 90))

        local problem
        if not offer then problem = "Choose a dungeon."
        elseif not total then problem = unit == "offer" and "Enter your offer." or "Check the amount."
        elseif listing.status == "away" then problem = "This healer is away."
        elseif H.HasRMT(self.note:GetText()) then problem = H.RMT_WARNING end
        self.error:SetText(problem or "")
        self.send:SetActive(problem == nil)
    end

    function d:Send()
        local contributors = {}
        if (self.split.value or "self") ~= "self" then
            for _, c in ipairs(self.contributors) do contributors[#contributors + 1] = { name = c.name, share = c.share } end
        end
        local unit = self.listing.offers[self.dungeon.value].unit
        local c, err = H.Contracts:Book({
            healer = self.listing.name, dungeon = self.dungeon.value,
            qty = tonumber(self.qty:GetText()) or 1,
            offer = unit == "offer" and H.ParseGold(self.qty:GetText()) or 0,
            split = self.split.value or "self", contributors = contributors,
            wish = self.wish:GetItems(), note = self.note:GetText(),
        })
        if not c then
            self.error:SetText(err or "Couldn't send.")
            return
        end
        self:Hide()
        H.Print(("Booking request sent to %s."):format(H.Short(self.listing.name)))
        H.UI:Open("contracts", c.id)
    end

    d:Hide()
    return d
end

function BookDialog:Open(listing)
    if not listing then return end
    dialog = dialog or Build()
    dialog.listing = listing
    dialog.contributors = {}
    dialog.title:SetText("Book " .. H.Short(listing.name))
    local firstKey, firstOrder
    for key in pairs(listing.offers or {}) do
        local dg = H.Dungeon(key)
        if dg and (not firstOrder or dg.order < firstOrder) then firstKey, firstOrder = key, dg.order end
    end
    local browse = H.UI.pages.browse and H.UI.pages.browse.frame
    local preferred = browse and browse.filters and browse.filters.dungeon
    if preferred and listing.offers[preferred] then firstKey = preferred end
    dialog.dungeon:SetValue(firstKey)
    dialog.qty:SetValue("")
    dialog.split:Select("self")
    dialog.wish:SetItems({})
    dialog.note:SetValue("")
    dialog:Update()
    dialog:Show()
end

--------------------------------------------------------------------------------
-- Edit my wishlist on an existing contract
--------------------------------------------------------------------------------

local editor

function BookDialog:EditWishlist(contract)
    if not editor then
        editor = CreateFrame("Frame", "HealersForHireWishlist", UIParent)
        editor:SetSize(500, 230)
        editor:SetPoint("CENTER", 0, 60)
        editor:SetFrameStrata("DIALOG")
        editor:EnableMouse(true)
        T.Skin(editor, "bg")
        table.insert(UISpecialFrames, "HealersForHireWishlist")
        editor.title = T.Text(editor, 14, "accent")
        editor.title:SetPoint("TOPLEFT", 16, -14)
        editor.wish = H.WishEditor(editor, 468)
        editor.wish:SetPoint("TOPLEFT", 16, -44)
        editor.wish.onResize = function(h) editor:SetHeight(44 + h + 56) end
        editor.save = W.Button(editor, "Save", "primary", 100, 26, function()
            H.Contracts:SetWishlist(editor.contractId, editor.wish:GetItems())
            editor:Hide()
        end)
        editor.save:SetPoint("BOTTOMRIGHT", -16, 14)
        local cancel = W.Button(editor, "Cancel", "ghost", 90, 26, function() editor:Hide() end)
        cancel:SetPoint("RIGHT", editor.save, "LEFT", -8, 0)
    end
    editor.contractId = contract.id
    editor.title:SetText("My wishlist - " .. H.DungeonName(contract.dungeon))
    local me = H.Contracts:Member(contract, H.me)
    editor.wish:SetItems(me and me.wish or {})
    local others = {}
    for _, m in ipairs(H.Contracts:MemberList(contract)) do
        if not H.SameName(m.name, H.me) then
            for _, id in ipairs(m.wish or {}) do
                others[id] = others[id] or {}
                table.insert(others[id], H.Short(m.name))
            end
        end
    end
    editor.wish:SetOthers(others)
    editor:SetHeight(44 + (editor.wish:GetHeight() or 64) + 56)
    editor:Show()
end
