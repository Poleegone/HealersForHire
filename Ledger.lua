-- Healers for Hire: payments.
--
-- Payment is due upfront. Only the healer confirms a payment. The healer's client
-- watches its own trade window, read-only: when a trade with a contract member
-- completes with gold in it, a toast offers "Received 25g from Bob -> apply to
-- #c7f3?". Clicking Apply records it and, if the setting is on, sends one party
-- line (the click is what sends it). The healer can also confirm by hand.
--
-- The addon never opens, fills or accepts a trade, and never moves gold.
local _, H = ...

local Ledger = {}
H.Ledger = Ledger

local trade = { partner = nil, money = 0, targetItems = {}, playerItems = {} }
Ledger.trade = trade

--------------------------------------------------------------------------------
-- Status of one payer
--------------------------------------------------------------------------------

-- "confirmed", "sent", "owed", "chipin" (waiting for their answer), "declined", "covered" or nil (healer)
function Ledger.Status(m)
    if not m or m.role == "healer" then return nil end
    if m.chip == "pending" then return "chipin" end
    if (m.share or 0) <= 0 then
        if m.chip == "declined" then return "declined" end
        if m.chip == "organizer" then return "covered" end
        return "confirmed"
    end
    if (m.paid or 0) >= m.share then return "confirmed" end
    if m.sent then return "sent" end
    return "owed"
end

Ledger.STATUS_TEXT = {
    confirmed = "Confirmed", sent = "Sent - awaiting healer", owed = "Owed", chipin = "Asked to chip in",
    declined = "Declined - organizer covers", covered = "Covered by organizer",
}

--------------------------------------------------------------------------------
-- Applying a payment (healer, from a click)
--------------------------------------------------------------------------------

function Ledger:ReceiptLine(c, name, amount)
    local paid, due = H.Contracts:PaidTotals(c)
    return ("%s Received %s from %s (%s / %s paid)"):format(H.TAG, H.FormatGold(amount), H.Short(name),
        H.FormatGold(paid), H.FormatGold(due))
end

-- Records `amount` copper from `name` on contract `id`. fromClick: send the party
-- receipt line (only ever true when a player clicked Apply or Confirm).
function Ledger:Apply(id, name, amount, fromClick)
    local c = H.Contracts:Get(id)
    if not c or c.myRole ~= "healer" or H.Contracts.TERMINAL[c.state] then return false end
    local m = H.Contracts:Member(c, name)
    amount = math.floor(tonumber(amount) or 0)
    if not m or m.role == "healer" or amount <= 0 then return false end
    local owed = math.max(0, (m.share or 0) - (m.paid or 0))
    m.paid = (m.paid or 0) + math.min(amount, owed)
    if amount > owed then m.tip = (m.tip or 0) + (amount - owed) end
    m.sent = false
    H.Contracts:Push(c)
    H.Contracts:CheckReady(c)
    if fromClick and H.db.settings.partyReceipts and IsInGroup and IsInGroup() then
        H.SendChat(self:ReceiptLine(c, m.name, amount), "PARTY")
    end
    return true
end

-- Manual confirm of a payer's whole remaining share.
function Ledger:Confirm(id, name)
    local c = H.Contracts:Get(id)
    local m = c and H.Contracts:Member(c, name)
    if not m then return false end
    return self:Apply(id, name, math.max(0, (m.share or 0) - (m.paid or 0)), true)
end

-- The open contract `name` owes me money on, oldest first.
function Ledger:OwingContract(name)
    for _, c in ipairs(H.Contracts:HealerContracts(H.Contracts.OPEN)) do
        local m = H.Contracts:Member(c, name)
        if m and m.role ~= "healer" and (m.paid or 0) < (m.share or 0) then return c, m end
    end
    for _, c in ipairs(H.Contracts:HealerContracts({ requested = true })) do
        local m = H.Contracts:Member(c, name)
        if m and m.role ~= "healer" and (m.paid or 0) < (m.share or 0) then return c, m end
    end
    return nil
end

function Ledger:OnTradeComplete(partner, money)
    if not partner or (money or 0) <= 0 then return end
    local c = self:OwingContract(partner)
    if not c then return end
    local id = c.id
    H:Notify({ kind = "payment", sticky = true, title = "Gold received",
        text = ("Received %s from %s -> apply to #%s (%s)?"):format(H.FormatGold(money), H.Short(partner), c.short,
            H.DungeonName(c.dungeon)),
        buttons = {
            { label = "Apply", fn = function() Ledger:Apply(id, partner, money, true) end },
            { label = "Ignore", fn = function() end },
        } })
end

--------------------------------------------------------------------------------
-- Watching the trade window (read-only)
--------------------------------------------------------------------------------

local function ReadItems()
    wipe(trade.targetItems)
    wipe(trade.playerItems)
    local slots = (MAX_TRADE_ITEMS or 7) - 1 -- the last slot is "will not be traded"
    for i = 1, slots do
        local target = GetTradeTargetItemLink and H.Try(GetTradeTargetItemLink, i)
        local player = GetTradePlayerItemLink and H.Try(GetTradePlayerItemLink, i)
        local targetId = target and H.Wishlist.ItemID(target)
        local playerId = player and H.Wishlist.ItemID(player)
        if targetId then trade.targetItems[#trade.targetItems + 1] = targetId end
        if playerId then trade.playerItems[#trade.playerItems + 1] = playerId end
    end
end

local function ReadMoney()
    local money = GetTargetTradeMoney and H.Try(GetTargetTradeMoney)
    if type(money) == "number" then trade.money = money end
end

H:On("TRADE_SHOW", function()
    trade.partner = H.UnitFullName("NPC")
    trade.money = 0
    wipe(trade.targetItems)
    wipe(trade.playerItems)
end)

for _, event in ipairs({ "TRADE_MONEY_CHANGED", "TRADE_ACCEPT_UPDATE", "TRADE_TARGET_ITEM_CHANGED",
    "TRADE_PLAYER_ITEM_CHANGED" }) do
    H:On(event, function()
        trade.partner = trade.partner or H.UnitFullName("NPC")
        ReadMoney()
        ReadItems()
    end)
end

H:On("UI_INFO_MESSAGE", function(_, message)
    if H.IsSecret(message) or not ERR_TRADE_COMPLETE or message ~= ERR_TRADE_COMPLETE then return end
    local partner, money = trade.partner, trade.money
    local targetItems, playerItems = H.CopyList(trade.targetItems), H.CopyList(trade.playerItems)
    trade.partner, trade.money = nil, 0
    if not partner then return end
    Ledger:OnTradeComplete(partner, money)
    H:Fire("TRADE_COMPLETED", partner, money, targetItems, playerItems)
end)
