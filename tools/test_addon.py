"""Offline tests for Healers for Hire.

Loads the whole addon (every .toc file, UI included) under real Lua 5.1 against a
stubbed WoW API, three times: a healer (Lumi, Priest), an organizer (Bob, Warrior)
and a contributor (Ana, Mage). A small Python "world" carries their hidden addon
messages, community posts and channel chat between them, so the tests run the real
protocol end to end. Catches syntax errors, nil calls, protocol and rule mistakes;
not rendering or the live servers' behaviour.

Needs `pip install lupa`.  Usage: py tools/test_addon.py
"""
import re
import sys
from pathlib import Path

from lupa import lua51

ROOT = Path(__file__).resolve().parent.parent
TOC = (ROOT / "Healers.toc").read_text(encoding="utf-8").splitlines()
FILES = [l.strip().replace("\\", "/") for l in TOC if l.strip().endswith(".lua")]
REALM = "TestRealm"

STUBS = r"""
SECRET = setmetatable({}, { __tostring = function() return "<secret>" end })
function issecretvalue(v) return v == SECRET end
now, serverNow = 1000, 1700000000
function GetTime() return now end
function GetServerTime() return math.floor(serverNow) end
time = function() return math.floor(serverNow) end
date = os.date
inClick = false
visibleOutsideClick = {}
addonOut, chatOut, clubOut, printed, invites, filters = {}, {}, {}, {}, {}, {}
group, channels, clubMessages = {}, {}, {}
inCommunity = true
tradeMoney, tradeTarget, tradePlayer, tradePartner = 0, {}, {}, nil
lootMethod = "group"

local function noop() end
local widgetMeta
local function NewWidget(kind)
    local w = { kind = kind, shown = true, scripts = {}, text = "", focus = false, enabled = true, w = 400, h = 300 }
    return setmetatable(w, widgetMeta)
end
local methods = {
    SetScript = function(self, k, f) self.scripts[k] = f end,
    HookScript = function(self, k, f) self.scripts[k] = f end,
    GetScript = function(self, k) return self.scripts[k] end,
    Show = function(self) local was = self.shown; self.shown = true; if not was and self.scripts.OnShow then self.scripts.OnShow(self) end end,
    Hide = function(self) local was = self.shown; self.shown = false; if was and self.scripts.OnHide then self.scripts.OnHide(self) end end,
    SetShown = function(self, v) if v then self:Show() else self:Hide() end end,
    IsShown = function(self) return self.shown end,
    IsVisible = function(self) return self.shown end,
    SetText = function(self, t) self.text = t or "" end,
    GetText = function(self) return self.text end,
    SetSize = function(self, w, h) self.w, self.h = w, h end,
    SetWidth = function(self, w) self.w = w end,
    SetHeight = function(self, h) self.h = h end,
    GetWidth = function(self) return self.w end,
    GetHeight = function(self) return self.h end,
    GetStringHeight = function() return 14 end,
    GetStringWidth = function(self) return #(self.text or "") * 6 end,
    GetPoint = function() return "CENTER", nil, "CENTER", 0, 0 end,
    GetCenter = function() return 100, 100 end,
    GetEffectiveScale = function() return 1 end,
    IsEnabled = function(self) return self.enabled end,
    SetEnabled = function(self, v) self.enabled = v and true or false end,
    Enable = function(self) self.enabled = true end,
    Disable = function(self) self.enabled = false end,
    HasFocus = function(self) return self.focus end,
    SetFocus = function(self) self.focus = true; if self.scripts.OnEditFocusGained then self.scripts.OnEditFocusGained(self) end end,
    ClearFocus = function(self) if self.focus then self.focus = false; if self.scripts.OnEditFocusLost then self.scripts.OnEditFocusLost(self) end end end,
    CreateTexture = function() return NewWidget("Texture") end,
    CreateFontString = function() return NewWidget("FontString") end,
    CreateMaskTexture = function() return NewWidget("MaskTexture") end,
    RegisterEvent = function(self, e) self.events = self.events or {}; self.events[e] = true end,
    IsProtected = function() return false end,
    GetParent = function(self) return self.parent end,
}
widgetMeta = { __index = function(t, k) if methods[k] then return methods[k] end if type(k) == "string" and k:match("^%u") then return noop end end }

function CreateFrame(kind, name, parent)
    local f = NewWidget(kind)
    f.parent = parent
    if kind == "Frame" or kind == "Button" then f.shown = true end
    if name then _G[name] = f end
    return f
end

UIParent = NewWidget("Frame")
Minimap = NewWidget("Frame")
GameTooltip = NewWidget("GameTooltip")
GameTooltip_Hide = noop
UISpecialFrames = {}
SlashCmdList = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) table.insert(printed, m) end }
STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
tinsert = table.insert
hooks = {}
function hooksecurefunc(a, b, c) table.insert(hooks, { a, b, c }) end
function PlaySound() end
function InCombatLockdown() return false end
function GetCursorPosition() return 0, 0 end
function GetCursorInfo() return nil end
function ClearCursor() end
function IsShiftKeyDown() return false end

timers = {}
C_Timer = {
    After = function(_, f) table.insert(timers, f) end,
    NewTicker = function() return { Cancel = noop } end,
}
function RunTimers()
    local n = 0
    while #timers > 0 and n < 20 do
        local list = timers; timers = {}
        for _, f in ipairs(list) do f() end
        n = n + 1
    end
end

RAID_CLASS_COLORS = {
    PRIEST = { r = 1, g = 1, b = 1 }, WARRIOR = { r = 0.78, g = 0.61, b = 0.43 }, MAGE = { r = 0.41, g = 0.8, b = 0.94 },
    DRUID = { r = 1, g = 0.49, b = 0.04 }, PALADIN = { r = 0.96, g = 0.55, b = 0.73 }, SHAMAN = { r = 0, g = 0.44, b = 0.87 },
}
LOCALIZED_CLASS_NAMES_MALE = { PRIEST = "Priest", WARRIOR = "Warrior", MAGE = "Mage", DRUID = "Druid", PALADIN = "Paladin", SHAMAN = "Shaman" }
ERR_TRADE_COMPLETE = "Trade complete."
ERR_CHAT_PLAYER_NOT_FOUND_S = "No player named '%s' is currently playing."
LOOT_ROLL_NEED = "%s has selected Need for: %s"
LOOT_ROLL_NEED_SELF = "You have selected Need for: %s"
LOOT_ITEM = "%s receives loot: %s."
LOOT_ITEM_SELF = "You receive loot: %s."
LOOT_ITEM_MULTIPLE = "%s receives loot: %sx%d."
LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d."
BIND_TRADE_TIME_REMAINING = "You may trade this item with players that were also eligible to loot this item for the next %s."
SOUNDKIT = { TELL_MESSAGE = 3081 }
Enum = {}

function GetNormalizedRealmName() return "TestRealm" end
function GetRealmName() return "TestRealm" end
function UnitName(unit)
    if unit == "player" then return myName end
    if unit == "NPC" then return tradePartner end
    local i = tonumber((unit or ""):match("^party(%d)$") or "")
    if i and group[i] then return group[i] end
    return nil
end
function UnitClass(unit) if unit == "player" then return myClassName, myClass end end
function UnitLevel() return myLevel end
function IsInGuild() return false end
function IsInGroup() return #group > 0 end
function IsInRaid() return false end
function GetNumGroupMembers() return #group > 0 and (#group + 1) or 0 end
function GetChannelName(name) if type(name) == "number" then return name end return channels[name] or 0 end
function GetLootMethod() return lootMethod, 0 end
function GetTargetTradeMoney() return tradeMoney end
function GetTradeTargetItemLink(i) return tradeTarget[i] end
function GetTradePlayerItemLink(i) return tradePlayer[i] end
MAX_TRADE_ITEMS = 7
function GetItemInfo(id)
    id = tonumber(id) or tonumber(tostring(id):match("item:(%d+)") or "")
    if not id then return nil end
    return "Item" .. id, "|cff0070dd|Hitem:" .. id .. "::::::::60:::::|h[Item" .. id .. "]|h|r", 3, 60, 60, "Armor", "Cloth", 1, "INVTYPE_CHEST", 134400
end
function GetItemIcon() return 134400 end
function GetLootRollItemLink(rollID) return rollLinks and rollLinks[rollID] end
function InitiateTrade(unit) tradeInitiated = unit end
C_PartyInfo = { InviteUnit = function(name) table.insert(invites, name) end }
function ChatFrame_AddMessageEventFilter(event, fn) filters[event] = fn end
function ChatEdit_InsertLink() return false end

local function Visible(kind, ...)
    if not inClick then table.insert(visibleOutsideClick, kind .. ": " .. tostring((...))) end
end

C_ChatInfo = {
    RegisterAddonMessagePrefix = function() return true end,
    SendAddonMessage = function(prefix, text, dist, target)
        table.insert(addonOut, { prefix = prefix, text = text, dist = dist, target = target })
        return 0
    end,
    SendChatMessage = function(text, chatType, lang, target)
        Visible("chat", text)
        table.insert(chatOut, { text = text, chatType = chatType, target = target })
    end,
}
SendAddonMessage = C_ChatInfo.SendAddonMessage
SendChatMessage = C_ChatInfo.SendChatMessage

C_Club = {
    GetSubscribedClubs = function() if inCommunity then return { { clubId = "1", name = "Healers for Hire", clubType = 1 } } end return {} end,
    GetStreams = function() return { { streamId = "10", name = "listings" }, { streamId = "11", name = "Ledger" } } end,
    SendMessage = function(clubId, streamId, text)
        Visible("club", text)
        table.insert(clubOut, { clubId = clubId, streamId = streamId, text = text })
    end,
    GetMessageInfo = function(clubId, streamId, messageId) return clubMessages[messageId.position] end,
    GetMessageRanges = function() return {} end,
    GetMessagesInRange = function() return {} end,
    RequestMoreMessagesBefore = function() return true end,
    GetClubMembers = function() return {} end,
    GetMemberInfo = function() return nil end,
}
"""


