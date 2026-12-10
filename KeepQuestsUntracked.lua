-- Keep Quests Untracked: a quest you untrack stays untracked, and a quest you accept is still tracked. Each of
-- Blizzard's two automatic tracking paths can be switched on or off.
local addonName = ...

local DEFAULTS = { keepUntracked = true, onAccept = true, hint = true }

-- Blizzard tracks quests by itself in two places, both behind the autoQuestWatch CVar (no option on Forever):
-- ObjectiveTrackerFrame on QUEST_ACCEPTED, and QuestMapFrame on QUEST_WATCH_UPDATE, which fires on every objective
-- update and so tracks again a quest you untracked. Neither handler does anything else with its event, so taking the
-- event from Blizzard's frame turns that path off. Never call the quest watch functions here: they fire
-- QUEST_WATCH_LIST_CHANGED inside the call, so the tracker's next update would run as this addon's code, and such an
-- update stops for good at the first secret value it meets in combat, leaving the tracker frozen until a /reload.
local PATHS = {
	{
		frame = "ObjectiveTrackerFrame",
		event = "QUEST_ACCEPTED",
		on = function(db)
			return db.onAccept
		end,
	},
	{
		frame = "QuestMapFrame",
		event = "QUEST_WATCH_UPDATE",
		on = function(db)
			return not db.keepUntracked
		end,
	},
}

local db, category
local taken = {}

local function Print(text)
	DEFAULT_CHAT_FRAME:AddMessage("|cffffd100Keep Quests Untracked:|r " .. text)
end

local function Apply()
	if not db then
		return
	end
	for _, path in ipairs(PATHS) do
		local frame = _G[path.frame]
		if frame then
			if path.on(db) then
				-- Only an event taken here goes back, so a build whose frame never had it is left alone.
				if taken[path.event] then
					frame:RegisterEvent(path.event)
					taken[path.event] = nil
				end
			elseif frame:IsEventRegistered(path.event) then
				frame:UnregisterEvent(path.event)
				taken[path.event] = true
			end
		end
	end
end

local HINT = CONTENT_TRACKING_UNTRACK_TOOLTIP_PROMPT or "<Shift click to stop tracking>"

local function CanUntrack()
	-- New Player Experience characters cannot untrack, so Shift-click does nothing for them.
	return not (QuestUtil and QuestUtil.CanRemoveQuestWatch) or QuestUtil.CanRemoveQuestWatch()
end

local function HintWanted(block)
	return db and db.hint and type(block) == "table" and block.HeaderButton and CanUntrack()
end

local function IsTrackerQuest(block)
	local module = type(block) == "table" and block.parentModule
	return module and (module == QuestObjectiveTracker or module == CampaignQuestObjectiveTracker)
end

-- In a group, hovering a quest's name shows the party's progress in GameTooltip; the hint goes in as its last line.
-- TooltipDataProcessor runs an addon's post call isolated and shows the tooltip itself afterwards, so the addon only
-- adds a line. The quest log's hover shows the same kind of tooltip, hence the owner check.
TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.QuestPartyProgress, function(tooltip)
	if tooltip == GameTooltip then
		local owner = tooltip:GetOwner()
		if IsTrackerQuest(owner) and HintWanted(owner) then
			tooltip:AddLine(HINT, GREEN_FONT_COLOR:GetRGB())
		end
	end
end)

-- Solo there is no tooltip, so the hint is a box of the addon's own, laid out like Blizzard's: driving GameTooltip from
-- here would run its cleared and shown handlers as this addon's code, and later tooltips (units and auras in combat)
-- would read what those handlers wrote.
local hint = CreateFrame("Frame", "KeepQuestsUntrackedHint", UIParent, "TooltipBackdropTemplate")
hint:SetFrameStrata("TOOLTIP")
hint:SetClampedToScreen(true)
hint:Hide()
hint.Title = hint:CreateFontString(nil, "ARTWORK", "GameTooltipHeaderText")
hint.Title:SetPoint("TOPLEFT", 10, -10)
hint.Title:SetTextColor(NORMAL_FONT_COLOR:GetRGB())
hint.Text = hint:CreateFontString(nil, "ARTWORK", "GameTooltipText")
hint.Text:SetPoint("TOPLEFT", hint.Title, "BOTTOMLEFT", 0, -2)
hint.Text:SetText(HINT)
hint.Text:SetTextColor(GREEN_FONT_COLOR:GetRGB())

local function Hovered(frame)
	if frame.IsMouseMotionFocus then
		return frame:IsMouseMotionFocus()
	end
	return frame:IsMouseOver()
end

local function BlizzardTooltipUp(block)
	return GameTooltip:IsShown() and GameTooltip:GetOwner() == block
