-- Reading the guild roster. A copy of the roster part of EzAcquaintances' Guild.lua (checked against the
-- Forever and Era API there; EzLevelBuddies and EzGuildKeeper have the same copy): the legacy
-- GetGuildRosterInfo/GetGuildRosterLastOnline (Era's guild window uses them), else C_Club's guild club (what
-- Forever's Communities window reads). Both can hold secret values, so every field goes through Readable.
-- Keep them in step.
local _, ns = ...

local issecret = issecretvalue or function() return false end

local function Readable(v)
    if v == nil or issecret(v) or v == "" then return nil end
    return v
end
ns.Readable = Readable

local function Number(v)
    if v == nil or issecret(v) or type(v) ~= "number" then return nil end
    return v
end

-- Display name: "First Surname" in Forever (chat links put a "-" between them), just "First" in Era (its
-- roster says "First-Realm").
function ns.CleanName(name)
    name = Readable(name)
    if type(name) ~= "string" then return end
    name = strtrim(name)
    if ns.ERA then
        name = name:match("^[^%s%-]+") or name
    else
        name = name:gsub("%-", " "):gsub("%s+", " ")
    end
    if name == "" then return end
    return name:sub(1, 1):upper() .. name:sub(2)
end

-- Days offline from last-online years/months/days/hours ago; 0 for under an hour.
local function Days(y, m, d, h)
    return (Number(y) or 0) * 365 + (Number(m) or 0) * 30 + (Number(d) or 0) + (Number(h) or 0) / 24
end

-- Legacy roster into out; returns the total, or nil when the API isn't there.
local function ReadLegacy(out)
    if not (GetNumGuildMembers and GetGuildRosterInfo) then return end
    local total = Number((GetNumGuildMembers()))
    if not total then return end
    for i = 1, total do
        local name, _, _, level, className, zone, _, _, isOnline, _, classFile = GetGuildRosterInfo(i)
        name = ns.CleanName(name)
        if name then
            local online = Readable(isOnline) and true or false
            out[#out + 1] = {
                name = name, level = Number(level), className = Readable(className), class = Readable(classFile),
                zone = Readable(zone), online = online,
                offline = (not online and GetGuildRosterLastOnline) and Days(GetGuildRosterLastOnline(i)) or 0,
            }
        end
    end
    return total
end

local ONLINE = { [1] = true, [2] = true, [4] = true, [5] = true } -- ClubMemberPresence Online, OnlineMobile, Away, Busy

local function ClassOf(classID)
    classID = Number(classID)
    if not classID then return end
    if C_CreatureInfo and C_CreatureInfo.GetClassInfo then
        local c = C_CreatureInfo.GetClassInfo(classID)
        if type(c) == "table" then return c.className, c.classFile end
    end
    if GetClassInfo then return GetClassInfo(classID) end
end

-- C_Club's guild club into out; same return as ReadLegacy.
local function ReadClub(out)
    if not (C_Club and C_Club.GetGuildClubId and C_Club.GetClubMembers and C_Club.GetMemberInfo) then return end
    local clubId = C_Club.GetGuildClubId()
    if clubId == nil or issecret(clubId) then return end
    local ids = C_Club.GetClubMembers(clubId)
    if issecret(ids) or type(ids) ~= "table" then return end
    for _, id in ipairs(ids) do
        local m = not issecret(id) and C_Club.GetMemberInfo(clubId, id)
        local name = type(m) == "table" and not issecret(m) and ns.CleanName(m.name)
        if name then
            local presence = Number(m.presence)
            local online = presence and ONLINE[presence] or false
            local className, classFile = ClassOf(m.classID)
            out[#out + 1] = {
                name = name, level = Number(m.level), className = Readable(className), class = Readable(classFile),
                zone = Readable(m.zone), online = online,
                offline = online and 0 or Days(m.lastOnlineYear, m.lastOnlineMonth, m.lastOnlineDay, m.lastOnlineHour),
            }
        end
    end
    return #ids
end

-- Your guild's name, or nil when you aren't in one.
function ns.GuildName()
    if not (IsInGuild and IsInGuild()) then return end
    return Readable((GetGuildInfo("player")))
end

-- The roster as a list of { key, name, level, className, class, zone, online, offline (days) }, you included;
-- nil when it hasn't arrived yet (or you aren't in a guild).
function ns.ReadRoster()
    if not ns.GuildName() then return end
    local list = {}
    local total = ReadLegacy(list)
    if not total or #list == 0 then
        local club = {}
        local clubTotal = ReadClub(club)
        if clubTotal and #club > 0 then list, total = club, clubTotal end
    end
    if not total or total == 0 or #list == 0 then return end
    for _, m in ipairs(list) do m.key = ns.Key(m.name) end
    return list
end

-- Asks the server for a fresh roster (GUILD_ROSTER_UPDATE follows), at most every ns.ASK_GAP s (5 s when soon:
-- the list was just opened).
local lastAsk = -math.huge
function ns.AskRoster(soon)
    if not (IsInGuild and IsInGuild()) then return end
    if GetTime() - lastAsk < (soon and 5 or ns.ASK_GAP) then return end
    lastAsk = GetTime()
    local ask = (C_GuildInfo and C_GuildInfo.GuildRoster) or _G.GuildRoster
    if ask then ask() end
end
