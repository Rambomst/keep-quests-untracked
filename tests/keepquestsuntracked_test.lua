-- Scenario tests for Keep Quests Untracked on forever_sim, the headless Forever client from cjber/forever-core, with
-- Blizzard's real objective tracker and quest log and a small quest log model here (the sim has none). Run with
-- tests/run.sh, which sets FOREVER_SIM and KEEPQUESTSUNTRACKED_SIM_CACHE.
local here = debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "./"
local SIM = assert(os.getenv("FOREVER_SIM"), "FOREVER_SIM is not set: run tests/run.sh")
local CACHE =
	assert(os.getenv("KEEPQUESTSUNTRACKED_SIM_CACHE"), "KEEPQUESTSUNTRACKED_SIM_CACHE is not set: run tests/run.sh")
-- The repository root holds the addon's TOC; KEEPQUESTSUNTRACKED_ADDON_DIR runs the scenarios against another copy,
-- such as an installed one.
local ADDON_DIR = os.getenv("KEEPQUESTSUNTRACKED_ADDON_DIR") or (here .. "..")
local ADDON = "KeepQuestsUntracked"

local Sim = dofile(SIM .. "sim.lua")

local tests = {}
local function test(name, fn)
	tests[#tests + 1] = { name = name, fn = fn }
end

local function eq(actual, expected, what)
	if actual ~= expected then
		error(string.format("%s: expected %s, got %s", what or "value", tostring(expected), tostring(actual)), 2)
	end
end

local function ok(value, what)
	if not value then
		error((what or "expected true") .. " was false", 2)
	end
end

-- Quests in the model: two objectives each, none complete.
local RAPTORS, SCALES, HIDES = 194, 195, 196
local TITLES = { [RAPTORS] = "Raptor Mastery", [SCALES] = "Raptor Scales", [HIDES] = "Thick Hides" }

-- The quest log and watch list, answered through sim.impl. The watch functions fire QUEST_WATCH_LIST_CHANGED inside
-- the call, as the client does (a SynchronousEvent): each listener's OnEvent runs in the caller's taint.
local function questModel(sim)
	local G = sim.G
	local m = { log = {}, watches = {}, calls = {} }

	local function syncEvent(event, ...)
		for _, frame in ipairs(sim.events.listeners(event)) do
			local st = sim.widgets.state[frame]
			if st and st.events and (st.events[event] or st.allEvents) then
				sim.widgets.fire(frame, "OnEvent", event, ...)
			end
		end
	end
	local function indexOf(id)
		for i, q in ipairs(m.log) do
			if q.id == id then
				return i
			end
		end
	end
	local function watchIndex(id)
		for i, w in ipairs(m.watches) do
			if w == id then
				return i
			end
		end
	end
	m.watchIndex = watchIndex

	local impl = sim.impl
	impl["C_QuestLog.GetNumQuestLogEntries"] = function()
		return #m.log, #m.log
	end
	impl["C_QuestLog.GetNumQuestWatches"] = function()
		return #m.watches
	end
	impl["C_QuestLog.GetQuestIDForQuestWatchIndex"] = function(i)
		return m.watches[i]
	end
	impl["C_QuestLog.GetQuestWatchType"] = function(id)
		return watchIndex(id) and 0 or nil
	end
	impl["C_QuestLog.AddQuestWatch"] = function(id)
		m.calls[#m.calls + 1] = { what = "add", id = id, secure = G.issecure() }
		if watchIndex(id) or not indexOf(id) then
			return false
		end
		m.watches[#m.watches + 1] = id
		syncEvent("QUEST_WATCH_LIST_CHANGED", id, true)
		return true
	end
	impl["C_QuestLog.RemoveQuestWatch"] = function(id)
		m.calls[#m.calls + 1] = { what = "remove", id = id, secure = G.issecure() }
		local i = watchIndex(id)
		if not i then
			return false
		end
		table.remove(m.watches, i)
		syncEvent("QUEST_WATCH_LIST_CHANGED", id, false)
		return true
	end
	impl["C_QuestLog.GetLogIndexForQuestID"] = indexOf
	impl["C_QuestLog.IsOnQuest"] = function(id)
		return indexOf(id) ~= nil
	end
	impl["C_QuestLog.GetInfo"] = function(i)
		local q = m.log[i]
		if not q then
			return nil
		end
		return {
			title = q.title,
			questLogIndex = i,
			questID = q.id,
			level = 20,
			difficultyLevel = 20,
			suggestedGroup = 0,
			frequency = 0,
			isHeader = false,
			isCollapsed = false,
			startEvent = false,
			isTask = false,
			isBounty = false,
			isStory = false,
			isScaling = false,
			isOnMap = true,
			hasLocalPOI = false,
			isHidden = false,
			isAutoComplete = false,
			overridesSortOrder = false,
			readyForTranslation = true,
			isInternalOnly = false,
			isAbandonOnDisable = false,
			headerSortKey = nil,
			questClassification = 4,
		}
	end
	impl["C_QuestLog.GetTitleForQuestID"] = function(id)
		return TITLES[id]
	end
	impl["C_QuestLog.IsComplete"] = function()
		return false
	end
	impl["C_QuestLog.IsQuestBounty"] = function()
		return false
	end
	impl["C_QuestLog.IsQuestTask"] = function()
		return false
	end
	impl["C_QuestInfoSystem.GetQuestClassification"] = function()
		return G.Enum.QuestClassification.Normal
	end
	G.HaveQuestData = function()
		return true
	end
	G.GetNumQuestLeaderBoards = function(i)
		return m.log[i] and 2 or 0
	end
	G.GetQuestLogLeaderBoard = function(objective, i)
		local q = m.log[i]
		if not q then
			return nil
		end
		return string.format("Objective %d: %d/10", objective, q.progress or 0), "monster", false
	end

	-- Accepting: the quest joins the log, then the server's QUEST_ACCEPTED and QUEST_LOG_UPDATE arrive.
	function m.accept(id)
		m.log[#m.log + 1] = { id = id, title = TITLES[id], progress = 0 }
		sim:event("QUEST_ACCEPTED", id)
		sim:event("QUEST_LOG_UPDATE")
		sim:advance(0.2)
	end
	-- One objective moves on (a kill or a loot): QUEST_WATCH_UPDATE, then the log update.
	function m.progress(id)
		local q = m.log[indexOf(id)]
		q.progress = q.progress + 1
		sim:event("QUEST_WATCH_UPDATE", id)
		sim:event("QUEST_LOG_UPDATE")
		sim:advance(0.2)
	end
	return m
end

local Session = {}
Session.__index = Session

-- A logged-in client. opts.addon = false runs Blizzard alone; opts.saved gives saved variables; opts.cvar sets
-- autoQuestWatch (default 1, the client's own; the sim answers 0 for a CVar it does not know).
local function boot(opts)
	opts = opts or {}
	local sim = Sim.new({ cache = CACHE })
	if opts.addon ~= false then
		sim:addon(ADDON_DIR)
	end
	sim.cvars.autoQuestWatch = opts.cvar or "1"
	local G = sim.G
	-- Shift is the client's default key for QUESTWATCHTOGGLE (Bindings_Camelot.xml); the sim answers false for every
	-- modified click.
	G.IsModifiedClick = function(action)
		if action == "QUESTWATCHTOGGLE" then
			return sim.modifiers.shift or false
		end
		return false
	end
	-- A client native the sim does not define, read by the quest log's update.
	G.IsTutorialFlagged = function()
		return true
	end
	-- The sim loads no chat frame: with no chat box open, the client's answer is that no link went in.
	G.ChatFrameUtil = G.ChatFrameUtil or {}
	G.ChatFrameUtil.TryInsertQuestLinkForQuestID = G.ChatFrameUtil.TryInsertQuestLinkForQuestID
		or function()
			return false
		end
	local quests = questModel(sim)
	sim:login({ savedVariables = opts.saved })
	sim:openObjectiveTracker()
	local s = setmetatable({ sim = sim, G = G, quests = quests }, Session)
	s.bootErrors = sim:takeErrors()
	return s
end

function Session:watched(id)
	return self.quests.watchIndex(id) ~= nil
end

function Session:block(id)
	local tracker = self.G.QuestObjectiveTracker
	return tracker and tracker:GetExistingBlock(id)
end

-- Shift-clicks the quest's name in Blizzard's tracker: Blizzard's own untrack.
function Session:shiftClickTitle(id)
	local block = self:block(id)
	ok(block, "a tracker block for quest " .. id)
	self.sim.modifiers.shift = true
	self.sim:click(block.HeaderButton, "LeftButton")
	self.sim.modifiers.shift = nil
	self.sim:advance(0.2)
end

function Session:hoverTitle(id)
	local block = self:block(id)
	ok(block, "a tracker block for quest " .. id)
	self.sim:hover(block.HeaderButton)
	self.sim:advance(0.05)
	return block
end

function Session:leave()
	self.sim:leave()
	self.sim:advance(0.05)
end

function Session:hint()
	return self.G.KeepQuestsUntrackedHint
end

-- In a group Blizzard shows the party's progress for a quest in GameTooltip; this answers the client's data for it.
function Session:partyProgress()
	local G = self.G
	self.sim.impl["C_TooltipInfo.GetQuestPartyProgress"] = function(questID)
		return {
			type = G.Enum.TooltipDataType.QuestPartyProgress,
			id = questID,
			lines = {
				{ type = 0, leftText = TITLES[questID] or "?", leftColor = G.NORMAL_FONT_COLOR },
				{ type = 0, leftText = "Tal Orin", leftColor = G.HIGHLIGHT_FONT_COLOR },
			},
		}
	end
end

-- GameTooltip's left lines, top to bottom.
function Session:tooltipLines()
	local G, out = self.G, {}
	for i = 1, G.GameTooltip:NumLines() do
		local fs = G["GameTooltipTextLeft" .. i]
		out[#out + 1] = fs and fs:GetText() or ""
	end
	return out
end

-- GameTooltip fields Blizzard's own tooltip code reads on later tooltips: one an addon wrote taints those.
local TOOLTIP_FIELDS = { "infoList", "processingInfo", "shownMoneyFrames", "insertedFrames" }

function Session:taintedTooltipFields()
	local G, out = self.G, {}
	for _, field in ipairs(TOOLTIP_FIELDS) do
		local secure, by = G.issecurevariable(G.GameTooltip, field)
		if not secure then
			out[#out + 1] = field .. " by " .. tostring(by)
		end
	end
	return table.concat(out, ", ")
end

function Session:chat()
	local lines = {}
	for _, line in ipairs(self.sim.chat or {}) do
		lines[#lines + 1] = tostring(type(line) == "table" and (line.text or line[1]) or line)
	end
	return table.concat(lines, "\n")
end

function Session:setting(key, value)
	local G = self.G
	self.sim.run(function()
		G.Settings.SetValue("KeepQuestsUntracked_" .. key, value)
	end)
	self.sim:advance(0.1)
end

function Session:registered(frame, event)
	return self.G[frame]:IsEventRegistered(event) and true or false
end

-- Every quest watch call so far was made by secure code.
function Session:secureWatchCalls()
	for _, call in ipairs(self.quests.calls) do
		if not call.secure then
			return false, call.what .. " " .. call.id
		end
	end
	return true
end

-- Fields of Blizzard's tracker its update reads: one an addon wrote runs the update as that addon's code.
local TRACKER_FIELDS = {
	{ "QuestObjectiveTracker", "isDirty" },
	{ "ObjectiveTrackerFrame", "dirty" },
	{ "ObjectiveTrackerFrame", "dirtyCallback" },
}

function Session:taintedTrackerFields()
	local G, out = self.G, {}
	for _, f in ipairs(TRACKER_FIELDS) do
		local secure, by = G.issecurevariable(G[f[1]], f[2])
		if not secure then
			out[#out + 1] = f[1] .. "." .. f[2] .. " by " .. tostring(by)
		end
	end
	return table.concat(out, ", ")
end

function Session:addonErrors()
	local out = {}
	for _, list in ipairs({ self.bootErrors, self.sim.errors }) do
		for _, e in ipairs(list) do
			if e.taint == ADDON or tostring(e.message):find(ADDON, 1, true) then
				out[#out + 1] = e
			end
		end
	end
	return out
end

local function clean(s)
	local errors = s:addonErrors()
	if #errors > 0 then
		error("Keep Quests Untracked caused errors:\n" .. Sim.describe(errors), 2)
	end
	local secure, which = s:secureWatchCalls()
	ok(secure, "every quest watch call secure (" .. tostring(which) .. " was not)")
	eq(s:taintedTrackerFields(), "", "tracker fields written by an addon")
	s.sim:expectNoGamepadTaint(ADDON)
end

---------------------------------------------------------------------------------------------------------------

test("Blizzard alone tracks a quest again when it progresses after you untrack it", function()
	local s = boot({ addon = false })
	s.quests.accept(RAPTORS)
	ok(s:watched(RAPTORS), "tracked when accepted")
	s:shiftClickTitle(RAPTORS)
	ok(not s:watched(RAPTORS), "untracked by Shift-click")
	s.quests.progress(RAPTORS)
	ok(s:watched(RAPTORS), "tracked again by QUEST_WATCH_UPDATE")
	ok(s:block(RAPTORS), "back on the tracker")
end)

test("a quest you untrack stays untracked as it progresses", function()
	local s = boot()
	eq(s:registered("QuestMapFrame", "QUEST_WATCH_UPDATE"), false, "quest log hears objective updates")
	eq(s:registered("ObjectiveTrackerFrame", "QUEST_ACCEPTED"), true, "tracker hears accepted quests")
	s.quests.accept(RAPTORS)
	ok(s:watched(RAPTORS), "tracked when accepted")
	ok(s:block(RAPTORS), "on the tracker")
	s:shiftClickTitle(RAPTORS)
	ok(not s:watched(RAPTORS), "untracked by Shift-click")
	for _ = 1, 3 do
		s.quests.progress(RAPTORS)
	end
	ok(not s:watched(RAPTORS), "still untracked after three objective updates")
	ok(not s:block(RAPTORS), "off the tracker")
	clean(s)
end)

test("other quests keep being tracked as you accept them", function()
	local s = boot()
	s.quests.accept(RAPTORS)
	s:shiftClickTitle(RAPTORS)
	s.quests.accept(SCALES)
	s.quests.progress(RAPTORS)
	s.quests.progress(SCALES)
	s.quests.accept(HIDES)
	ok(not s:watched(RAPTORS), "the untracked one stays off")
	ok(s:watched(SCALES) and s:watched(HIDES), "the new ones are tracked")
	ok(s:block(SCALES) and s:block(HIDES), "and shown")
	clean(s)
end)

test("a quest that was never tracked is not tracked by its progress either", function()
	local s = boot({ saved = { KeepQuestsUntrackedDB = { keepUntracked = true, onAccept = false, tipShown = true } } })
	s.quests.accept(RAPTORS)
	ok(not s:watched(RAPTORS), "not tracked when accepted")
	s.quests.progress(RAPTORS)
	ok(not s:watched(RAPTORS), "not tracked by progress")
	clean(s)
end)

test("unticking Keep quests you untrack off the tracker brings back Blizzard's way", function()
	local s = boot()
	s.quests.accept(RAPTORS)
	s:shiftClickTitle(RAPTORS)
	s:setting("keepUntracked", false)
	eq(s:registered("QuestMapFrame", "QUEST_WATCH_UPDATE"), true, "quest log hears objective updates")
	s.quests.progress(RAPTORS)
	ok(s:watched(RAPTORS), "tracked again by progress")
	s:setting("keepUntracked", true)
	s:shiftClickTitle(RAPTORS)
	s.quests.progress(RAPTORS)
	ok(not s:watched(RAPTORS), "ticked again: stays untracked")
	clean(s)
end)

test("unticking Track quests you accept leaves new quests untracked, and ticking it brings that back", function()
	local s = boot()
	s:setting("onAccept", false)
	eq(s:registered("ObjectiveTrackerFrame", "QUEST_ACCEPTED"), false, "tracker hears accepted quests")
	s.quests.accept(RAPTORS)
	ok(not s:watched(RAPTORS), "not tracked when accepted")
	s:setting("onAccept", true)
	eq(s:registered("ObjectiveTrackerFrame", "QUEST_ACCEPTED"), true, "tracker hears accepted quests again")
	s.quests.accept(SCALES)
	ok(s:watched(SCALES), "tracked when accepted")
	clean(s)
end)

test("settings changed in combat apply at once and stay secure", function()
	local s = boot()
	s.quests.accept(RAPTORS)
	s.sim:enterCombat()
	s:setting("onAccept", false)
	s:setting("keepUntracked", false)
	s.quests.accept(SCALES)
	ok(not s:watched(SCALES), "not tracked when accepted in combat")
	s:shiftClickTitle(RAPTORS)
	s.quests.progress(RAPTORS)
	ok(s:watched(RAPTORS), "tracked again by progress in combat")
	s.sim:leaveCombat()
	clean(s)
end)

test("the settings and the tip survive a reload", function()
	local s = boot()
	ok(s:chat():find("stay off the quest tracker", 1, true), "first login tip:\n" .. s:chat())
	s:setting("onAccept", false)
	local saved = s.sim:savedState()
	local again = boot({ saved = saved })
	ok(not again:chat():find("stay off the quest tracker", 1, true), "tip only once:\n" .. again:chat())
	eq(again:registered("ObjectiveTrackerFrame", "QUEST_ACCEPTED"), false, "accepted quests after reload")
	eq(again:registered("QuestMapFrame", "QUEST_WATCH_UPDATE"), false, "objective updates after reload")
	again.quests.accept(RAPTORS)
	ok(not again:watched(RAPTORS), "not tracked when accepted")
	clean(again)
end)

test("with autoQuestWatch off it says why accepted quests are not tracked", function()
	local s = boot({ cvar = "0" })
	ok(s:chat():find("autoQuestWatch 0", 1, true), "explains the CVar:\n" .. s:chat())
	local quiet = boot({ cvar = "0", saved = { KeepQuestsUntrackedDB = { onAccept = false, tipShown = true } } })
	ok(not quiet:chat():find("autoQuestWatch", 1, true), "nothing when Track quests you accept is off")
	clean(s)
end)

test("/kqu opens the options, and in combat says it waits", function()
	local s = boot()
	s.sim:slash("/kqu")
	s.sim:slash("/keepquestsuntracked")
	s.sim:enterCombat()
	s.sim:slash("/kqu")
	ok(s:chat():find("open after combat", 1, true), "combat line:\n" .. s:chat())
	s.sim:leaveCombat()
	clean(s)
end)

local HINT = "<Shift click to stop tracking>"

test("solo, hovering a quest's name shows a tooltip with its title and the hint, and moving away hides it", function()
	local s = boot()
	s.quests.accept(RAPTORS)
	local block = s:hoverTitle(RAPTORS)
	local hint = s:hint()
	ok(hint:IsShown(), "hint shown")
	eq(hint.Title:GetText(), "Raptor Mastery", "title")
	eq(hint.Text:GetText(), HINT, "hint text")
	local point, relativeTo, relativePoint = hint:GetPoint(1)
	eq(point .. " " .. relativePoint, "TOPRIGHT TOPLEFT", "hint anchor")
	ok(relativeTo == block, "beside the quest, where Blizzard puts its group tooltip")
	ok(not s.G.GameTooltip:IsShown(), "GameTooltip left alone")
	s:leave()
	ok(not hint:IsShown(), "hint gone after leaving")
	clean(s)
end)

test("in a group the hint is the last line of Blizzard's party progress tooltip", function()
	local s = boot()
	s:partyProgress()
	s.sim:joinGroup({ { name = "Tal Orin", classFile = "MAGE", level = 50 } })
	s.quests.accept(RAPTORS)
	local block = s:hoverTitle(RAPTORS)
	local G = s.G
	ok(G.GameTooltip:IsShown() and G.GameTooltip:GetOwner() == block, "Blizzard's party tooltip up")
	local lines = s:tooltipLines()
	eq(table.concat(lines, " | "), "Raptor Mastery | Tal Orin | " .. HINT, "tooltip lines")
	local r, g, b = G["GameTooltipTextLeft" .. #lines]:GetTextColor()
	eq(string.format("%.2f %.2f %.2f", r, g, b), string.format("%.2f %.2f %.2f", G.GREEN_FONT_COLOR:GetRGB()), "green")
	ok(not s:hint():IsShown(), "no box of its own")
	eq(s:taintedTooltipFields(), "", "GameTooltip fields written by an addon")
	s:leave()
	clean(s)
end)

test("a party tooltip that shows up after the hover takes the hint over from the box", function()
	local s = boot()
	s.sim:joinGroup({ { name = "Tal Orin", classFile = "MAGE", level = 50 } })
	s.quests.accept(RAPTORS)
	local block = s:hoverTitle(RAPTORS)
	local G, hint = s.G, s:hint()
	ok(hint:IsShown(), "box while the party's data is not there")
	-- The party's data arriving: Blizzard's tooltip for the same quest name.
	s:partyProgress()
	s.sim.run(function()
		G.GameTooltip:SetOwner(block, "ANCHOR_PRESERVE")
		G.GameTooltip:SetQuestPartyProgress(RAPTORS)
	end)
	s.sim:advance(0.05)
	local lines = s:tooltipLines()
	eq(lines[#lines], HINT, "hint in the tooltip")
	ok(not hint:IsShown(), "box gone")
	eq(s:taintedTooltipFields(), "", "GameTooltip fields written by an addon")
	clean(s)
end)

test("the quest log's party tooltip gets no hint", function()
	local s = boot()
	s:partyProgress()
	s.sim:joinGroup({ { name = "Tal Orin", classFile = "MAGE", level = 50 } })
	s.quests.accept(RAPTORS)
	local G = s.G
	s.sim.run(function()
		G.GameTooltip:SetOwner(G.UIParent, "ANCHOR_CURSOR")
		G.GameTooltip:SetQuestPartyProgress(RAPTORS)
	end)
	eq(table.concat(s:tooltipLines(), " | "), "Raptor Mastery | Tal Orin", "tooltip lines")
	clean(s)
end)

test("the hint can be turned off, solo and in a group", function()
	local s = boot()
	s:setting("hint", false)
	s.quests.accept(RAPTORS)
	s:hoverTitle(RAPTORS)
	ok(not s:hint():IsShown(), "no box solo")
	s:leave()
	s:partyProgress()
	s.sim:joinGroup({ { name = "Tal Orin", classFile = "MAGE", level = 50 } })
	s:hoverTitle(RAPTORS)
	eq(table.concat(s:tooltipLines(), " | "), "Raptor Mastery | Tal Orin", "no line in a group")
	clean(s)
end)

test("after the hint, unit tooltips in combat raise nothing", function()
	local s = boot()
	s.quests.accept(RAPTORS)
	s:hoverTitle(RAPTORS)
	s:leave()
	s.sim:enterCombat()
	s:hoverTitle(RAPTORS)
	ok(s:hint():IsShown(), "hint shown in combat")
	s:leave()
	s:partyProgress()
	s.sim:joinGroup({ { name = "Tal Orin", classFile = "MAGE", level = 50 } })
	s:hoverTitle(RAPTORS)
	local lines = s:tooltipLines()
	eq(lines[#lines], HINT, "hint line in combat")
	s:leave()
	s.sim:hoverUnit({ name = "Defias Bandit", level = 12, friendly = false })
	s.sim:unhoverUnit()
	s.sim:leaveCombat()
	clean(s)
	eq(#s.sim.errors, 0, "client errors: " .. Sim.describe(s.sim.errors))
end)

-- Why the addon has no untrack button of its own: an addon's call to the watch functions fires
-- QUEST_WATCH_LIST_CHANGED in that addon's taint, and the tracker's next update runs as its code. The stand-in is
-- not this addon.
test("an addon's own untrack button would run the tracker's next update as that addon", function()
	local s = boot()
	s.quests.accept(RAPTORS)
	s.quests.accept(SCALES)
	s.sim:runAs(
		"UntrackButtonStandIn",
		[[
		local questID = ...
		local button = CreateFrame("Button", "UntrackButtonStandIn", UIParent)
		button:SetSize(10, 10)
		button:SetPoint("CENTER")
		button:SetScript("OnClick", function() C_QuestLog.RemoveQuestWatch(questID) end)
	]],
		RAPTORS
	)
	s.sim:click(s.G.UntrackButtonStandIn)
	s.sim:advance(0.2)
	ok(not s:watched(RAPTORS), "untracked by the stand-in")
	local secure = s:secureWatchCalls()
	ok(not secure, "the stand-in's call is not secure")
	ok(s:taintedTrackerFields():find("UntrackButtonStandIn", 1, true), "tracker fields: " .. s:taintedTrackerFields())
end)

-- Why the solo hint is a box of its own: an addon that fills GameTooltip itself leaves fields Blizzard's later
-- tooltips read written by that addon. The stand-in is not this addon.
test("an addon that fills GameTooltip itself leaves its fields written by that addon", function()
	local s = boot()
	s:partyProgress()
	s.quests.accept(RAPTORS)
	s.sim:runAs(
		"TooltipStandIn",
		[[
		local questID = ...
		GameTooltip:SetOwner(UIParent, "ANCHOR_CURSOR")
		GameTooltip:SetQuestPartyProgress(questID)
	]],
		RAPTORS
	)
	ok(s:taintedTooltipFields():find("TooltipStandIn", 1, true), "tooltip fields: " .. s:taintedTooltipFields())
end)

test("every surface, in and out of combat and across a reload", function()
	local sim = Sim.new({ cache = CACHE })
	sim:addon(ADDON_DIR)
	sim.cvars.autoQuestWatch = "1"
	sim.G.IsTutorialFlagged = function()
		return true
	end
	questModel(sim)
	sim:exercise()
end)

---------------------------------------------------------------------------------------------------------------

local filter = arg[1]
local passed, failed = 0, 0
for _, t in ipairs(tests) do
	if not filter or t.name:find(filter, 1, true) then
		local okRun, err = pcall(t.fn)
		if okRun then
			passed = passed + 1
			print("ok   " .. t.name)
		else
			failed = failed + 1
			print("FAIL " .. t.name .. "\n     " .. tostring(err):gsub("\n", "\n     "))
		end
	end
end
print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
