-- Healers for Hire: loot pact violations.
--
-- The pact: during a contract, members Need only on items on their own wishlist;
-- contested items are rolled between their wishers. The addon can never block or
-- force a roll. It notices broken pacts from the game's loot lines and records them:
--   * group loot: a member selected Need on an item they didn't wishlist that another
--     member did, and won it ("need");
--   * master loot: a member received such an item ("assigned"; the healer or
--     organizer decides whether to post it).
-- Only the healer's and the organizer's clients record violations (the healer's copy
-- travels to everyone in R). Every member's client watches, so the winner gets a
-- hand-back prompt when the game allows trading looted items for 2 hours. Handing
-- the item to the wisher clears the violation (message H).
-- Posting to the Loot Pact Record is a separate click (Ratings.lua).
local _, H = ...

local Violations = {}
H.Violations = Violations

local needs = {}               -- [actorKey:itemID] = GetTime() they selected Need
local prompted = {}            -- [contractId:itemID] = true, hand-back prompt shown
local NEED_MEMORY = 600

--------------------------------------------------------------------------------
-- Loot line patterns, built from the client's own strings
--------------------------------------------------------------------------------

local function ToPattern(format)
    if type(format) ~= "string" then return nil end
    -- Escape magic characters (not %), then turn %s / %d into captures.
    local pattern = format:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
    pattern = pattern:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
    return "^" .. pattern .. "$"
end

local PATTERNS = {
    need = { ToPattern(LOOT_ROLL_NEED or "%s has selected Need for: %s"), self = false },
    needSelf = { ToPattern(LOOT_ROLL_NEED_SELF or "You have selected Need for: %s"), self = true },
    receive = { ToPattern(LOOT_ITEM or "%s receives loot: %s."), self = false },
    receiveMultiple = { ToPattern(LOOT_ITEM_MULTIPLE or "%s receives loot: %sx%d."), self = false },
    receiveSelf = { ToPattern(LOOT_ITEM_SELF or "You receive loot: %s."), self = true },
    receiveSelfMultiple = { ToPattern(LOOT_ITEM_SELF_MULTIPLE or "You receive loot: %sx%d."), self = true },
}

-- "need"/"receive", actor, itemID from one loot line, or nil.
function Violations.ParseLootLine(text)
    if type(text) ~= "string" or H.IsSecret(text) then return nil end
    for kind, p in pairs(PATTERNS) do
        if p[1] then
            local a, b = text:match(p[1])
            if a then
                local actor, link
                if p.self then actor, link = H.me, a else actor, link = a, b end
                local item = H.Wishlist.ItemID(link)
                if item and actor then
                    return (kind:find("^need") and "need" or "receive"), H.FullName(actor), item
                end
            end
        end
    end
    return nil
end

local function LootMethod()
    local get = (C_PartyInfo and C_PartyInfo.GetLootMethod) or GetLootMethod
    if not get then return nil end
    local ok, method = pcall(get)
    if not ok or H.IsSecret(method) then return nil end
    if type(method) == "number" and Enum and Enum.LootMethod then
        for name, value in pairs(Enum.LootMethod) do
            if value == method then return name:lower() end
        end
    end
    return type(method) == "string" and method:lower() or nil
end
Violations.LootMethod = LootMethod

--------------------------------------------------------------------------------
-- Recording
--------------------------------------------------------------------------------

local function Find(c, actor, item)
    for _, v in ipairs(c.violations or {}) do
        if H.SameName(v.actor, actor) and v.item == item then return v end
    end
end

local function OtherWisher(c, actor, item)
    for _, m in ipairs(H.Contracts:MemberList(c)) do
        if not H.SameName(m.name, actor) and H.Wishlist.Wants(m, item) then return m.name end
    end
end

local function MaybeAutoBlock(c, v)
    if not H.db.settings.autoBlock or v.cleared or v.kind ~= "need" then return end
    if H.SameName(v.actor, H.me) or H:IsBlocked(v.actor) then return end
    H:Block(v.actor, "auto: loot pact #" .. (c.short or "?"))
    H.Print(("%s was added to your block list (loot pact). Undo in Settings."):format(H.Short(v.actor)))
end

local function PromptHandBack(c, v)
    if not BIND_TRADE_TIME_REMAINING or v.cleared then return end
    local key = c.id .. ":" .. v.item
    if prompted[key] then return end
    prompted[key] = true
    local wisher = v.wished
    H:Notify({ kind = "handback", sticky = true, title = "Hand it back?",
        text = ("%s wishlisted %s. Trade it to them within 2 hours to keep your record clean."):format(
            H.Short(wisher or "?"), H.ItemName(v.item)),
        buttons = { { label = "Open trade", fn = function()
            local inGroup, unit = H:InGroupWith(wisher)
            if inGroup and InitiateTrade then pcall(InitiateTrade, unit) else H.Print("They aren't in your group.") end
        end } } })
