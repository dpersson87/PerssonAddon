local ADDON_NAME, PA = ...

local Addon = LibStub("AceAddon-3.0"):NewAddon("PerssonAddon", "AceConsole-3.0")

PA.Addon = Addon

local db = {
	icons = {},
	disabledProcOverlays = {},
	announceMissingOnReadyCheck = false,
	openMissingOnReadyCheck = false,
	minimumEnhancementItemLevel = 0,
	focusCastBar = { width = 260, height = 24, x = 0, y = 180, color = { 0.25, 0.75, 1 }, showIcon = true, showTimer = true, showSpellName = true, showTargetName = true, showInterrupter = true, interruptedFadeTime = 0.75 },
	spellReflectBar = { enabled = true, hideMatchingFocusKick = true, width = 260, height = 24, x = 0, y = 125, color = { 0.95, 0.65, 0.2 }, activeColor = { 0.2, 0.85, 0.3 }, showIcon = true, useReflectIcon = true, showTimer = true, showSpellName = true, showInterrupter = true, interruptedFadeTime = 0.75 },
	pandemicSwipeColor = { 1, 1, 1, 0.25 },
}

PA.db = db
PA.configMode = false
PA.configReminderKey = nil
PA.reminderIcons = {}
PA.reminderIconsByKey = {}

local DEFAULT_ICON_SIZE = 35
local ICON_DEFAULTS_VERSION = 1

-- Global pandemic swipe color: red, green, blue, alpha (0-1).
-- Change these four values to update every pandemic swipe in the addon.
PA.PANDEMIC_SWIPE_COLOR = { 1, 1, 1, 0.25 }

function PA.ApplyPandemicSwipeColor(swipe, reminderKey)
	local color = PA.db.pandemicSwipeColor or PA.PANDEMIC_SWIPE_COLOR
	swipe:SetSwipeColor(color[1], color[2], color[3], color[4])
end

local ROLL_THE_BONES_SPELL_ID = 1214909
local ROLL_THE_BONES_DURATION = 30
local KEEP_IT_ROLLING_SPELL_ID = 381989
local KEEP_IT_ROLLING_EXTENSION = 30
local SINISTER_STRIKE_SPELL_ID = 193315
local OUTLAW_SPEC_INDEX = 2
local OUTLAW_SPEC_ID = 260

-- Hur många tvetydiga Sinister Strikes som måste
-- ge exakt 2 combo points innan stage 2+ antas.
local REQUIRED_TWO_POINT_STRIKES = 2

-- Minst två lediga platser behövs. Annars kan
-- stage 2-effekten kapas till 1 combo point.
local REQUIRED_FREE_COMBO_POINT_SLOTS = 2

-- Kort fördröjning så att combo points hinner
-- uppdateras efter en lyckad Sinister Strike.
local COMBO_POINT_READ_DELAY = 0.10

local COMBO_POINT_POWER_TYPE = Enum.PowerType.ComboPoints

local STAGE_UNKNOWN = "unknown"
local STAGE_ONE = "stage1"
local STAGE_TWO_PLUS = "stage2plus"