class Client:
    def __init__(self, world, name, class_file, class_name, level=60):
        self.world, self.name = world, name
        self.full = f"{name}-{REALM}"
        self.lua = lua51.LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(STUBS)
        G = self.G = self.lua.globals()
        G.myName, G.myClass, G.myClassName, G.myLevel = name, class_file, class_name, level
        ns = self.lua.table()
        loadstring = self.lua.eval("loadstring")
        for f in FILES:
            res = loadstring((ROOT / f).read_text(encoding="utf-8"), "@" + f)
            chunk, err = res if isinstance(res, tuple) else (res, None)
            if chunk is None:
                raise SystemExit(f"syntax error: {err}")
            chunk("Healers", ns)
        self.H = G.HealersForHire
        self.H.debug = True  # print handler errors, so the "no errors printed" checks see them
        self.fire("ADDON_LOADED", "Healers")
        self.fire("PLAYER_LOGIN")
        self.run_timers()

    def fire(self, event, *args):
        frame = self.H.eventFrame
        frame.scripts.OnEvent(frame, event, *args)

    def run_timers(self):
        self.G.RunTimers()

    def click(self, fn, *args):
        self.G.inClick = True
        try:
            return fn(*args)
        finally:
            self.G.inClick = False

    def table(self, d):
        return self.lua.table_from(d)


