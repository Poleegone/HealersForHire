-- Healers for Hire: shared namespace, saved data, helpers, events and slash commands.
--
-- Every file receives (addonName, H) from the game and publishes its parts on H.
-- Files resolve each other at call time, so the .toc order only matters for what
-- a file reads while it loads (Core first, data second).
local ADDON, H = ...
_G.HealersForHire = H -- one global, for /dump and the offline test harness

local GetMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
H.ADDON = ADDON
H.version = (GetMetadata and GetMetadata(ADDON, "Version")) or "dev"
if H.version:find("@", 1, true) then H.version = "dev" end -- a git checkout the packager hasn't stamped
H.PROTOCOL = "1"
H.TITLE = "Healers for Hire"

-- Plain-text tags. Chat and community messages can't carry colour codes, and the
-- game font has no check marks or stars, so these stay ASCII.
H.TAG = "[H4H]"            -- an advert
H.TAG_DONE = "[H4H-Done]"  -- healer's completion receipt (#ledger)
H.TAG_RATE = "[H4H-Rate]"  -- a rating (#ledger)
H.TAG_PACT = "[H4H-Pact]"  -- a loot pact violation (#ledger)
H.TAG_CLEAR = "[H4H-Clear]" -- a violation made good (#ledger)
H.TAG_REPLY = "[H4H-Reply]" -- the accused's reply (#ledger)

H.HEALER_CLASSES = { PRIEST = true, DRUID = true, PALADIN = true, SHAMAN = true }
H.SPECS = {
    PRIEST = { "Holy", "Discipline" },
    DRUID = { "Restoration" },
    PALADIN = { "Holy" },
    SHAMAN = { "Restoration" },
}

--------------------------------------------------------------------------------
-- Saved data
--------------------------------------------------------------------------------

local ACCOUNT_DEFAULTS = {
    settings = {
        notifyToast = true,
        notifySound = true,
        notifyBadge = true,
        notifyChat = true,
        partyReceipts = true,       -- party line when the healer confirms a payment
        autoBlock = false,          -- block players with a recorded violation in your contract
        showOwnListing = true,      -- show my own post in Browse (built from My Post)
        minimapHide = false,
        minimapAngle = 215,
        scale = 1,
        communityName = "Healers for Hire",
        clubId = nil,               -- chosen community (string id), nil = find by name
        listingsStream = "listings",
        ledgerStream = "ledger",
        cooldownChannel = 90,       -- seconds between adverts to one destination (never lower)
        cooldownGlobal = 30,        -- seconds between any two adverts (never lower)
        window = nil,               -- { point, x, y, w, h }
    },
    favorites = {},                 -- [key] = true
    blocks = {},                    -- [key] = { name, at, reason }
    history = {},                   -- finished contracts, newest last (capped)
    ledger = {                      -- parsed #ledger messages, kept past the club's history window
        seen = {},                  -- [messageKey] = true
        receipts = {},              -- [short] = { healer, organizer, dungeon, members = { [key] = name }, at, author }
        ratings = {},               -- [short:rater:target] = { rater, target, value, text, at, short }
        violations = {},            -- [short:actor:item] = { reporter, actor, item, wished, at, short }
        clears = {},                -- [short:actor:item] = { by, at }
        replies = {},               -- [short:author] = { author, text, at, short }
    },
    welcomeSeen = false,
}

local CHAR_DEFAULTS = {
    post = {
        status = "available",       -- available / busy / away
        autoBusy = false,           -- busy was set by Start, not by the player
        spec = nil,
        tagline = "",
        mlRequired = false,
        offers = {},                -- [dungeonKey] = { price = copper, unit = "run"|"hour"|"boss"|"offer", minutes = n }
        destinations = { listings = true, Services = true, LookingForGroup = true },
    },
    contracts = {},                 -- [contractId] = contract (see Contracts.lua)
    nextContract = 1,
    adLast = {},                    -- [destination] = GetTime-independent server time of last advert
    adLastAny = 0,
    adCycle = 0,
}

local function Merge(target, defaults)
    for k, v in pairs(defaults) do
        if target[k] == nil then
            if type(v) == "table" then
                target[k] = {}
                Merge(target[k], v)
            else
                target[k] = v
            end
        elseif type(v) == "table" and type(target[k]) == "table" then
            Merge(target[k], v)
        end
    end
end
H.MergeDefaults = Merge

--------------------------------------------------------------------------------
-- Small helpers
--------------------------------------------------------------------------------

-- Forever can hand addons "secret" values in restricted states; they must never be
-- compared, concatenated or stored.
function H.IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) == true
end

-- Calls fn(...) safely; first result, or nil if it errored or was secret.
function H.Try(fn, ...)
    if not fn then return nil end
    local ok, value = pcall(fn, ...)
    if not ok or H.IsSecret(value) then return nil end
    return value
end

function H.Print(msg)
    local frame = DEFAULT_CHAT_FRAME
    if frame then frame:AddMessage("|cff7fd1ff[Healers for Hire]|r " .. tostring(msg)) end
end

function H.Now()
    return (GetServerTime and GetServerTime()) or time()
end

-- Byte-truncates without leaving half a UTF-8 character at the end.
function H.Truncate(text, maxBytes)
    if #text <= maxBytes then return text end
    text = text:sub(1, maxBytes)
    local i = #text
    while i > 0 do
        local byte = text:byte(i)
        if byte < 0x80 then break end
        if byte >= 0xC0 then
            local need = (byte >= 0xF0 and 4) or (byte >= 0xE0 and 3) or 2
            if #text - i + 1 < need then text = text:sub(1, i - 1) end
            break
        end
        i = i - 1
    end
    return text
end

-- Cleans typed or received text: no "|" escape sequences, no control characters.
function H.Clean(text, maxBytes)
    if H.IsSecret(text) then return "" end
    text = tostring(text or "")
    text = text:gsub("|", "")
    text = text:gsub("%c", " ")
    text = text:gsub("  +", " ")
    text = text:gsub("^%s+", "")
    text = text:gsub("%s+$", "")
    if maxBytes then text = H.Truncate(text, maxBytes) end
    return text
end

function H.MyRealm()
    local realm = GetNormalizedRealmName and GetNormalizedRealmName()
    if not realm or realm == "" then
        realm = (GetRealmName and GetRealmName() or ""):gsub("[%s%-]", "")
    end
    return realm
end

-- "Name" or "Name-Realm" -> "Name-Realm"
function H.FullName(name, realm)
    if type(name) ~= "string" or H.IsSecret(name) or name == "" then return nil end
    if name:find("-", 1, true) then return name end
    if not realm or realm == "" then realm = H.MyRealm() end
    return name .. "-" .. realm
end

function H.Key(name)
    local full = H.FullName(name)
    return full and full:lower()
end

function H.SameName(a, b)
    local ka, kb = H.Key(a), H.Key(b)
    return ka ~= nil and ka == kb
end

-- Drops the realm when it is our own.
function H.Short(fullName)
    if not fullName then return "?" end
    local name, realm = fullName:match("^(.-)%-(.+)$")
    if name and realm == H.MyRealm() then return name end
    return fullName
end

-- A name typed by the player -> "Name-Realm", or nil.
function H.NormalizeInputName(text)
    text = H.Clean(text, 80):gsub("%s", "")
    local name, realm = text:match("^([^%-]+)%-?(.*)$")
    if not name or #name < 2 or #name > 36 then return nil end
    if name:find("[%d%p]") then return nil end
    -- First letter upper case, the rest lower (UTF-8 safe enough for WoW names).
    name = name:sub(1, 1):upper() .. name:sub(2):lower()
    return H.FullName(name, realm ~= "" and realm or nil)
end

function H.UnitFullName(unit)
    local ok, name, realm = pcall(UnitName, unit)
    if not ok or H.IsSecret(name) or H.IsSecret(realm) then return nil end
    if not name or name == "" or name == UNKNOWNOBJECT then return nil end
    return H.FullName(name, realm)
end

function H.Ago(timestamp)
    if not timestamp then return "" end
    local s = math.max(0, H.Now() - timestamp)
    if s < 60 then return "just now" end
    if s < 3600 then return ("%dm ago"):format(s / 60) end
    if s < 86400 then return ("%dh ago"):format(s / 3600) end
    return ("%dd ago"):format(s / 86400)
end

function H.Clock(timestamp)
    if not timestamp then return "" end
    return date("%H:%M", timestamp)
end

function H.ClassColor(classFile)
    local c = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
    if c then return c.r, c.g, c.b end
    return 0.9, 0.9, 0.9
end

function H.ClassColored(text, classFile)
    local r, g, b = H.ClassColor(classFile)
    return ("|cff%02x%02x%02x%s|r"):format(r * 255, g * 255, b * 255, text)
end

function H.ClassName(classFile)
    return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[classFile])
        or (classFile and (classFile:sub(1, 1) .. classFile:sub(2):lower())) or "?"
end

--------------------------------------------------------------------------------
-- Gold
--------------------------------------------------------------------------------

-- 255000 -> "25g 50s"; plain text, safe for chat.
function H.FormatGold(copper)
    copper = math.floor(tonumber(copper) or 0)
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. "g" end
    if s > 0 then parts[#parts + 1] = s .. "s" end
    if c > 0 or #parts == 0 then parts[#parts + 1] = c .. "c" end
    return table.concat(parts, " ")
end

-- "25", "25g", "25g 50s", "25.5", "50s" -> copper, or nil.
function H.ParseGold(text)
    text = H.Clean(text, 32):lower():gsub("%s", "")
    if text == "" then return nil end
    local plain = tonumber(text)
    if plain then
        if plain < 0 then return nil end
        return math.floor(plain * 10000 + 0.5)
    end
    local total, matched = 0, false
    local rest = text
    for amount, unit in text:gmatch("(%d+)([gsc])") do
        matched = true
        local n = tonumber(amount)
        if unit == "g" then total = total + n * 10000
        elseif unit == "s" then total = total + n * 100
        else total = total + n end
    end
    rest = rest:gsub("%d+[gsc]", "")
    if not matched or rest ~= "" then return nil end
    return total
end

--------------------------------------------------------------------------------
-- Gold only: posts, notes and offers refuse real-money terms.
--------------------------------------------------------------------------------

local RMT_PATTERNS = {
    "%$", "\226\130\172", "\194\163",                 -- $ € £
    "%f[%a]usd%f[%A]", "%f[%a]eur%f[%A]", "%f[%a]gbp%f[%A]", "%f[%a]btc%f[%A]", "%f[%a]eth%f[%A]",
    "%f[%a]usdt%f[%A]", "%f[%a]irl%f[%A]", "paypal", "venmo", "cash%s?app", "zelle", "skrill",
    "revolut", "bitcoin", "crypto", "real money", "real%-money", "dollar", "euro", "gift%s?card",
    "alipay", "wechat pay", "%f[%a]rmt%f[%A]",
}

function H.HasRMT(text)
    if type(text) ~= "string" or H.IsSecret(text) then return false end
    local lower = text:lower()
    for _, pattern in ipairs(RMT_PATTERNS) do
        if lower:find(pattern) then return true end
    end
    return false
end

H.RMT_WARNING = "Gold only: selling services for real money breaks Blizzard's Terms of Use."

--------------------------------------------------------------------------------
-- Events and internal messages
--------------------------------------------------------------------------------

local eventFrame = CreateFrame("Frame")
local eventHandlers = {}
H.eventFrame = eventFrame

function H:On(event, handler)
    if not eventHandlers[event] then
        eventHandlers[event] = {}
        pcall(eventFrame.RegisterEvent, eventFrame, event)
    end
    table.insert(eventHandlers[event], handler)
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    local list = eventHandlers[event]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok and H.debug then H.Print("error in " .. event .. ": " .. tostring(err)) end
    end
end)

local listeners = {}
function H:Listen(message, fn)
    listeners[message] = listeners[message] or {}
    table.insert(listeners[message], fn)
end

function H:Fire(message, ...)
    local list = listeners[message]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok and H.debug then H.Print("error in " .. message .. ": " .. tostring(err)) end
    end
end

--------------------------------------------------------------------------------
-- Visible chat. Every line other players can read goes through here, and only
-- from a click or a typed command (one click, one message).
--------------------------------------------------------------------------------

-- chatType: "CHANNEL" (target = channel number), "PARTY", "GUILD", "WHISPER" (target = name)
function H.SendChat(text, chatType, target)
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if not send then return false, "no chat API" end
    if H.HasRMT(text) then return false, H.RMT_WARNING end
    local ok, err = pcall(send, text, chatType, nil, target)
    if not ok then return false, tostring(err) end
    return true
end

--------------------------------------------------------------------------------
-- Player, group, favorites and blocks
--------------------------------------------------------------------------------

function H:RefreshPlayer()
    H.me = H.UnitFullName("player") or H.me
    local _, classFile = UnitClass("player")
    if classFile and not H.IsSecret(classFile) then H.myClass = classFile end
    local level = H.Try(UnitLevel, "player")
    if level then H.myLevel = level end
end

function H:IsHealerClass(classFile)
    return H.HEALER_CLASSES[classFile or H.myClass or ""] == true
end

-- Full names of the other players in my party or raid, with their unit tokens.
function H:GroupMembers()
    local members = {}
    if not (IsInGroup and IsInGroup()) then return members end
    local isRaid = IsInRaid and IsInRaid()
    local count = (GetNumGroupMembers and GetNumGroupMembers()) or 0
    for i = 1, count do
        local unit = isRaid and ("raid" .. i) or ("party" .. i)
        local name = H.UnitFullName(unit)
        if name and not H.SameName(name, H.me) then
            members[#members + 1] = { name = name, unit = unit }
        end
    end
    return members
end

function H:InGroupWith(name)
    for _, m in ipairs(H:GroupMembers()) do
        if H.SameName(m.name, name) then return true, m.unit end
    end
    return false
end

function H:IsFavorite(name)
    return HealersDB ~= nil and HealersDB.favorites[H.Key(name) or ""] == true
end

function H:ToggleFavorite(name)
    local key = H.Key(name)
    if not key then return end
    HealersDB.favorites[key] = (not HealersDB.favorites[key]) or nil
    H:Fire("SOCIAL_CHANGED")
end

function H:IsBlocked(name)
    return HealersDB ~= nil and HealersDB.blocks[H.Key(name) or ""] ~= nil
end

function H:Block(name, reason)
    local key = H.Key(name)
    if not key or H.SameName(name, H.me) then return end
    HealersDB.blocks[key] = { name = H.FullName(name), at = H.Now(), reason = reason }
    H:Fire("SOCIAL_CHANGED")
end

function H:Unblock(name)
    local key = H.Key(name)
    if key then HealersDB.blocks[key] = nil end
    H:Fire("SOCIAL_CHANGED")
end

function H:Settings()
    return HealersDB.settings
end

--------------------------------------------------------------------------------
-- Loading
--------------------------------------------------------------------------------

H:On("ADDON_LOADED", function(name)
    if name ~= ADDON then return end
    HealersDB = type(HealersDB) == "table" and HealersDB or {}
    HealersCharDB = type(HealersCharDB) == "table" and HealersCharDB or {}
    Merge(HealersDB, ACCOUNT_DEFAULTS)
    Merge(HealersCharDB, CHAR_DEFAULTS)
    -- Cooldowns can be raised in Settings, never set below the minimum.
    local s = HealersDB.settings
    s.cooldownChannel = math.max(90, tonumber(s.cooldownChannel) or 90)
    s.cooldownGlobal = math.max(30, tonumber(s.cooldownGlobal) or 30)
    H.db, H.char = HealersDB, HealersCharDB
    H:Fire("DB_READY")
end)

H:On("PLAYER_LOGIN", function()
    H:RefreshPlayer()
    H:Fire("LOGIN")
end)

H:On("PLAYER_LEVEL_UP", function() C_Timer.After(1, function() H:RefreshPlayer() end) end)

--------------------------------------------------------------------------------
-- Slash commands
--------------------------------------------------------------------------------

local function PrintHelp()
    H.Print("/h4h - open or close the window")
    H.Print("/h4h post | contracts | record | settings - open a page")
    H.Print("/h4h ad - advertise to the next destination (one message)")
    H.Print("/h4h welcome - show the introduction again")
end

SLASH_HEALERSFORHIRE1 = "/h4h"
SLASH_HEALERSFORHIRE2 = "/healers"
SlashCmdList.HEALERSFORHIRE = function(msg)
    local cmd = H.Clean(msg or "", 64):lower()
    if cmd == "" then
        if H.UI then H.UI:Toggle() end
    elseif cmd == "post" or cmd == "contracts" or cmd == "record" or cmd == "settings" or cmd == "browse" then
        if H.UI then H.UI:Open(cmd) end
    elseif cmd == "ad" or cmd == "advertise" then
        if H.Ads then H.Ads:Advertise() end
    elseif cmd == "welcome" then
        if H.Welcome then H.Welcome:Show() end
    else
        PrintHelp()
    end
end
