-- Guild members linked in tasks: a notice when one named by an open task comes online, their state on the task
-- row and in the link's tooltip, whispering them from the link. Read from the guild roster (Roster.lua), asked
-- for every ns.ASK_GAP s while an open task names someone, and from the game's "[Name] has come online." line,
-- which comes sooner when the guild notices are on. Never sends chat.
local _, ns = ...

local roster = {}     -- key → member, from the last read
local rosterList      -- the last read, for the Member picker
local online          -- keys online at the last read; nil before the first
local readPending = false

local function IsSecret(v)
    return issecretvalue and issecretvalue(v) or false
end

local function Watched()
    return ns.Watched(ns.db, ns.me, ns.Reset())
end

-- "First Surname" in Forever (UnitName's 2nd return is the surname there), the first name in Era (realm).
function ns.UnitFullName(unit)
    local name, second = UnitName(unit)
    if not name or IsSecret(name) then return end
    if not ns.ERA and type(second) == "string" and not IsSecret(second) and second ~= "" then
        name = name .. " " .. second
    end
    return ns.CleanName(name)
end

function ns.RosterList()
    return rosterList
end

function ns.RosterMember(name)
    return name and roster[ns.Key(name)]
end

-- Your target when it's a guild member.
function ns.TargetMember()
    if not (UnitExists("target") and UnitIsPlayer("target")) then return end
    local name = ns.UnitFullName("target")
    return ns.RosterMember(name)
end

-- Never Blizzard's SendTell from here: opening the chat box from addon code leaves its active-box global tainted,
-- and the next R (reply) then trips on a secret whisperer name in ChatFrameUtil.GetLastTellTarget (BugSack,
-- 2026-12-16). So the click prints a Blizzard player link, whose click is Blizzard's own path, unless your
-- EzAcquaintances pick is another addon's own whisper box (they never touch the chat box).
local BOXES = { accent = "EzAccentAPI", ooc = "EzOOCAPI", tongue = "EzTonguesAPI" }

function ns.PlayerLink(name)
    return ("|cffffd100|Hplayer:%s|h[%s]|h|r"):format(name, name)
end

function ns.Whisper(name)
    if not name then return end
    local acq = _G.EzAcquaintancesDB
    local api = type(acq) == "table" and BOXES[acq.whisperWith] and _G[BOXES[acq.whisperWith]]
    if type(api) == "table" and type(api.Whisper) == "function" then return api.Whisper(name) end
    ns.Print(("Click %s to whisper them."):format(ns.PlayerLink(name)))
end

-- A task row's few words: "online" / "offline 3d"; nil while the roster hasn't come in or they aren't in it.
function ns.MemberState(name)
    local m = ns.RosterMember(name)
    if not m then return end
    if m.online then return "|cff40ff40online|r" end
    return "|cff999999" .. ns.OfflineText(m.offline) .. "|r"
end

function ns.MemberTooltip(tip, name)
    local m = ns.RosterMember(name)
    tip:AddLine(m and m.name or name, 0.25, 1, 0.25)
    if m then
        local who = {}
        if m.level then who[#who + 1] = "Level " .. m.level end
        if m.className then who[#who + 1] = m.className end
        if #who > 0 then tip:AddLine(table.concat(who, " "), 1, 1, 1) end
        if m.online then
            tip:AddLine("Online" .. (m.zone and (": " .. m.zone) or ""), 0.25, 1, 0.25)
        elseif (m.offline or 0) < 1 then
            tip:AddLine("Offline, on within the day", 0.7, 0.7, 0.7)
        else
            tip:AddLine(("Offline for %d days"):format(math.floor(m.offline)), 0.7, 0.7, 0.7)
        end
    elseif rosterList then
        tip:AddLine("Not in your guild's roster", 1, 0.4, 0.4)
    end
    tip:AddLine("While a task with them is open, you're told when they come online.", 0.7, 0.7, 0.7, true)
    tip:AddLine("Click: a link in chat to whisper them", 0.7, 0.7, 0.7)
end

---------------------------------------------------------------------------
-- Telling you
---------------------------------------------------------------------------
local function Notify(key, w, came)
    local db = ns.db
    local m = roster[key]
    local name = m and m.name or w.name
    local who = ns.MemberLink(name)
    local verb = came and "has come online" or "is online"
    local tasks = w.tasks
    local function Line(t)
        return ("%s |cff999999(%s)|r %s"):format(t.item.text, t.page.title or "", ns.PageLink(t.page))
    end
    if #tasks == 1 then
        ns.Print(("%s %s: %s"):format(who, verb, Line(tasks[1])))
    else
        ns.Print(("%s %s, %d open tasks:"):format(who, verb, #tasks))
        for i = 1, math.min(#tasks, ns.NOTICE_TASKS) do ns.Print("  - " .. Line(tasks[i])) end
        if #tasks > ns.NOTICE_TASKS then
            ns.Print(("  ...and %d more (/nb members)"):format(#tasks - ns.NOTICE_TASKS))
        end
    end
    if RaidNotice_AddMessage and RaidWarningFrame then
        RaidNotice_AddMessage(RaidWarningFrame, name .. " " .. verb, { r = 0.25, g = 1, b = 0.25 })
    end
    if db.onlineSound and PlaySound and SOUNDKIT and SOUNDKIT.TELL_MESSAGE then
        pcall(PlaySound, SOUNDKIT.TELL_MESSAGE)
    end
end

local function Read()
    readPending = false
    local list = ns.ReadRoster()
    if not list then
        if not ns.GuildName() then
            roster, rosterList, online = {}, nil, nil
        end
        return
    end
    rosterList = list
    roster = {}
    local now = {}
    for _, m in ipairs(list) do
        roster[m.key] = m
        if m.online and m.key ~= ns.myKey then now[m.key] = true end
    end
    local watched = Watched()
    -- Counted even while notices are off, so turning them on doesn't tell you about everyone at once.
    local notices = ns.OnlineNotices(watched, now, online, ns.char.told, time(), ns.TOLD_GRACE)
    online = now
    if ns.db.online then
        for _, n in ipairs(notices) do Notify(n.key, watched[n.key], n.came) end
    end
    ns.Refresh() -- states on the rows
end

local function ReadSoon()
    if readPending then return end
    readPending = true
    C_Timer.After(0.5, Read)
end

-- A task naming someone was just added or edited: someone already online isn't news, so they're counted as told
-- (you hear about them the next time they come online).
function ns.MembersChanged()
    if not online then return end
    local now = time()
    for key in pairs(Watched()) do
        if online[key] and not ns.char.told[key] then ns.char.told[key] = now end
    end
end

local onlineFormat
local function OnSystem(msg)
    if type(msg) ~= "string" or IsSecret(msg) then return end
    onlineFormat = onlineFormat or ns.FormatPattern(ERR_FRIEND_ONLINE_SS)
    local args = ns.MatchFormat(onlineFormat, msg)
    if not args then return end
    local watched = Watched()
    -- arg 1 is the link's target, arg 2 the name shown: whichever we know.
    local key = ns.WatchedKey(watched, ns.CleanName(args[1])) or ns.WatchedKey(watched, ns.CleanName(args[2]))
    if not key or key == ns.myKey then return end
    ns.AskRoster(true)
    if ns.char.told[key] then return end
    ns.char.told[key] = time()
    if online then online[key] = true end
    if ns.db.online then Notify(key, watched[key], true) end
end

function ns.ListMembers()
    local watched = Watched()
    local keys = {}
    for key in pairs(watched) do keys[#keys + 1] = key end
    table.sort(keys)
    if #keys == 0 then
        return ns.Print("No open task names a guild member: the Member button by the task box links one.")
    end
    for _, key in ipairs(keys) do
        local w = watched[key]
        local state = ns.MemberState(w.name) or (rosterList and "|cffff6666not in your guild|r" or "?")
        ns.Print(("%s: %s, %d open task%s"):format(ns.MemberLink(w.name), state, #w.tasks, #w.tasks == 1 and "" or "s"))
    end
    if not rosterList then
        ns.Print("The guild roster hasn't come in yet.")
        ns.AskRoster(true)
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local function Poll()
    C_Timer.After(ns.ASK_GAP + 1, Poll)
    if ns.db.online and next(Watched()) then ns.AskRoster() end
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, a)
    if event == "GUILD_ROSTER_UPDATE" or event == "CLUB_MEMBER_PRESENCE_UPDATED" then
        ReadSoon()
    elseif event == "PLAYER_GUILD_UPDATE" then
        ns.AskRoster(true)
        ReadSoon()
    elseif event == "CHAT_MSG_SYSTEM" then
        OnSystem(a)
    elseif event == "PLAYER_LOGOUT" then
        ns.char.toldAt = time()
    end
end)

function ns.MembersLogin()
    local char = ns.char
    -- Who you were told about lasts through a /reload or a quick relog, not to the next evening.
    if not char.told or not char.toldAt or time() - char.toldAt > ns.RELOAD_KEEP then char.told = {} end
    ns.myKey = ns.Key(ns.UnitFullName("player") or "")
    for _, ev in ipairs({ "GUILD_ROSTER_UPDATE", "PLAYER_GUILD_UPDATE", "CHAT_MSG_SYSTEM", "PLAYER_LOGOUT" }) do
        events:RegisterEvent(ev)
    end
    pcall(events.RegisterEvent, events, "CLUB_MEMBER_PRESENCE_UPDATED") -- Forever's C_Club only
    C_Timer.After(5, function() ns.AskRoster(true) end)
    C_Timer.After(ns.ASK_GAP + 1, Poll)
end
