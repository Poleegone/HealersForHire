-- Healers for Hire: adverts.
--
-- A healer's advert is one readable line, built from their post plus a tagline:
--   [H4H] Holy Priest 60 healing for gold: Scholo 25g, Strat UD 25g. "0 wipes" Book via the Healers for Hire addon or /w me
-- One Advertise button cycles through the destinations, #listings (community) ->
-- Services -> LookingForGroup, sending ONE message per click. Each destination has
-- its own cooldown (90s minimum) and any two adverts are 30s apart at least. The
-- cooldowns use server time and are saved, so /reload doesn't reset them.
--
-- Every client reads "[H4H]" lines from chat channels, guild chat and the
-- community's #listings and turns them into listings (Market.lua).
local _, H = ...

local Ads = {}
H.Ads = Ads

Ads.MAX_BYTES = 255
Ads.DESTINATIONS = {
    { key = "listings", label = "#listings" },
    { key = "Services", label = "Services" },
    { key = "LookingForGroup", label = "LookingForGroup" },
}

local CLASS_WORDS = { priest = "PRIEST", druid = "DRUID", paladin = "PALADIN", shaman = "SHAMAN" }

--------------------------------------------------------------------------------
-- Building
--------------------------------------------------------------------------------

-- Offers of a post, in dungeon order: { { key, price, unit, minutes }, ... }
function Ads.SortedOffers(post)
    local list = {}
    for key, offer in pairs(post.offers or {}) do
        local d = H.Dungeon(key)
        if d and offer.enabled ~= false then
            list[#list + 1] = { key = key, price = offer.price or 0, unit = offer.unit or "run",
                minutes = offer.minutes or 45, order = d.order }
        end
    end
    table.sort(list, function(a, b) return a.order < b.order end)
    return list
end

