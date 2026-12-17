-- lua tests/notebook.lua (inside the addon folder). Part 1: the rules in Logic.lua. Part 2: the whole addon on a
-- stubbed game API: login, /todo, tasks ticking themselves, the window, note editing, link insertion, menus, pin.
-- Catches nil calls and wrong state, not looks.
local checks, failed = 0, 0
local function check(ok, what)
    checks = checks + 1
    if not ok then
        failed = failed + 1
        print("FAIL: " .. what)
    end
end

---------------------------------------------------------------------------
-- Stubs (enough for Data/Logic to load on their own too)
---------------------------------------------------------------------------
local now = 1800000000
local state = {
    level = 10, zone = "Elwynn Forest", sub = "Goldshire", map = 1429, inside = false, instance = nil,
    counts = {}, done = {}, onQuest = {}, untilReset = 6 * 3600, dead = false, cursor = nil,
}
local printed = {}
_G.time = function() return now end
_G.GetTime = function() return now end
_G.GetBuildInfo = function() return "1.60.1", "0", "", 16001 end
_G.issecretvalue = function() return false end

local timers = {}
_G.C_Timer = { After = function(s, fn) timers[#timers + 1] = { s = s, fn = fn } end }
local function runTimers(maxDelay)
    local due, keep = {}, {}
    for _, t in ipairs(timers) do
        if t.s <= (maxDelay or 5) then due[#due + 1] = t else keep[#keep + 1] = t end
    end
    timers = keep
    for _, t in ipairs(due) do t.fn() end
end

local Widget
local function Methods()
    return {
        SetScript = function(self, name, fn) self.scripts[name] = fn end,
        GetScript = function(self, name) return self.scripts[name] end,
        HookScript = function(self, name, fn) self.scripts[name] = fn end,
        SetText = function(self, t) self.text = t or "" end,
        GetText = function(self) return self.text end,
        Insert = function(self, t)
            self.text = self.text .. t
            if self.scripts.OnTextChanged then self.scripts.OnTextChanged(self, false) end
        end,
        Show = function(self)
            local was = self.shown
            self.shown = true
            if not was and self.scripts.OnShow then self.scripts.OnShow(self) end
        end,
        Hide = function(self)
            local was = self.shown
            self.shown = false
            if was and self.scripts.OnHide then self.scripts.OnHide(self) end
        end,
        SetShown = function(self, on) if on then self:Show() else self:Hide() end end,
        IsShown = function(self) return self.shown end,
        IsVisible = function(self) return self.shown end,
        SetFocus = function(self)
            if self.focus then return end
            self.focus = true
            if self.scripts.OnEditFocusGained then self.scripts.OnEditFocusGained(self) end
        end,
        ClearFocus = function(self)
            if not self.focus then return end
            self.focus = false
            if self.scripts.OnEditFocusLost then self.scripts.OnEditFocusLost(self) end
        end,
        HasFocus = function(self) return self.focus end,
        SetChecked = function(self, on) self.checked = on and true or false end,
        GetChecked = function(self) return self.checked end,
        Click = function(self)
            if self.kind == "CheckButton" then self.checked = not self.checked end
            if self.scripts.OnClick then self.scripts.OnClick(self, "LeftButton") end
        end,
        CreateFontString = function() return Widget("FontString") end,
        CreateTexture = function() return Widget("Texture") end,
        GetStringWidth = function() return 60 end,
        GetStringHeight = function() return 40 end,
        GetWidth = function() return 300 end,
        GetHeight = function(self) return self.height or 300 end,
        SetHeight = function(self, h) self.height = h end,
        GetLeft = function() return 10 end,
        GetTop = function() return 500 end,
        GetVerticalScroll = function() return 0 end,
        GetVerticalScrollRange = function() return 0 end,
        GetCursorPosition = function(self) return #self.text end,
        GetFrameLevel = function() return 1 end,
        GetEffectiveScale = function() return 1 end,
        GetDebugName = function() return "stub" end,
    }
end
local methods = Methods()
function Widget(kind)
    local w = { kind = kind, scripts = {}, text = "", shown = true, checked = false }
    -- Capitalized names are methods (unknown ones do nothing); anything else is a plain field.
    return setmetatable(w, { __index = function(_, k)
        if methods[k] then return methods[k] end
        if type(k) == "string" and k:match("^%u") then return function() end end
    end })
end

local events, created = {}, {}
_G.CreateFrame = function(kind, name, _, template)
    local f = Widget(template == "UICheckButtonTemplate" and "CheckButton" or kind)
    created[#created + 1] = f
    f.RegisterEvent = function(self, e) events[e] = self end
    if name then _G[name] = f end
    return f
end
_G.UIParent = Widget("Frame")
_G.GameTooltip = Widget("GameTooltip")
_G.ItemRefTooltip = Widget("GameTooltip")
_G.ChatFrame1 = Widget("Frame")
_G.DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) printed[#printed + 1] = msg end }
_G.UISpecialFrames = {}
_G.tinsert = table.insert
_G.SlashCmdList = {}
_G.hooksecurefunc = function(a, b, c)
    if type(a) == "table" then
        local old = a[b]
        a[b] = function(...)
            local r = old(...)
            c(...)
            return r
        end
    else
        local old = _G[a]
        _G[a] = function(...)
            local r = old(...)
            b(...)
            return r
        end
    end
end
_G.ChatFrameUtil = { InsertLink = function() return false end }
_G.ChatEdit_InsertLink = _G.ChatFrameUtil.InsertLink -- Forever's alias
_G.IsModifiedClick = function() return false end
_G.GetCursorPosition = function() return 0, 0 end
_G.GetCursorInfo = function()
    if state.cursor then return "item", state.cursor.id, state.cursor.link end
end
_G.ClearCursor = function() state.cursor = nil end
_G.C_DateAndTime = { GetSecondsUntilDailyReset = function() return state.untilReset end }
_G.C_QuestLog = {
    IsQuestFlaggedCompleted = function(id) return state.done[id] == true end,
    IsOnQuest = function(id) return state.onQuest[id] == true end,
    GetNumQuestLogEntries = function() return 2 end,
    GetInfo = function(i)
        if i == 1 then return { isHeader = true, title = "Elwynn Forest" } end
        return { title = "The Fargodeep Mine", questID = 62, level = 7 }
    end,
}
_G.GetQuestLink = function(id) return ("|cffffff00|Hquest:%d:7|h[The Fargodeep Mine]|h|r"):format(id) end
_G.C_Item = { GetItemCount = function(id) return state.counts[id] or 0 end }
_G.UnitLevel = function() return state.level end
_G.UnitGUID = function() return "Player-1-0000AAAA" end
_G.UnitName = function() return "Olizzy", "Duskmantle" end
_G.UnitIsDeadOrGhost = function() return state.dead end
_G.GetRealZoneText = function() return state.zone end
_G.GetZoneText = function() return state.zone end
_G.GetSubZoneText = function() return state.sub end
_G.C_Map = {
    GetBestMapForUnit = function() return state.map end,
    GetPlayerMapPosition = function() return { GetXY = function() return 0.4231, 0.6512 end } end,
}
_G.IsInInstance = function() return state.inside, state.inside and "party" or "none" end
_G.GetInstanceInfo = function()
    if state.instance then return state.instance.name, "party", 1, "Normal", 5, 0, false, state.instance.id end
    return state.zone, "none", 0, "", 0, 0, false, 0
end

-- Guild: state.guild = { { name, online, level, days } }; whispers, notices and sounds recorded.
state.guild = {}
local asksForRoster, whispers, notices, sounds, itemRefs = 0, {}, {}, 0, {}
_G.strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
_G.IsInGuild = function() return true end
_G.GetGuildInfo = function() return "Indecent Council", "Member", 3 end
_G.GetNumGuildMembers = function() return #state.guild end
_G.GetGuildRosterInfo = function(i)
    local m = state.guild[i]
    return m.name:gsub(" ", "-"), "Member", 3, m.level or 20, "Warlock", m.online and "Duskwood" or "Orgrimmar", "",
        "", m.online, 0, "WARLOCK"
end
_G.GetGuildRosterLastOnline = function(i) return 0, 0, state.guild[i].days or 0, 0 end
_G.C_GuildInfo = { GuildRoster = function() asksForRoster = asksForRoster + 1 end }
_G.ERR_FRIEND_ONLINE_SS = "|Hplayer:%s|h[%s]|h has come online."
_G.RaidWarningFrame = {}
_G.RaidNotice_AddMessage = function(_, text) notices[#notices + 1] = text end
_G.SOUNDKIT = { TELL_MESSAGE = 3081 }
_G.PlaySound = function() sounds = sounds + 1 end
_G.ChatFrameUtil.SendTell = function(name) whispers[#whispers + 1] = name end
_G.UnitExists = function() return false end
_G.UnitIsPlayer = function() return false end
_G.EventRegistry = { RegisterCallback = function(_, name, fn) itemRefs[name] = fn end }

_G.Minimap = Widget("Frame")
_G.GetMinimapShape = function() return "ROUND" end
local drawerUpdates = 0
_G.AddonCompartmentFrame = {
    registeredAddons = {},
    RegisterAddon = function(self, data) table.insert(self.registeredAddons, data) end,
    UpdateDisplay = function() drawerUpdates = drawerUpdates + 1 end,
}

---------------------------------------------------------------------------
-- Load
---------------------------------------------------------------------------
local ns = {}
local toc = io.open("EzNotebook.toc"):read("*a")
for file in toc:gmatch("\n([%w_]+%.lua)") do
    assert(loadfile(file))("EzNotebook", ns)
end

---------------------------------------------------------------------------
-- Part 1: rules
---------------------------------------------------------------------------
local ITEM = "|cffffffff|Hitem:2589::::::::10:::::::|h[Linen Cloth]|h|r"
local QUEST = "|cffffff00|Hquest:123:10|h[Kobold Camp Cleanup]|h|r"

do
    local link, goal = ns.ParseTask("Gather 20 " .. ITEM)
    check(link and link.k == "item" and link.id == 2589 and goal == 20, "item with a count")
    check(link.name == "Linen Cloth", "item label read")
    link, goal = ns.ParseTask(ITEM .. " x35")
    check(link.k == "item" and goal == 35, "item with x35 after")
    link, goal = ns.ParseTask("Sell " .. ITEM)
    check(link.k == "item" and goal == nil, "item without a count has no goal")
    link = ns.ParseTask("Turn in " .. QUEST)
    check(link and link.k == "quest" and link.id == 123 and link.name == "Kobold Camp Cleanup", "quest link")
    link = ns.ParseTask(QUEST .. " then 20 " .. ITEM)
    check(link.k == "quest", "quest wins over item")
    link = ns.ParseTask("Do " .. ns.QuestLink(456, "Era Quest [x]"))
    check(link.k == "quest" and link.id == 456 and link.name == "Era Quest x", "our quest link, brackets dropped")
    link = ns.ParseTask("Run " .. ns.DungeonLink(36, "The Deadmines"))
    check(link.k == "dungeon" and link.id == 36 and link.boss == nil and link.name == "The Deadmines", "dungeon run")
    link = ns.ParseTask(ns.DungeonLink(36, "The Deadmines", 1002, "Sneed: Shredder"))
    check(link.boss == 1002 and link.name == "The Deadmines" and link.bossName == "Sneed: Shredder",
        "dungeon boss, colon in the boss name")
    local place = ns.PlaceLink("Zul:Aman", "Hall 100%", 1429, 0.4231, 0.6512)
    local kind, f = ns.ParseLink(place:match("|H(.-)|h"))
    check(kind == "place" and f.zone == "Zul:Aman" and f.sub == "Hall 100%", "spot zone/sub survive")
    check(math.abs(f.x - 0.423) < 0.0001 and f.map == 1429, "spot coordinates")
    _, f = ns.ParseLink(ns.PlaceLink("Elwynn Forest", "", 1429, 0, 0):match("|H(.-)|h"))
    check(f.sub == nil and f.zone == "Elwynn Forest", "spot without a subzone")
    check(ns.ParseTask("Visit " .. place) == nil, "a marked spot doesn't make a task tick")
    link, goal = ns.ParseTask("Gather 20 " .. ITEM .. " at " .. place)
    check(link.k == "item" and goal == 20, "a spot next to an item leaves the item's count")
    check(ns.ParseTask("Reach level 30").lv == 30, "reach level")
    check(ns.ParseTask("ding 42").lv == 42, "ding")
    check(ns.ParseTask("Level 20 then hearth").lv == 20, "level at the start")
    check(ns.ParseTask("Buy 20 bread") == nil, "plain task has no link")
    check(ns.ParseTask("I hit level 3 yesterday") == nil, "level mid-sentence isn't a goal")
    check(ns.Plain("Get " .. ITEM .. " ||") == "Get [Linen Cloth] |", "plain text")
end

do
    check(ns.LastReset(1000000, 3600) == 1000000 + 3600 - 86400, "last reset from the game")
    local r = ns.LastReset(now, nil)
    local t = os.date("*t", r)
    check(t.hour == 0 and t.min == 0 and r <= now and now - r < 86400, "fallback reset is local midnight")
    local page, item = { kind = "list" }, { text = "x" }
    check(not ns.IsDone(page, item, "A", 100), "not done")
    ns.SetDone(page, item, "A", true, 150)
    check(ns.IsDone(page, item, "A", 100) and ns.IsDone(page, item, "B", 100), "shared done")
    item.daily = true
    check(not ns.IsDone(page, item, "A", 200), "daily done before the reset is open again")
    page.each = true
    item.done = nil
    ns.SetDone(page, item, "A", true, 250)
    check(ns.IsDone(page, item, "A", 200) and not ns.IsDone(page, item, "B", 200), "each character ticks its own")
    ns.SetDone(page, item, "A", false, 260)
    check(item.by == nil, "empty per-character table dropped")
end

do
    local db = { pages = {
        [1] = { id = 1, kind = "list", items = {
            { text = "once old", done = 50 }, { text = "once new", done = 150 }, { text = "daily", daily = true, done = 50 },
            { text = "open" } } },
        [2] = { id = 2, kind = "list", keep = true, items = { { text = "kept", done = 50 } } },
        [3] = { id = 3, kind = "list", each = true, items = { { text = "each", by = { A = 50 } } } },
    } }
    check(ns.Sweep(db, 100) == 1, "sweep removes one")
    check(#db.pages[1].items == 3 and db.pages[1].items[1].text == "once new", "sweep keeps new, daily and open")
    check(#db.pages[2].items == 1 and #db.pages[3].items == 1, "keep and each lists untouched")
end

do
    local me, other = "A", "B"
    local db = { folders = {}, pages = {} }
    db.folders[1] = { id = 1, name = "Quests", open = true }
    db.folders[2] = { id = 2, name = "Elwynn", parent = 1, open = false }
    db.folders[3] = { id = 3, name = "Alt stuff", char = other }
    db.pages[4] = { id = 4, kind = "list", title = "Today" }
    db.pages[5] = { id = 5, kind = "note", title = "Kobolds", folder = 2, text = "Bring " .. ITEM }
    db.pages[6] = { id = 6, kind = "note", title = "Secret", folder = 3, text = "" }
    db.pages[7] = { id = 7, kind = "note", title = "Wq", folder = 1, text = "" }
    local rows = ns.Tree(db, me)
    local names = {}
    for _, r in ipairs(rows) do names[#names + 1] = (r.page and r.page.title or r.folder.name) .. r.depth end
    check(table.concat(names, ",") == "Today0,Quests0,Wq1,Elwynn1", "tree order, closed folder, hidden folder: "
        .. table.concat(names, ","))
    check(#ns.Tree(db, me, { all = true }) == 5, "every character's things with all (their folder closed)")
    local found = ns.Search(db, "linen bring", function(p) return ns.PageShown(db, p, me) end)
    check(found[5] and not found[4], "search reads link labels")
    rows = ns.Tree(db, me, { match = found })
    check(#rows == 3 and rows[3].page and rows[3].page.id == 5, "search opens the way to a hit")
    check(not ns.PageShown(db, db.pages[6], me) and ns.PageShown(db, db.pages[6], other), "hidden by its folder")
    check(ns.Path(db, 2) == "Quests / Elwynn", "path")
    check(not ns.CanMoveFolder(db, 1, 2) and ns.CanMoveFolder(db, 2, nil) and ns.CanMoveFolder(db, 2, 3),
        "no folder inside itself")
    check(ns.MoveAmong(db, db.pages[7], false, -1) == false, "first can't go up")
    db.pages[8] = { id = 8, kind = "note", title = "Second", folder = 1, text = "" }
    check(ns.MoveAmong(db, db.pages[8], false, -1) and db.pages[8].order < db.pages[7].order, "move up")
    check(ns.DeleteFolder(db, 1) == 3 and db.folders[2].parent == nil and db.pages[7].folder == nil,
        "deleting a folder moves its things up")
end

-- Guild members
do
    local bob = ns.MemberLink("Bob Stone")
    local kind, f = ns.ParseLink(bob:match("|H(.-)|h"))
    check(kind == "member" and f.name == "Bob Stone", "member link round trip")
    local item = { text = "Give 20 " .. ITEM .. " to " .. bob }
    ns.ReadTask(item)
    check(item.link.k == "item" and item.goal == 20 and item.member == "Bob Stone", "member next to an item")
    item = { text = "Ask " .. bob .. " about the raid" }
    ns.ReadTask(item)
    check(item.link == nil and item.member == "Bob Stone", "a member alone doesn't make a task tick")
    check(ns.Plain(item.text) == "Ask [Bob Stone] about the raid", "member link reads as its name")
    _, f = ns.ParseLink(ns.PageLink({ id = 12 }):match("|H(.-)|h"))
    check(f.id == 12, "page link")

    local db = { folders = {}, pages = {
        [1] = { id = 1, kind = "list", items = { { text = "a", member = "Bob Stone" }, { text = "b", member = "Cara",
            done = 5 }, { text = "c", member = "bob  stone" } } },
        [2] = { id = 2, kind = "list", char = "B", items = { { text = "d", member = "Dan" } } },
        [3] = { id = 3, kind = "note", text = "", items = nil },
    } }
    local w = ns.Watched(db, "A", 0)
    check(w["bob stone"] and #w["bob stone"].tasks == 2 and not w.cara and not w.dan,
        "watched: open tasks of my pages, one entry per member")

    local told, out = {}, nil
    out = ns.OnlineNotices(w, { ["bob stone"] = true }, nil, told, 100, 90)
    check(#out == 1 and out[1].key == "bob stone" and out[1].came == false, "first look: is online")
    out = ns.OnlineNotices(w, { ["bob stone"] = true }, { ["bob stone"] = true }, told, 110, 90)
    check(#out == 0, "told once")
    out = ns.OnlineNotices(w, {}, { ["bob stone"] = true }, told, 150, 90)
    check(told["bob stone"] == 100, "a lagging roster within the grace keeps them told")
    out = ns.OnlineNotices(w, {}, {}, told, 300, 90)
    check(told["bob stone"] == nil, "seen offline: forgotten")
    out = ns.OnlineNotices(w, { ["bob stone"] = true }, {}, told, 400, 90)
    check(#out == 1 and out[1].came == true, "back online: has come online")

    w = { ["bob stone"] = {}, ["bob smith"] = {}, ["cara vale"] = {} }
    check(ns.WatchedKey(w, "Cara") == "cara vale", "first name alone, only one")
    check(ns.WatchedKey(w, "Bob") == nil, "first name shared: nobody")
    check(ns.WatchedKey(w, "Bob Stone") == "bob stone", "whole name")
    check(ns.WatchedKey(w, "Cara Stone") == nil, "same first name, other surname: not her")
    check(ns.WatchedKey({ cara = {} }, "Cara Vale") == "cara", "watched without a surname (Era)")

    local roster = { { name = "Bob Stone", key = "bob stone" }, { name = "Bob Smith", key = "bob smith" },
        { name = "Cara Vale", key = "cara vale" }, { name = "Dorn Ashvale", key = "dorn ashvale" } }
    check(ns.FindMember(roster, "cara").name == "Cara Vale", "find: first name")
    local m, several = ns.FindMember(roster, "bob")
    check(m == nil and #several == 2 and several[1].name == "Bob Smith", "find: two Bobs offered")
    check(ns.FindMember(roster, "bob st").name == "Bob Stone", "find: start of the name")
    check(ns.FindMember(roster, "ash").name == "Dorn Ashvale", "find: start of the surname")
    check(ns.FindMember(roster, "  BOB   STONE ").name == "Bob Stone", "find: case and spaces")
    m, several = ns.FindMember(roster, "zed")
    check(m == nil and #several == 0, "find: nobody")

    local fmt = ns.FormatPattern(_G.ERR_FRIEND_ONLINE_SS)
    local args = ns.MatchFormat(fmt, _G.ERR_FRIEND_ONLINE_SS:format("Bob-Stone", "Bob Stone"))
    check(args and args[1] == "Bob-Stone" and args[2] == "Bob Stone", "online line read")
    check(ns.MatchFormat(fmt, "Bob Stone has gone offline.") == nil, "other lines aren't")
    check(ns.OfflineText(0.5) == "offline" and ns.OfflineText(3.2) == "offline 3d" and ns.OfflineText(90) ==
        "offline 3mo", "offline text")
end

---------------------------------------------------------------------------
-- Part 2: the whole addon
---------------------------------------------------------------------------
events.PLAYER_LOGIN.scripts.OnEvent(events.PLAYER_LOGIN, "PLAYER_LOGIN")
local db = EzNotebookDB
local function fire(e, ...) events[e].scripts.OnEvent(events[e], e, ...) end
local function lastPrint() return printed[#printed] or "" end

check(db.seeded and db.pages[db.inbox] and db.pages[db.inbox].title == "Today", "seeded Today list")
local today = db.pages[db.inbox]
local welcome
for _, p in pairs(db.pages) do if p.kind == "note" then welcome = p end end
check(welcome and welcome.text:find("Shift%-click") and db.folders[welcome.folder].name == "Notes", "welcome note")
check(_G.EzNotebookIcon and _G.EzNotebookIcon:IsShown(), "launcher icon")
local mm = _G.EzNotebookMinimapButton
check(mm and mm:IsShown(), "minimap button shown by default")
local drawer = _G.AddonCompartmentFrame.registeredAddons
check(#drawer == 1 and drawer[1].text == "EzNotebook" and drawer[1].icon == ns.ICON, "drawer entry registered")
SlashCmdList.EZNOTEBOOK("minimap off")
check(not mm:IsShown() and EzNotebookDB.minimap == false, "/nb minimap off hides it")
SlashCmdList.EZNOTEBOOK("minimap")
check(mm:IsShown(), "/nb minimap toggles it back")
SlashCmdList.EZNOTEBOOK("drawer off")
check(#drawer == 0 and drawerUpdates == 1, "/nb drawer off takes the entry out")
SlashCmdList.EZNOTEBOOK("drawer on")
check(#drawer == 1, "/nb drawer on puts it back once")
SlashCmdList.EZNOTEBOOK("drawer on")
check(#drawer == 1, "no second entry")
mm.scripts.OnEnter(mm)
drawer[1].funcOnEnter(mm)

-- /todo and tasks ticking themselves
local function task(text)
    for _, item in ipairs(today.items) do if item.text:find(text, 1, true) then return item end end
end
local function done(text) return ns.IsDone(today, task(text), ns.me, ns.Reset()) end

SlashCmdList.EZNOTEBOOKTODO("Gather 20 " .. ITEM)
check(lastPrint():find("Added to Today"), "/todo confirms")
state.counts[2589] = 5
fire("BAG_UPDATE_DELAYED")
runTimers()
check(not done("Gather 20"), "5 of 20 isn't done")
check(ns.Progress(task("Gather 20")) == "5/20", "progress 5/20")
state.counts[2589] = 21
fire("BAG_UPDATE_DELAYED")
fire("BAG_UPDATE_DELAYED")
runTimers()
check(done("Gather 20") and lastPrint():find("Done:"), "21 of 20 ticks, with a chat line")

SlashCmdList.EZNOTEBOOKTODO("Turn in " .. QUEST)
check(not done("Turn in"), "quest open")
fire("QUEST_TURNED_IN", 999)
check(not done("Turn in"), "other quest doesn't tick it")
fire("QUEST_TURNED_IN", 123)
check(done("Turn in"), "quest turned in ticks")
state.done[77] = true
SlashCmdList.EZNOTEBOOKTODO("Old " .. ns.QuestLink(77, "Done Before"))
check(done("Old"), "a quest done before ticks as it's added")

SlashCmdList.EZNOTEBOOKTODO("Reach level 12")
check(not done("Reach level 12"), "level 10 isn't 12")
fire("PLAYER_LEVEL_UP", 12)
check(done("Reach level 12"), "level up ticks")

-- Dungeons
SlashCmdList.EZNOTEBOOKTODO("Run " .. ns.DungeonLink(36, "The Deadmines"))
SlashCmdList.EZNOTEBOOKTODO("Kill " .. ns.DungeonLink(36, "The Deadmines", 1002, "Sneed"))
state.inside, state.instance = true, { id = 36, name = "The Deadmines" }
fire("PLAYER_ENTERING_WORLD")
check(ns.char.run and ns.char.run.id == 36 and db.instances[36] == "The Deadmines", "run started, name learned")
fire("ENCOUNTER_END", 1001, "Rhahk'Zor", 1, 5, 0)
check(ns.char.run.kills == 0, "a wipe isn't a kill")
fire("ENCOUNTER_END", 1001, "Rhahk'Zor", 1, 5, 1)
check(ns.char.run.kills == 1 and db.bosses[36][1001] == "Rhahk'Zor", "boss kill counted and learned")
check(not done("Run ") and not done("Kill "), "nothing ticks inside yet")
fire("ENCOUNTER_END", 1002, "Sneed", 1, 5, 1)
check(done("Kill ") and not done("Run "), "picked boss ticks at once")
state.inside, state.instance, state.dead = false, nil, true
fire("PLAYER_ENTERING_WORLD")
check(not done("Run ") and ns.char.run, "released as a ghost: run waits")
state.dead = false
fire("ZONE_CHANGED_NEW_AREA")
check(done("Run ") and ns.char.run == nil, "out alive with a boss down: run ticks")

-- Marked spots: bookmarks only. Clicking one in Era (no map pins for addons) prints where it is.
SlashCmdList.EZNOTEBOOKTODO("Visit " .. ns.HereLink())
runTimers()
check(not done("Visit") and task("Visit").link == nil, "a marked spot is a plain task")
fire("ZONE_CHANGED_NEW_AREA")
check(not done("Visit"), "walking around doesn't tick it")
ns.LinkClick(ns.HereLink():match("|H(.-)|h"), "[Goldshire]")
check(lastPrint():find("Goldshire, Elwynn Forest: 42.3, 65.1", 1, true), "no map pins: coordinates in chat")

-- Daily tasks and the reset
local daily = ns.AddTask(today, "Cook fish", true)
ns.SetDone(today, daily, ns.me, true, now)
check(ns.IsDone(today, daily, ns.me, ns.Reset()), "daily done today")
local before = #today.items
now = now + 7 * 3600 -- past the reset (6 h away)
state.untilReset = 23 * 3600
check(not ns.IsDone(today, daily, ns.me, ns.Reset()), "daily open again after the reset")
runTimers(86400) -- the reset timer (and anything else waiting)
check(#today.items < before and task("Cook fish"), "reset swept done one-time tasks, kept the daily")

-- Someone else's page never ticks for us
local alt = ns.NewPage("list", "Alt list")
alt.char = "Player-1-0000BBBB"
ns.AddTask(alt, "Turn in " .. QUEST:gsub("123", "321"))
fire("QUEST_TURNED_IN", 321)
check(not alt.items[1].done, "hidden page doesn't tick")

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local menus, asks = {}, {}
local realMenu = ns.Menu
ns.Menu = function(entries)
    menus[#menus + 1] = entries
    return realMenu(entries)
end
ns.Ask = function(title, default, onOk)
    asks[#asks + 1] = { title = title, default = default, onOk = onOk }
end
local function pick(entries, text)
    for _, e in ipairs(entries) do
        if e.text and e.text:find(text, 1, true) and e.func then return e.func() end
    end
    check(false, "menu entry " .. text)
end

ns.Open(today.id)
local win = _G.EzNotebookFrame
check(win and win:IsShown(), "window opens")
runTimers()

-- Find our widgets by what they are.
local addBox, noteEdit
for _, f in ipairs(created) do
    if f.kind == "EditBox" and f.scripts.OnEnterPressed and f.scripts.OnReceiveDrag then addBox = f end
    if f.kind == "EditBox" and f.ezAfterInsert then noteEdit = f end
end
check(addBox and noteEdit, "found the add box and the note editor")

local n = #today.items
addBox:SetFocus()
addBox:SetText("Buy bread")
addBox.scripts.OnEnterPressed(addBox)
check(#today.items == n + 1 and today.items[#today.items].text == "Buy bread" and addBox:GetText() == "",
    "add box adds a task")

-- Shift-click while the add box has focus puts the link in it.
_G.ChatFrameUtil.InsertLink(QUEST)
_G.ChatEdit_InsertLink(QUEST) -- same click through the alias: only once
check(addBox:GetText() == QUEST, "shift-click inserts once: " .. addBox:GetText())
addBox:SetText("")
state.cursor = { id = 2589, link = ITEM }
addBox.scripts.OnReceiveDrag(addBox)
check(addBox:GetText() == ITEM and state.cursor == nil, "dropped item goes in")
addBox:SetText("")
addBox:ClearFocus()

-- Notes: open the welcome note, click to edit, type, insert a link, Done.
ns.SelectPage(welcome.id)
local noteChild
for _, f in ipairs(created) do
    if f.kind == "Frame" and f.scripts.OnHyperlinkClick and f.scripts.OnMouseUp and f.index == nil and f.check == nil then
        noteChild = f
    end
end
check(noteChild ~= nil, "note view found")
noteChild.scripts.OnHyperlinkClick(noteChild, "item:2589", "[Linen Cloth]", "LeftButton")
noteChild.scripts.OnMouseUp(noteChild, "LeftButton")
runTimers()
check(not noteEdit:HasFocus(), "clicking a link doesn't start editing")
now = now + 1
noteChild.scripts.OnMouseUp(noteChild, "LeftButton")
runTimers()
check(noteEdit:HasFocus() and noteEdit:GetText() == welcome.text, "click on the note edits it")
noteEdit:SetText(welcome.text .. "\nMy line")
noteEdit.scripts.OnTextChanged(noteEdit, true)
check(welcome.text:find("My line$"), "typing saves")
_G.ChatFrameUtil.InsertLink(ITEM)
check(welcome.text:find("Linen Cloth", 1, true), "shift-click into the note saves")
noteEdit.scripts.OnEscapePressed(noteEdit)
check(not noteEdit:HasFocus(), "escape leaves editing")

-- Tree menus: delete a folder (its note moves up), page options.
local treeRow
for _, f in ipairs(created) do
    if f.kind == "Button" and f.folder then treeRow = f end
end
check(treeRow and treeRow.folder.name == "Notes", "folder row drawn")
treeRow.scripts.OnClick(treeRow, "RightButton")
pick(menus[#menus], "Delete folder")
pick(menus[#menus], "Yes")
check(not next(db.folders) and welcome.folder == nil, "folder deleted, note kept at the top")

local pageRow
for _, f in ipairs(created) do
    if f.kind == "Button" and f.page == today and f.shown then pageRow = f end
end
check(pageRow ~= nil, "Today row drawn")
pageRow.scripts.OnClick(pageRow, "RightButton")
pick(menus[#menus], "Only Olizzy")
check(today.char == ns.me and today.charName == "Olizzy", "only this character")
pageRow.scripts.OnClick(pageRow, "RightButton")
pick(menus[#menus], "Pin to the screen")
check(_G.EzNotebookPin and _G.EzNotebookPin:IsShown() and db.pinned == today.id, "pinned")

-- New list from the button, via the name prompt.
for _, f in ipairs(created) do
    if f.kind == "Button" and f.text and f.text.text == "+ List" then f.scripts.OnClick(f, "LeftButton") end
end
check(#asks > 0, "name asked")
asks[#asks].onOk("Dungeon goals")
local sel = db.pages[ns.char.sel]
check(sel and sel.kind == "list" and sel.title == "Dungeon goals", "new list made and opened")

-- Task row: right-click > Daily
ns.AddTask(sel, "Heroic stuff")
ns.RedrawWindow()
local taskRow
for _, f in ipairs(created) do
    if f.item and f.item.text == "Heroic stuff" then taskRow = f end
end
check(taskRow ~= nil, "task row drawn")
taskRow.scripts.OnMouseUp(taskRow, "RightButton")
runTimers()
pick(menus[#menus], "Daily")
check(sel.items[1].daily == true, "task made daily")
taskRow.scripts.OnMouseUp(taskRow, "LeftButton")
runTimers()
check(ns.IsDone(sel, sel.items[1], ns.me, ns.Reset()), "clicking a task ticks it")

-- Search and slash
SlashCmdList.EZNOTEBOOK("find kobold")
check(win:IsShown(), "search opens the window")
SlashCmdList.EZNOTEBOOK("notify off")
check(db.notify == false, "notify off")
SlashCmdList.EZNOTEBOOK("new folder Raids")
local raids
for _, f in pairs(db.folders) do if f.name == "Raids" then raids = f end end
check(raids ~= nil, "/nb new folder")
SlashCmdList.EZNOTEBOOK("pin")
check(db.pinned ~= today.id, "/nb pin moves or clears the pin")
_G.EzNotebook_AddTask("down")
_G.EzNotebook_AddTask("up")
check(addBox:HasFocus(), "add-task key focuses the add box on release")
addBox:ClearFocus()
win:Hide()
drawer[1].func(nil, { buttonName = "LeftButton" })
check(win:IsShown(), "drawer click opens the notebook")
drawer[1].func(nil, { buttonName = "LeftButton" })
check(not win:IsShown(), "and closes it")
mm.scripts.OnClick(mm, "RightButton")
check(win:IsShown() and addBox:HasFocus(), "minimap right-click: add a task")
SlashCmdList.EZNOTEBOOK("help")
SlashCmdList.EZNOTEBOOK("reset")

-- Guild members: a task naming Bob tells you when he comes online.
---------------------------------------------------------------------------
local function rosterUpdate()
    fire("GUILD_ROSTER_UPDATE")
    runTimers(1)
end
local function printedSince(n, text)
    for i = n + 1, #printed do
        if printed[i]:find(text, 1, true) then return true end
    end
    return false
end
state.guild = { { name = "Bob Stone", online = false, days = 3 }, { name = "Cara Vale", online = false },
    { name = "Dorn Ashvale", online = true } }
runTimers()
check(asksForRoster >= 1, "roster asked after login")
rosterUpdate()
local guild = ns.NewPage("list", "Guild")
local p0 = #printed
local bobTask = ns.AddTask(guild, "Ask " .. ns.MemberLink("Bob Stone") .. " about the raid")
local caraTask = ns.AddTask(guild, "Trade " .. ns.MemberLink("Cara Vale") .. " the bracers")
local dornTask = ns.AddTask(guild, "Thank " .. ns.MemberLink("Dorn Ashvale"))
check(bobTask.member == "Bob Stone" and ns.MemberState("Bob Stone"):find("offline 3d"), "offline state on the row")
rosterUpdate()
check(not printedSince(p0, "Dorn"), "already online when linked: no news")
state.guild[1].online = true
local n0 = #notices
rosterUpdate()
check(printedSince(p0, "has come online") and printedSince(p0, "about the raid") and printedSince(p0, "[Open]"),
    "Bob comes online: told, with the task and an Open link")
check(#notices == n0 + 1 and notices[#notices] == "Bob Stone has come online" and sounds >= 1, "on screen and a sound")
p0 = #printed
rosterUpdate()
check(not printedSince(p0, "Bob"), "told once")
check(ns.MemberState("Bob Stone"):find("online"), "online on the row")
ns.SelectPage(guild.id)
ns.RedrawWindow()

-- The game's "has come online" line is sooner than the roster.
p0 = #printed
fire("CHAT_MSG_SYSTEM", _G.ERR_FRIEND_ONLINE_SS:format("Cara-Vale", "Cara"))
check(printedSince(p0, "Cara Vale") and printedSince(p0, "the bracers"), "online line tells at once")
p0 = #printed
rosterUpdate() -- still offline in the roster: within the grace
state.guild[2].online = true
rosterUpdate()
check(not printedSince(p0, "Cara"), "no second notice when the roster catches up")
fire("CHAT_MSG_SYSTEM", "Someone has gone offline.")

-- Done tasks and the switch.
ns.SetDone(guild, dornTask, ns.me, true, time())
state.guild[1].online = false
state.guild[3].online = false
now = now + 200
rosterUpdate()
state.guild[1].online = true
state.guild[3].online = true
p0 = #printed
rosterUpdate()
check(printedSince(p0, "Bob Stone") and not printedSince(p0, "Dorn"), "back online again: told; done task: not")
SlashCmdList.EZNOTEBOOK("online off")
state.guild[1].online = false
now = now + 200
rosterUpdate()
state.guild[1].online = true
p0 = #printed
rosterUpdate()
check(db.online == false and not printedSince(p0, "Bob"), "/nb online off: quiet")
SlashCmdList.EZNOTEBOOK("online on")
SlashCmdList.EZNOTEBOOK("members")
check(lastPrint():find("open task") or printed[#printed - 1]:find("open task"), "/nb members lists them")

-- The Member button: type a name.
local memberButton
for _, f in ipairs(created) do
    if f.kind == "Button" and f.text and f.text.text == "Member" and f.scripts.OnClick then memberButton = f end
end
check(memberButton ~= nil, "Member button")
addBox:SetText("")
memberButton.scripts.OnClick(memberButton, "LeftButton")
check(menus[#menus][1].text == "Guild member", "member picker opens")
local onlineEntry = false
for _, e in ipairs(menus[#menus]) do
    if e.text and e.text:find("Bob Stone", 1, true) then onlineEntry = true end
end
check(onlineEntry, "online members listed")
pick(menus[#menus], "Type a name")
check(asks[#asks].onOk("zed") == "No one by that name in your guild.", "unknown name refused")
check(asks[#asks].onOk("cara") == nil and ns.TaskMember(addBox:GetText()) == "Cara Vale", "typed first name links her")
addBox:SetText("")
addBox:ClearFocus()

-- Clicking: the name whispers, Open (in chat) opens the page.
ns.LinkClick(ns.MemberLink("Bob Stone"):match("|H(.-)|h"), "[Bob Stone]")
check(#whispers == 0 and lastPrint():find("|Hplayer:Bob Stone|h[Bob Stone]|h", 1, true),
    "member link prints a player link, never SendTell")
local boxed
_G.EzAcquaintancesDB = { whisperWith = "ooc" }
_G.EzOOCAPI = { Whisper = function(n) boxed = n end }
ns.LinkClick(ns.MemberLink("Bob Stone"):match("|H(.-)|h"), "[Bob Stone]")
check(boxed == "Bob Stone" and #whispers == 0, "EzAcquaintances' box pick is used")
_G.EzAcquaintancesDB, _G.EzOOCAPI = nil, nil
win:Hide()
itemRefs.SetItemRef(nil, ns.PageLink(guild):match("|H(.-)|h"), "[Open]")
check(win:IsShown() and ns.char.sel == guild.id, "Open in chat opens the page")
ns.LinkEnter(win, ns.MemberLink("Bob Stone"):match("|H(.-)|h"))
fire("PLAYER_LOGOUT")
check(ns.char.toldAt == now, "told kept for a reload")

print(("%d checks, %d failed"):format(checks, failed))
if failed > 0 then os.exit(1) end