class World:
    def __init__(self):
        self.clients = {}
        self.club_position = 0

    def add(self, *args, **kw):
        c = Client(self, *args, **kw)
        self.clients[c.full.lower()] = c
        return c

    def client(self, name):
        if "-" not in name:
            name = f"{name}-{REALM}"
        return self.clients.get(name.lower())

    def advance(self, seconds):
        for c in self.clients.values():
            c.G.now = c.G.now + seconds
            c.G.serverNow = c.G.serverNow + seconds

    def pump(self, c):
        pump = c.H.Comm.pump
        for _ in range(40):
            if not pump.shown:
                break
            self.advance(1.3)  # one clock for the whole world
            pump.scripts.OnUpdate(pump, 1.3)

    def settle(self, rounds=30):
        for _ in range(rounds):
            busy = False
            for c in list(self.clients.values()):
                c.run_timers()
                self.pump(c)
            for c in list(self.clients.values()):
                out = list(c.G.addonOut.values())
                c.G.addonOut = c.lua.table()
                for m in out:
                    busy = True
                    assert m.dist != "CHANNEL", "addon message on CHANNEL"
                    self.deliver_addon(c, m)
                clubs = list(c.G.clubOut.values())
                c.G.clubOut = c.lua.table()
                for m in clubs:
                    busy = True
                    self.deliver_club(c, m)
                chats = list(c.G.chatOut.values())
                c.G.chatOut = c.lua.table()
                for m in chats:
                    busy = True
                    self.chat_log.append((c.name, m.chatType, m.text))
                    if m.chatType == "CHANNEL":
                        for other in self.clients.values():
                            if other is not c:
                                other.fire("CHAT_MSG_CHANNEL", m.text, c.name, "", "2. Services", "", "", 0, 2, "Services")
            if not busy:
                return

    chat_log = []

    def deliver_addon(self, sender, m):
        if m.dist == "WHISPER":
            target = self.client(m.target)
            if target:
                target.fire("CHAT_MSG_ADDON", m.prefix, m.text, "WHISPER", sender.full)
        elif m.dist in ("PARTY", "RAID"):
            for other in self.clients.values():
                if other is not sender and other.name in list(sender.G.group.values()):
                    other.fire("CHAT_MSG_ADDON", m.prefix, m.text, m.dist, sender.full)

    def deliver_club(self, sender, m):
        self.club_position += 1
        pos = self.club_position
        for c in self.clients.values():
            # Shaped like ClubMessageInfo: the time is messageId.epoch in microseconds.
            epoch = int(c.G.serverNow) * 1000000
            info = c.lua.table_from({
                "messageId": c.lua.table_from({"epoch": epoch, "position": pos}),
                "content": m.text,
                "author": c.lua.table_from({"name": sender.name}),
                "destroyed": False,
            })
            c.G.clubMessages[pos] = info
            c.fire("CLUB_MESSAGE_ADDED", "1", m.streamId, c.lua.table_from({"epoch": epoch, "position": pos}))


failures = 0


def check(cond, msg):
    global failures
    if cond:
        print("ok  ", msg)
    else:
        failures += 1
        print("FAIL", msg)


def lua_list(t):
    return [t[i] for i in range(1, len(t) + 1)] if t else []


def notes(c):
    return [n.text or "" for n in lua_list(c.H.Toasts.log)]


# ---------------------------------------------------------------------------
world = World()
lumi = world.add("Lumi", "PRIEST", "Priest")
bob = world.add("Bob", "WARRIOR", "Warrior")
ana = world.add("Ana", "MAGE", "Mage")
kai = world.add("Kai", "MAGE", "Mage")
for c in (lumi, bob, ana, kai):
    c.G.channels = c.table({"Services": 2, "LookingForGroup": 4})
    c.G.HealersDB.settings.notifyToast = True

H = lumi.H

# --- helpers and guards ------------------------------------------------------
check(H.FormatGold(255000) == "25g 50s", "FormatGold 25g 50s")
check(H.ParseGold("25g 50s") == 255000 and H.ParseGold("25") == 250000 and H.ParseGold("1.5") == 15000, "ParseGold forms")
check(H.ParseGold("abc") is None, "ParseGold rejects junk")
for bad in ["selling for $20", "paypal only", "10 usd", "real money", "BTC ok", "cash app"]:
    check(H.HasRMT(bad), f"RMT guard catches '{bad}'")
for good in ["25g per run", "chill and fast", "Stratholme UD", "Busy until 20:30", "Ethereal healer"]:
    check(not H.HasRMT(good), f"RMT guard allows '{good}'")
check(H.DungeonFromText("strat ud").key == "STRATU", "alias 'strat ud' -> Stratholme Service Gate")
check(H.DungeonFromText("Scholomance").key == "SCHOLO", "full name -> Scholomance")
check(H.DungeonFromText("st").key == "ST", "short alias 'st'")

# --- non-healer can't post ---------------------------------------------------
check(bob.H.Ads.Problem(bob.H.Ads) is not None, "a Warrior can't advertise")
check(not bob.H.Market.CanPost(bob.H.Market), "a Warrior has no post to answer with")