function Ads.Build(post, classFile, level)
    post = post or (H.char and H.char.post) or {}
    classFile = classFile or H.myClass
    level = level or H.myLevel or 60
    local who = ("%s %s %d"):format(post.spec or "Healer", H.ClassName(classFile), level)
    local offers = {}
    for _, offer in ipairs(Ads.SortedOffers(post)) do
        offers[#offers + 1] = H.Dungeon(offer.key).short .. " " .. H.FormatPrice(offer.price, offer.unit)
    end
    local tagline = H.Clean(post.tagline or "", 80)
    local tail = "Book via the Healers for Hire addon or /w me"

    local function Compose(count, tag)
        local shown = {}
        for i = 1, count do shown[i] = offers[i] end
        local list = table.concat(shown, ", ")
        if count < #offers then list = list .. ", +" .. (#offers - count) .. " more" end
        local text = ("%s %s healing for gold: %s."):format(H.TAG, who, list)
        if tag ~= "" then text = text .. ' "' .. tag .. '"' end
        return text .. " " .. tail
    end

    local count = #offers
    local text = Compose(count, tagline)
    while #text > Ads.MAX_BYTES and count > 1 do
        count = count - 1
        text = Compose(count, tagline)
    end
    if #text > Ads.MAX_BYTES then
        local room = #tagline - (#text - Ads.MAX_BYTES)
        text = Compose(count, room > 3 and H.Truncate(tagline, room) or "")
    end
    return H.Truncate(text, Ads.MAX_BYTES)
end

--------------------------------------------------------------------------------
-- Parsing other healers' adverts
--------------------------------------------------------------------------------

local UNIT_SUFFIX = { hr = "hour", hour = "hour", boss = "boss" }

-- -> { classFile, spec, level, offers = { [key] = { price, unit } } } or nil
function Ads.Parse(text)
    if type(text) ~= "string" or H.IsSecret(text) then return nil end
    local body = text:match("^%s*%[H4H%]%s+(.*)$")
    if not body then return nil end
    local who, level, list = body:match("^(.-)%s+(%d+)%s+healing for gold:%s*(.-)%.")
    if not who then return nil end
    local spec, classWord = who:match("^(.-)%s*(%a+)$")
    local classFile = classWord and CLASS_WORDS[classWord:lower()]
    if not classFile then return nil end
    local result = { classFile = classFile, spec = H.Clean(spec, 20), level = tonumber(level), offers = {} }
    for item in (list .. ","):gmatch("%s*(.-)%s*,") do
        local name, rest = item:match("^(.-)%s+(%d.*)$")
        if not name then name, rest = item:match("^(.-)%s+(offers)$") end
        local d = name and H.DungeonFromText(name)
        if d then
            if rest == "offers" then
                result.offers[d.key] = { price = 0, unit = "offer" }
            else
                local suffix = rest:match("/(%a+)$")
                local price = H.ParseGold((rest:gsub("/%a+$", "")))
                if price then
                    result.offers[d.key] = { price = price, unit = UNIT_SUFFIX[suffix or ""] or "run" }
                end
            end
        end
    end
    result.tagline = text:match('"(.-)"')
    return result
end

local function HandleAd(text, sender, source, at, verified)
    if H.IsSecret(text) or H.IsSecret(sender) then return end
    if type(text) ~= "string" or not text:find("[H4H]", 1, true) then return end
    local parsed = Ads.Parse(text)
    if not parsed then return end
    local name = H.FullName(sender)
    if not name or H.SameName(name, H.me) then return end
    if H.Market then H.Market:SeenAd(name, parsed, text, source, at, verified) end
end

H:On("CHAT_MSG_CHANNEL", function(text, sender, _, channelName, _, _, _, _, baseName)
    if H.IsSecret(channelName) or H.IsSecret(baseName) then return end
    local channel = (type(baseName) == "string" and baseName ~= "" and baseName) or channelName
    local source = "channel"
    if type(channel) == "string" then
        local lower = channel:lower()
        if lower:find("services") then source = "Services"
        elseif lower:find("lookingforgroup") then source = "LookingForGroup" end
    end
    HandleAd(text, sender, source, H.Now(), false)
end)

H:On("CHAT_MSG_GUILD", function(text, sender)
    HandleAd(text, sender, "guild", H.Now(), false)
end)

H:Listen("COMMUNITY_MESSAGE", function(kind, author, text, at)
    if kind == "listings" then HandleAd(text, author, "community", at, true) end
end)

--------------------------------------------------------------------------------
-- Destinations and cooldowns
--------------------------------------------------------------------------------

function Ads:IsAvailable(key)
    if key == "listings" then return H.Community and H.Community:IsReady("listings") or false end
    local number = GetChannelName and GetChannelName(key)
    return type(number) == "number" and number > 0
end

-- Seconds until this destination may be used again (0 = ready).
function Ads:Wait(key)
    local s, c = H.db.settings, H.char
    local now = H.Now()
    local own = (c.adLast[key] or 0) + s.cooldownChannel - now
    local any = (c.adLastAny or 0) + s.cooldownGlobal - now
    return math.max(0, own, any)
end

function Ads:IsEnabled(key)
    return H.char.post.destinations[key] ~= false
end

-- The destination the next click goes to: (destination, nil), or (nil, wait, destination)
-- with the shortest wait when none is ready, or (nil, nil) when none can be used.
function Ads:Next()
    local list = Ads.DESTINATIONS
    local start = H.char.adCycle or 0
    local soonest, soonestWait
    for step = 1, #list do
        local index = (start + step - 1) % #list + 1
        local dest = list[index]
        if self:IsEnabled(dest.key) and self:IsAvailable(dest.key) then
            local wait = self:Wait(dest.key)
            if wait <= 0 then return dest, nil, index end
            if not soonestWait or wait < soonestWait then soonest, soonestWait = dest, wait end
        end
    end
    return nil, soonestWait, soonest
end

-- Why the player can't advertise right now, or nil.
function Ads:Problem()
    if not H:IsHealerClass() then return "Only Priests, Druids, Paladins and Shamans can post." end
    local post = H.char.post
    if #Ads.SortedOffers(post) == 0 then return "Add at least one dungeon and price in My Post." end
    if post.status == "away" then return "You are Away. Set yourself Available or Busy to advertise." end
    if H.HasRMT(post.tagline) then return H.RMT_WARNING end
    return nil
end

-- Sends the advert to the next ready destination. Call only from a click or a typed
-- command: it sends one visible message.
function Ads:Advertise()
    local problem = self:Problem()
    if problem then
        H.Print(problem)
        return false
    end
    local dest, wait, index = self:Next()
    if not dest then
        if wait then
            H.Print(("Next advert in %d seconds."):format(math.ceil(wait)))
        else
            H.Print("No destination available: join the Services or LookingForGroup channel, or the Healers for Hire community.")
        end
        return false
    end
    local text = Ads.Build(H.char.post)
    if dest.key == "listings" then
        H.Community:Post("listings", text)
    else
        local ok, err = H.SendChat(text, "CHANNEL", GetChannelName(dest.key))
        if not ok then
            H.Print("The advert wasn't sent: " .. tostring(err))
            return false
        end
    end
    local now = H.Now()
    H.char.adLast[dest.key] = now
    H.char.adLastAny = now
    H.char.adCycle = index
    if H.Market then H.Market:BroadcastGuild() end
    H:Fire("AD_SENT", dest.key)
    return true
end
