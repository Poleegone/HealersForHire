-- Healers for Hire: the #ledger channel - receipts, ratings and the Loot Pact Record.
--
-- Everything shared about reputation lives in the community's #ledger channel, as
-- readable lines whose author the server vouches for:
--   [H4H-Done] #c7f3 Lumi completed Scholomance for Bob, Ana, Kai (org Bob) 75g
--   [H4H-Rate] #c7f3 +1 Lumi smooth run
--   [H4H-Pact] #c7f3 Bob took item:19140 (Cadaverous Armor) wished by Ana
--   [H4H-Clear] #c7f3 Bob item:19140 handed back
--   [H4H-Reply] #c7f3 I passed it to Ana right after
-- Rules (checked by every client, so a forged line simply doesn't count):
--   * a receipt counts only when its author is the healer it names;
--   * a rating counts only when rater and rated are both in a receipt with that id,
--     one per rater per rated player per contract (the latest wins);
--   * a pact record counts only when posted by that receipt's healer or organizer
--     about another player in it; a clear needs the same authors;
--   * a reply counts only from the player the record is about;
--   * records older than 90 days stop counting.
-- Counts are labelled "unverified": nothing stops alts from vouching for each other.
local _, H = ...

local Ratings = {}
H.Ratings = Ratings

local DECAY = 90 * 86400
local cache, dirty = {}, true

local function L() return H.db.ledger end

local function SplitNames(text)
    local names = {}
    for name in (text or ""):gmatch("[^,%s]+") do
        local full = H.FullName(name)
        if full then names[#names + 1] = full end
    end
    return names
end

--------------------------------------------------------------------------------
-- Parsing (author is the server's)
--------------------------------------------------------------------------------

function Ratings:Ingest(author, text, at, messageKey)
    if type(text) ~= "string" or type(author) ~= "string" then return false end
    local ledger = L()
    if messageKey then
        if ledger.seen[messageKey] then return false end
        ledger.seen[messageKey] = true
    end
    author = H.FullName(author)
    at = at or H.Now()
    local stored = false

    local short, healer, dungeon, members, organizer = text:match(
        "^%[H4H%-Done%]%s+#(%x%x%x%x)%s+(%S+)%s+completed%s+(.-)%s+for%s+(.-)%s+%(org%s+(%S+)%)")
    if short then
        if H.SameName(healer, author) then
            local set = {}
            for _, name in ipairs(SplitNames(members)) do set[H.Key(name)] = name end
            organizer = H.FullName(organizer)
            if organizer then set[H.Key(organizer)] = organizer end
            ledger.receipts[short .. ":" .. H.Key(author)] = { short = short, healer = author, organizer = organizer,
                dungeon = H.Clean(dungeon, 40), members = set, at = at }
            stored = true
        end
    end

    local rshort, value, target, note = text:match("^%[H4H%-Rate%]%s+#(%x%x%x%x)%s+([%+%-]1)%s+(%S+)%s*(.-)$")
    if rshort and H.FullName(target) then
        target = H.FullName(target)
        ledger.ratings[rshort .. ":" .. H.Key(author) .. ":" .. H.Key(target)] = { short = rshort, rater = author,
            target = target, value = tonumber(value), text = H.Clean(note, 80), at = at }
        stored = true
    end

    local pshort, actor, item, wished = text:match("^%[H4H%-Pact%]%s+#(%x%x%x%x)%s+(%S+)%s+took item:(%d+).-wished by (%S+)")
    if pshort and H.FullName(actor) then
        actor = H.FullName(actor)
        ledger.violations[pshort .. ":" .. H.Key(actor) .. ":" .. item] = { short = pshort, reporter = author,
            actor = actor, item = tonumber(item), wished = H.FullName(wished), at = at }
        stored = true
    end

    local cshort, cactor, citem = text:match("^%[H4H%-Clear%]%s+#(%x%x%x%x)%s+(%S+)%s+item:(%d+)")
    if cshort and H.FullName(cactor) then
        ledger.clears[cshort .. ":" .. H.Key(cactor) .. ":" .. citem] = { by = author, at = at }
        stored = true
    end

    local yshort, reply = text:match("^%[H4H%-Reply%]%s+#(%x%x%x%x)%s+(.+)$")
    if yshort then
        ledger.replies[yshort .. ":" .. H.Key(author)] = { short = yshort, author = author,
            text = H.Clean(reply, 160), at = at }
        stored = true
    end

    if stored then
        dirty = true
        H:Fire("LEDGER_CHANGED")
    end
    return stored
end

H:Listen("COMMUNITY_MESSAGE", function(kind, author, text, at, key)
    if kind == "ledger" then Ratings:Ingest(author, text, at, key) end
end)

--------------------------------------------------------------------------------
-- Validation and aggregation
--------------------------------------------------------------------------------

local function ReceiptsByShort()
    local index = {}
    for _, r in pairs(L().receipts) do
        index[r.short] = index[r.short] or {}
        table.insert(index[r.short], r)
    end
    return index
end

local function InReceipt(r, name)
    local key = H.Key(name)
    return key ~= nil and (H.Key(r.healer) == key or r.members[key] ~= nil)
end

local function FindReceipt(index, short, test)
    for _, r in ipairs(index[short] or {}) do
        if test(r) then return r end
    end
end

local function Bucket(stats, name)
    local key = H.Key(name)
    local entry = stats[key]
    if not entry then
        entry = { name = name, up = 0, down = 0, runs = 0, buyerRuns = 0, violations = 0, total = 0,
            last = nil, records = {}, notes = {} }
        stats[key] = entry
    end
    return entry
end

function Ratings:Rebuild()
    local stats = {}
    local index = ReceiptsByShort()
    local now = H.Now()
    for _, r in pairs(L().receipts) do
        Bucket(stats, r.healer).runs = Bucket(stats, r.healer).runs + 1
        for _, name in pairs(r.members) do
            if not H.SameName(name, r.healer) then
                local b = Bucket(stats, name)
                b.buyerRuns = b.buyerRuns + 1
            end
        end
    end
    for _, rating in pairs(L().ratings) do
        local valid = not H.SameName(rating.rater, rating.target) and FindReceipt(index, rating.short, function(r)
            return InReceipt(r, rating.rater) and InReceipt(r, rating.target)
        end)
        if valid then
            local b = Bucket(stats, rating.target)
            if rating.value > 0 then b.up = b.up + 1 else b.down = b.down + 1 end
            if rating.text ~= "" then
                b.notes[#b.notes + 1] = { rater = rating.rater, value = rating.value, text = rating.text, at = rating.at }
            end
        end
    end
    for key, v in pairs(L().violations) do
        local receipt = FindReceipt(index, v.short, function(r)
            return (H.SameName(v.reporter, r.healer) or H.SameName(v.reporter, r.organizer))
                and InReceipt(r, v.actor) and not H.SameName(v.reporter, v.actor)
        end)
        if receipt then
            local clear = L().clears[key]
            local cleared = clear and (H.SameName(clear.by, receipt.healer) or H.SameName(clear.by, receipt.organizer))
            local expired = now - (v.at or now) > DECAY
            local reply = L().replies[v.short .. ":" .. H.Key(v.actor)]
            local b = Bucket(stats, v.actor)
            b.total = b.total + 1
            if not cleared and not expired then
                b.violations = b.violations + 1
                if not b.last or v.at > b.last then b.last = v.at end
            end
            b.records[#b.records + 1] = { short = v.short, item = v.item, wished = v.wished, reporter = v.reporter,
                at = v.at, cleared = cleared and true or false, expired = expired, dungeon = receipt.dungeon,
                reply = reply and reply.text or nil }
        end
    end
    for _, b in pairs(stats) do
        table.sort(b.records, function(x, y) return (x.at or 0) > (y.at or 0) end)
        table.sort(b.notes, function(x, y) return (x.at or 0) > (y.at or 0) end)
    end
    cache, dirty = stats, false
end

local EMPTY = { up = 0, down = 0, runs = 0, buyerRuns = 0, violations = 0, total = 0, records = {}, notes = {} }

function Ratings:Stats(name)
    if dirty then self:Rebuild() end
    return cache[H.Key(name) or ""] or EMPTY
end

-- The Loot Pact Record: everyone with at least one record, most active first.
function Ratings:Board(search)
    if dirty then self:Rebuild() end
    local list = {}
    local needle = search and search ~= "" and search:lower() or nil
    for _, b in pairs(cache) do
        if b.total > 0 and (not needle or b.name:lower():find(needle, 1, true)) then list[#list + 1] = b end
    end
    table.sort(list, function(a, b)
        if a.violations ~= b.violations then return a.violations > b.violations end
        if (a.last or 0) ~= (b.last or 0) then return (a.last or 0) > (b.last or 0) end
        return a.name < b.name
    end)
    return list
end

--------------------------------------------------------------------------------
-- Posting (each from one click)
--------------------------------------------------------------------------------

local function Post(text)
    text = H.Truncate(text, 255)
    local sent = H.Community:Post("ledger", text)
    if sent and H.me then Ratings:Ingest(H.me, text, H.Now(), nil) end
    return sent
end

function Ratings.ReceiptText(c)
    local names = {}
    -- Everyone on the run, including contributors who declined to chip in: they were
    -- in the group, so they can rate and be rated.
    for _, m in ipairs(H.Contracts:MemberList(c)) do
        if m.role ~= "healer" then names[#names + 1] = H.Short(m.name) end
    end
    local paid = H.Contracts:PaidTotals(c)
    return ("%s #%s %s completed %s for %s (org %s) %s"):format(H.TAG_DONE, c.short, H.Short(c.healer),
        H.DungeonName(c.dungeon), table.concat(names, ", "), H.Short(c.organizer), H.FormatGold(paid))
end

function Ratings:PostReceipt(c)
    c.posted = c.posted or {}
    if c.posted.receipt then return end
    c.posted.receipt = true
    Post(Ratings.ReceiptText(c))
end

function Ratings:PostRating(c, target, value, note)
    note = H.Clean(note or "", 80)
    if H.HasRMT(note) then
        H.Print(H.RMT_WARNING)
        return false
    end
    c.rated = c.rated or {}
    c.rated[H.Key(target)] = value
    local text = ("%s #%s %s %s"):format(H.TAG_RATE, c.short, value > 0 and "+1" or "-1", H.Short(target))
    if note ~= "" then text = text .. " " .. note end
    Post(text)
    H:Fire("CONTRACTS_CHANGED", c.id)
    return true
end

function Ratings:PostViolation(c, v)
    v.posted = true
    local name = H.ItemName(v.item)
    Post(("%s #%s %s took item:%d (%s) wished by %s"):format(H.TAG_PACT, c.short, H.Short(v.actor), v.item,
        H.Clean(name, 60), H.Short(v.wished or "?")))
    H:Fire("CONTRACTS_CHANGED", c.id)
end

function Ratings:PostClear(c, v)
    v.clearPosted = true
    Post(("%s #%s %s item:%d handed back"):format(H.TAG_CLEAR, c.short, H.Short(v.actor), v.item))
    H:Fire("CONTRACTS_CHANGED", c.id)
end

function Ratings:PostReply(short, text)
    text = H.Clean(text or "", 160)
    if text == "" then return false end
    if H.HasRMT(text) then
        H.Print(H.RMT_WARNING)
        return false
    end
    Post(("%s #%s %s"):format(H.TAG_REPLY, short, text))
    return true
end

H:Listen("DB_READY", function()
    local n = 0
    for _ in pairs(L().seen) do n = n + 1 end
    if n > 5000 then wipe(L().seen) end -- records are keyed by meaning, so re-reading is harmless
    dirty = true
end)
