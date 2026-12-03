-- Healers for Hire: hidden addon-to-addon messages.
--
-- Distributions: WHISPER, PARTY, RAID and GUILD only. WoW: Forever's servers refuse
-- addon messages on custom chat channels, so this file never sends on CHANNEL.
--
-- Rate limits: the game lets each prefix send 10 messages, refilled at one per
-- second. Everything here goes through one queue: a burst of 4, then one message
-- every 1.25 seconds. Messages over 250 bytes are split into parts. While the game
-- blocks addon messages (lockdowns) the queue waits; after "throttled" it backs off.
--
-- Inbound: anyone may whisper us (buyers are strangers), so each sender is limited
-- to 16 messages in 10 seconds (our own queue never exceeds ~12) and every field
-- is checked by its handler.
local _, H = ...

local Comm = {}
H.Comm = Comm

local PREFIX = "Healers"
local PART_SIZE = 250
local MAX_MESSAGE = 4000
local BURST = 4
local REFILL_SECONDS = 1.25
local THROTTLE_PAUSE = 30
local SEP = "^"
local INBOUND_WINDOW, INBOUND_MAX = 10, 16 -- our own queue sends at most ~12 in 10s
local ALLOWED = { WHISPER = true, PARTY = true, RAID = true, GUILD = true }

Comm.PREFIX = PREFIX

local queues = { high = {}, low = {} }
local current
local tokens, lastRefill = BURST, GetTime()
local pausedUntil, throttleCount = 0, 0
local handlers = {}
local partial = {}
local inbound = {}               -- sender -> { count, since }
Comm.lastHeard = {}              -- sender key -> GetTime() of their last message

--------------------------------------------------------------------------------
-- Field encoding
--------------------------------------------------------------------------------

local function Escape(value)
    if value == nil then value = "" end
    if value == true then value = 1 elseif value == false then value = 0 end
    return (tostring(value):gsub("[%%%^\n|]", function(c) return ("%%%02X"):format(c:byte()) end))
end

local function Unescape(value)
    return (value:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end))
end

function Comm.Pack(...)
    local fields = {}
    for i = 1, select("#", ...) do fields[i] = Escape((select(i, ...))) end
    return table.concat(fields, SEP)
end