end

-- Applies one loot event to the active contract.
function Violations:OnLoot(kind, actor, item)
    local c = H.Wishlist.ActiveContract()
    if not c then return end
    local key = (H.Key(actor) or "") .. ":" .. item
    if kind == "need" then
        needs[key] = GetTime()
        return
    end
    -- kind == "receive"
    local member = H.Contracts:Member(c, actor)
    if not member then return end
    if H.Wishlist.Wants(member, item) then
        if H.SameName(actor, H.me) then
            c.won = c.won or {}
            table.insert(c.won, item)
        end
        return
    end
    local wished = OtherWisher(c, actor, item)
    if not wished then return end
    local violationKind
    if needs[key] and GetTime() - needs[key] < NEED_MEMORY then
        violationKind = "need"
    elseif LootMethod() == "master" or LootMethod() == "masterlooter" then
        violationKind = "assigned"
    else
        return
    end
    needs[key] = nil
    local v = Find(c, actor, item) or { actor = actor, item = item, wished = wished, at = H.Now(), kind = violationKind }
    if H.SameName(actor, H.me) then PromptHandBack(c, v) end
    if c.myRole ~= "healer" and c.myRole ~= "organizer" then return end
    if not Find(c, actor, item) then
        c.violations = c.violations or {}
        table.insert(c.violations, v)
    end
    MaybeAutoBlock(c, v)
    if c.myRole == "healer" then H.Contracts:Push(c) else H:Fire("CONTRACTS_CHANGED", c.id) end
    H:Notify({ kind = "violation", title = "Loot pact broken",
        text = ("%s took %s, wishlisted by %s."):format(H.Short(actor), H.ItemName(item), H.Short(wished)),
        buttons = { { label = "View", fn = function() H.UI:Open("contracts", c.id) end } } })
end

H:On("CHAT_MSG_LOOT", function(text)
    local kind, actor, item = Violations.ParseLootLine(text)
    if kind then Violations:OnLoot(kind, actor, item) end
end)

--------------------------------------------------------------------------------
-- Hand-backs
--------------------------------------------------------------------------------

function Violations:Clear(c, actor, item)
    local v = Find(c, actor, item)
    if not v or v.cleared then return false end
    v.cleared = true
    if c.myRole == "healer" then H.Contracts:Push(c) else H:Fire("CONTRACTS_CHANGED", c.id) end
    return true
end

-- A trade finished: did an item someone took against the pact go back to its wisher?
H:Listen("TRADE_COMPLETED", function(partner, _, targetItems, playerItems)
    for _, c in pairs(H.char.contracts) do
        for _, v in ipairs(c.violations or {}) do
            if not v.cleared then
                local received = H.SameName(v.actor, partner) and H.SameName(v.wished, H.me)
                local gave = H.SameName(v.actor, H.me) and H.SameName(v.wished, partner)
                local list = received and targetItems or (gave and playerItems) or {}
                for _, id in ipairs(list) do
                    if id == v.item then
                        local payload = H.Comm.Pack("H", c.id, v.actor, v.item)
                        H.Comm:Send(payload, "WHISPER", c.healer, "high")
                        if not H.SameName(c.organizer, c.healer) then H.Comm:Send(payload, "WHISPER", c.organizer, "high") end
                        Violations:Clear(c, v.actor, v.item)
                    end
                end
            end
        end
    end
end)

H.Comm:Register("H", function(f, sender)
    local c = H.Contracts:Get(f[2])
    if not c or (c.myRole ~= "healer" and c.myRole ~= "organizer") then return end
    local actor, item = H.FullName(f[3]), tonumber(f[4])
    local v = actor and item and Find(c, actor, item)
    if not v or not (H.SameName(sender, v.actor) or H.SameName(sender, v.wished)) then return end
    if Violations:Clear(c, actor, item) then
        H:Notify({ kind = "handback", title = "Item handed back",
            text = ("%s handed %s to %s."):format(H.Short(actor), H.ItemName(item), H.Short(v.wished or "?")) })
    end
end)

-- After the healer's copy of a contract arrives: prompt and auto-block as needed.
function Violations:AfterSync(c)
    for _, v in ipairs(c.violations or {}) do
        if H.SameName(v.actor, H.me) then PromptHandBack(c, v) else MaybeAutoBlock(c, v) end
    end
end
