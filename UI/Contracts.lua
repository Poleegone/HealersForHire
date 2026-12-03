-- Healers for Hire: Contracts. Requests, active runs, the queue, my bookings and
-- history on the left; the chosen contract on the right: stepper, ledger,
-- wishlists, loot pact and ratings, with actions for my role.
local _, H = ...

local T, W = H.Theme, H.Widgets
local C -- H.Contracts, resolved at build time

local STEPS = { "requested", "accepted", "ready", "started", "completed" }
local STEP_LABEL = { requested = "Requested", accepted = "Accepted", ready = "Ready", started = "Started", completed = "Completed" }
local STATUS_COLOR = { confirmed = "success", sent = "info", owed = "warning", chipin = "dim", declined = "dim", covered = "dim" }

local function Counterpart(c)
    if c.myRole == "healer" then return "for " .. H.Short(c.organizer) end
    return "with " .. H.Short(c.healer)
end

local function Sections()
    local requests, active, queue, mine, finished = {}, {}, {}, {}, {}
    for _, c in pairs(C:All()) do
        if c.state == "requested" and c.myRole == "healer" then requests[#requests + 1] = c
        elseif c.state == "requested" then mine[#mine + 1] = c
        elseif c.state == "queued" then queue[#queue + 1] = c
        elseif C.OPEN[c.state] then active[#active + 1] = c
        else finished[#finished + 1] = c end
    end
    local function ByTime(a, b) return (a.createdAt or 0) > (b.createdAt or 0) end
    for _, list in ipairs({ requests, active, queue, mine, finished }) do table.sort(list, ByTime) end
    local rows = {}
    local function Add(label, list)
        if #list == 0 then return end
        rows[#rows + 1] = { header = label .. "  " .. T.Colorize(#list, "faint") }
        for _, c in ipairs(list) do rows[#rows + 1] = { contract = c } end
    end
    Add("Requests", requests)
    Add("Active", active)
    Add("Queue", queue)
    Add("My requests", mine)
    Add("Finished", finished)
    -- Older history (already gone from the live list)
    local older = {}
    local live = C:All()
    for i = #H.db.history, 1, -1 do
        local h = H.db.history[i]
        if not live[h.id] and #older < 50 then older[#older + 1] = { history = h } end
    end
    if #older > 0 then
        rows[#rows + 1] = { header = "Recent runs  " .. T.Colorize(#older, "faint") }
        for _, r in ipairs(older) do rows[#rows + 1] = r end
    end
    return rows
end

local function Invite(name)
    local invite = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
    if invite then pcall(invite, H.Short(name)) end
end

local function Whisper(name)
    local send = (ChatFrameUtil and ChatFrameUtil.SendTell) or ChatFrame_SendTell
    if send then pcall(send, H.Short(name)) end
end

local function Build(parent)
    C = H.Contracts
    local page = CreateFrame("Frame", nil, parent)

    ------------------------------------------------------------------ list
    local listBox = CreateFrame("Frame", nil, page)
    listBox:SetPoint("TOPLEFT")
    listBox:SetPoint("BOTTOMLEFT")
    listBox:SetWidth(300)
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
        row.title = T.Text(row, 12, "text")
        row.title:SetPoint("TOPLEFT", 12, -8)
        row.title:SetPoint("RIGHT", -90, 0)
        row.sub = T.Text(row, 11, "dim")
        row.sub:SetPoint("TOPLEFT", 12, -25)
        row.sub:SetPoint("RIGHT", -90, 0)
        row.state = T.Text(row, 11, "text")
        row.state:SetPoint("TOPRIGHT", -10, -8)
        row.state:SetJustifyH("RIGHT")
        row.total = T.Text(row, 11, "dim")
        row.total:SetPoint("TOPRIGHT", -10, -25)
        row.total:SetJustifyH("RIGHT")
        row:SetScript("OnEnter", function(self) if not self.isHeader then self.hl:Show() end end)
        row:SetScript("OnLeave", function(self) self.hl:Hide() end)
        row:SetScript("OnClick", function(self)
            if self.contract then
                page.selected, page.selectedHistory = self.contract.id, nil
                page:Refresh()
            elseif self.history then
                page.selected, page.selectedHistory = nil, self.history
                page:Refresh()
            end
        end)
    end, function(row, data)
        row.isHeader = data.header ~= nil
        row.contract = data.contract
        row.history = data.history
        row.sel:SetShown((data.contract ~= nil and page.selected == data.contract.id)
            or (data.history ~= nil and page.selectedHistory == data.history))
        if data.header then
            row.title:SetText(T.Colorize(data.header:upper(), "dim"))
            row.sub:SetText("")
            row.state:SetText("")
            row.total:SetText("")
            return
        end
        local c = data.contract or data.history
        local state = T.STATE[c.state] or { c.state, "dim" }
        row.title:SetText(H.DungeonName(c.dungeon))
        if data.contract then
            row.sub:SetText(Counterpart(c) .. T.Colorize("  #" .. (c.short or ""), "faint"))
        else
            row.sub:SetText(((c.role == "healer") and ("for " .. H.Short(c.organizer)) or ("with " .. H.Short(c.healer)))
                .. T.Colorize("  " .. date("%b %d", c.at or 0), "faint"))
        end
        row.state:SetText(T.Colorize(state[1], state[2]))
        row.total:SetText(H.FormatGold(c.total or 0))
    end)
    page.list:SetPoint("TOPLEFT", 1, -1)
    page.list:SetPoint("BOTTOMRIGHT", -1, 1)
    page.listEmpty = W.Empty(listBox, "No contracts yet", "Book a healer from Browse, or advertise from My Post.")
    page.listEmpty:SetPoint("CENTER")
    page.listEmpty.body:SetWidth(260)

    ------------------------------------------------------------------ detail (scrollable canvas)
    local detail = CreateFrame("Frame", nil, page)
    detail:SetPoint("TOPLEFT", listBox, "TOPRIGHT", 12, 0)
    detail:SetPoint("BOTTOMRIGHT", 0, 76) -- the action bar (hint line + buttons) sits below
    T.Skin(detail, "surface")
    detail:SetClipsChildren(true)
    detail:EnableMouseWheel(true)
    local canvas = CreateFrame("Frame", nil, detail)
    canvas:SetPoint("TOPLEFT")
    canvas:SetPoint("TOPRIGHT")
    canvas:SetHeight(10)
    detail.scroll = 0
    detail:SetScript("OnMouseWheel", function(self, delta)
        local maxScroll = math.max(0, (page.contentHeight or 0) - (self:GetHeight() or 0))
        self.scroll = math.max(0, math.min(maxScroll, self.scroll - delta * 40))
        canvas:ClearAllPoints()
        canvas:SetPoint("TOPLEFT", 0, self.scroll)
        canvas:SetPoint("TOPRIGHT", 0, self.scroll)
    end)

    page.placeholder = W.Empty(detail, "Pick a contract", "Payments, wishlists and the loot pact for a run show here.")
    page.placeholder:SetPoint("CENTER")

    -- Pools so a refresh reuses widgets.
    local pools = { text = {}, slot = {}, button = {}, bar = {}, edit = {}, dot = {} }
    local used = {}
    local function Reset()
        for kind, list in pairs(pools) do
            for _, w in ipairs(list) do w:Hide() end
            used[kind] = 0
        end
    end
    local function Take(kind, make)
        used[kind] = (used[kind] or 0) + 1
        local w = pools[kind][used[kind]]
        if not w then
            w = make()
            pools[kind][used[kind]] = w
        end
        w:ClearAllPoints()
        w:Show()
        return w
    end
    local function Text(size, color)
        local fs = Take("text", function() return T.Text(canvas, size, color) end)
        fs:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", size or 12, "")
        fs:SetTextColor(T.Color(color or "text"))
        fs:SetWordWrap(true)
        fs:SetWidth(0)
        return fs
    end
    local function Button(label, kind, width, onClick)
        local b = Take("button", function() return W.Button(canvas, "", "ghost", 80, 22) end)
        b.kind = kind or "ghost"
        b:SetSize(width or 80, 22)
        b:SetLabel(label)
        b:SetActive(true)
        b:SetSelected(false)
        b.tooltip = nil
        b:SetScript("OnClick", onClick)
        return b
    end
    local function Slot()
        return Take("slot", function()
            local s = W.ItemSlot(canvas, 26)
            return s
        end)
    end
    local function Edit(placeholder)
        local e = Take("edit", function() return W.EditBox(canvas, 200, 22, "", 80) end)
        e.placeholder:SetText(placeholder or "")
        e.onEnter, e.onChange, e.onCommit = nil, nil, nil
        return e
    end
    local function Bar()
        return Take("bar", function() return W.Progress(canvas, 300, 8) end)
    end
    local function Dot()
        return Take("dot", function()
            local f = CreateFrame("Frame", nil, canvas)
            f:SetSize(10, 10)
            f.dot = W.Dot(f, 10)
            f.dot:SetAllPoints()
            return f
        end)
    end

    ------------------------------------------------------------------ action bar
    local actions = CreateFrame("Frame", nil, page)
    actions:SetPoint("TOPLEFT", detail, "BOTTOMLEFT", 0, -6)
    actions:SetPoint("BOTTOMRIGHT")
    -- The hint gets its own full-width line (up to two lines) above the buttons.
    page.hint = T.Text(actions, 11, "dim")
    page.hint:SetPoint("TOPLEFT", 4, -2)
    page.hint:SetPoint("TOPRIGHT", -4, -2)
    page.hint:SetWordWrap(true)
    if page.hint.SetMaxLines then page.hint:SetMaxLines(2) end
    page.actionButtons = {}
    for i = 1, 4 do
        local b = W.Button(actions, "", i == 1 and "primary" or "ghost", 124, 28)
        if i == 1 then b:SetPoint("BOTTOMRIGHT") else b:SetPoint("RIGHT", page.actionButtons[i - 1], "LEFT", -8, 0) end
        page.actionButtons[i] = b
    end

    local function SetActions(list, hint)
        for i, b in ipairs(page.actionButtons) do
            local spec = list[i]
            if spec then
                b.kind = spec.kind or (i == 1 and "primary" or "ghost")
                b:SetLabel(spec.label)
                b:SetScript("OnClick", spec.fn)
                b:SetActive(spec.enabled ~= false)
                b.tooltip = spec.tooltip
                b:Show()
            else
                b:Hide()
            end
        end
        page.hint:SetText(hint or "")
    end

    ------------------------------------------------------------------ detail rendering
    function page:ShowContract(c)
        Reset()
        self.placeholder:SetShown(c == nil)
        if not c then
            SetActions({})
            self.contentHeight = 0
            return
        end
        local width = (detail:GetWidth() or 480) - 28
        local y = -14
        local function Place(fs, gap, x)
            fs:SetPoint("TOPLEFT", x or 14, y)
            fs:SetWidth(width - ((x or 14) - 14))
            y = y - (fs:GetStringHeight() or 14) - (gap or 6)
        end
        local function Section(label)
            y = y - 6
            local h = Text(11, "dim")
            h:SetText(label:upper())
            Place(h, 8)
        end

        local role = c.myRole
        local me = C:Member(c, H.me)
        local state = T.STATE[c.state] or { c.state, "dim" }

        local title = Text(16, "text")
        title:SetText(H.DungeonName(c.dungeon) .. "  " .. T.Colorize("#" .. (c.short or "----"), "faint")
            .. "  " .. T.Colorize(state[1], state[2]))
        Place(title, 4)

        local unitText = ""
        if c.unit == "hour" then unitText = (" (%d h)"):format(c.qty or 1)
        elseif c.unit == "boss" then unitText = (" (%d bosses)"):format(c.qty or 1)
        elseif c.unit == "offer" then unitText = " (offer)" end
        local meta = Text(12, "dim")
        meta:SetText(("Healer %s   Organizer %s   %s%s%s"):format(H.Short(c.healer), H.Short(c.organizer),
            T.Colorize(H.FormatGold(c.total or 0), "accent"), unitText,
            c.ml and T.Colorize("   Master Loot required", "warning") or ""))
        Place(meta, 4)
        if c.note and c.note ~= "" then
            local note = Text(12, "text")
            note:SetText('"' .. c.note .. '"')
            Place(note, 4)
        end
        if c.declineReason and c.declineReason ~= "" then
            local reason = Text(12, "danger")
            reason:SetText("Declined: " .. c.declineReason)
            Place(reason, 4)
        end

        -- Stepper
        y = y - 8
        local stepIndex = 0
        for i, s in ipairs(STEPS) do if s == c.state then stepIndex = i end end
        if c.state == "queued" then stepIndex = 2 end
        local x = 14
        for i, s in ipairs(STEPS) do
            local dot = Dot()
            dot:SetPoint("TOPLEFT", x, y - 2)
            local done = i <= stepIndex and not C.TERMINAL[c.state] or (c.state == "completed")
            if done then dot.dot:SetVertexColor(T.Color(i == stepIndex and "accent" or "success"))
            else dot.dot:SetVertexColor(T.Color("border")) end
            local label = Text(11, done and "text" or "faint")
            label:SetWordWrap(false)
            local text = STEP_LABEL[s]
            if s == "accepted" and c.state == "queued" then text = "Queued" .. (c.eta and (" ~" .. H.Clock(c.eta)) or "") end
            label:SetText(text)
            label:SetPoint("LEFT", dot, "RIGHT", 6, 0)
            x = x + 22 + math.max(60, (label:GetStringWidth() or 60)) + 12
        end
        y = y - 24

        -- Ledger
        Section("Ledger - paid upfront")
        local paid, due = C:PaidTotals(c)
        local bar = Bar()
        bar:SetPoint("TOPLEFT", 14, y)
        bar:SetWidth(width - 130)
        bar:SetProgress(due > 0 and paid / due or 0)
        local amount = Text(12, "text")
        amount:SetWordWrap(false)
        amount:SetText(("%s / %s"):format(H.FormatGold(paid), H.FormatGold(due)))
        amount:SetPoint("LEFT", bar, "RIGHT", 10, 0)
        y = y - 20
        for _, m in ipairs(C:MemberList(c)) do
            if m.role ~= "healer" then
                local status = H.Ledger.Status(m)
                local name = Text(12, "text")
                name:SetWordWrap(false)
                name:SetText(H.ClassColored(H.Short(m.name), m.class) .. T.Colorize(m.role == "organizer" and "  organizer" or "", "faint"))
                name:SetPoint("TOPLEFT", 14, y - 4)
                name:SetWidth(150) -- fixed columns: long names truncate instead of overlapping
                local share = Text(12, "text")
                share:SetWordWrap(false)
                share:SetText(H.FormatGold(m.share or 0) .. (m.tip and T.Colorize(" +" .. H.FormatGold(m.tip) .. " tip", "success") or ""))
                share:SetPoint("TOPLEFT", 170, y - 4)
                share:SetWidth(86)
                local st = Text(12, STATUS_COLOR[status] or "dim")
                st:SetWordWrap(false)
                st:SetText(H.Ledger.STATUS_TEXT[status] or "")
                st:SetPoint("TOPLEFT", 262, y - 4)
                st:SetWidth(math.max(60, width - 262 - 100)) -- leaves room for the row's button
                local open = not C.TERMINAL[c.state]
                if open and role == "healer" and (status == "owed" or status == "sent") then
                    local b = Button("Confirm", "ghost", 80, function()
                        H.UI:Confirm(("Confirm %s received from %s?"):format(
                            H.FormatGold(math.max(0, (m.share or 0) - (m.paid or 0))), H.Short(m.name)),
                            function() H.Ledger:Confirm(c.id, m.name) end, "Confirm")
                    end)
                    b:SetPoint("TOPRIGHT", canvas, "TOPRIGHT", -14, y)
                elseif open and role == "organizer" and (status == "chipin") then
                    local b = Button("Cover it", "ghost", 80, function() C:CoverShare(c.id, m.name) end)
                    b.tooltip = "Take over their share (they haven't answered or don't have the addon)."
                    b:SetPoint("TOPRIGHT", canvas, "TOPRIGHT", -14, y)
                elseif open and H.SameName(m.name, H.me) and status == "owed" then
                    local b = Button("I've sent it", "primary", 96, function() C:MarkSent(c.id) end)
                    b.tooltip = ("Trade %s to %s first; the healer confirms it."):format(
                        H.FormatGold((m.share or 0) - (m.paid or 0)), H.Short(c.healer))
                    b:SetPoint("TOPRIGHT", canvas, "TOPRIGHT", -14, y)
                end
                y = y - 26
            end
        end
        if me and role ~= "healer" and H.Ledger.Status(me) == "owed" and not C.TERMINAL[c.state] then
            local how = Text(11, "dim")
            how:SetText(("Pay by trading %s to %s, then click I've sent it. Only the healer can mark it confirmed.")
                :format(H.FormatGold((me.share or 0) - (me.paid or 0)), H.Short(c.healer)))
            Place(how, 4)
        end

        -- Wishlists
        Section("Wishlists - wishers Need, contested items are rolled between wishers")
        local tally = H.Wishlist.Tally(C:MemberList(c))
        for _, m in ipairs(C:MemberList(c)) do
            local who = Text(12, "text")
            who:SetWordWrap(false)
            who:SetText(H.ClassColored(H.Short(m.name), m.class) .. (m.role == "healer" and T.Colorize("  healer", "faint") or ""))
            who:SetPoint("TOPLEFT", 14, y - 6)
            who:SetWidth(128)
            local sx = 150
            local perRow = math.max(1, math.floor((width - sx + 14) / 30))
            if #(m.wish or {}) == 0 then
                local none = Text(11, "faint")
                none:SetWordWrap(false)
                none:SetText("no wishes")
                none:SetPoint("TOPLEFT", sx, y - 7)
            end
            for i, item in ipairs(m.wish or {}) do
                -- Wrap onto extra rows instead of running off the pane.
                local s = Slot()
                s:SetPoint("TOPLEFT", sx + ((i - 1) % perRow) * 30, y - math.floor((i - 1) / perRow) * 30)
                local entry = tally[item]
                s:SetItem(item, entry and entry.contested and "contested" or (H.SameName(m.name, H.me) and "mine" or nil))
                s.extra = H.Wishlist.Advice(item, C:MemberList(c), H.me)
            end
            y = y - math.max(1, math.ceil(#(m.wish or {}) / perRow)) * 30 - 2
        end
        if me and not C.TERMINAL[c.state] then
            local edit = Button("Edit my wishlist", "ghost", 130, function() H.BookDialog:EditWishlist(c) end)
            edit:SetPoint("TOPLEFT", 14, y)
            y = y - 30
        end

        -- Loot pact
        if #(c.violations or {}) > 0 then
            Section("Loot pact")
            for _, v in ipairs(c.violations) do
                local line = Text(12, v.cleared and "dim" or "danger")
                line:SetText(("%s took %s, wishlisted by %s%s"):format(H.Short(v.actor), H.ItemName(v.item),
                    H.Short(v.wished or "?"), v.cleared and " - handed back" or
                    (v.kind == "assigned" and " (master loot)" or " (Need roll)")))
                Place(line, 4)
                local canPost = (role == "healer" or role == "organizer") and c.state == "completed"
                    and not H.SameName(v.actor, H.me)
                if canPost and not v.cleared and not v.posted then
                    local b = Button("Post to Pact Record", "danger", 150, function()
                        H.UI:Confirm(("Post a loot pact record for %s to the community's #ledger? Everyone in the community can see it; %s can reply.")
                            :format(H.Short(v.actor), H.Short(v.actor)), function() H.Ratings:PostViolation(c, v) end, "Post")
                    end)
                    b:SetPoint("TOPLEFT", 14, y)
                    y = y - 28
                elseif canPost and v.cleared and v.posted and not v.clearPosted then
                    local b = Button("Post that it was handed back", "ghost", 200, function() H.Ratings:PostClear(c, v) end)
                    b:SetPoint("TOPLEFT", 14, y)
                    y = y - 28
                elseif v.posted then
                    local p = Text(11, "faint")
                    p:SetText("Posted to the Pact Record.")
                    Place(p, 4)
                end
            end
            if role ~= "healer" and role ~= "organizer" then
                local p = Text(11, "faint")
                p:SetText("The healer or organizer can post records once the run is completed.")
                Place(p, 4)
            end
        end

        -- Ratings
        if c.state == "completed" then
            Section("Rate this run (posted to #ledger, counts as unverified)")
            for _, m in ipairs(C:MemberList(c)) do
                local relevant = not H.SameName(m.name, H.me) and (role == "healer" or m.role == "healer")
                if relevant then
                    local name = Text(12, "text")
                    name:SetWordWrap(false)
                    name:SetText(H.ClassColored(H.Short(m.name), m.class))
                    name:SetPoint("TOPLEFT", 14, y - 5)
                    name:SetWidth(128)
                    local rated = c.rated and c.rated[H.Key(m.name)]
                    if rated then
                        local done = Text(12, rated > 0 and "success" or "danger")
                        done:SetWordWrap(false)
                        done:SetText(rated > 0 and "You rated +1" or "You rated -1")
                        done:SetPoint("TOPLEFT", 150, y - 5)
                    else
                        local violation
                        for _, v in ipairs(c.violations or {}) do
                            if H.SameName(v.actor, m.name) and not v.cleared then violation = v end
                        end
                        local choice = { value = violation and -1 or 1 }
                        local up = Button("+1", "ghost", 36)
                        local down = Button("-1", "ghost", 36)
                        local function Paint()
                            up:SetSelected(choice.value > 0)
                            down:SetSelected(choice.value < 0)
                        end
                        up:SetScript("OnClick", function() choice.value = 1 Paint() end)
                        down:SetScript("OnClick", function() choice.value = -1 Paint() end)
                        up:SetPoint("TOPLEFT", 150, y)
                        down:SetPoint("LEFT", up, "RIGHT", 4, 0)
                        Paint()
                        local note = Edit("Short note (optional)")
                        note:SetSize(math.max(120, width - 330), 22)
                        note:SetPoint("LEFT", down, "RIGHT", 8, 0)
                        note:SetValue(violation and ("Broke loot pact: took %s wished by %s"):format(
                            H.ItemName(violation.item), H.Short(violation.wished or "?")) or "")
                        local post = Button("Post", "primary", 60, function()
                            H.Ratings:PostRating(c, m.name, choice.value, note:GetText())
                        end)
                        post:SetPoint("LEFT", note, "RIGHT", 6, 0)
                    end
                    y = y - 30
                end
            end
        end

        self.contentHeight = -y + 20
        canvas:SetHeight(self.contentHeight)
        if self.shownId ~= c.id then
            self.shownId = c.id
            detail.scroll = 0
        end
        detail.scroll = math.max(0, math.min(detail.scroll, self.contentHeight - (detail:GetHeight() or 0)))
        canvas:ClearAllPoints()
        canvas:SetPoint("TOPLEFT", 0, detail.scroll)
        canvas:SetPoint("TOPRIGHT", 0, detail.scroll)

        -- Actions for my role and the state
        local list, hint = {}, nil
        local other = role == "healer" and c.organizer or c.healer
        if role == "healer" then
            if c.state == "requested" then
                list = {
                    { label = "Accept", fn = function() C:Accept(c.id) end },
                    { label = "Decline", kind = "danger", fn = function()
                        H.UI:Confirm("Decline this booking? Add a short reason (optional):",
                            function(reason) C:Decline(c.id, reason) end, "Decline", true)
                    end },
                    { label = "Whisper", fn = function() Whisper(other) end },
                }
                local stats = H.Ratings:Stats(c.organizer)
                hint = ("%s: +%d / -%d, %d runs%s"):format(H.Short(c.organizer), stats.up, stats.down, stats.buyerRuns,
                    stats.violations > 0 and T.Colorize((", %d loot pact record(s)"):format(stats.violations), "danger") or "")
            elseif c.state == "accepted" or c.state == "ready" then
                local fullyPaid = C:FullyPaid(c)
                list = {
                    { label = "Start", fn = function()
                        if fullyPaid then C:Start(c.id) else
                            H.UI:Confirm("Not everyone has paid yet (payment is upfront). Start anyway?",
                                function() C:Start(c.id) end, "Start")
                        end
                    end },
                    { label = "Cancel", kind = "danger", fn = function()
                        H.UI:Confirm("Cancel this contract?", function() C:Cancel(c.id) end, "Cancel contract")
                    end },
                    { label = "Whisper", fn = function() Whisper(other) end },
                }
                hint = c.ml and "Master Loot is required: ask the organizer (party leader) to set it." or
                    "Wait for the organizer's invite. Trades with members are detected for one-click confirm."
            elseif c.state == "queued" then
                list = { { label = "Cancel", kind = "danger", fn = function() C:Cancel(c.id) end },
                    { label = "Whisper", fn = function() Whisper(other) end } }
                hint = "Queued: it becomes active when your current run is completed."
            elseif c.state == "started" then
                list = {
                    { label = "Complete", fn = function()
                        H.UI:Confirm("Complete this run? A receipt is posted to the community's #ledger (one message) so members can rate it.",
                            function() C:Complete(c.id) end, "Complete")
                    end },
                    { label = "Cancel", kind = "danger", fn = function()
                        H.UI:Confirm("Cancel this run?", function() C:Cancel(c.id) end, "Cancel run")
                    end },
                    { label = "Whisper", fn = function() Whisper(other) end },
                }
            end
        elseif role == "organizer" then
            if c.state == "requested" then
                list = { { label = "Cancel request", kind = "danger", fn = function() C:Cancel(c.id) end },
                    { label = "Whisper", fn = function() Whisper(other) end } }
                hint = "Waiting for the healer to accept."
            elseif c.state == "accepted" or c.state == "ready" or c.state == "started" then
                list = {
                    { label = "Invite healer", fn = function() Invite(c.healer) end, enabled = not H:InGroupWith(c.healer) },
                    { label = "Cancel", kind = "danger", fn = function()
                        H.UI:Confirm("Cancel this booking?", function() C:Cancel(c.id) end, "Cancel booking")
                    end },
                    { label = "Whisper", fn = function() Whisper(other) end },
                }
                hint = c.ml and "Master Loot is required: set it from your party frame before the first pull." or nil
            elseif c.state == "queued" then
                list = { { label = "Cancel", kind = "danger", fn = function() C:Cancel(c.id) end },
                    { label = "Whisper", fn = function() Whisper(other) end } }
                hint = c.eta and ("You're in the queue; about " .. H.Clock(c.eta) .. ".") or "You're in the queue."
            end
        elseif role == "contributor" then
            if me and me.chip == "pending" then
                list = { { label = "Chip in", fn = function() C:ChipReply(c.id, true) end },
                    { label = "Decline", kind = "danger", fn = function() C:ChipReply(c.id, false) end } }
                hint = ("%s asks you to chip in %s."):format(H.Short(c.organizer), H.FormatGold(me.share or 0))
            else
                list = { { label = "Whisper healer", fn = function() Whisper(c.healer) end } }
            end
        end
        SetActions(list, hint)
    end

    function page:ShowHistory(h)
        Reset()
        self.placeholder:SetShown(false)
        local title = Text(16, "text")
        title:SetPoint("TOPLEFT", 14, -14)
        local state = T.STATE[h.state] or { h.state, "dim" }
        title:SetText(H.DungeonName(h.dungeon) .. "  " .. T.Colorize(state[1], state[2]))
        local body = Text(12, "dim")
        body:SetPoint("TOPLEFT", 14, -40)
        body:SetWidth((detail:GetWidth() or 480) - 28)
        local won = {}
        for _, id in ipairs(h.won or {}) do won[#won + 1] = H.ItemName(id) end
        body:SetText(("%s\nHealer %s, organizer %s\nTotal %s, paid %s, your share %s%s"):format(
            date("%A %d %B %Y, %H:%M", h.at or 0), H.Short(h.healer), H.Short(h.organizer), H.FormatGold(h.total or 0),
            H.FormatGold(h.paid or 0), H.FormatGold(h.myShare or 0),
            #won > 0 and ("\nWishlist items you won: " .. table.concat(won, ", ")) or ""))
        self.contentHeight = 120
        SetActions({})
    end

    function page:Refresh()
        local rows = Sections()
        self.list:SetData(rows)
        self.listEmpty:SetShown(#rows == 0)
        if self.selectedHistory and not self.selected then
            self:ShowHistory(self.selectedHistory)
            return
        end
        local c = self.selected and C:Get(self.selected)
        if not c then
            -- Pick the most relevant one: the first contract in the list.
            for _, row in ipairs(rows) do
                if row.contract then
                    c = row.contract
                    self.selected = c.id
                    break
                end
            end
        end
        self:ShowContract(c)
    end

    function page:OnOpen(id)
        if id then self.selected = id end
        H:Fire("BADGE_CHANGED")
    end

    return page
end

H.UI:RegisterPage("contracts", { label = "Contracts", tab = true, order = 3, tabWidth = 110, build = Build })
