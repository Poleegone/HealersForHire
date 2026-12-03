-- Healers for Hire: contracts (bookings).
--
-- Roles: the healer; the organizer (the player who books and chooses who pays);
-- contributors (party members the organizer asks to chip in).
--
-- States: requested -> accepted (or queued, when the healer is busy) -> ready (paid
-- in full and grouped) -> started -> completed. Also declined and cancelled.
--
-- The healer's client holds the true copy of every contract and pushes it (R) to
-- every member after each change. Members send requests to the healer:
--   B  book (organizer)            A/D  accepted or queued / declined (healer)
--   C  chip-in request (healer -> contributor)   J  chip-in answer (contributor)
--   O  organizer covers a share    W  wishlist update (any member)
--   S  "I've sent it" (payer)      X  cancel (organizer)
--   H  item handed back (wronged wisher, see Violations.lua)
-- Payments are confirmed by the healer only (Ledger.lua). Payment is due upfront.
local _, H = ...

local Contracts = {}
H.Contracts = Contracts

local TERMINAL = { completed = true, declined = true, cancelled = true }
local OPEN = { accepted = true, queued = true, ready = true, started = true }
local MAX_CONTRIBUTORS = 4
local MAX_WISH = 200
local HISTORY_MAX = 200
local KEEP_FINISHED = 3 * 86400

Contracts.TERMINAL, Contracts.OPEN = TERMINAL, OPEN

--------------------------------------------------------------------------------
-- Helpers
--------------------------------------------------------------------------------

function Contracts.ShortId(id)
    local h = 5381
    for i = 1, #id do h = (h * 33 + id:byte(i)) % 65536 end
    return ("%04x"):format(h)
end

function Contracts:Get(id)
    return id and H.char.contracts[id]
end

function Contracts:All()
    return H.char.contracts
end

function Contracts:Member(c, name)
    return c and c.members and c.members[H.Key(name) or ""]
end

local ROLE_ORDER = { healer = 1, organizer = 2, contributor = 3 }