# --- healer post and advert --------------------------------------------------
post = lumi.G.HealersCharDB.post
post.spec = "Holy"
post.tagline = "0 wipes, fast and chill"
post.offers.SCHOLO = lumi.table({"price": 250000, "unit": "run", "minutes": 50})
post.offers.STRATU = lumi.table({"price": 200000, "unit": "boss", "minutes": 40})
post.offers.BRD = lumi.table({"price": 100000, "unit": "hour", "minutes": 60})
post.offers.ST = lumi.table({"price": 0, "unit": "offer", "minutes": 60})
ad = H.Ads.Build(post)
print("   ad:", ad)
check(len(ad.encode()) <= 255, "advert fits in 255 bytes")
check(ad.startswith("[H4H] Holy Priest 60 healing for gold:"), "advert is readable and tagged")
parsed = H.Ads.Parse(ad)
check(parsed is not None and parsed.classFile == "PRIEST" and parsed.level == 60, "own advert parses back")
check(parsed.offers.SCHOLO.price == 250000 and parsed.offers.STRATU.unit == "boss" and parsed.offers.BRD.unit == "hour"
      and parsed.offers.ST.unit == "offer", "advert prices and units parse back")
many = lumi.table({"spec": "Holy", "tagline": "x" * 80, "offers": lumi.table({})})
for d in lua_list(H.DUNGEONS):
    many.offers[d.key] = lumi.table({"price": 123450000, "unit": "hour", "minutes": 45})
long_ad = H.Ads.Build(many)
check(len(long_ad.encode()) <= 255 and "more" in long_ad, "a huge post still fits (with '+N more')")

post.tagline = "paypal accepted"
check(H.Ads.Problem(H.Ads) == H.RMT_WARNING, "RMT tagline blocks advertising")
post.tagline = "0 wipes, fast and chill"

# Advertise cycles: #listings -> Services -> LookingForGroup, with cooldowns
dests = []
for i in range(3):
    dests.append(H.Ads.Next(H.Ads)[0].key)
    check(lumi.click(H.Ads.Advertise, H.Ads), f"advert {i + 1} sent")
    world.settle()
    if i < 2:
        world.advance(31)
check(dests == ["listings", "Services", "LookingForGroup"], f"adverts cycle the destinations: {dests}")
check(not lumi.click(H.Ads.Advertise, H.Ads), "an advert right after another is refused (30s between any two)")
world.advance(30)  # t+92: #listings (t+0) is ready again, Services (t+31) still waits 29s
check(H.Ads.Next(H.Ads)[0].key == "listings", "after 90s the cycle comes back to #listings")
post.destinations.listings = False
dest, wait = H.Ads.Next(H.Ads)[0], H.Ads.Next(H.Ads)[1]
check(dest is None and wait is not None and 28 <= wait <= 30, f"per-destination cooldown: Services waits {wait}s")
post.destinations.listings = True
check(len(lua_list(lumi.G.visibleOutsideClick)) == 0, "no visible message outside a click")
listing = bob.H.Market.Get(bob.H.Market, "Lumi")
check(listing is not None, "Bob sees Lumi's listing")
check(listing.verified, "listing from #listings is server-verified")
check(listing.sources.community and listing.sources.Services, "listing records both sources")
world.advance(90)
check(lumi.click(H.Ads.Advertise, H.Ads), "advertising works again after the cooldown")
world.settle()

# Channel lines with secret text or from a non-healer class are ignored
kai.fire("CHAT_MSG_CHANNEL", kai.G.SECRET, "Zed", "", "2. Services", "", "", 0, 2, "Services")
kai.fire("CHAT_MSG_CHANNEL", "[H4H] Arms Warrior 60 healing for gold: Scholo 5g. x", "Zed", "", "2. Services", "", "", 0, 2, "Services")
check(kai.H.Market.Get(kai.H.Market, "Zed") is None, "secret and non-healer adverts are ignored")

# --- Q / P details -------------------------------------------------------------
bob.H.Market.RequestDetails(bob.H.Market, "Lumi", True)
world.settle()
listing = bob.H.Market.Get(bob.H.Market, "Lumi")
check(listing.detailsAt is not None and listing.spec == "Holy", "details arrive by Q/P")
check(listing.offers.BRD.minutes == 60 and listing.tagline == "0 wipes, fast and chill", "details carry minutes and tagline")
res = bob.H.Market.Query(bob.H.Market, bob.table({"dungeon": "SCHOLO", "maxPrice": 300000}))
check(len(res) == 1, "Query filters by dungeon and price (match)")
res = bob.H.Market.Query(bob.H.Market, bob.table({"dungeon": "SCHOLO", "maxPrice": 100000}))
check(len(res) == 0, "Query filters by price (too expensive)")
res = bob.H.Market.Query(bob.H.Market, bob.table({"search": "chill"}))
check(len(res) == 1, "Query searches the tagline")

# Own listing in Browse (built from My Post, adverts from yourself are never read back)
mine = [l for l in lua_list(H.Market.Query(H.Market, lumi.table({}))) if l.isMine]
check(len(mine) == 1 and mine[0].offers.SCHOLO.price == 250000 and mine[0].spec == "Holy",
      "the healer sees their own listing, built from My Post")
check(H.Market.Get(H.Market, "Lumi").isMine, "Market:Get finds your own listing by name")
check(len(lua_list(H.Market.Query(H.Market, lumi.table({"dungeon": "RFC"})))) == 0, "own listing obeys the filters")
lumi.G.HealersDB.settings.showOwnListing = False
check(not [l for l in lua_list(H.Market.Query(H.Market, lumi.table({}))) if l.isMine], "setting off hides your own listing")
lumi.G.HealersDB.settings.showOwnListing = True
check(not [l for l in lua_list(bob.H.Market.Query(bob.H.Market, bob.table({}))) if l.isMine],
      "a non-healer has no own listing")