function Comm.Unpack(text)
    local fields = {}
    for field in (text .. SEP):gmatch("(.-)%^") do fields[#fields + 1] = Unescape(field) end
    return fields
end

--------------------------------------------------------------------------------
-- Sending
--------------------------------------------------------------------------------

function Comm.IsLockedDown()
    if not C_ChatInfo then return false end
    for _, check in ipairs({ "InChatMessagingLockdown", "AreOutgoingAddonChatMessagesRestricted" }) do
        if C_ChatInfo[check] then
            local ok, locked = pcall(C_ChatInfo[check])
            if ok and locked == true then return true end
        end
    end
    return false
end

local resultNames
local function ResultName(result)
    if not (Enum and Enum.SendAddonMessageResult) then return nil end
    if not resultNames then
        resultNames = {}
        for name, value in pairs(Enum.SendAddonMessageResult) do resultNames[value] = name end
    end
    return resultNames[result]
end

-- "sent", "throttled", "later" or "drop"
local function SendRaw(message, text)
    local send = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or SendAddonMessage
    if not send or not ALLOWED[message.dist] then return "drop" end
    local ok, result = pcall(send, PREFIX, text, message.dist, message.target)
    if not ok then return "drop" end
    if result == nil or result == true or result == 0 then return "sent" end
    if result == false then return "drop" end
    local name = ResultName(result) or ""
    if name == "Success" then return "sent" end
    if name:find("Throttle") then return "throttled" end
    if name:find("Lockdown") or name:find("Restrict") then return "later" end
    return "drop"
end

local function NextMessage()
    if #queues.high > 0 then return table.remove(queues.high, 1) end
    if #queues.low > 0 then return table.remove(queues.low, 1) end
end

local function Refill()
    local now = GetTime()
    local gained = math.floor((now - lastRefill) / REFILL_SECONDS)
    if gained > 0 then
        tokens = math.min(BURST, tokens + gained)
        lastRefill = lastRefill + gained * REFILL_SECONDS
    end
    if tokens >= BURST then lastRefill = now end
end

local pump = CreateFrame("Frame")
Comm.pump = pump
pump:Hide()
pump:SetScript("OnUpdate", function(self)
    local now = GetTime()
    if now < pausedUntil or Comm.IsLockedDown() then return end
    Refill()
    while tokens >= 1 do
        current = current or NextMessage()
        if not current then
            self:Hide()
            return
        end
        local outcome = SendRaw(current, current.parts[current.index])
        if outcome == "throttled" then
            throttleCount = throttleCount + 1
            tokens = 0
            pausedUntil = now + THROTTLE_PAUSE * throttleCount
            return
        elseif outcome == "later" then
            pausedUntil = now + 10
            return
        elseif outcome == "drop" then
            current = nil
        else
            tokens = tokens - 1
            current.index = current.index + 1
            if current.index > #current.parts then current = nil end
        end
    end
end)

-- payload: a string from Comm.Pack. dist: WHISPER/PARTY/RAID/GUILD. priority: "high" or "low".
function Comm:Send(payload, dist, target, priority)
    if not ALLOWED[dist] then return false end
    if dist == "WHISPER" then
        if not target or H.SameName(target, H.me) then return false end
        target = H.FullName(target)
    elseif dist == "GUILD" and not (IsInGuild and IsInGuild()) then
        return false
    elseif (dist == "PARTY" or dist == "RAID") and not (IsInGroup and IsInGroup()) then
        return false
    end
    local parts = {}
    if #payload <= PART_SIZE then
        parts[1] = "S" .. payload
    else
        local position, length = 1, #payload
        while position <= length do
            local piece = payload:sub(position, position + PART_SIZE - 1)
            local marker = (position == 1 and "F") or (position + PART_SIZE > length and "L") or "M"
            parts[#parts + 1] = marker .. piece
            position = position + PART_SIZE
        end
    end
    table.insert(queues[priority or "high"], { parts = parts, index = 1, dist = dist, target = target })
    pump:Show()
    return true
end

function Comm:DropWhispersTo(target)
    local key = H.Key(target)
    if current and current.dist == "WHISPER" and H.Key(current.target) == key then current = nil end
    for _, queue in pairs(queues) do
        for i = #queue, 1, -1 do
            if queue[i].dist == "WHISPER" and H.Key(queue[i].target) == key then table.remove(queue, i) end
        end
    end
end

function Comm:QueueSize()
    return #queues.high + #queues.low + (current and 1 or 0)
end

function Comm:HeardRecently(name, seconds)
    local t = self.lastHeard[H.Key(name) or ""]
    return t ~= nil and GetTime() - t < (seconds or 600)
end

--------------------------------------------------------------------------------
-- Receiving
--------------------------------------------------------------------------------

function Comm:Register(messageType, handler)
    handlers[messageType] = handler
end

local function Dispatch(payload, sender, dist)
    local fields = Comm.Unpack(payload)
    local handler = handlers[fields[1]]
    if handler then
        local ok, err = pcall(handler, fields, sender, dist)
        if not ok and H.debug then H.Print("error in message " .. tostring(fields[1]) .. ": " .. tostring(err)) end
    end
end

local function OverInboundLimit(sender)
    local now = GetTime()
    local entry = inbound[sender]
    if not entry or now - entry.since > INBOUND_WINDOW then
        inbound[sender] = { count = 1, since = now }
        return false
    end
    entry.count = entry.count + 1
    return entry.count > INBOUND_MAX
end

H:On("CHAT_MSG_ADDON", function(prefix, text, dist, senderName)
    if H.IsSecret(prefix) or prefix ~= PREFIX then return end
    if H.IsSecret(text) or H.IsSecret(senderName) or H.IsSecret(dist) then return end
    if not ALLOWED[dist] or type(text) ~= "string" or #text < 1 then return end
    if not H.db or not H.me then return end
    local sender = H.FullName(senderName)
    if not sender or H.SameName(sender, H.me) then return end
    if H:IsBlocked(sender) then return end
    local key = H.Key(sender)
    if OverInboundLimit(key) then return end

    Comm.lastHeard[key] = GetTime()
    local marker, body = text:sub(1, 1), text:sub(2)
    local bufferKey = key .. "\001" .. dist
    if marker == "S" then
        Dispatch(body, sender, dist)
    elseif marker == "F" then
        partial[bufferKey] = { parts = { body }, size = #body, time = GetTime() }
    elseif marker == "M" or marker == "L" then
        local buffer = partial[bufferKey]
        if not buffer then return end
        buffer.parts[#buffer.parts + 1] = body
        buffer.size = buffer.size + #body
        buffer.time = GetTime()
        if buffer.size > MAX_MESSAGE then
            partial[bufferKey] = nil
        elseif marker == "L" then
            partial[bufferKey] = nil
            Dispatch(table.concat(buffer.parts), sender, dist)
        end
    end
end)

C_Timer.NewTicker(30, function()
    local now = GetTime()
    for key, buffer in pairs(partial) do
        if now - buffer.time > 60 then partial[key] = nil end
    end
    for key, entry in pairs(inbound) do
        if now - entry.since > 60 then inbound[key] = nil end
    end
end)

--------------------------------------------------------------------------------
-- A hidden whisper to someone who just logged off makes the game print "No player
-- named X is currently playing". Hide those for players we are messaging, and stop.
--------------------------------------------------------------------------------

local notFoundPattern
if ERR_CHAT_PLAYER_NOT_FOUND_S then
    notFoundPattern = "^" .. ERR_CHAT_PLAYER_NOT_FOUND_S:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", "(.+)") .. "$"
end

local function IsQueuedWhisperTarget(name)
    local key = H.Key(name)
    if current and current.dist == "WHISPER" and H.Key(current.target) == key then return true end
    for _, queue in pairs(queues) do
        for _, message in ipairs(queue) do
            if message.dist == "WHISPER" and H.Key(message.target) == key then return true end
        end
    end
    return Comm:HeardRecently(name, 900)
end

local AddMessageEventFilter = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
if notFoundPattern and AddMessageEventFilter then
    AddMessageEventFilter("CHAT_MSG_SYSTEM", function(_, _, message)
        if H.IsSecret(message) or type(message) ~= "string" then return false end
        local name = message:match(notFoundPattern)
        if name and IsQueuedWhisperTarget(name) then
            Comm:DropWhispersTo(name)
            if H.Market then H.Market:MarkOffline(name) end
            return true
        end
        return false
    end)
end

H:On("PLAYER_LOGIN", function()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
    end
end)
