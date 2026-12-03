-- Healers for Hire: the dungeons healers can be hired for (v1 is dungeons only).
--
-- key      short id used on the wire (never changes)
-- name     English name as the Group Finder shows it
-- short    name used in adverts, to keep them under 255 bytes
-- min/max  level range
-- bosses   bosses in a full clear (an upper bound for per-boss pricing)
-- aliases  lower-case words players type in chat for it, matched when reading adverts
local _, H = ...

H.DUNGEONS = {
    { key = "RFC",  name = "Ragefire Chasm",            short = "RFC",       min = 13, max = 18, bosses = 3,  aliases = { "rfc", "ragefire" } },
    { key = "HOT",  name = "Hall of Thanes",            short = "Thanes",    min = 13, max = 18, bosses = 3,  aliases = { "thanes", "hall of thanes", "hot" } },
    { key = "ROL",  name = "Ruins of Lordaeron",        short = "Ruins",     min = 15, max = 20, bosses = 5,  aliases = { "ruins of lordaeron", "rol", "lordaeron" } },
    { key = "WC",   name = "Wailing Caverns",           short = "WC",        min = 17, max = 24, bosses = 8,  aliases = { "wc", "wailing caverns" } },
    { key = "DM",   name = "Deadmines",                 short = "VC",        min = 17, max = 26, bosses = 8,  aliases = { "vc", "deadmines", "dm" } },
    { key = "SFK",  name = "Shadowfang Keep",           short = "SFK",       min = 22, max = 30, bosses = 8,  aliases = { "sfk", "shadowfang" } },
    { key = "BFD",  name = "Blackfathom Deeps",         short = "BFD",       min = 24, max = 32, bosses = 7,  aliases = { "bfd", "blackfathom" } },
    { key = "STOCK",name = "Stormwind Stockades",       short = "Stocks",    min = 24, max = 32, bosses = 5,  aliases = { "stocks", "stockades", "stockade" } },
    { key = "EXC",  name = "Excavation Site: Wetlands", short = "Excavation",min = 24, max = 29, bosses = 2,  aliases = { "excavation", "excavation site" } },
    { key = "SMGY", name = "Scarlet Graveyard",         short = "SM GY",     min = 26, max = 36, bosses = 4,  aliases = { "sm gy", "graveyard", "smgy" } },
    { key = "DAL",  name = "City of Dalaran",           short = "Dalaran",   min = 28, max = 33, bosses = 7,  aliases = { "dalaran", "city of dalaran" } },
    { key = "GNOME",name = "Gnomeregan",                short = "Gnomer",    min = 29, max = 38, bosses = 5,  aliases = { "gnomer", "gnomeregan" } },
    { key = "RFK",  name = "Razorfen Kraul",            short = "RFK",       min = 29, max = 38, bosses = 7,  aliases = { "rfk", "kraul" } },
    { key = "SMLIB",name = "Scarlet Library",           short = "SM Lib",    min = 29, max = 39, bosses = 2,  aliases = { "sm lib", "library", "smlib" } },
    { key = "SMARM",name = "Scarlet Armory",            short = "SM Arm",    min = 32, max = 42, bosses = 1,  aliases = { "sm arm", "armory", "smarm" } },
    { key = "SMCATH",name = "Scarlet Cathedral",        short = "SM Cath",   min = 35, max = 45, bosses = 3,  aliases = { "sm cath", "cathedral", "smcath", "cath" } },
    { key = "DROWN",name = "The Drowned City",          short = "Drowned",   min = 35, max = 40, bosses = 6,  aliases = { "drowned", "drowned city" } },
    { key = "RFD",  name = "Razorfen Downs",            short = "RFD",       min = 37, max = 46, bosses = 5,  aliases = { "rfd", "downs" } },
    { key = "KROL", name = "Krol'dok Stronghold",       short = "Krol'dok",  min = 40, max = 45, bosses = 5,  aliases = { "krol'dok", "kroldok" } },
    { key = "ULDA", name = "Uldaman",                   short = "Ulda",      min = 41, max = 51, bosses = 7,  aliases = { "ulda", "uldaman", "uld" } },
    { key = "ZF",   name = "Zul'Farrak",                short = "ZF",        min = 42, max = 50, bosses = 11, aliases = { "zf", "zul'farrak", "zulfarrak" } },
    { key = "MARA", name = "Maraudon",                  short = "Mara",      min = 46, max = 55, bosses = 8,  aliases = { "mara", "maraudon" } },
    { key = "ALCAZ",name = "Alcaz Prison",              short = "Alcaz",     min = 48, max = 53, bosses = 4,  aliases = { "alcaz", "alcaz prison" } },
    { key = "ST",   name = "Sunken Temple",             short = "ST",        min = 50, max = 56, bosses = 8,  aliases = { "st", "sunken temple", "temple" } },
    { key = "DFC",  name = "Demon Fall Canyon",         short = "DFC",       min = 55, max = 60, bosses = 5,  aliases = { "dfc", "demon fall" } },
    { key = "BRD",  name = "Blackrock Depths",          short = "BRD",       min = 52, max = 60, bosses = 22, aliases = { "brd", "blackrock depths" } },
    { key = "LBRS", name = "Lower Blackrock Spire",     short = "LBRS",      min = 55, max = 60, bosses = 16, aliases = { "lbrs", "lower spire" } },
    { key = "UBRS", name = "Upper Blackrock Spire",     short = "UBRS",      min = 55, max = 60, bosses = 8,  aliases = { "ubrs", "upper spire" } },
    { key = "DME",  name = "Dire Maul (East)",          short = "DM East",   min = 55, max = 60, bosses = 5,  aliases = { "dm east", "dme", "dire maul east" } },
    { key = "DMW",  name = "Dire Maul (West)",          short = "DM West",   min = 57, max = 60, bosses = 6,  aliases = { "dm west", "dmw", "dire maul west" } },
    { key = "DMN",  name = "Dire Maul (North)",         short = "DM North",  min = 57, max = 60, bosses = 7,  aliases = { "dm north", "dmn", "dire maul north", "tribute" } },
    { key = "BMH",  name = "Blackmaw Hold",             short = "Blackmaw",  min = 55, max = 60, bosses = 10, aliases = { "blackmaw", "blackmaw hold" } },
    { key = "STRATL",name = "Stratholme (Main Gate)",   short = "Strat Live",min = 58, max = 60, bosses = 8,  aliases = { "strat live", "strat main", "live strat", "stratl" } },
    { key = "STRATU",name = "Stratholme (Service Gate)",short = "Strat UD",  min = 58, max = 60, bosses = 7,  aliases = { "strat ud", "strat undead", "ud strat", "service gate", "stratu" } },
    { key = "SCHOLO",name = "Scholomance",              short = "Scholo",    min = 58, max = 60, bosses = 15, aliases = { "scholo", "scholomance" } },
    { key = "SHAPER",name = "The Shaper's Terrace",     short = "Shaper's",  min = 58, max = 60, bosses = 9,  aliases = { "shaper's", "shapers", "shaper's terrace", "shapers terrace" } },
    { key = "KCRYPT",name = "Karazhan Crypts",          short = "Kara Crypts",min = 58, max = 60, bosses = 4, aliases = { "kara crypts", "karazhan crypts", "crypts" } },
}