# Comm chunking, malformed fields and floods
C = lumi.H.Comm
big = C.Pack("ZZ", "x" * 900)
got = []
ana.H.Comm.Register(ana.H.Comm, "ZZ", lambda f, s, d: got.append(f[2]))
C.Send(C, big, "WHISPER", "Ana")
world.settle()
check(got == ["x" * 900], "a 900-byte message is split and reassembled")
check(C.Unpack(C.Pack("a^b", "c%d", "line\nbreak"))[1] == "a^b", "Pack/Unpack escapes separators")
ana.fire("CHAT_MSG_ADDON", "Healers", "SR^1^garbage", "WHISPER", "Kai-TestRealm")
check(True, "malformed R is ignored without error")
world.advance(11)
before = len(got)
for i in range(40):
    ana.fire("CHAT_MSG_ADDON", "Healers", "SZZ^flood", "WHISPER", "Zed-TestRealm")
check(len(got) - before == 16, f"a flood is cut off after 16 messages in 10 seconds ({len(got) - before})")
ana.fire("CHAT_MSG_ADDON", "Healers", "SZZ^chan", "CHANNEL", "Kai-TestRealm")
check(got[-1] != "chan", "messages on CHANNEL are ignored")

# --- booking: organizer Bob, contributors Ana and Kai, even split -----------------
bob.G.group = bob.table({1: "Ana", 2: "Kai"})
book = bob.H.Contracts.Book(bob.H.Contracts, bob.table({
    "healer": "Lumi-TestRealm", "dungeon": "STRATU", "qty": 3, "split": "even",
    "contributors": bob.table({1: bob.table({"name": "Ana"}), 2: bob.table({"name": "Kai"})}),
    "wish": bob.table({1: 13340, 2: 13344}), "note": "tank ready",
}))
check(book is not None and book.total == 600000, "per-boss booking: 3 x 20g = 60g")
world.settle()
requests = [c for c in lua_list(lumi.lua.eval("function(t) local l={} for _,c in pairs(t) do l[#l+1]=c end return l end")(lumi.G.HealersCharDB.contracts))]
check(len(requests) == 1 and requests[0].state == "requested", "healer receives the request")
c1 = requests[0]
cid = c1.id
check(c1.members["bob-testrealm"].share == 200000 and c1.members["ana-testrealm"].share == 200000, "even split: 20g each")
check(lumi.H.unread == 1, "request counts toward the badge")
check(any("wants The" in t or "wants Strat" in t or "Stratholme" in t for t in notes(lumi)), "healer gets a booking toast")

lumi.click(lumi.H.Contracts.Accept, lumi.H.Contracts, cid)
world.settle()
bc = bob.G.HealersCharDB.contracts[cid]
check(bc is not None and bc.state == "accepted", "organizer's booking becomes the accepted contract")
ac = ana.G.HealersCharDB.contracts[cid]
check(ac is not None and ac.members["ana-testrealm"].chip == "pending", "contributor Ana gets a chip-in card")
check(kai.G.HealersCharDB.contracts[cid] is not None, "contributor Kai gets a chip-in card")

ana.click(ana.H.Contracts.ChipReply, ana.H.Contracts, cid, True)
kai.click(kai.H.Contracts.ChipReply, kai.H.Contracts, cid, False)
world.settle()
lc = lumi.G.HealersCharDB.contracts[cid]
check(lc.members["ana-testrealm"].chip == "accepted", "Ana's chip-in accepted")
check(lc.members["kai-testrealm"].share == 0 and lc.members["bob-testrealm"].share == 400000,
      "Kai declined: his share falls back to organizer Bob (40g)")
check(bob.G.HealersCharDB.contracts[cid].members["bob-testrealm"].share == 400000, "Bob's copy shows the new share")

# Wishlists: Ana and Lumi both wish 13340 (contested), Bob alone 13344
ana.click(ana.H.Contracts.SetWishlist, ana.H.Contracts, cid, ana.table({1: 13340, 2: 22222}))
lumi.click(lumi.H.Contracts.SetWishlist, lumi.H.Contracts, cid, lumi.table({1: 13340}))
world.settle()
bm = bob.H.Contracts.MemberList(bob.H.Contracts, bob.G.HealersCharDB.contracts[cid])
tally = bob.H.Wishlist.Tally(bm)
check(tally[13340] is not None and tally[13340].contested and len(lua_list(tally[13340].wishers)) == 3,
      "13340 contested by Bob, Ana and Lumi")
check(tally[22222] is not None and not tally[22222].contested, "22222 is Ana's alone")
text, kind = bob.H.Wishlist.Advice(22222, bm, "Bob-TestRealm")
check(kind == "other" and "Ana" in text, f"advice for another's item: {text}")
text, kind = bob.H.Wishlist.Advice(13340, bm, "Bob-TestRealm")
check(kind == "contested" and "You" in text, f"advice for a contested item: {text}")
check(bob.H.Wishlist.Advice(99999, bm, "Bob-TestRealm")[0] is None, "no advice for an unlisted item")
# The healer's P shows open contracts' wishlists to buyers
kai.H.Market.SeenAd(kai.H.Market, "Lumi-TestRealm", kai.H.Ads.Parse(ad), ad, "Services", kai.G.serverNow, False)
kai.H.Market.RequestDetails(kai.H.Market, "Lumi", True)
world.settle()
kl = kai.H.Market.Get(kai.H.Market, "Lumi")
check(len(lua_list(kl.wishlists)) == 1, "buyers browsing see the current contract's wishlists")

