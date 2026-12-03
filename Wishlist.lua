-- Healers for Hire: wishlists.
--
-- Every member of a contract (the healer too, who rolls like the buyers) keeps a
-- wishlist of item IDs, with no limit. Everyone sees everyone's wishlist. An item
-- wished by one member is theirs to Need ("sole"); an item wished by two or more is
-- "contested" and the wishers Need-roll for it. Nothing here touches a real roll.
local _, H = ...

local Wishlist = {}
H.Wishlist = Wishlist

--------------------------------------------------------------------------------
-- Items
--------------------------------------------------------------------------------

-- All item IDs in a text: item links, "item:12345" and Wowhead-style "item=12345".
function Wishlist.ItemIDs(text)
    local ids, seen = {}, {}
    if type(text) ~= "string" or H.IsSecret(text) then return ids end
    for id in text:gmatch("item[:=](%d+)") do
        id = tonumber(id)
        if id and id > 0 and not seen[id] then
            seen[id] = true
            ids[#ids + 1] = id
        end
    end
    return ids
end

function Wishlist.ItemID(link)
    return Wishlist.ItemIDs(link)[1]
end

-- name, link, quality, icon (some may be nil until the client has the item cached)
function H.ItemInfo(itemID)
    if not itemID then return nil end
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local name, link, quality, _, _, _, _, _, _, icon
    if getInfo then
        local ok, n, l, q, _, _, _, _, _, _, ic = pcall(getInfo, itemID)
        if ok then name, link, quality, icon = n, l, q, ic end
    end
    if not icon then
        local getIcon = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
        if getIcon then icon = H.Try(getIcon, itemID) end
    end
    if not name and C_Item and C_Item.RequestLoadItemDataByID then
        pcall(C_Item.RequestLoadItemDataByID, itemID)
    end
    return name, link, quality, icon or 134400 -- question mark icon
end

function H.ItemName(itemID)
    return (H.ItemInfo(itemID)) or ("item " .. tostring(itemID))
end

H:On("GET_ITEM_INFO_RECEIVED", function()
    if H.itemInfoPending then return end
    H.itemInfoPending = true
    C_Timer.After(0.3, function()
        H.itemInfoPending = false
        H:Fire("ITEM_INFO")
    end)
end)

--------------------------------------------------------------------------------
-- Tally: who wants what
--------------------------------------------------------------------------------

-- members: { { name, wish = { itemID, ... } }, ... }
-- -> [itemID] = { wishers = { name, ... }, contested = bool }
function Wishlist.Tally(members)
    local items = {}
    for _, m in ipairs(members or {}) do
        local seen = {}
        for _, id in ipairs(m.wish or {}) do
            if not seen[id] then
                seen[id] = true
                items[id] = items[id] or { wishers = {} }
                table.insert(items[id].wishers, m.name)
            end
        end
    end
    for _, entry in pairs(items) do entry.contested = #entry.wishers >= 2 end
    return items
end

function Wishlist.Wants(member, itemID)
    for _, id in ipairs(member and member.wish or {}) do
        if id == itemID then return true end
    end
    return false
end

-- Plain-language guidance for one item: text, and "mine"/"other"/"contested"/nil.
function Wishlist.Advice(itemID, members, me)
    local entry = Wishlist.Tally(members)[itemID]
    if not entry then return nil, nil end
    local names = {}
    local mine = false
    for _, name in ipairs(entry.wishers) do
        if H.SameName(name, me) then
            mine = true
            names[#names + 1] = "You"
        else
            names[#names + 1] = H.Short(name)
        end
    end
    if entry.contested then
        return "Contested: " .. table.concat(names, ", ") .. " -> wishers Need", "contested"
    end
    if mine then return "On your wishlist -> Need", "mine" end
    return ("Wishlisted by %s -> %s Needs, others pass"):format(names[1], names[1]), "other"
end

-- The contract loot is being shared under right now: a started contract I'm in,
-- else a ready/accepted one whose healer is in my group.
function Wishlist.ActiveContract()
    if not H.Contracts then return nil end
    local fallback
    for _, c in pairs(H.char.contracts) do
        if c.state == "started" then return c end
        if (c.state == "ready" or c.state == "accepted") and not fallback then
            local other = H.SameName(c.healer, H.me) and c.organizer or c.healer
            if H:InGroupWith(other) then fallback = c end
        end
    end
    return fallback
end
