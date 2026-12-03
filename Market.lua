-- Healers for Hire: the list of healers (listings) and the details exchange.
--
-- A listing starts as a "stub" from a seen advert. When the Browse page shows it,
-- this client asks the healer for details with one hidden whisper (Q), at most once
-- a minute per healer and six a minute overall. The healer's client answers (P) with
-- the post: status, prices, tagline, queue, and the wishlists on its contracts.
-- Healers also send P to their guild (hidden) when they advertise.
local _, H = ...

local Market = {}
H.Market = Market

Market.listings = {}            -- [key] = listing

local EXPIRE = 2 * 3600
local REQUEST_GAP = 60
local REQUESTS_PER_MINUTE = 6
local ANSWER_GAP = 20
local GUILD_GAP = 300

local requestTimes = {}         -- GetTime() of our recent Q sends
local answered = {}             -- [key] = GetTime() we last answered them
local lastGuildBroadcast = -GUILD_GAP
local offline = {}              -- [key] = GetTime() the game said they're offline

local function NewListing(name)
    return { name = name, key = H.Key(name), sources = {}, offers = {}, wishlists = {},
        firstSeen = H.Now(), lastAd = 0 }
end

function Market:Get(name)
    if H.SameName(name, H.me) then return self:SelfListing() end
    return self.listings[H.Key(name) or ""]
end

--------------------------------------------------------------------------------
-- Adverts
--------------------------------------------------------------------------------

function Market:SeenAd(name, parsed, text, source, at, verified)
    if H:IsBlocked(name) then return end
    local key = H.Key(name)
    local listing = self.listings[key]
    local isNew = not listing or (H.Now() - (listing.lastAd or 0) > 600)
    if not listing then
        listing = NewListing(name)
        self.listings[key] = listing
    end
    listing.sources[source] = at or H.Now()
    listing.lastAd = math.max(listing.lastAd or 0, at or H.Now())
    listing.adText = text
    listing.verified = listing.verified or verified or false
    if not listing.detailsAt then
        -- Until details arrive, the advert is all we know.
        listing.classFile = parsed.classFile
        listing.spec = parsed.spec
        listing.level = parsed.level
        listing.tagline = parsed.tagline
        listing.offers = parsed.offers
    end
    offline[key] = nil
    H:Fire("LISTINGS_CHANGED", key)
    if isNew and H:IsFavorite(name) and H.Now() - (at or 0) < 300 then
        H:Notify({ kind = "favorite", title = "Favorite healer advertising",
            text = H.Short(name) .. " is taking bookings.",
            buttons = { { label = "View", fn = function() H.UI:Open("browse", name) end } } })
    end
end

--------------------------------------------------------------------------------
-- Details: Q (ask) and P (post)
--------------------------------------------------------------------------------

