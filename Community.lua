-- Healers for Hire: the "Healers for Hire" community (WoW Communities, C_Club).
--
-- One community with two channels (streams):
--   #listings  healers' adverts
--   #ledger    healers' completion receipts, ratings, loot pact records and replies
-- The server attaches the real author to every community message, which is what
-- makes receipts, ratings and pact records trustworthy (see Ratings.lua).
--
-- The addon never creates or joins a community: a player joins with an invite link
-- and the community's owner creates the two channels once. Everything posted here
-- is sent from a click, one message per click. Club data can be secret in some
-- states (Mythic+, raids), so every value is checked before use.
local _, H = ...

local Community = {}
H.Community = Community

local seen = {}               -- [messageKey] = true, this session
local online = {}             -- [key] = presence (Enum.ClubMemberPresence), from the member list
local recentText = {}         -- author key .. text -> GetTime(), to drop duplicate deliveries

local PRESENCE_ONLINE = { [1] = true, [2] = true, [4] = true, [5] = true } -- Online, Mobile, Away, Busy

local function Plain(value)
    if H.IsSecret(value) then return nil end
    return value
end

local function Settings()
    return H.db and H.db.settings or {}
end

local function NormalizeStreamName(name)
    name = Plain(name)
    if type(name) ~= "string" then return "" end
    return name:lower():gsub("^#", ""):gsub("%s", "")
end

--------------------------------------------------------------------------------
-- Finding the club and its streams
--------------------------------------------------------------------------------