function Contracts:MemberList(c)
    local list = {}
    for _, m in pairs(c.members or {}) do list[#list + 1] = m end
    table.sort(list, function(a, b)
        local ra, rb = ROLE_ORDER[a.role] or 9, ROLE_ORDER[b.role] or 9
        if ra ~= rb then return ra < rb end
        return a.name < b.name
    end)
    return list
end

-- paid, due (both copper; due is the sum of payers' shares)
function Contracts:PaidTotals(c)
    local paid, due = 0, 0
    for _, m in pairs(c.members or {}) do
        if m.role ~= "healer" then
            due = due + (m.share or 0)
            paid = paid + math.min(m.paid or 0, m.share or 0)
        end
    end
    return paid, due
end

function Contracts:FullyPaid(c)
    local paid, due = self:PaidTotals(c)
    return due > 0 and paid >= due
end

function Contracts:MyRole(c)
    if H.SameName(c.healer, H.me) then return "healer" end
    if H.SameName(c.organizer, H.me) then return "organizer" end
    if self:Member(c, H.me) then return "contributor" end
    return nil
end

-- Total price for a booking: per run, per hour x hours, per boss x bosses, or the offer.
function Contracts.Total(offer, dungeonKey, qty, offerCopper)
    if not offer then return nil end
    qty = math.max(1, math.floor(tonumber(qty) or 1))
    if offer.unit == "run" then return offer.price, 1 end
    if offer.unit == "hour" then return offer.price * math.min(qty, 12), math.min(qty, 12) end
    if offer.unit == "boss" then
        local d = H.Dungeon(dungeonKey)
        qty = math.min(qty, d and d.bosses or qty)
        return offer.price * qty, qty
    end
    if offer.unit == "offer" then
        offerCopper = math.floor(tonumber(offerCopper) or 0)
        if offerCopper <= 0 then return nil end
        return offerCopper, 1
    end
    return nil
end

-- Shares for a split: split "self" | "even" | "custom".
-- contributors: { { name, share }, ... } (organizer not included). Returns
-- organizerShare, { [i] = share } or nil when custom shares don't add up.
function Contracts.Shares(total, split, contributors)
    local n = #contributors
    if split == "even" and n > 0 then
        local each = math.floor(total / (n + 1))
        local shares = {}
        for i = 1, n do shares[i] = each end
        return total - each * n, shares
    elseif split == "custom" and n > 0 then
        local shares, sum = {}, 0
        for i, c in ipairs(contributors) do
            shares[i] = math.max(0, math.floor(tonumber(c.share) or 0))
            sum = sum + shares[i]
        end
        if sum > total then return nil end
        return total - sum, shares
    end
    return total, {}
end

local function EncodeList(list) return table.concat(list, ".") end

local function DecodeItems(text, max)
    local items, seen = {}, {}
    for id in (text or ""):gmatch("%d+") do
        id = tonumber(id)
        if id and id > 0 and not seen[id] and #items < (max or MAX_WISH) then
            seen[id] = true
            items[#items + 1] = id
        end
    end
    return items
end
Contracts.DecodeItems = DecodeItems

local function AddHistory(c)
    local paid, due = Contracts:PaidTotals(c)
    local mine = Contracts:Member(c, H.me)
    local entry = { id = c.id, short = c.short, dungeon = c.dungeon, healer = c.healer, organizer = c.organizer,
        role = Contracts:MyRole(c), total = c.total, paid = paid, due = due, state = c.state,
        at = c.completedAt or H.Now(), myShare = mine and mine.share or 0, won = c.won and H.CopyList(c.won) or nil }
    local history = H.db.history
    for i = #history, 1, -1 do
        if history[i].id == c.id then table.remove(history, i) end
    end
    history[#history + 1] = entry
    while #history > HISTORY_MAX do table.remove(history, 1) end
end
Contracts.AddHistory = AddHistory

function H.CopyList(list)
    local copy = {}
    for i, v in ipairs(list or {}) do copy[i] = v end
    return copy
end

--------------------------------------------------------------------------------
-- Healer queue
--------------------------------------------------------------------------------

function Contracts:HealerContracts(states)
    local list = {}
    for _, c in pairs(H.char.contracts) do
        if c.myRole == "healer" and (not states or states[c.state]) then list[#list + 1] = c end
    end
    table.sort(list, function(a, b) return (a.acceptedAt or a.createdAt or 0) < (b.acceptedAt or b.createdAt or 0) end)
    return list
end

function Contracts:HealerOpen()
    return self:HealerContracts(OPEN)
end

-- The healer's one active contract (accepted, ready or started), or nil.
function Contracts:Active()
    for _, c in ipairs(self:HealerContracts({ accepted = true, ready = true, started = true })) do return c end
    return nil
end

local function Minutes(c)
    local offer = H.char.post.offers[c.dungeon]
    local minutes = offer and offer.minutes or 45
    if c.unit == "hour" then minutes = (c.qty or 1) * 60 end
    return minutes
end

-- queued count, server time the healer is next free (nil when free now)
function Contracts:QueueInfo()
    local now = H.Now()
    local active = self:Active()
    local free = now
    if active then
        local start = active.startedAt or now
        free = math.max(now, start + Minutes(active) * 60)
    end
    local queued = self:HealerContracts({ queued = true })
    for _, c in ipairs(queued) do
        c.eta = free
        free = free + Minutes(c) * 60
    end
    if not active and #queued == 0 then return 0, nil end
    return #queued, free
end

--------------------------------------------------------------------------------
-- Wire format of a whole contract (R)
--------------------------------------------------------------------------------

local function EncodeMembers(c)
    local parts = {}
    for _, m in ipairs(Contracts:MemberList(c)) do
        parts[#parts + 1] = table.concat({ m.name, m.role, m.share or 0, m.paid or 0, m.chip or "none",
            m.sent and 1 or 0, m.class or "", EncodeList(m.wish or {}) }, ",")
    end
    return table.concat(parts, ";")
end

local function DecodeMembers(text)
    local members = {}
    for entry in (text or ""):gmatch("[^;]+") do
        local name, role, share, paid, chip, sent, class, wish =
            entry:match("^([^,]*),([^,]*),(%d+),(%d+),([^,]*),([01]),([^,]*),?(.*)$")
        name = name and H.FullName(name)
        if name and ROLE_ORDER[role] then
            members[H.Key(name)] = { name = name, role = role, share = tonumber(share), paid = tonumber(paid),
                chip = chip, sent = sent == "1", class = class ~= "" and class or nil, wish = DecodeItems(wish) }
        end
    end
    return members
end

local function EncodeViolations(c)
    local parts = {}
    for _, v in ipairs(c.violations or {}) do
        parts[#parts + 1] = table.concat({ v.actor, v.item, v.wished or "", math.floor(v.at or 0), v.cleared and 1 or 0, v.kind or "need" }, ",")
    end
    return table.concat(parts, ";")
end

local function DecodeViolations(text)
    local list = {}
    for entry in (text or ""):gmatch("[^;]+") do
        local actor, item, wished, at, cleared, kind = entry:match("^([^,]+),(%d+),([^,]*),(%d+),([01]),(%a+)$")
        if actor and H.FullName(actor) then
            list[#list + 1] = { actor = H.FullName(actor), item = tonumber(item), wished = H.FullName(wished),
                at = tonumber(at), cleared = cleared == "1", kind = kind }
        end
    end
    return list
end

function Contracts.Encode(c)
    return H.Comm.Pack("R", H.PROTOCOL, c.id, c.healer, c.organizer, c.dungeon, c.state, c.unit, c.rate or 0,
        c.qty or 1, c.total or 0, c.ml and 1 or 0, c.eta or 0, c.createdAt or 0, c.startedAt or 0,
        EncodeMembers(c), EncodeViolations(c), H.Clean(c.note or "", 120), c.completedAt or 0, c.declineReason or "")
end

function Contracts.Decode(fields)
    if fields[1] ~= "R" or fields[2] ~= H.PROTOCOL then return nil end
    local c = {
        id = fields[3], healer = H.FullName(fields[4]), organizer = H.FullName(fields[5]), dungeon = fields[6],
        state = fields[7], unit = fields[8], rate = tonumber(fields[9]) or 0, qty = tonumber(fields[10]) or 1,
        total = tonumber(fields[11]) or 0, ml = fields[12] == "1", eta = tonumber(fields[13]),
        createdAt = tonumber(fields[14]), startedAt = tonumber(fields[15]),
        members = DecodeMembers(fields[16]), violations = DecodeViolations(fields[17]),
        note = H.Clean(fields[18], 120), completedAt = tonumber(fields[19]), declineReason = H.Clean(fields[20], 80),
    }
    if c.eta == 0 then c.eta = nil end
    if c.startedAt == 0 then c.startedAt = nil end
    if c.completedAt == 0 then c.completedAt = nil end
    if not (c.id and c.healer and c.organizer and H.Dungeon(c.dungeon)) then return nil end
    if not (OPEN[c.state] or TERMINAL[c.state] or c.state == "requested") then return nil end
    c.short = Contracts.ShortId(c.id)
    return c
end

--------------------------------------------------------------------------------
-- Pushing state (healer)
--------------------------------------------------------------------------------

local pushPending = {}

function Contracts:Push(c)
    if c.myRole ~= "healer" then return end
    H:Fire("CONTRACTS_CHANGED", c.id)
    if pushPending[c.id] then return end
    pushPending[c.id] = true
    C_Timer.After(0.3, function()
        pushPending[c.id] = nil
        local payload = Contracts.Encode(c)
        for _, m in pairs(c.members) do
            if not H.SameName(m.name, H.me) then H.Comm:Send(payload, "WHISPER", m.name, "high") end
        end
    end)
end

-- Ready = accepted, paid in full and grouped with the organizer.
function Contracts:CheckReady(c)
    if c.myRole ~= "healer" then return end
    if c.state == "accepted" and self:FullyPaid(c) and H:InGroupWith(c.organizer) then
        c.state = "ready"
        self:Push(c)
        H:Notify({ kind = "ready", title = "Ready to start", text = ("%s: paid in full and grouped."):format(H.DungeonName(c.dungeon)),
            buttons = { { label = "View", fn = function() H.UI:Open("contracts", c.id) end } } })
    elseif c.state == "ready" and not H:InGroupWith(c.organizer) then
        c.state = "accepted"
        self:Push(c)
    end
end

local function Promote()
    if Contracts:Active() then return end
    local nextUp = Contracts:HealerContracts({ queued = true })[1]
    if nextUp then
        nextUp.state = "accepted"
        nextUp.acceptedAt = H.Now()
        nextUp.eta = nil
        Contracts:Push(nextUp)
    end
    Contracts:QueueInfo()
end
Contracts.Promote = Promote

--------------------------------------------------------------------------------
-- Organizer: booking
--------------------------------------------------------------------------------

-- opts = { healer, dungeon, qty, offer (copper), split, contributors = { { name, share } }, wish, note }
-- Returns the local contract, or nil and a reason.
function Contracts:Book(opts)
    local listing = H.Market:Get(opts.healer)
    if not listing then return nil, "That healer isn't listed any more." end
    local offer = listing.offers[opts.dungeon]
    if not offer then return nil, "That healer doesn't offer this dungeon." end
    local total, qty = Contracts.Total(offer, opts.dungeon, opts.qty, opts.offer)
    if not total then return nil, "Enter how much you offer." end
    local note = H.Clean(opts.note or "", 120)
    if H.HasRMT(note) then return nil, H.RMT_WARNING end
    local contributors = {}
    for _, c in ipairs(opts.contributors or {}) do
        local name = H.FullName(c.name)
        if name and not H.SameName(name, H.me) and not H.SameName(name, opts.healer) and #contributors < MAX_CONTRIBUTORS then
            contributors[#contributors + 1] = { name = name, share = c.share }
        end
    end
    local split = (#contributors > 0) and opts.split or "self"
    local organizerShare, shares = Contracts.Shares(total, split, contributors)
    if not organizerShare then return nil, "The shares add up to more than the price." end

    local bookingId = ("%x%04x"):format(H.Now() % 0xFFFFFF, math.random(0, 0xFFFF))
    local id = "pending:" .. bookingId
    local c = {
        id = id, short = "----", bookingId = bookingId, healer = H.FullName(opts.healer), organizer = H.me,
        dungeon = opts.dungeon, unit = offer.unit, rate = offer.price, qty = qty, total = total,
        ml = listing.mlRequired, state = "requested", createdAt = H.Now(), note = note, myRole = "organizer",
        members = {}, violations = {},
    }
    c.members[H.Key(H.me)] = { name = H.me, role = "organizer", share = organizerShare, paid = 0, chip = "none",
        sent = false, class = H.myClass, wish = DecodeItems(EncodeList(opts.wish or {})) }
    c.members[H.Key(c.healer)] = { name = c.healer, role = "healer", share = 0, paid = 0, chip = "none",
        sent = false, class = listing.classFile, wish = {} }
    local wire = {}
    for i, contributor in ipairs(contributors) do
        c.members[H.Key(contributor.name)] = { name = contributor.name, role = "contributor", share = shares[i] or 0,
            paid = 0, chip = "pending", sent = false, wish = {} }
        wire[#wire + 1] = contributor.name .. "=" .. (shares[i] or 0)
    end
    H.char.contracts[id] = c
    H.Comm:Send(H.Comm.Pack("B", H.PROTOCOL, bookingId, opts.dungeon, qty, opts.offer or 0, split,
        table.concat(wire, ","), EncodeList(c.members[H.Key(H.me)].wish), note, H.myClass or "", H.myLevel or 0),
        "WHISPER", c.healer, "high")
    H:Fire("CONTRACTS_CHANGED", id)
    return c
end

local function FindBooking(bookingId, healer)
    for id, c in pairs(H.char.contracts) do
        if c.bookingId == bookingId and H.SameName(c.healer, healer) then return id, c end
    end
end

--------------------------------------------------------------------------------
-- Healer: incoming bookings
--------------------------------------------------------------------------------

local function Decline(sender, bookingId, reason)
    H.Comm:Send(H.Comm.Pack("D", bookingId, reason), "WHISPER", sender, "high")
end

H.Comm:Register("B", function(f, sender, dist)
    if dist ~= "WHISPER" or f[2] ~= H.PROTOCOL then return end
    local bookingId, dungeon = H.Clean(f[3], 16), f[4]
    if bookingId == "" then return end
    for _, c in pairs(H.char.contracts) do
        if c.bookingId == bookingId and H.SameName(c.organizer, sender) then return end -- duplicate
    end
    if not H:IsHealerClass() then return end
    local post = H.char.post
    if post.status == "away" then return Decline(sender, bookingId, "The healer is away.") end
    local offer = post.offers[dungeon]
    if not offer or offer.enabled == false then return Decline(sender, bookingId, "That dungeon isn't offered any more.") end
    local total, qty = Contracts.Total(offer, dungeon, tonumber(f[5]), tonumber(f[6]))
    if not total then return Decline(sender, bookingId, "No offer was entered.") end
    local note = H.Clean(f[10], 120)
    if H.HasRMT(note) then return Decline(sender, bookingId, "Gold only.") end

    local contributors = {}
    for name, share in (f[8] or ""):gmatch("([^=,]+)=(%d+)") do
        name = H.FullName(name)
        if name and not H.SameName(name, sender) and not H.SameName(name, H.me) and #contributors < MAX_CONTRIBUTORS then
            contributors[#contributors + 1] = { name = name, share = tonumber(share) }
        end
    end
    local split = f[7]
    if split ~= "even" and split ~= "custom" then split = "self" end
    if #contributors == 0 then split = "self" end
    local organizerShare, shares = Contracts.Shares(total, split, contributors)
    if not organizerShare then return Decline(sender, bookingId, "The shares add up to more than the price.") end

    local n = H.char.nextContract or 1
    H.char.nextContract = n + 1
    local id = H.me .. "#" .. n
    local classFile = (RAID_CLASS_COLORS and RAID_CLASS_COLORS[f[11] or ""]) and f[11] or nil
    local c = {
        id = id, short = Contracts.ShortId(id), bookingId = bookingId, healer = H.me, organizer = H.FullName(sender),
        dungeon = dungeon, unit = offer.unit, rate = offer.price, qty = qty, total = total, ml = post.mlRequired,
        state = "requested", createdAt = H.Now(), note = note, myRole = "healer", members = {}, violations = {},
        organizerLevel = tonumber(f[12]),
    }
    c.members[H.Key(H.me)] = { name = H.me, role = "healer", share = 0, paid = 0, chip = "none", sent = false,
        class = H.myClass, wish = {} }
    c.members[H.Key(sender)] = { name = H.FullName(sender), role = "organizer", share = organizerShare, paid = 0,
        chip = "none", sent = false, class = classFile, wish = DecodeItems(f[9]) }
    for i, contributor in ipairs(contributors) do
        c.members[H.Key(contributor.name)] = { name = contributor.name, role = "contributor", share = shares[i] or 0,
            paid = 0, chip = "pending", sent = false, wish = {} }
    end
    H.char.contracts[id] = c
    H.unread = (H.unread or 0) + 1
    H:Fire("CONTRACTS_CHANGED", id)
    local stats = H.Ratings and H.Ratings:Stats(sender)
    local warning = (stats and stats.violations > 0) and (" (|cffff6b6b%d loot pact record%s|r)"):format(
        stats.violations, stats.violations == 1 and "" or "s") or ""
    H:Notify({ kind = "request", sticky = true, title = "New booking request",
        text = ("%s wants %s, %s%s"):format(H.Short(sender), H.DungeonName(dungeon), H.FormatGold(total), warning),
        buttons = {
            { label = "Accept", fn = function() Contracts:Accept(id) end },
            { label = "View", fn = function() H.UI:Open("contracts", id) end },
        } })
end)

function Contracts:Accept(id)
    local c = self:Get(id)
    if not c or c.myRole ~= "healer" or c.state ~= "requested" then return end
    local active = self:Active()
    c.state = (active and active.id ~= id) and "queued" or "accepted"
    c.acceptedAt = H.Now()
    self:QueueInfo()
    H.unread = math.max(0, (H.unread or 0) - 1)
    H.Comm:Send(H.Comm.Pack("A", c.bookingId, c.id, c.state, c.eta or 0), "WHISPER", c.organizer, "high")
    for _, m in pairs(c.members) do
        if m.role == "contributor" and m.chip == "pending" then
            H.Comm:Send(H.Comm.Pack("C", c.id, c.healer, c.organizer, c.dungeon, m.share or 0), "WHISPER", m.name, "high")
        end
    end
    self:Push(c)
end

function Contracts:Decline(id, reason)
    local c = self:Get(id)
    if not c or c.myRole ~= "healer" or c.state ~= "requested" then return end
    c.state = "declined"
    c.declineReason = H.Clean(reason or "", 80)
    H.unread = math.max(0, (H.unread or 0) - 1)
    Decline(c.organizer, c.bookingId, c.declineReason)
    AddHistory(c)
    H:Fire("CONTRACTS_CHANGED", id)
end

--------------------------------------------------------------------------------
-- Organizer: answers
--------------------------------------------------------------------------------

H.Comm:Register("A", function(f, sender)
    local oldId, c = FindBooking(f[2], sender)
    local id = f[3]
    if not c or type(id) ~= "string" or not H.SameName(id:match("^(.-)#%d+$"), sender) then return end
    H.char.contracts[oldId] = nil
    c.id, c.short = id, Contracts.ShortId(id)
    c.state = (f[4] == "queued") and "queued" or "accepted"
    c.eta = tonumber(f[5])
    if c.eta == 0 then c.eta = nil end
    H.char.contracts[id] = c
    H:Fire("CONTRACTS_CHANGED", id)
    local text = c.state == "queued"
        and ("%s queued your %s run (about %s)."):format(H.Short(sender), H.DungeonName(c.dungeon), H.Clock(c.eta))
        or ("%s accepted your %s booking. Pay %s upfront, then invite them."):format(H.Short(sender),
            H.DungeonName(c.dungeon), H.FormatGold((Contracts:Member(c, H.me) or {}).share or 0))
    H:Notify({ kind = "accepted", title = "Booking accepted", text = text,
        buttons = { { label = "View", fn = function() H.UI:Open("contracts", id) end } } })
end)

H.Comm:Register("D", function(f, sender)
    local id, c = FindBooking(f[2], sender)
    if not c or c.state ~= "requested" then return end
    c.state = "declined"
    c.declineReason = H.Clean(f[3], 80)
    AddHistory(c)
    H:Fire("CONTRACTS_CHANGED", id)
    H:Notify({ kind = "declined", title = "Booking declined",
        text = H.Short(sender) .. (c.declineReason ~= "" and (": " .. c.declineReason) or " declined.") })
end)

--------------------------------------------------------------------------------
-- Contributors: chip in
--------------------------------------------------------------------------------

local function FromHealerOf(id, sender)
    return type(id) == "string" and H.SameName(id:match("^(.-)#%d+$"), sender)
end

H.Comm:Register("C", function(f, sender)
    local id = f[2]
    if not FromHealerOf(id, sender) or not H.Dungeon(f[5]) then return end
    local c = H.char.contracts[id]
    if not c then
        c = { id = id, short = Contracts.ShortId(id), healer = H.FullName(sender), organizer = H.FullName(f[4]),
            dungeon = f[5], state = "accepted", createdAt = H.Now(), myRole = "contributor", members = {},
            violations = {}, total = 0 }
        H.char.contracts[id] = c
    end
    local share = tonumber(f[6]) or 0
    c.members[H.Key(H.me)] = c.members[H.Key(H.me)] or { name = H.me, role = "contributor", paid = 0, sent = false, wish = {} }
    local me = c.members[H.Key(H.me)]
    me.share, me.chip = share, "pending"
    H:Fire("CONTRACTS_CHANGED", id)
    H:Notify({ kind = "chipin", sticky = true, title = "Chip in?",
        text = ("%s asks you to chip in %s for %s with %s."):format(H.Short(c.organizer), H.FormatGold(share),
            H.DungeonName(c.dungeon), H.Short(c.healer)),
        buttons = {
            { label = "Accept", fn = function() Contracts:ChipReply(id, true) end },
            { label = "Decline", fn = function() Contracts:ChipReply(id, false) end },
        } })
end)

function Contracts:ChipReply(id, accept)
    local c = self:Get(id)
    local me = c and self:Member(c, H.me)
    if not me or me.chip ~= "pending" then return end
    me.chip = accept and "accepted" or "declined"
    if not accept then me.share = 0 end
    H.Comm:Send(H.Comm.Pack("J", id, accept and 1 or 0), "WHISPER", c.healer, "high")
    H:Fire("CONTRACTS_CHANGED", id)
end

-- Moves a contributor's share onto the organizer.
local function MoveShareToOrganizer(c, m, chip)
    local organizer = Contracts:Member(c, c.organizer)
    if not organizer or not m or m.role ~= "contributor" then return false end
    local unpaid = math.max(0, (m.share or 0) - (m.paid or 0))
    organizer.share = (organizer.share or 0) + unpaid
    m.share = math.min(m.share or 0, m.paid or 0)
    m.chip = chip
    return true
end

H.Comm:Register("J", function(f, sender)
    local c = Contracts:Get(f[2])
    if not c or c.myRole ~= "healer" or TERMINAL[c.state] then return end
    local m = Contracts:Member(c, sender)
    if not m or m.role ~= "contributor" or m.chip ~= "pending" then return end
    if f[3] == "1" then
        m.chip = "accepted"
    else
        MoveShareToOrganizer(c, m, "declined")
    end
    Contracts:Push(c)
end)

function Contracts:CoverShare(id, name)
    local c = self:Get(id)
    if not c or c.myRole ~= "organizer" then return end
    local m = self:Member(c, name)
    if not m or m.role ~= "contributor" then return end
    MoveShareToOrganizer(c, m, "organizer")
    H.Comm:Send(H.Comm.Pack("O", id, m.name), "WHISPER", c.healer, "high")
    H:Fire("CONTRACTS_CHANGED", id)
end

H.Comm:Register("O", function(f, sender)
    local c = Contracts:Get(f[2])
    if not c or c.myRole ~= "healer" or not H.SameName(c.organizer, sender) or TERMINAL[c.state] then return end
    if MoveShareToOrganizer(c, Contracts:Member(c, f[3]), "organizer") then Contracts:Push(c) end
end)

--------------------------------------------------------------------------------
-- Members: wishlists, "I've sent it", cancel
--------------------------------------------------------------------------------

function Contracts:SetWishlist(id, wish)
    local c = self:Get(id)
    local me = c and self:Member(c, H.me)
    if not me or TERMINAL[c.state] then return end
    me.wish = DecodeItems(EncodeList(wish or {}))
    if c.myRole == "healer" then
        self:Push(c)
    else
        H.Comm:Send(H.Comm.Pack("W", id, EncodeList(me.wish)), "WHISPER", c.healer, "high")
        H:Fire("CONTRACTS_CHANGED", id)
    end
end

H.Comm:Register("W", function(f, sender)
    local c = Contracts:Get(f[2])
    if not c or c.myRole ~= "healer" or TERMINAL[c.state] then return end
    local m = Contracts:Member(c, sender)
    if not m then return end
    m.wish = DecodeItems(f[3])
    Contracts:Push(c)
end)

function Contracts:MarkSent(id)
    local c = self:Get(id)
    local me = c and self:Member(c, H.me)
    if not me or me.role == "healer" or TERMINAL[c.state] then return end
    me.sent = true
    H.Comm:Send(H.Comm.Pack("S", id), "WHISPER", c.healer, "high")
    H:Fire("CONTRACTS_CHANGED", id)
end

H.Comm:Register("S", function(f, sender)
    local c = Contracts:Get(f[2])
    if not c or c.myRole ~= "healer" or TERMINAL[c.state] then return end
    local m = Contracts:Member(c, sender)
    if not m or m.role == "healer" or m.sent then return end
    m.sent = true
    Contracts:Push(c)
    H:Notify({ kind = "payment", title = "Payment sent", text = ("%s says they sent %s for %s."):format(
        H.Short(sender), H.FormatGold(math.max(0, (m.share or 0) - (m.paid or 0))), H.DungeonName(c.dungeon)),
        buttons = { { label = "View", fn = function() H.UI:Open("contracts", c.id) end } } })
end)

function Contracts:Cancel(id)
    local c = self:Get(id)
    if not c or TERMINAL[c.state] then return end
    if c.myRole == "organizer" then
        c.state = "cancelled"
        if c.bookingId and id:find("^pending:") then
            H.Comm:Send(H.Comm.Pack("X", "", c.bookingId), "WHISPER", c.healer, "high")
        else
            H.Comm:Send(H.Comm.Pack("X", id, c.bookingId or ""), "WHISPER", c.healer, "high")
        end
        AddHistory(c)
        H:Fire("CONTRACTS_CHANGED", id)
    elseif c.myRole == "healer" then
        c.state = "cancelled"
        AddHistory(c)
        self:Push(c)
        Promote()
        self:RestoreStatus()
    end
end

H.Comm:Register("X", function(f, sender)
    local c = Contracts:Get(f[2])
    if not c then
        for _, candidate in pairs(H.char.contracts) do
            if candidate.myRole == "healer" and candidate.bookingId == f[3] and H.SameName(candidate.organizer, sender) then
                c = candidate
            end
        end
    end
    if not c or c.myRole ~= "healer" or not H.SameName(c.organizer, sender) or TERMINAL[c.state] then return end
    if c.state == "requested" then H.unread = math.max(0, (H.unread or 0) - 1) end
    c.state = "cancelled"
    AddHistory(c)
    Contracts:Push(c)
    Promote()
    Contracts:RestoreStatus()
    H:Notify({ kind = "cancelled", title = "Booking cancelled",
        text = ("%s cancelled %s."):format(H.Short(sender), H.DungeonName(c.dungeon)) })
end)

--------------------------------------------------------------------------------
-- Healer: start and complete
--------------------------------------------------------------------------------

function Contracts:Start(id)
    local c = self:Get(id)
    if not c or c.myRole ~= "healer" or not (c.state == "accepted" or c.state == "ready") then return end
    c.state = "started"
    c.startedAt = H.Now()
    local post = H.char.post
    if post.status == "available" then
        post.status = "busy"
        post.autoBusy = true
    end
    self:Push(c)
    H:Fire("POST_CHANGED")
end

function Contracts:RestoreStatus()
    local post = H.char.post
    if post.autoBusy and not self:HealerContracts({ started = true })[1] then
        post.status = "available"
        post.autoBusy = false
        H:Fire("POST_CHANGED")
    end
end

-- Completes the run and posts the receipt to #ledger: call from a click (one message).
function Contracts:Complete(id)
    local c = self:Get(id)
    if not c or c.myRole ~= "healer" or c.state ~= "started" then return end
    c.state = "completed"
    c.completedAt = H.Now()
    AddHistory(c)
    self:Push(c)
    self:RestoreStatus()
    Promote()
    if H.Ratings then H.Ratings:PostReceipt(c) end
end

--------------------------------------------------------------------------------
-- Members: receiving the healer's copy
--------------------------------------------------------------------------------

local STATE_NOTES = {
    accepted = "is ready for your group: pay upfront, then invite them.",
    started = "started the run.",
    completed = "completed the run. Rate it in Contracts.",
    cancelled = "cancelled the booking.",
}

H.Comm:Register("R", function(f, sender)
    local incoming = Contracts.Decode(f)
    if not incoming or not FromHealerOf(incoming.id, sender) or not H.SameName(incoming.healer, sender) then return end
    if not incoming.members[H.Key(H.me)] then return end
    local c = H.char.contracts[incoming.id]
    if not c then
        -- First copy for the organizer may arrive before A (both are queued high).
        local oldId, booking = nil, nil
        for id, candidate in pairs(H.char.contracts) do
            if candidate.myRole == "organizer" and id:find("^pending:") and H.SameName(candidate.healer, sender)
                and candidate.dungeon == incoming.dungeon then oldId, booking = id, candidate end
        end
        if oldId then H.char.contracts[oldId] = nil end
        c = booking or {}
        H.char.contracts[incoming.id] = c
    end
    local previous = c.state
    local keep = { myRole = c.myRole, rated = c.rated, posted = c.posted, bookingId = c.bookingId,
        localViolations = c.violations, won = c.won }
    for k in pairs(c) do c[k] = nil end
    for k, v in pairs(incoming) do c[k] = v end
    c.myRole = Contracts:MyRole(c)
    c.rated, c.posted, c.bookingId, c.won = keep.rated, keep.posted, keep.bookingId, keep.won
    -- Keep violations this client saw itself (the organizer also watches rolls).
    for _, v in ipairs(keep.localViolations or {}) do
        local found = false
        for _, w in ipairs(c.violations) do
            if H.SameName(w.actor, v.actor) and w.item == v.item then
                found = true
                w.cleared = w.cleared or v.cleared
            end
        end
        if not found then table.insert(c.violations, v) end
    end
    if TERMINAL[c.state] and previous ~= c.state then AddHistory(c) end
    H:Fire("CONTRACTS_CHANGED", c.id)
    if previous ~= c.state and STATE_NOTES[c.state] and not (previous == "requested" and c.state == "accepted") then
        if not (previous == "ready" and c.state == "accepted") then
            H:Notify({ kind = c.state, title = H.DungeonName(c.dungeon),
                text = H.Short(c.healer) .. " " .. STATE_NOTES[c.state],
                buttons = { { label = "View", fn = function() H.UI:Open("contracts", c.id) end } } })
        end
    end
    if H.Violations then H.Violations:AfterSync(c) end
end)

--------------------------------------------------------------------------------
-- Group changes, login tidying
--------------------------------------------------------------------------------

H:On("GROUP_ROSTER_UPDATE", function()
    for _, c in ipairs(Contracts:HealerContracts({ accepted = true, ready = true })) do Contracts:CheckReady(c) end
end)

H:Listen("DB_READY", function()
    local now = H.Now()
    for id, c in pairs(H.char.contracts) do
        if TERMINAL[c.state] and now - (c.completedAt or c.createdAt or now) > KEEP_FINISHED then
            H.char.contracts[id] = nil
        end
    end
    H.unread = 0
    for _, c in pairs(H.char.contracts) do
        if c.myRole == "healer" and c.state == "requested" then H.unread = H.unread + 1 end
    end
end)

-- After a /reload, the healer pushes open contracts again so members catch up.
H:Listen("LOGIN", function()
    C_Timer.After(15, function()
        for _, c in ipairs(Contracts:HealerOpen()) do Contracts:Push(c) end
    end)
end)