end

-- Blizzard has no leave event for addons; the box goes when its quest name is no longer under the mouse, or when the
-- party's tooltip shows up late (then the hint is in that tooltip).
hint:SetScript("OnUpdate", function(self)
	local header = self.block and self.block.HeaderButton
	if not header or not header:IsVisible() or not Hovered(header) or BlizzardTooltipUp(self.block) then
		self.block = nil
		self:Hide()
	end
end)

local function ShowHint(_, block, questID)
	if not HintWanted(block) or BlizzardTooltipUp(block) then
		return
	end
	hint.block = block
	hint.Title:SetText(C_QuestLog.GetTitleForQuestID(questID) or "")
	local width = math.max(hint.Title:GetStringWidth(), hint.Text:GetStringWidth())
	hint:SetSize(width + 20, hint.Title:GetStringHeight() + hint.Text:GetStringHeight() + 22)
	-- Where Blizzard puts the party's tooltip.
	hint:ClearAllPoints()
	hint:SetPoint("TOPRIGHT", block, "TOPLEFT")
	hint:Show()
end

-- Blizzard fires this for addons on every hover of a quest's name in the tracker, in a group or not.
EventRegistry:RegisterCallback("OnQuestBlockHeader.OnEnter", ShowHint, hint)

-- Rows go in through Settings.RegisterInitializer: on Forever, rows added with Settings.CreateCheckbox taint the
-- settings search (SkillUp Forever's finding).
local function RegisterSettings()
	category = Settings.RegisterVerticalLayoutCategory("Keep Quests Untracked")
	local function Checkbox(key, name, tooltip)
		local setting = Settings.RegisterAddOnSetting(
			category,
			"KeepQuestsUntracked_" .. key,
			key,
			db,
			Settings.VarType.Boolean,
			name,
			DEFAULTS[key]
		)
		setting:SetValueChangedCallback(Apply)
		Settings.RegisterInitializer(category, Settings.CreateCheckboxInitializer(setting, nil, tooltip))
	end
	Checkbox(
		"keepUntracked",
		"Keep quests you untrack off the tracker",
		"Blizzard puts a quest you untracked back on the quest tracker every time one of its objectives updates. This stops that. Untick it for Blizzard's way."
	)
	Checkbox(
		"onAccept",
		"Track quests you accept",
		"A quest you accept goes on the quest tracker, the way Blizzard does it."
	)
	Checkbox(
		"hint",
		"Untrack hint when hovering a quest",
		"Hovering a quest's name in the tracker shows Blizzard's reminder that Shift-click stops tracking it."
	)
	Settings.RegisterAddOnCategory(category)
end

-- Settings.OpenToCategory runs its gamepad focus code under the caller and is refused from addon code on Forever, so
-- the panel opens through the client's own opener.
local function OpenSettings()
	if not category then
		return
	end
	if InCombatLockdown() then
		Print("the options open after combat.")
		return
	end
	local open = C_SettingsUtil and C_SettingsUtil.OpenSettingsPanel
	if open then
		securecallfunction(open, category:GetID())
	else
		Print("Esc, Options, AddOns, Keep Quests Untracked.")
	end
end

local function Loaded()
	KeepQuestsUntrackedDB = KeepQuestsUntrackedDB or {}
	db = KeepQuestsUntrackedDB
	for key, value in pairs(DEFAULTS) do
		if db[key] == nil then
			db[key] = value
		end
	end
	RegisterSettings()
end

local function LoggedIn()
	if not db.tipShown then
		db.tipShown = true
		Print(
			"quests you untrack now stay off the quest tracker. Shift-click a quest's name in the tracker to untrack it, or right-click it and pick Untrack. Options: /kqu"
		)
	end
	-- Both paths sit behind this CVar: with it off, Blizzard tracks nothing by itself, accepted quests included.
	if db.onAccept and not GetCVarBool("autoQuestWatch") then
		Print(
			"Blizzard's automatic quest tracking is off (autoQuestWatch 0), so quests you accept are not tracked either. Type /console autoQuestWatch 1 to turn it back on."
		)
	end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(_, event, name)
	if event == "ADDON_LOADED" then
		if name == addonName then
			Loaded()
		end
		-- Covers a Blizzard addon that loads after this one and brings one of the frames.
		Apply()
	elseif event == "PLAYER_LOGIN" then
		Apply()
		LoggedIn()
	end
end)

SLASH_KEEPQUESTSUNTRACKED1 = "/kqu"
SLASH_KEEPQUESTSUNTRACKED2 = "/keepquestsuntracked"
SlashCmdList.KEEPQUESTSUNTRACKED = OpenSettings