function Community:Clubs()
    if not (C_Club and C_Club.GetSubscribedClubs) then return {} end
    local ok, clubs = pcall(C_Club.GetSubscribedClubs)
    if not ok or type(clubs) ~= "table" or H.IsSecret(clubs) then return {} end
    local list = {}
    for _, club in ipairs(clubs) do
        local id, name = Plain(club.clubId), Plain(club.name)
        if id and name then list[#list + 1] = { clubId = id, name = name, clubType = Plain(club.clubType) } end
    end
    return list
end

-- The market community: the one chosen in Settings, else the first named like it.
function Community:Club()
    local s = Settings()
    local wanted = (s.communityName or ""):lower()
    local byName
    for _, club in ipairs(self:Clubs()) do
        if s.clubId and tostring(club.clubId) == tostring(s.clubId) then return club end
        if not byName and club.name:lower() == wanted then byName = club end
    end
    return byName
end

-- kind: "listings" or "ledger" -> streamId, or nil
function Community:StreamId(kind)
    local club = self:Club()
    if not (club and C_Club and C_Club.GetStreams) then return nil end
    local wanted = NormalizeStreamName(kind == "ledger" and Settings().ledgerStream or Settings().listingsStream)
    local ok, streams = pcall(C_Club.GetStreams, club.clubId)
    if not ok or type(streams) ~= "table" or H.IsSecret(streams) then return nil end
    for _, stream in ipairs(streams) do
        if NormalizeStreamName(stream.name) == wanted then return Plain(stream.streamId) end
    end
    return nil
end

function Community:KindOf(clubId, streamId)
    local club = self:Club()
    if not club or tostring(club.clubId) ~= tostring(clubId) then return nil end
    if tostring(self:StreamId("listings")) == tostring(streamId) then return "listings" end
    if tostring(self:StreamId("ledger")) == tostring(streamId) then return "ledger" end
    return nil
end

function Community:IsReady(kind)
    return self:StreamId(kind) ~= nil
end

--------------------------------------------------------------------------------
-- Reading messages
--------------------------------------------------------------------------------

local function MessageKey(info)
    local id = info.messageId
    if type(id) == "table" then return tostring(id.epoch) .. ":" .. tostring(id.position) end
    return tostring(id)
end

local function Seconds(timestamp)
    timestamp = Plain(timestamp)
    if type(timestamp) ~= "number" then return H.Now() end
    if timestamp > 1e14 then return math.floor(timestamp / 1e6) end -- microseconds
    if timestamp > 1e11 then return math.floor(timestamp / 1e3) end -- milliseconds
    return math.floor(timestamp)
end

-- Hands one message to the rest of the addon: COMMUNITY_MESSAGE(kind, author, text, at, key)
local function Deliver(kind, info)
    if type(info) ~= "table" or H.IsSecret(info) then return end
    if Plain(info.destroyed) then return end
    local key = MessageKey(info)
    if seen[key] then return end
    local text = Plain(info.content)
    local author = info.author and Plain(info.author.name)
    if type(text) ~= "string" or type(author) ~= "string" then return end
    seen[key] = true
    author = H.FullName(author)
    recentText[(H.Key(author) or "") .. "\001" .. text] = GetTime()
    -- ClubMessageInfo has no timestamp field: the time is the id's epoch (microseconds).
    local epoch = type(info.messageId) == "table" and Plain(info.messageId.epoch) or nil
    H:Fire("COMMUNITY_MESSAGE", kind, author, text, Seconds(epoch), key)
end

function Community:ReadHistory(kind)
    local club, streamId = self:Club(), self:StreamId(kind)
    if not (club and streamId and C_Club.GetMessageRanges and C_Club.GetMessagesInRange) then return end
    local ok, ranges = pcall(C_Club.GetMessageRanges, club.clubId, streamId)
    if not ok or type(ranges) ~= "table" or H.IsSecret(ranges) then return end
    for _, range in ipairs(ranges) do
        local okMessages, messages = pcall(C_Club.GetMessagesInRange, club.clubId, streamId,
            range.oldestMessageId, range.newestMessageId)
        if okMessages and type(messages) == "table" and not H.IsSecret(messages) then
            for _, info in ipairs(messages) do Deliver(kind, info) end
        end
    end
end

-- Asks the server for older messages; CLUB_MESSAGE_HISTORY_RECEIVED follows.
function Community:RequestHistory(kind, count)
    local club, streamId = self:Club(), self:StreamId(kind)
    if not (club and streamId and C_Club.RequestMoreMessagesBefore) then return end
    pcall(C_Club.RequestMoreMessagesBefore, club.clubId, streamId, nil, count or 100)
end

function Community:Refresh()
    for _, kind in ipairs({ "listings", "ledger" }) do
        self:RequestHistory(kind, kind == "ledger" and 200 or 100)
        self:ReadHistory(kind)
    end
    self:RefreshPresence()
end

H:On("CLUB_MESSAGE_ADDED", function(clubId, streamId, messageId)
    if H.IsSecret(clubId) or H.IsSecret(streamId) or H.IsSecret(messageId) then return end
    local kind = Community:KindOf(clubId, streamId)
    if not kind or not C_Club.GetMessageInfo then return end
    local ok, info = pcall(C_Club.GetMessageInfo, clubId, streamId, messageId)
    if ok then Deliver(kind, info) end
end)

H:On("CLUB_MESSAGE_HISTORY_RECEIVED", function(clubId, streamId)
    if H.IsSecret(clubId) or H.IsSecret(streamId) then return end
    local kind = Community:KindOf(clubId, streamId)
    if kind then Community:ReadHistory(kind) end
end)

-- Some clients deliver community lines as chat events instead; read those too.
H:On("CHAT_MSG_COMMUNITIES_CHANNEL", function(text, sender, _, channelName)
    if H.IsSecret(text) or H.IsSecret(sender) or H.IsSecret(channelName) then return end
    if type(channelName) ~= "string" or type(text) ~= "string" then return end
    local clubId, streamId = channelName:match("Community:(%d+):(%d+)")
    local kind = clubId and Community:KindOf(clubId, streamId)
    if not kind then return end
    local author = H.FullName(sender)
    local dupeKey = (H.Key(author) or "") .. "\001" .. text
    if recentText[dupeKey] and GetTime() - recentText[dupeKey] < 30 then return end
    recentText[dupeKey] = GetTime()
    H:Fire("COMMUNITY_MESSAGE", kind, author, text, H.Now(), "chat:" .. dupeKey .. ":" .. math.floor(GetTime()))
end)

--------------------------------------------------------------------------------
-- Presence
--------------------------------------------------------------------------------

function Community:RefreshPresence()
    local club = self:Club()
    if not (club and C_Club.GetClubMembers and C_Club.GetMemberInfo) then return end
    local ok, members = pcall(C_Club.GetClubMembers, club.clubId)
    if not ok or type(members) ~= "table" or H.IsSecret(members) then return end
    wipe(online)
    for _, memberId in ipairs(members) do
        local okInfo, info = pcall(C_Club.GetMemberInfo, club.clubId, memberId)
        if okInfo and type(info) == "table" and not H.IsSecret(info) then
            local name, presence = Plain(info.name), Plain(info.presence)
            local key = name and H.Key(name)
            if key then online[key] = presence end
        end
    end
    H:Fire("PRESENCE_CHANGED")
end

-- true / false when the member list knows, nil when this player isn't a member.
function Community:IsOnline(name)
    local presence = online[H.Key(name) or ""]
    if presence == nil then return nil end
    return PRESENCE_ONLINE[presence] == true
end

H:On("CLUB_MEMBER_PRESENCE_UPDATED", function(clubId, memberId, presence)
    if H.IsSecret(clubId) or H.IsSecret(memberId) or H.IsSecret(presence) then return end
    local club = Community:Club()
    if not club or tostring(club.clubId) ~= tostring(clubId) then return end
    local ok, info = pcall(C_Club.GetMemberInfo, clubId, memberId)
    if ok and type(info) == "table" and not H.IsSecret(info) then
        local key = H.Key(Plain(info.name))
        if key then
            online[key] = presence
            H:Fire("PRESENCE_CHANGED")
        end
    end
end)

--------------------------------------------------------------------------------
-- Posting (from a click only)
--------------------------------------------------------------------------------

-- Shows the text in a box the player can copy, when the client won't post it for us.
function Community:ShowCopyBox(text, kind)
    if H.UI and H.UI.ShowCopyBox then
        H.UI:ShowCopyBox(("Paste this into the community's #%s channel:"):format(
            kind == "ledger" and Settings().ledgerStream or Settings().listingsStream), text)
    else
        H.Print(text)
    end
end

-- Posts one message to #listings or #ledger. Returns true when the client sent it.
-- Falls back to the chat box (the player presses Enter) or a copy box.
function Community:Post(kind, text)
    if H.HasRMT(text) then
        H.Print(H.RMT_WARNING)
        return false
    end
    local club, streamId = self:Club(), self:StreamId(kind)
    if not (club and streamId) then
        H.Print(("The %s community or its #%s channel wasn't found. Check Settings > Community."):format(
            Settings().communityName or "?", kind == "ledger" and Settings().ledgerStream or Settings().listingsStream))
        return false
    end
    if C_Club.SendMessage then
        local ok = pcall(C_Club.SendMessage, club.clubId, streamId, text)
        if ok then return true end
    end
    -- Fallback: open the chat box on the community channel with the text filled in.
    local channel = Chat_GetCommunitiesChannel and H.Try(Chat_GetCommunitiesChannel, club.clubId, streamId)
    local number = channel and GetChannelName(channel)
    local open = (ChatFrameUtil and ChatFrameUtil.OpenChat) or ChatFrame_OpenChat
    if number and number > 0 and open then
        pcall(open, "/" .. number .. " " .. text)
        H.Print("Press Enter to post it to the community.")
        return false
    end
    self:ShowCopyBox(text, kind)
    return false
end

H:Listen("LOGIN", function()
    C_Timer.After(8, function() Community:Refresh() end)
    C_Timer.NewTicker(120, function() Community:RefreshPresence() end)
end)

H:On("CLUB_ADDED", function() C_Timer.After(2, function() Community:Refresh() end) end)
H:On("CLUB_STREAMS_LOADED", function() Community:Refresh() end)