function Market:RequestDetails(name, force)
    local listing = self:Get(name)
    if not listing or H:IsBlocked(name) then return false end
    local now = GetTime()
    if not force and listing.requestedAt and now - listing.requestedAt < REQUEST_GAP then return false end
    for i = #requestTimes, 1, -1 do
        if now - requestTimes[i] > 60 then table.remove(requestTimes, i) end
    end
    if #requestTimes >= REQUESTS_PER_MINUTE then return false end
    requestTimes[#requestTimes + 1] = now
    listing.requestedAt = now
    return H.Comm:Send(H.Comm.Pack("Q", H.PROTOCOL), "WHISPER", name, "high")
end

local function EncodeOffers(post)
    local parts = {}
    for _, offer in ipairs(H.Ads.SortedOffers(post)) do
        parts[#parts + 1] = ("%s:%d:%s:%d"):format(offer.key, offer.price, offer.unit, offer.minutes)
    end
    return table.concat(parts, ",")
end

local function DecodeOffers(text)
    local offers = {}
    for key, price, unit, minutes in (text or ""):gmatch("([%w_]+):(%d+):(%a+):(%d+)") do
        if H.Dungeon(key) and H.UNIT_BY_KEY[unit] then
            offers[key] = { price = tonumber(price), unit = unit, minutes = tonumber(minutes) }
        end
    end
    return offers
end

-- Wishlists on the healer's open contracts: "cid~dungeon~state~name:item.item/name:item;..."
local function EncodeWishlists()
    local parts = {}
    for _, c in ipairs(H.Contracts:HealerOpen()) do
        local members = {}
        for _, m in ipairs(H.Contracts:MemberList(c)) do
            if #m.wish > 0 then members[#members + 1] = m.name .. ":" .. table.concat(m.wish, ".") end
        end
        parts[#parts + 1] = table.concat({ c.id, c.dungeon, c.state, table.concat(members, "/") }, "~")
    end
    return table.concat(parts, ";")
end

local function DecodeWishlists(text)
    local list = {}
    for entry in (text or ""):gmatch("[^;]+") do
        local id, dungeon, state, members = entry:match("^(.-)~(.-)~(.-)~(.*)$")
        if id then
            local wl = { id = id, dungeon = dungeon, state = state, members = {} }
            for member in members:gmatch("[^/]+") do
                local name, items = member:match("^(.-):(.*)$")
                if name and H.FullName(name) then
                    local wish = {}
                    for item in items:gmatch("%d+") do wish[#wish + 1] = tonumber(item) end
                    wl.members[#wl.members + 1] = { name = H.FullName(name), wish = wish }
                end
            end
            list[#list + 1] = wl
        end
    end
    return list
end
Market.DecodeWishlists = DecodeWishlists

function Market:BuildPost()
    local post = H.char.post
    local queue, nextFree = H.Contracts:QueueInfo()
    return H.Comm.Pack("P", H.PROTOCOL, H.version, H.myClass or "", H.myLevel or 0, post.spec or "",
        post.status or "available", nextFree or 0, H.Clean(post.tagline or "", 80), post.mlRequired and 1 or 0,
        queue or 0, EncodeOffers(post), EncodeWishlists())
end

function Market:CanPost()
    return H:IsHealerClass() and #H.Ads.SortedOffers(H.char.post) > 0
end

-- My own listing, built live from My Post (adverts from yourself are never read
-- back, so this is how you see yourself in Browse). nil when off or nothing to show.
function Market:SelfListing()
    if not H.me or not H.db or H.db.settings.showOwnListing == false or not self:CanPost() then return nil end
    local post = H.char.post
    local queue, nextFree = H.Contracts:QueueInfo()
    local offers = {}
    for _, offer in ipairs(H.Ads.SortedOffers(post)) do
        offers[offer.key] = { price = offer.price, unit = offer.unit, minutes = offer.minutes }
    end
    local sources, lastAd = {}, 0
    for key, at in pairs(H.char.adLast or {}) do
        local source = key == "listings" and "community" or key
        sources[source] = at
        lastAd = math.max(lastAd, at)
    end
    return {
        name = H.me, key = H.Key(H.me), isMine = true, verified = true,
        classFile = H.myClass, spec = post.spec, level = H.myLevel, status = post.status or "available",
        tagline = H.Clean(post.tagline or "", 80), mlRequired = post.mlRequired, queue = queue, nextFree = nextFree,
        offers = offers, wishlists = DecodeWishlists(EncodeWishlists()),
        sources = sources, lastAd = lastAd > 0 and lastAd or H.Now(), detailsAt = H.Now(),
    }
end

H.Comm:Register("Q", function(fields, sender)
    if fields[2] ~= H.PROTOCOL or not Market:CanPost() then return end
    local key = H.Key(sender)
    local now = GetTime()
    if answered[key] and now - answered[key] < ANSWER_GAP then return end
    answered[key] = now
    H.Comm:Send(Market:BuildPost(), "WHISPER", sender, "low")
end)

H.Comm:Register("P", function(fields, sender, dist)
    if fields[2] ~= H.PROTOCOL or (dist ~= "WHISPER" and dist ~= "GUILD") then return end
    local classFile = fields[4]
    if not H.HEALER_CLASSES[classFile] then return end
    local key = H.Key(sender)
    local listing = Market.listings[key]
    if not listing then
        if dist ~= "GUILD" then return end -- a whisper we never asked for
        listing = NewListing(sender)
        listing.sources.guild = H.Now()
        listing.lastAd = H.Now()
        Market.listings[key] = listing
    end
    listing.version = H.Clean(fields[3], 16)
    listing.classFile = classFile
    listing.level = tonumber(fields[5]) or listing.level
    listing.spec = H.Clean(fields[6], 20)
    local status = fields[7]
    listing.status = (status == "busy" or status == "away") and status or "available"
    listing.nextFree = tonumber(fields[8])
    if listing.nextFree == 0 then listing.nextFree = nil end
    listing.tagline = H.Clean(fields[9], 80)
    listing.mlRequired = fields[10] == "1"
    listing.queue = tonumber(fields[11]) or 0
    listing.offers = DecodeOffers(fields[12])
    listing.wishlists = DecodeWishlists(fields[13])
    listing.detailsAt = H.Now()
    offline[key] = nil
    H:Fire("LISTINGS_CHANGED", key)
end)

-- Hidden copy of my post to my guild, at most every 5 minutes.
function Market:BroadcastGuild()
    if not (IsInGuild and IsInGuild()) or not self:CanPost() then return end
    local now = GetTime()
    if now - lastGuildBroadcast < GUILD_GAP then return end
    lastGuildBroadcast = now
    H.Comm:Send(self:BuildPost(), "GUILD", nil, "low")
end

--------------------------------------------------------------------------------
-- Presence
--------------------------------------------------------------------------------

function Market:MarkOffline(name)
    local key = H.Key(name)
    if key then
        offline[key] = GetTime()
        H:Fire("LISTINGS_CHANGED", key)
    end
end

-- true, false or nil (unknown)
function Market:IsOnline(name)
    if H.SameName(name, H.me) then return true end
    local key = H.Key(name)
    if offline[key] and GetTime() - offline[key] < 600 then return false end
    local community = H.Community and H.Community:IsOnline(name)
    if community ~= nil then return community end
    if H.Comm:HeardRecently(name, 600) then return true end
    local listing = self.listings[key]
    if listing and H.Now() - (listing.lastAd or 0) < 900 then return true end
    return nil
end

--------------------------------------------------------------------------------
-- Querying (pure; the Browse page calls this)
--------------------------------------------------------------------------------

function Market:CheapestPrice(listing, dungeonKey)
    local best
    for key, offer in pairs(listing.offers or {}) do
        if (not dungeonKey or key == dungeonKey) and offer.unit ~= "offer" then
            if not best or offer.price < best then best = offer.price end
        end
    end
    return best
end

local function Matches(listing, filters)
    if H:IsBlocked(listing.name) then return false end
    if filters.dungeon and not (listing.offers or {})[filters.dungeon] then return false end
    if filters.maxPrice then
        local price = Market:CheapestPrice(listing, filters.dungeon)
        local hasOffer = filters.dungeon and listing.offers[filters.dungeon] and listing.offers[filters.dungeon].unit == "offer"
        if not hasOffer and (not price or price > filters.maxPrice) then return false end
    end
    if filters.onlineOnly and Market:IsOnline(listing.name) == false then return false end
    if filters.availableOnly and (listing.status or "available") ~= "available" then return false end
    if filters.favoritesOnly and not H:IsFavorite(listing.name) then return false end
    if filters.search and filters.search ~= "" then
        local needle = filters.search:lower()
        local hay = { listing.name, listing.spec or "", listing.tagline or "", H.ClassName(listing.classFile) }
        for key in pairs(listing.offers or {}) do hay[#hay + 1] = H.DungeonName(key) end
        local found = false
        for _, text in ipairs(hay) do
            if text:lower():find(needle, 1, true) then found = true break end
        end
        if not found then return false end
    end
    return true
end

local function Score(listing)
    local score = 0
    if H:IsFavorite(listing.name) then score = score + 1000 end
    if (listing.status or "available") == "available" then score = score + 100 end
    if Market:IsOnline(listing.name) ~= false then score = score + 50 end
    if H.Ratings then
        local stats = H.Ratings:Stats(listing.name)
        score = score + math.max(-40, math.min(40, (stats.up - stats.down) * 2)) - stats.violations * 20
    end
    return score
end

function Market:Query(filters)
    filters = filters or {}
    local list = {}
    for _, listing in pairs(self.listings) do
        if Matches(listing, filters) then list[#list + 1] = listing end
    end
    local mine = self:SelfListing()
    if mine and Matches(mine, filters) then list[#list + 1] = mine end
    local sort = filters.sort or "recommended"
    table.sort(list, function(a, b)
        if sort == "price" then
            local pa = Market:CheapestPrice(a, filters.dungeon) or math.huge
            local pb = Market:CheapestPrice(b, filters.dungeon) or math.huge
            if pa ~= pb then return pa < pb end
        elseif sort == "rating" and H.Ratings then
            local sa, sb = H.Ratings:Stats(a.name), H.Ratings:Stats(b.name)
            local ra, rb = sa.up - sa.down, sb.up - sb.down
            if ra ~= rb then return ra > rb end
        elseif sort == "newest" then
            if (a.lastAd or 0) ~= (b.lastAd or 0) then return (a.lastAd or 0) > (b.lastAd or 0) end
        else
            local sa, sb = Score(a), Score(b)
            if sa ~= sb then return sa > sb end
            if (a.lastAd or 0) ~= (b.lastAd or 0) then return (a.lastAd or 0) > (b.lastAd or 0) end
        end
        return a.key < b.key
    end)
    return list
end

-- Listings fall off 2 hours after their last advert or details.
C_Timer.NewTicker(60, function()
    local now = H.Now()
    local changed = false
    for key, listing in pairs(Market.listings) do
        local last = math.max(listing.lastAd or 0, listing.detailsAt or 0)
        if now - last > EXPIRE then
            Market.listings[key] = nil
            changed = true
        end
    end
    if changed then H:Fire("LISTINGS_CHANGED") end
end)

H:Listen("SOCIAL_CHANGED", function() H:Fire("LISTINGS_CHANGED") end)