# Payment: Bob trades 40g, Lumi applies it (party receipt line)
lumi.G.group = lumi.table({1: "Bob", 2: "Ana", 3: "Kai"})
bob.click(bob.H.Contracts.MarkSent, bob.H.Contracts, cid)
world.settle()
check(lumi.G.HealersCharDB.contracts[cid].members["bob-testrealm"].sent, "'I've sent it' reaches the healer")
lumi.G.tradePartner = "Bob"
lumi.fire("TRADE_SHOW")
lumi.G.tradeMoney = 400000
lumi.fire("TRADE_MONEY_CHANGED")
lumi.fire("UI_INFO_MESSAGE", 0, "Trade complete.")
log = lua_list(lumi.H.Toasts.log)
pay = [n for n in log if n.title == "Gold received"]
check(len(pay) == 1 and "40g" in pay[0].text, "trade detection offers to apply 40g from Bob")
world.chat_log.clear()
lumi.click(pay[0].buttons[1].fn)
world.settle()
lc = lumi.G.HealersCharDB.contracts[cid]
check(lc.members["bob-testrealm"].paid == 400000, "Apply records Bob's 40g")
check(any(ch == "PARTY" and "Received 40g from Bob" in t for _, ch, t in world.chat_log), "party receipt line sent on the click")
check(lc.state == "accepted", "not ready yet: Ana hasn't paid")
lumi.click(lumi.H.Ledger.Confirm, lumi.H.Ledger, cid, "Ana-TestRealm")
world.settle()
check(lumi.H.Contracts.FullyPaid(lumi.H.Contracts, lc), "manual confirm completes payment")
check(lc.state == "ready", "paid in full and grouped -> Ready")
check(bob.G.HealersCharDB.contracts[cid].state == "ready", "organizer's copy is Ready")
paid, due = bob.H.Contracts.PaidTotals(bob.H.Contracts, bob.G.HealersCharDB.contracts[cid])
check(paid == 600000 and due == 600000, "ledger totals 60g / 60g on the organizer's side")

# --- queue: Kai books Scholo while Lumi is busy ----------------------------------
kai.H.Market.RequestDetails(kai.H.Market, "Lumi", True)
world.settle()
k2 = kai.H.Contracts.Book(kai.H.Contracts, kai.table({"healer": "Lumi-TestRealm", "dungeon": "SCHOLO", "split": "self",
                                                    "wish": kai.table({1: 13340})}))
world.settle()
cid2 = None
for c in lua_list(lumi.lua.eval("function(t) local l={} for _,c in pairs(t) do l[#l+1]=c end return l end")(lumi.G.HealersCharDB.contracts)):
    if c.organizer == "Kai-TestRealm":
        cid2 = c.id
lumi.click(lumi.H.Contracts.Accept, lumi.H.Contracts, cid2)
world.settle()
check(lumi.G.HealersCharDB.contracts[cid2].state == "queued", "second booking is queued behind the active one")
check(kai.G.HealersCharDB.contracts[cid2].eta is not None, "queued organizer gets an ETA")
q, nf = lumi.H.Contracts.QueueInfo(lumi.H.Contracts)
check(q == 1 and nf is not None, "queue info: 1 queued, next free time known")

# Booking with an offer and validation
bad = kai.H.Contracts.Book(kai.H.Contracts, kai.table({"healer": "Lumi-TestRealm", "dungeon": "ST", "split": "self"}))
check(bad[0] is None, "an offer booking without an offer is refused")
bad, why = kai.H.Contracts.Book(kai.H.Contracts, kai.table({"healer": "Lumi-TestRealm", "dungeon": "SCHOLO", "split": "self", "note": "pay via paypal"}))
check(bad is None and why == H.RMT_WARNING, "a booking note with real money is refused")

# --- run: start, loot pact, complete -----------------------------------------------
lumi.click(lumi.H.Contracts.Start, lumi.H.Contracts, cid)
world.settle()
check(lumi.G.HealersCharDB.post.status == "busy", "Start sets the healer Busy automatically")
check(bob.G.HealersCharDB.contracts[cid].state == "started", "members see Started")
for c in (lumi, bob, ana, kai):
    c.G.group = c.table({i + 1: n for i, n in enumerate([x for x in ("Lumi", "Bob", "Ana", "Kai") if x != c.name])})

# Roll banner text for a contested item (Ana's client)
ana.G.rollLinks = ana.table({7: "|cff0070dd|Hitem:13340::|h[Item13340]|h|r"})
t, k = ana.H.LootBanner.TextFor(13340)
check(k == "contested" and "You" in t, f"roll banner on Ana's client: {t}")

# Kai needs and wins Ana's 22222 (Kai didn't wish it): a violation
link = "|cff0070dd|Hitem:22222::|h[Item22222]|h|r"
for c in (lumi, bob, ana, kai):
    c.fire("CHAT_MSG_LOOT", f"Kai has selected Need for: {link}" if c is not kai else f"You have selected Need for: {link}")
    c.fire("CHAT_MSG_LOOT", f"Kai receives loot: {link}." if c is not kai else f"You receive loot: {link}.")
world.settle()
lv = lua_list(lumi.G.HealersCharDB.contracts[cid].violations)
check(len(lv) == 1 and lv[0].actor == "Kai-TestRealm" and lv[0].wished == "Ana-TestRealm", "healer records Kai's pact violation")
check(len(lua_list(bob.G.HealersCharDB.contracts[cid].violations)) == 1, "organizer has the violation too")
check(any(n.title == "Hand it back?" for n in lua_list(kai.H.Toasts.log)), "Kai gets a hand-back prompt")
# Ana needs and wins her own wish: no violation
link2 = "|cff0070dd|Hitem:13344::|h[Item13344]|h|r"
for c in (lumi, bob):
    c.fire("CHAT_MSG_LOOT", f"Bob has selected Need for: {link2}")
    c.fire("CHAT_MSG_LOOT", f"Bob receives loot: {link2}.")