H.DUNGEON_BY_KEY = {}
for i, d in ipairs(H.DUNGEONS) do
    d.order = i
    H.DUNGEON_BY_KEY[d.key] = d
end

function H.Dungeon(key)
    return key and H.DUNGEON_BY_KEY[key]
end

function H.DungeonName(key)
    local d = H.Dungeon(key)
    return d and d.name or tostring(key or "?")
end

-- A dungeon from text players typed ("strat ud", "Scholomance"), or nil.
-- Longest alias wins, so "strat ud" beats "st".
function H.DungeonFromText(text)
    if type(text) ~= "string" then return nil end
    local lower = " " .. text:lower():gsub("[^%w' ]", " ") .. " "
    local best, bestLength
    for _, d in ipairs(H.DUNGEONS) do
        local candidates = { d.name:lower(), d.short:lower() }
        for _, alias in ipairs(d.aliases) do candidates[#candidates + 1] = alias end
        for _, alias in ipairs(candidates) do
            local pattern = " " .. alias:gsub("[^%w' ]", " "):gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1") .. " "
            if lower:find(pattern) and (not bestLength or #alias > bestLength) then
                best, bestLength = d, #alias
            end
        end
    end
    return best
end

H.UNITS = {
    { key = "run",   label = "per run",  short = "per run",  suffix = "" },
    { key = "hour",  label = "per hour", short = "per hour", suffix = "/hr" },
    { key = "boss",  label = "per boss", short = "per boss", suffix = "/boss" },
    { key = "offer", label = "make an offer", short = "offers", suffix = "" },
}
H.UNIT_BY_KEY = {}
for _, u in ipairs(H.UNITS) do H.UNIT_BY_KEY[u.key] = u end

-- "25g/hr", "Offers", for adverts and listings.
function H.FormatPrice(price, unit)
    if unit == "offer" then return "offers" end
    local u = H.UNIT_BY_KEY[unit] or H.UNIT_BY_KEY.run
    return H.FormatGold(price or 0) .. u.suffix
end