local function RegisterReminderIcon(key, frame, label, defaults)
	local reminder = {
		key = key,
		frame = frame,
		label = label,
		group = defaults.group or "Misc",
		previewGroup = defaults.previewGroup or defaults.group or "Misc",
		defaults = defaults,
	}

	PA.reminderIcons[#PA.reminderIcons + 1] = reminder
	PA.reminderIconsByKey[key] = reminder

	db.icons[key] = db.icons[key] or {
		enabled = false,
		size = DEFAULT_ICON_SIZE,
		glowWhenActive = false,
		x = defaults.x,
		y = defaults.y,
		delaySeconds = defaults.delaySeconds,
		textSize = defaults.textSize,
		stackThreshold = defaults.stackThreshold,
		useIceLanceIcon = defaults.useIceLanceIcon,
		showBeforeThreshold = defaults.showBeforeThreshold,
		showGlow = defaults.showGlow,
		strata = defaults.strata or "MEDIUM",
		level = defaults.level or 100,
	}

	local glow = CreateFrame("Frame", nil, frame, "ActionButtonSpellAlertTemplate")
	glow:SetPoint("CENTER", frame, "CENTER")
	glow:SetFrameLevel(frame:GetFrameLevel() + 10)
	glow:SetSize(frame:GetWidth() * 1.4, frame:GetHeight() * 1.4)
	frame:HookScript("OnSizeChanged", function(self)
		glow:SetSize(self:GetWidth() * 1.4, self:GetHeight() * 1.4)
	end)
	glow.ProcStartAnim:Stop()
	glow.ProcStartFlipbook:SetAlpha(0)
	glow:Hide()
	reminder.glow = glow
end

local function AttachReminderGlowToAura(key, button, mask)
	local reminder = PA.reminderIconsByKey[key]
	if not reminder then return end

	local glow = reminder.glow
	glow:SetParent(button)
	glow:SetFrameLevel(button:GetFrameLevel() + 10)
	if mask then
		glow.ProcStartFlipbook:AddMaskTexture(mask)
		glow.ProcLoopFlipbook:AddMaskTexture(mask)
		glow.ProcAltGlow:AddMaskTexture(mask)
	end
end

local function RefreshReminderGlows(key)
	for _, reminder in ipairs(PA.reminderIcons) do
		if not key or reminder.key == key then
			local glow = reminder.glow
			if db.icons[reminder.key].glowWhenActive == true then
				glow:Show()
				glow.ProcLoop:Play()
			else
				glow.ProcLoop:Stop()
				glow:Hide()
			end
		end
	end
end

local function ShouldPreviewReminder(key)
	if not PA.configMode or not PA.configReminderKey then
		return false
	end

	local reminder = PA.reminderIconsByKey[key]
	local selectedReminder = PA.reminderIconsByKey[PA.configReminderKey]
	return reminder and selectedReminder and reminder.previewGroup == selectedReminder.previewGroup
end

local function RegisterFrameLevelChild(parentFrame, childFrame, levelOffset)
	parentFrame.paFrameLevelChildren = parentFrame.paFrameLevelChildren or {}
	parentFrame.paFrameLevelChildren[#parentFrame.paFrameLevelChildren + 1] = {
		frame = childFrame,
		offset = levelOffset or 1,
	}

	childFrame:SetFrameLevel(parentFrame:GetFrameLevel() + (levelOffset or 1))
end

local function ApplyIconSettings(key)
	for _, reminder in ipairs(PA.reminderIcons) do
		if not key or reminder.key == key then
			local settings = db.icons[reminder.key]
			local frame = reminder.frame

			frame:SetSize(settings.size, settings.size)
			frame:ClearAllPoints()
			frame:SetPoint("CENTER", UIParent, "CENTER", settings.x, settings.y)
			frame:SetFrameStrata(settings.strata or "MEDIUM")
			frame:SetFrameLevel(settings.level or 100)
			if reminder.glow:GetParent() == frame then
				reminder.glow:SetFrameLevel((settings.level or 100) + 10)
			end

			if frame.paFrameLevelChildren then
				for _, child in ipairs(frame.paFrameLevelChildren) do
					child.frame:SetFrameLevel((settings.level or 100) + child.offset)
				end
			end
		end
	end

	if PA.UpdatePandemicDisplaySettings then
		PA.UpdatePandemicDisplaySettings(key)
	end
end

PA.RegisterReminderIcon = RegisterReminderIcon
PA.AttachReminderGlowToAura = AttachReminderGlowToAura
PA.RefreshReminderGlows = RefreshReminderGlows
PA.ApplyIconSettings = ApplyIconSettings
PA.RegisterFrameLevelChild = RegisterFrameLevelChild
PA.ShouldPreviewReminder = ShouldPreviewReminder

function Addon:OnInitialize()
	-- AceDB removes values that match the old defaults on logout. Materialize
	-- existing profiles before changing those defaults, preserving their icons.
	local saved = _G.PerssonAddonAceDB
	if type(saved) == "table" and saved.iconDefaultsVersion ~= ICON_DEFAULTS_VERSION
		and (type(saved.profiles) == "table" or type(saved.profileKeys) == "table") then
		saved.profiles = saved.profiles or {}
		if type(saved.profileKeys) == "table" then
			for _, profileName in pairs(saved.profileKeys) do
				if type(profileName) == "string" and not saved.profiles[profileName] then
					saved.profiles[profileName] = {}
				end
			end
		end
		for _, profile in pairs(saved.profiles) do
			if type(profile) == "table" then
				profile.icons = profile.icons or {}
				for _, reminder in ipairs(PA.reminderIcons) do
					local icon = profile.icons[reminder.key] or {}
					if icon.enabled == nil then icon.enabled = reminder.defaults.enabled ~= false end
					-- Module sizes describe the old defaults for this one-time migration.
					if icon.size == nil then icon.size = reminder.defaults.size or DEFAULT_ICON_SIZE end
					profile.icons[reminder.key] = icon
				end
			end
		end
		saved.iconDefaultsVersion = ICON_DEFAULTS_VERSION
	end

	local defaults = {
		profile = {
			icons = {},
			disabledProcOverlays = {},
			announceMissingOnReadyCheck = false,
			openMissingOnReadyCheck = false,
			minimumEnhancementItemLevel = 0,
			focusCastBar = { width = 260, height = 24, x = 0, y = 180, color = { 0.25, 0.75, 1 }, showIcon = true, showTimer = true, showSpellName = true, showTargetName = true, showInterrupter = true, interruptedFadeTime = 0.75 },
			spellReflectBar = { enabled = true, hideMatchingFocusKick = true, width = 260, height = 24, x = 0, y = 125, color = { 0.95, 0.65, 0.2 }, activeColor = { 0.2, 0.85, 0.3 }, showIcon = true, useReflectIcon = true, showTimer = true, showSpellName = true, showInterrupter = true, interruptedFadeTime = 0.75 },
			pandemicSwipeColor = {
				PA.PANDEMIC_SWIPE_COLOR[1],
				PA.PANDEMIC_SWIPE_COLOR[2],
				PA.PANDEMIC_SWIPE_COLOR[3],
				PA.PANDEMIC_SWIPE_COLOR[4],
			},
		},
	}

	for _, reminder in ipairs(PA.reminderIcons) do
		defaults.profile.icons[reminder.key] = {
			enabled = false,
			size = DEFAULT_ICON_SIZE,
			glowWhenActive = false,
			x = reminder.defaults.x,
			y = reminder.defaults.y,
			delaySeconds = reminder.defaults.delaySeconds,
			textSize = reminder.defaults.textSize,
			stackThreshold = reminder.defaults.stackThreshold,
			useIceLanceIcon = reminder.defaults.useIceLanceIcon,
			showBeforeThreshold = reminder.defaults.showBeforeThreshold,
			showGlow = reminder.defaults.showGlow,
			strata = reminder.defaults.strata or "MEDIUM",
			level = reminder.defaults.level or 100,
		}
	end

	self.db = LibStub("AceDB-3.0"):New("PerssonAddonAceDB", defaults, true)
	db = self.db.profile
	PA.db = db

	local function RefreshProfile()
		db = self.db.profile
		PA.db = db
		ApplyIconSettings()
		RefreshReminderGlows()
		if PA.UpdateFireBlastFont then PA.UpdateFireBlastFont() end
		if PA.RefreshArcaneSalvoThreshold then PA.RefreshArcaneSalvoThreshold() end
		if PA.RefreshArcaneSalvoDisplay then PA.RefreshArcaneSalvoDisplay() end
		if PA.RefreshFrostShatterIcon then PA.RefreshFrostShatterIcon() end
		if PA.RefreshFrostShatterThreshold then PA.RefreshFrostShatterThreshold() end
		if PA.RefreshFocusCastBar then PA.RefreshFocusCastBar() end

		if PA.ApplyProcOverlaySetting then
			PA.ApplyProcOverlaySetting()
		end

		if PA.RefreshAceConfig then
			PA.RefreshAceConfig()
		end
	end

	self.db.RegisterCallback(self, "OnProfileChanged", RefreshProfile)
	self.db.RegisterCallback(self, "OnProfileCopied", RefreshProfile)
	self.db.RegisterCallback(self, "OnProfileReset", RefreshProfile)

	if PA.InitializeAceConfig then
		PA.InitializeAceConfig()
	end
	RefreshReminderGlows()

	self:RegisterChatCommand("pa", function()
		PA.ToggleAceConfig()
	end)

	ApplyIconSettings()
end

local iconFrame = CreateFrame("Frame", "RollTheBonesReminderIcon", UIParent, "BackdropTemplate")

PA.iconFrame = iconFrame

RegisterReminderIcon("rollTheBones", iconFrame, "Roll the Bones", {
	group = "Rogue",
	previewGroup = "Rogue - Outlaw",
	size = 64,
	x = 0,
	y = -120,
})

ApplyIconSettings("rollTheBones")

iconFrame:SetFrameStrata("MEDIUM")
iconFrame:SetFrameLevel(100)
iconFrame:Hide()

local icon = iconFrame:CreateTexture(nil, "ARTWORK")

iconFrame:SetBackdrop({
	edgeFile = "Interface\\Buttons\\WHITE8X8",
	edgeSize = 1,
})

iconFrame:SetBackdropBorderColor(0, 0, 0, 1)

icon:SetPoint("TOPLEFT", 1, -1)
icon:SetPoint("BOTTOMRIGHT", -1, 1)

icon:SetTexture(C_Spell.GetSpellTexture(ROLL_THE_BONES_SPELL_ID))

icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

-- Aura-informationen för Roll the Bones är hemlig i strid sedan
-- patch 12.1. Vi håller därför reda på buffperioden lokalt från
-- en lyckad cast i stället för att läsa Cooldown Viewerns frames.
local rollTheBonesExpiresAt = 0

local function StartRollTheBonesTimer()
	rollTheBonesExpiresAt = GetTime() + ROLL_THE_BONES_DURATION
end

local function ExtendRollTheBonesTimer()
	rollTheBonesExpiresAt = rollTheBonesExpiresAt + KEEP_IT_ROLLING_EXTENSION
end

local function HasAnyRollTheBonesBuff()
	return GetTime() < rollTheBonesExpiresAt
end

local function IsRollTheBonesReady()
	local durationObject = C_Spell.GetSpellCooldownDuration(ROLL_THE_BONES_SPELL_ID, true)

	if not durationObject then
		return false
	end

	return durationObject:IsZero()
end

local function IsSameSpell(spellID, expectedSpellID)
	if not spellID then
		return false
	end

	if spellID == expectedSpellID then
		return true
	end

	local baseSpellID = C_Spell.GetBaseSpell(spellID)

	return baseSpellID == expectedSpellID
end

local function ReadComboPoints()
	local value = UnitPower("player", COMBO_POINT_POWER_TYPE)

	if value == nil then
		return nil
	end

	if issecretvalue and issecretvalue(value) then
		return nil
	end

	return value
end

local function ReadMaximumComboPoints()
	local value = UnitPowerMax("player", COMBO_POINT_POWER_TYPE)

	if value == nil then
		return nil
	end

	if issecretvalue and issecretvalue(value) then
		return nil
	end

	return value
end

local addonActive = false
local events = CreateFrame("Frame")

local detectedStage = STAGE_UNKNOWN
local twoPointStrikeCount = 0
local pendingSinisterStrike = nil
local detectionGeneration = 0

local function ResetStageDetection()
	detectedStage = STAGE_UNKNOWN
	twoPointStrikeCount = 0
	pendingSinisterStrike = nil

	detectionGeneration = detectionGeneration + 1
end

local function UpdateIcon()
	if not db.icons.rollTheBones.enabled then
		iconFrame:Hide()
		return
	end

	if PA.configMode then
		iconFrame:SetShown(PA.ShouldPreviewReminder("rollTheBones"))
		iconFrame:SetAlpha(1)
		return
	end

	if not addonActive then
		iconFrame:Hide()
		return
	end

	local hasBuff = HasAnyRollTheBonesBuff()

	local shouldShow = not hasBuff or detectedStage == STAGE_ONE

	if not shouldShow then
		iconFrame:Hide()
		return
	end

	iconFrame:Show()

	local isReady = IsRollTheBonesReady()

	-- Cooldown-resultatet kan vara hemligt och
	-- skickas därför direkt till Blizzard-API:t.
	iconFrame:SetAlphaFromBoolean(isReady)
end

PA.UpdateIcon = UpdateIcon

local function LockDetectedStage(stage)
	if detectedStage ~= STAGE_UNKNOWN then
		return
	end

	detectedStage = stage
	pendingSinisterStrike = nil

	UpdateIcon()
end

local function BeginSinisterStrikeMeasurement(castGUID)
	if detectedStage ~= STAGE_UNKNOWN then
		return
	end

	if not HasAnyRollTheBonesBuff() then
		return
	end

	local comboPoints = ReadComboPoints()

	local maximumComboPoints = ReadMaximumComboPoints()

	if comboPoints == nil or maximumComboPoints == nil then
		pendingSinisterStrike = nil
		return
	end

	local freeSlots = maximumComboPoints - comboPoints

	if freeSlots < REQUIRED_FREE_COMBO_POINT_SLOTS then
		pendingSinisterStrike = nil
		return
	end

	pendingSinisterStrike = {
		castGUID = castGUID,
		comboPointsBefore = comboPoints,
		generation = detectionGeneration,
	}
end

local function CompleteSinisterStrikeMeasurement(castGUID)
	local pending = pendingSinisterStrike

	pendingSinisterStrike = nil

	if not pending then
		return
	end

	if pending.castGUID ~= castGUID then
		return
	end

	local comboPointsBefore = pending.comboPointsBefore

	local measurementGeneration = pending.generation

	C_Timer.After(COMBO_POINT_READ_DELAY, function()
		if not addonActive then
			return
		end

		if detectedStage ~= STAGE_UNKNOWN then
			return
		end

		if measurementGeneration ~= detectionGeneration then
			return
		end

		if not HasAnyRollTheBonesBuff() then
			return
		end

		local comboPointsAfter = ReadComboPoints()

		if comboPointsAfter == nil then
			return
		end

		local gainedComboPoints = comboPointsAfter - comboPointsBefore

		if gainedComboPoints == 1 then
			-- Exakt 1 betyder att stage 2-effektens
			-- permanenta extra combo point saknas.
			LockDetectedStage(STAGE_ONE)

			return
		end

		if gainedComboPoints >= 3 then
			-- Tre eller fler betraktas direkt
			-- som säker stage 2+.
			LockDetectedStage(STAGE_TWO_PLUS)

			return
		end

		if gainedComboPoints == 2 then
			twoPointStrikeCount = twoPointStrikeCount + 1

			if twoPointStrikeCount >= REQUIRED_TWO_POINT_STRIKES then
				LockDetectedStage(STAGE_TWO_PLUS)

				return
			end
		end

		UpdateIcon()
	end)
end

local function HandleSpellcastSent(unit, target, castGUID, spellID)
	if unit ~= "player" then
		return
	end

	if IsSameSpell(spellID, SINISTER_STRIKE_SPELL_ID) then
		BeginSinisterStrikeMeasurement(castGUID)
	end
end

local function HandleSpellcastSucceeded(unit, castGUID, spellID)
	if unit ~= "player" then
		return
	end

	if IsSameSpell(spellID, ROLL_THE_BONES_SPELL_ID) then
		StartRollTheBonesTimer()
		ResetStageDetection()
		UpdateIcon()
		return
	end

	if IsSameSpell(spellID, KEEP_IT_ROLLING_SPELL_ID) then
		ExtendRollTheBonesTimer()
		UpdateIcon()
		return
	end

	if IsSameSpell(spellID, SINISTER_STRIKE_SPELL_ID) then
		CompleteSinisterStrikeMeasurement(castGUID)
	end
end

local elapsedSinceUpdate = 0

local function OnActiveUpdate(_, elapsed)
	elapsedSinceUpdate = elapsedSinceUpdate + elapsed

	if elapsedSinceUpdate < 0.1 then
		return
	end

	elapsedSinceUpdate = 0
	UpdateIcon()
end

local function EnableOutlawMode()
	if addonActive then
		return
	end

	addonActive = true
	elapsedSinceUpdate = 0

	ResetStageDetection()

	events:RegisterEvent("PLAYER_REGEN_DISABLED")

	events:RegisterEvent("PLAYER_REGEN_ENABLED")

	events:RegisterEvent("PLAYER_TALENT_UPDATE")

	events:RegisterEvent("SPELL_UPDATE_COOLDOWN")

	events:RegisterEvent("COOLDOWN_VIEWER_SPELL_OVERRIDE_UPDATED")

	events:RegisterUnitEvent("UNIT_AURA", "player")

	events:RegisterUnitEvent("UNIT_SPELLCAST_SENT", "player")

	events:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")

	events:SetScript("OnUpdate", OnActiveUpdate)

	UpdateIcon()
end

local function DisableOutlawMode()
	addonActive = false

	events:UnregisterEvent("PLAYER_REGEN_DISABLED")

	events:UnregisterEvent("PLAYER_REGEN_ENABLED")

	events:UnregisterEvent("PLAYER_TALENT_UPDATE")

	events:UnregisterEvent("SPELL_UPDATE_COOLDOWN")

	events:UnregisterEvent("COOLDOWN_VIEWER_SPELL_OVERRIDE_UPDATED")

	events:UnregisterEvent("UNIT_AURA")

	events:UnregisterEvent("UNIT_SPELLCAST_SENT")

	events:UnregisterEvent("UNIT_SPELLCAST_SUCCEEDED")

	events:SetScript("OnUpdate", nil)

	ResetStageDetection()
	iconFrame:Hide()
end

local function RefreshSpecialization()
	local specIndex = GetSpecialization()
	local specID = specIndex and GetSpecializationInfo(specIndex)

	if specID == OUTLAW_SPEC_ID then
		EnableOutlawMode()
	else
		DisableOutlawMode()
	end
end

events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")

events:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")

events:SetScript("OnEvent", function(_, event, ...)
	if event == "ADDON_LOADED" then
		local loadedAddonName = ...

		if loadedAddonName ~= ADDON_NAME then
			return
		end

		ApplyIconSettings()
		RefreshSpecialization()
		return
	end

	if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
		RefreshSpecialization()
		return
	end

	if event == "PLAYER_SPECIALIZATION_CHANGED" then
		local unit = ...

		if unit and unit ~= "player" then
			return
		end

		RefreshSpecialization()
		return
	end

	if event == "UNIT_SPELLCAST_SENT" then
		HandleSpellcastSent(...)
		return
	end

	if event == "UNIT_SPELLCAST_SUCCEEDED" then
		HandleSpellcastSucceeded(...)
		return
	end

	if event == "PLAYER_TALENT_UPDATE" then
		RefreshSpecialization()
	end

	UpdateIcon()
end)