check(len(lua_list(lumi.G.HealersCharDB.contracts[cid].violations)) == 1, "winning your own wish is no violation")
# Auto-block (Bob turned it on)
bob.G.HealersDB.settings.autoBlock = True
lumi.H.Contracts.Push(lumi.H.Contracts, lumi.G.HealersCharDB.contracts[cid])
world.settle()
check(bob.H.IsBlocked(bob.H, "Kai"), "auto-block adds Kai on the organizer's side")
bob.H.Unblock(bob.H, "Kai")

# Kai hands it back to Ana: cleared
ana.G.tradePartner = "Kai"
ana.fire("TRADE_SHOW")
ana.G.tradeTarget = ana.table({1: link})
ana.fire("TRADE_TARGET_ITEM_CHANGED")
ana.fire("UI_INFO_MESSAGE", 0, "Trade complete.")
world.settle()
lv = lua_list(lumi.G.HealersCharDB.contracts[cid].violations)
check(lv[0].cleared, "handing the item back clears the violation")
lv[0].cleared = False  # keep one uncleared for the record tests

# Complete: posts the receipt to #ledger and promotes the queue
world.chat_log.clear()
lumi.click(lumi.H.Contracts.Complete, lumi.H.Contracts, cid)
world.settle()
lc = lumi.G.HealersCharDB.contracts[cid]
check(lc.state == "completed", "Complete")
check(lumi.G.HealersCharDB.post.status == "available", "healer back to Available")
check(lumi.G.HealersCharDB.contracts[cid2].state == "accepted", "queued contract promoted to accepted")
check(any(n.text and "ready for your group" in n.text for n in lua_list(kai.H.Toasts.log)), "next organizer told the healer is ready")
short = lc.short
receipts = [r for r in lua_list(bob.lua.eval("function(t) local l={} for _,r in pairs(t) do l[#l+1]=r end return l end")(bob.G.HealersDB.ledger.receipts))]
check(len(receipts) == 1 and receipts[0].short == short, "everyone parsed the healer's receipt from #ledger")
check(bob.H.Ratings.Stats(bob.H.Ratings, "Lumi").runs == 1, "healer run count 1")

# Ratings
bob.click(bob.H.Ratings.PostRating, bob.H.Ratings, bob.G.HealersCharDB.contracts[cid], "Lumi-TestRealm", 1, "smooth run")
world.settle()
check(ana.H.Ratings.Stats(ana.H.Ratings, "Lumi").up == 1, "Bob's +1 for Lumi counts (both in the receipt)")
bob.click(bob.H.Ratings.PostRating, bob.H.Ratings, bob.G.HealersCharDB.contracts[cid], "Lumi-TestRealm", -1, "changed my mind")
world.settle()
st = ana.H.Ratings.Stats(ana.H.Ratings, "Lumi")
check(st.up == 0 and st.down == 1, "one rating per rater per contract: the latest wins")
# Forged rating by an outsider (Zed not in receipt), and self-rating
ana.H.Ratings.Ingest(ana.H.Ratings, "Zed", f"[H4H-Rate] #{short} -1 Lumi bad", ana.G.serverNow, "m-zed")
ana.H.Ratings.Ingest(ana.H.Ratings, "Lumi", f"[H4H-Rate] #{short} +1 Lumi me", ana.G.serverNow, "m-self")
st = ana.H.Ratings.Stats(ana.H.Ratings, "Lumi")
check(st.down == 1 and st.up == 0, "ratings from outsiders and self-ratings don't count")
# A forged receipt (author isn't the healer it names)
ana.H.Ratings.Ingest(ana.H.Ratings, "Zed", "[H4H-Done] #beef Lumi completed Scholomance for Zed (org Zed) 1g", ana.G.serverNow, "m-forge")
check(ana.H.Ratings.Stats(ana.H.Ratings, "Lumi").runs == 1, "a receipt posted by someone else doesn't count")

# Pact record: posted by the healer about Kai
v = lua_list(lumi.G.HealersCharDB.contracts[cid].violations)[0]
lumi.click(lumi.H.Ratings.PostViolation, lumi.H.Ratings, lumi.G.HealersCharDB.contracts[cid], v)
world.settle()
check(ana.H.Ratings.Stats(ana.H.Ratings, "Kai").violations == 1, "the healer's pact record counts against Kai")
board = lua_list(ana.H.Ratings.Board(ana.H.Ratings, ""))
check(len(board) == 1 and board[0].name == "Kai-TestRealm", "Kai is on the Pact Record board")
# Forged pact records: by an outsider, and about someone not in the receipt
ana.H.Ratings.Ingest(ana.H.Ratings, "Zed", f"[H4H-Pact] #{short} Bob took item:1 (x) wished by Ana", ana.G.serverNow, "p1")
ana.H.Ratings.Ingest(ana.H.Ratings, "Lumi", f"[H4H-Pact] #{short} Zed took item:2 (x) wished by Ana", ana.G.serverNow, "p2")
check(ana.H.Ratings.Stats(ana.H.Ratings, "Bob").violations == 0 and ana.H.Ratings.Stats(ana.H.Ratings, "Zed").violations == 0,
      "forged pact records don't count")
