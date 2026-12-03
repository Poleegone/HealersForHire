-- Healers for Hire: the Loot Pact Record. Players with evidence-backed loot pact
-- records from the community's #ledger, most active first. Records need a healer's
-- receipt behind them, carry no free text, can be answered by the player they're
-- about, are cleared by a hand-back and stop counting after 90 days.
local _, H = ...

local T, W = H.Theme, H.Widgets

local function Build(parent)
    local page = CreateFrame("Frame", nil, parent)

    page.search = W.EditBox(page, 200, 24, "Search a name", 40)
    page.search:SetPoint("TOPLEFT")
    page.search.onChange = function() page:Refresh() end

    local about = T.Text(page, 11, "dim")
    about:SetPoint("LEFT", page.search, "RIGHT", 14, 0)
    about:SetPoint("RIGHT")
    about:SetWordWrap(true)
    if about.SetMaxLines then about:SetMaxLines(2) end
    about:SetText("Only records posted by a run's healer or organizer, about someone named in that healer's receipt, count. "
        .. "Records are unverified, cleared by a hand-back and expire after 90 days.")

    local listBox = CreateFrame("Frame", nil, page)
    listBox:SetPoint("TOPLEFT", 0, -36)
    listBox:SetPoint("BOTTOMLEFT")
    listBox:SetWidth(320)
    T.Skin(listBox, "surface")

    page.list = W.List(listBox, 44, function(row)
        row.hl = row:CreateTexture(nil, "BACKGROUND")
        row.hl:SetAllPoints()
        row.hl:SetColorTexture(T.Color("hover"))
        row.hl:Hide()
        row.sel = row:CreateTexture(nil, "ARTWORK")
        row.sel:SetPoint("TOPLEFT")
        row.sel:SetPoint("BOTTOMLEFT")
        row.sel:SetWidth(3)
        row.sel:SetColorTexture(T.Color("accent"))
        row.name = T.Text(row, 13, "text")
        row.count = T.Text(row, 16, "danger")
        row.count:SetPoint("RIGHT", -14, 0)
        row.count:SetWidth(40)
        row.count:SetJustifyH("RIGHT")
        row.name:SetPoint("TOPLEFT", 12, -7)
        row.name:SetPoint("RIGHT", row.count, "LEFT", -8, 0)
        row.sub = T.Text(row, 11, "dim")
        row.sub:SetPoint("TOPLEFT", 12, -25)
        row.sub:SetPoint("RIGHT", row.count, "LEFT", -8, 0)
        row:SetScript("OnEnter", function(self) self.hl:Show() end)
        row:SetScript("OnLeave", function(self) self.hl:Hide() end)
        row:SetScript("OnClick", function(self)
            page.selected = H.Key(self.entry.name)
            page:Refresh()
        end)
    end, function(row, entry)
        row.entry = entry
        row.sel:SetShown(page.selected == H.Key(entry.name))
        row.name:SetText(H.Short(entry.name))
        row.sub:SetText(("%d total%s  -  +%d / -%d"):format(entry.total,
            entry.last and (", last " .. H.Ago(entry.last)) or "", entry.up, entry.down))
        row.count:SetText(entry.violations > 0 and tostring(entry.violations) or T.Colorize("0", "dim"))
    end)
    page.list:SetPoint("TOPLEFT", 1, -1)
    page.list:SetPoint("BOTTOMRIGHT", -1, 1)
    page.empty = W.Empty(listBox, "No records", "Nobody has a loot pact record yet. Long may it last.")
    page.empty:SetPoint("CENTER")
    page.empty.body:SetWidth(280)

    local detail = CreateFrame("Frame", nil, page)
    detail:SetPoint("TOPLEFT", listBox, "TOPRIGHT", 12, 0)
    detail:SetPoint("BOTTOMRIGHT")
    T.Skin(detail, "surface")
    detail.lines, detail.buttons = {}, {}
    local area = W.ScrollArea(detail)
    area:SetPoint("TOPLEFT", 1, -1)
    area:SetPoint("BOTTOMRIGHT", -1, 1)
    local canvas = area.canvas
    page.placeholder = W.Empty(detail, "Pick a player", "Their records, replies and recent ratings show here.")
    page.placeholder:SetPoint("CENTER")

    function page:ShowEntry(entry)
        for _, fs in ipairs(detail.lines) do fs:Hide() end
        for _, b in ipairs(detail.buttons) do b:Hide() end
        self.placeholder:SetShown(entry == nil)
        area:SetShown(entry ~= nil)
        if not entry then return end
        if self.shownKey ~= H.Key(entry.name) then
            self.shownKey = H.Key(entry.name)
            area:ResetScroll()
        end
        local width = (detail:GetWidth() or 480) - 32
        local used, usedButtons = 0, 0
        local y = -14
        local function Line(size, color)
            used = used + 1
            local fs = detail.lines[used]
            if not fs then
                fs = T.Text(canvas, size, color)
                detail.lines[used] = fs
            end
            fs:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", size or 12, "")
            fs:SetTextColor(T.Color(color or "text"))
            fs:SetWordWrap(true)
            fs:ClearAllPoints()
            fs:SetPoint("TOPLEFT", 14, y)
            fs:SetWidth(width)
            fs:Show()
            return fs
        end
        local function Advance(fs, gap) y = y - (fs:GetStringHeight() or 14) - (gap or 6) end

        local title = Line(16, "text")
        title:SetText(H.Short(entry.name))
        Advance(title, 4)
        local stats = Line(12, "dim")
        stats:SetText(("%s active record%s, %d total.  Ratings +%d / -%d.  %d runs as healer, %d as buyer (unverified)."):format(
            T.Colorize(entry.violations, entry.violations > 0 and "danger" or "success"), entry.violations == 1 and "" or "s",
            entry.total, entry.up, entry.down, entry.runs, entry.buyerRuns))
        Advance(stats, 14)

        local isMe = H.SameName(entry.name, H.me)
        for _, r in ipairs(entry.records) do
            local status = r.cleared and T.Colorize("handed back", "success") or
                (r.expired and T.Colorize("expired", "faint") or T.Colorize("active", "danger"))
            local line = Line(12, (r.cleared or r.expired) and "dim" or "text")
            line:SetText(("%s  #%s  %s\nTook %s, wishlisted by %s. Posted by %s.  %s"):format(
                date("%b %d", r.at or 0), r.short, r.dungeon or "", H.ItemName(r.item), H.Short(r.wished or "?"),
                H.Short(r.reporter), status))
            Advance(line, 4)
            if r.reply then
                local reply = Line(12, "info")
                reply:SetText(("Reply from %s: %s"):format(H.Short(entry.name), r.reply))
                Advance(reply, 4)
            end
            if isMe and not r.reply then
                usedButtons = usedButtons + 1
                local b = detail.buttons[usedButtons]
                if not b then
                    b = W.Button(canvas, "Reply", "ghost", 70, 22)
                    detail.buttons[usedButtons] = b
                end
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", 14, y)
                b:SetScript("OnClick", function()
                    H.UI:Confirm(("Reply to record #%s (one message to #ledger, everyone can read it):"):format(r.short),
                        function(text) H.Ratings:PostReply(r.short, text) end, "Post reply", true)
                end)
                b:Show()
                y = y - 28
            end
            y = y - 8
        end

        if #entry.notes > 0 then
            local head = Line(11, "dim")
            head:SetText("RECENT RATING NOTES")
            Advance(head, 6)
            for i = 1, math.min(5, #entry.notes) do
                local n = entry.notes[i]
                local fs = Line(12, n.value > 0 and "success" or "danger")
                fs:SetText(("%s %s: %s"):format(n.value > 0 and "+1" or "-1", H.Short(n.rater), n.text))
                Advance(fs, 4)
            end
        end
        area:SetContentHeight(-y + 10)
    end

    function page:Refresh()
        local board = H.Ratings:Board(H.Clean(self.search:GetText() or "", 40))
        self.list:SetData(board)
        self.empty:SetShown(#board == 0)
        local selected
        for _, entry in ipairs(board) do
            if H.Key(entry.name) == self.selected then selected = entry end
        end
        self:ShowEntry(selected)
    end

    function page:OnOpen()
        if H.Community then H.Community:ReadHistory("ledger") end
    end

    return page
end

H.UI:RegisterPage("record", { label = "Pact Record", tab = true, order = 4, tabWidth = 110, build = Build })