# Ana (a contributor, not healer/organizer) can't post records
ana.H.Ratings.Ingest(ana.H.Ratings, "Ana", f"[H4H-Pact] #{short} Bob took item:3 (x) wished by Ana", ana.G.serverNow, "p3")
check(ana.H.Ratings.Stats(ana.H.Ratings, "Bob").violations == 0, "a contributor's pact record doesn't count")
# Reply from Kai attaches; a reply from someone else doesn't
kai.click(kai.H.Ratings.PostReply, kai.H.Ratings, short, "I traded it to Ana right after")
world.settle()
rec = lua_list(ana.H.Ratings.Stats(ana.H.Ratings, "Kai").records)[0]
check(rec.reply == "I traded it to Ana right after", "Kai's reply shows under his record")
# Clear posted by the healer
lumi.click(lumi.H.Ratings.PostClear, lumi.H.Ratings, lumi.G.HealersCharDB.contracts[cid], v)
world.settle()
check(ana.H.Ratings.Stats(ana.H.Ratings, "Kai").violations == 0, "a healer's clear stops the record counting")
# 90-day decay
ana.H.Ratings.Ingest(ana.H.Ratings, "Lumi", f"[H4H-Pact] #{short} Bob took item:4 (x) wished by Ana",
                     ana.G.serverNow - 91 * 86400, "old")
st = ana.H.Ratings.Stats(ana.H.Ratings, "Bob")
check(st.violations == 0 and st.total == 1, "records older than 90 days stop counting")
# The same through the community event: the time must come from messageId.epoch
old_epoch = (int(ana.G.serverNow) - 100 * 86400) * 1000000
ana.G.clubMessages[9999] = ana.table({
    "messageId": ana.table({"epoch": old_epoch, "position": 9999}),
    "content": f"[H4H-Pact] #{short} Bob took item:5 (x) wished by Ana",
    "author": ana.table({"name": "Lumi"}), "destroyed": False})
ana.fire("CLUB_MESSAGE_ADDED", "1", "11", ana.table({"epoch": old_epoch, "position": 9999}))
st = ana.H.Ratings.Stats(ana.H.Ratings, "Bob")
check(st.total == 2 and st.violations == 0, "a 100-day-old #ledger message (time from messageId.epoch) arrives expired")

# Healers see a buyer's record on requests (Kai booked earlier; stats reachable)
check(lumi.H.Ratings.Stats(lumi.H.Ratings, "Kai").total >= 1, "healer can see Kai's record when he books")

# --- master loot helper data ---------------------------------------------------------
check(H.Violations.ParseLootLine("Kai receives loot: |cff0070dd|Hitem:5::|h[Item5]|h|r.")[1] == "Kai-TestRealm",
      "loot line parser reads the receiver")

# --- cancel flows -------------------------------------------------------------------
kai.click(kai.H.Contracts.Cancel, kai.H.Contracts, cid2)
world.settle()
check(lumi.G.HealersCharDB.contracts[cid2].state == "cancelled", "organizer cancel reaches the healer")
decl = bob.H.Contracts.Book(bob.H.Contracts, bob.table({"healer": "Lumi-TestRealm", "dungeon": "SCHOLO", "split": "self"}))
world.settle()
for c in lua_list(lumi.lua.eval("function(t) local l={} for _,c in pairs(t) do l[#l+1]=c end return l end")(lumi.G.HealersCharDB.contracts)):
    if c.state == "requested":
        lumi.click(lumi.H.Contracts.Decline, lumi.H.Contracts, c.id, "fully booked")
world.settle()
declined = [c for c in lua_list(bob.lua.eval("function(t) local l={} for _,c in pairs(t) do l[#l+1]=c end return l end")(bob.G.HealersCharDB.contracts)) if c.state == "declined"]
check(len(declined) == 1 and declined[0].declineReason == "fully booked", "decline with a reason reaches the organizer")
post.status = "away"
bob.H.Contracts.Book(bob.H.Contracts, bob.table({"healer": "Lumi-TestRealm", "dungeon": "SCHOLO", "split": "self"}))
world.settle()
declined = [c for c in lua_list(bob.lua.eval("function(t) local l={} for _,c in pairs(t) do l[#l+1]=c end return l end")(bob.G.HealersCharDB.contracts)) if c.state == "declined"]
check(len(declined) == 2, "an Away healer declines automatically")
post.status = "available"

# --- UI: every page builds and refreshes on every client ------------------------------
for c in (lumi, bob, ana, kai):
    for page in ("browse", "post", "contracts", "record", "settings"):
        c.H.UI.Open(c.H.UI, page)
    c.H.BookDialog.Open(c.H.BookDialog, c.H.Market.Get(c.H.Market, "Lumi") or lumi.H.Market.Get(lumi.H.Market, "Lumi"))
    c.H.Welcome.Show(c.H.Welcome)
    c.run_timers()
lb = bob.H.Market.Get(bob.H.Market, "Lumi")
bob.H.BookDialog.Open(bob.H.BookDialog, lb)
bob.H.UI.Open(bob.H.UI, "contracts", cid)
lumi.H.UI.Open(lumi.H.UI, "contracts", cid)
lumi.H.UI.Open(lumi.H.UI, "post")
bob.H.UI.Open(bob.H.UI, "browse", "Lumi")
ana.H.UI.Open(ana.H.UI, "record")
check(True, "all pages, the Book dialog and the Welcome screen build without errors")
for c in (lumi, bob, ana, kai):
    errs = [p for p in lua_list(c.G.printed) if "error" in (p or "").lower()]
    check(not errs, f"{c.name}: no errors printed" + (f": {errs[:2]}" if errs else ""))

# --- whole-run guarantees -------------------------------------------------------------
for c in (lumi, bob, ana, kai):
    outside = lua_list(c.G.visibleOutsideClick)
    check(not outside, f"{c.name}: every visible message came from a click" + (f": {outside}" if outside else ""))
src = "\n".join((ROOT / f).read_text(encoding="utf-8") for f in FILES)
check(not re.search(r'Send\([^)]*"CHANNEL"', src.replace("H.SendChat", "")), "no code sends addon messages on CHANNEL")

print()
print("FAILED: %d" % failures if failures else "All checks passed.")
sys.exit(1 if failures else 0)
