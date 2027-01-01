local _, V = ...
local L = V.L
local UI = V.UI

-- The key to point with, and the page under Options > AddOns.

-- The key --------------------------------------------------------------------------------------------

local Keys = {}
V.Keys = Keys

local ACTION = "VOILA_POINT"
-- Keys the left hand reaches while the right one moves the mouse; the first one without a task is suggested.
local LIKELY = { "G", "H", "T", "F", "Y", "J", "R", "U", "ALT-F", "ALT-E", "ALT-Q", "ALT-T", "ALT-G", "CTRL-E", "CTRL-F", "SHIFT-F", "SHIFT-T" }

function Keys:Current()
	local key = GetBindingKey(ACTION)
	return key and GetBindingText(key)
end

function Keys:Suggest()
	for _, key in ipairs(LIKELY) do
		if GetBindingAction(key) == "" then return key end
	end
end

function Keys:Set(key)
	if not key then return end
	if InCombatLockdown() then return V:Print(L["Not possible in combat. Try again afterwards."]) end
	local before = { GetBindingKey(ACTION) }
	for _, old in ipairs(before) do SetBinding(old, nil) end
	if SetBinding(key, ACTION) then
		SaveBindings(GetCurrentBindingSet())
		V:Print(L["Hold %s, move the mouse onto something and let go."], GetBindingText(key))
	else -- the game does not want that one: the old one stays, and the question with it
		for _, old in ipairs(before) do SetBinding(old, ACTION) end
		C_Timer.After(0, function() Keys:Choose() end)
	end
	V:Fire("KEY")
end

local catcher

local function take(key)
	if key == "ESCAPE" then return catcher:Hide() end
	key = GetConvertedKeyOrButton and GetConvertedKeyOrButton(key) or key
	if key:find("^BUTTON") or key:find("^MOUSEWHEEL") then -- asked first: the game ignores some of these for bindings, too
		return catcher.Text:SetText(L["You need the mouse for pointing. Pick a key on the keyboard."])
	end
	if IsKeyPressIgnoredForBinding and IsKeyPressIgnoredForBinding(key) then return end
	key = CreateKeyChordStringUsingMetaKeyState and CreateKeyChordStringUsingMetaKeyState(key) or key
	catcher:Hide()
	local task = GetBindingAction(key)
	if task == "" or task == ACTION then return Keys:Set(key) end
	UI.Ask({ title = L["%s is already in use"]:format(GetBindingText(key)), text = V.Try(GetBindingName, task) or task,
		buttons = { { L["Another key …"], function() C_Timer.After(0, function() Keys:Choose() end) end, true }, { L["Use it anyway"], function() Keys:Set(key) end },
			{ L["Cancel"] } } })
end

-- Waits for a key press.
function Keys:Choose()
	if InCombatLockdown() then return V:Print(L["Not possible in combat. Try again afterwards."]) end
	if not catcher then
		catcher = CreateFrame("Button", "VoilaKeyCatcher", UIParent)
		UI.Box(catcher, "window")
		catcher:SetFrameStrata("FULLSCREEN_DIALOG")
		catcher:SetSize(360, 88)
		catcher:SetFrameLevel(50)
		catcher:SetPoint("CENTER", 0, -120)
		catcher:RegisterForClicks("AnyUp")
		catcher:EnableMouseWheel(true)
		catcher.Icon = UI.Picture(catcher, "key", 30, "gold")
		catcher.Icon:SetPoint("LEFT", 22, 0)
		catcher.Text = UI.Text(catcher, "normal", "bright")
		catcher.Text:SetPoint("LEFT", 72, 9)
		catcher.Text:SetPoint("RIGHT", -20, 9)
		catcher.Text:SetSpacing(3)
		catcher.Hint = UI.Text(catcher, "small", "dim")
		catcher.Hint:SetPoint("TOPLEFT", catcher.Text, "BOTTOMLEFT", 0, -5)
		catcher.Hint:SetText(L["Escape: cancel"])
		catcher:SetScript("OnKeyDown", function(_, key) take(key) end)
		catcher:SetScript("OnGamePadButtonDown", function(_, key) take(key) end)
		catcher:SetScript("OnMouseWheel", function() take("MOUSEWHEELUP") end)
		catcher:SetScript("OnClick", function(_, button) take(button == "RightButton" and "BUTTON2" or "BUTTON1") end)
		catcher:Hide()
	end
	catcher.Text:SetText(L["Press the key you want to point with."])
	catcher:Show()
	catcher:EnableKeyboard(true)
	V.Try(catcher.EnableGamePadButton, catcher, true)
end

V:OnEvent("PLAYER_REGEN_DISABLED", function() if catcher then catcher:Hide() end end)
V.commands.key = function() Keys:Choose() end

-- The page -------------------------------------------------------------------------------------------

local Options = {}
V.Options = Options

-- { setting, name, explanation, choices }; a text alone is a heading.
local LIST = {
	L["When somebody points things out to you"],
	{ "trust", L["Show without asking me first"], L["Who may light something up on your screen without a question. Everybody else has to ask first."],
		{ { "none", L["Nobody"] }, { "friends", L["My friends"] }, { "group", L["My friends and my group"] } } },
	{ "inCombat", L["Also in combat"], L["Off: what is shown in combat waits until the fight is over."] },
	{ "duration", L["How long it stays"], L["It goes away sooner once you have clicked the spot."],
		{ { 10, L["%d seconds"]:format(10) }, { 25, L["%d seconds"]:format(25) }, { 60, L["%d seconds"]:format(60) }, { 0, L["Until it is done"] } } },
	{ "color", L["Color of the light"], nil,
		{ { "gold", L["Gold"] }, { "blue", L["Blue"] }, { "green", L["Green"] }, { "pink", L["Pink"] }, { "white", L["White"] } } },
	{ "scale", L["Size of hand and words"], nil, { { 0.85, "85 %" }, { 1, "100 %" }, { 1.2, "120 %" }, { 1.45, "145 %" } } },
	{ "motion", L["Moving hand and pulsing light"] },
	{ "sound", L["Soft sounds"] },
	{ "speak", L["Read the words aloud"], L["With the voice you have chosen for text to speech in the game."] },
	L["On your screen"],
	{ "badge", L["Badge while connected"], L["It shows who you are connected to and what becomes of the things you point at."] },
	{ "noteMarks", L["Small sheets where a note is"] },
	{ "minimap", L["Button at the minimap"] },
}

local category

local function leaveOptions() -- closed later, the options would take every open window along
	if SettingsPanel and SettingsPanel:IsShown() and not InCombatLockdown() and not SettingsPanel:HasUnappliedSettings() then HideUIPanel(SettingsPanel) end
end

local function build()
	if not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterProxySetting) then return end
	local layout
	category, layout = Settings.RegisterVerticalLayoutCategory("Voil\195\160")
	local function button(text, action)
		layout:AddInitializer(CreateSettingsButtonInitializer("", text, action, nil, false))
	end
	button(L["Open Voilà"], function()
		leaveOptions()
		V.Window:Open()
	end)
	button(L["Choose the key"], function()
		leaveOptions()
		Keys:Choose()
	end)
	for _, entry in ipairs(LIST) do
		if type(entry) == "string" then
			layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(entry))
		else
			local key, name, text, choices = entry[1], entry[2], entry[3], entry[4]
			local default = V.DEFAULTS[key]
			local setting = Settings.RegisterProxySetting(category, "Voila_" .. key, type(default), name, default,
				function() return V.db[key] end, function(value) V:Set(key, value) end)
			if choices then
				Settings.CreateDropdown(category, setting, function()
					local list = Settings.CreateControlTextContainer()
					for _, choice in ipairs(choices) do list:Add(choice[1], choice[2]) end
					return list:GetData()
				end, text)
			else
				Settings.CreateCheckbox(category, setting, text)
			end
		end
	end
	button(L["Reset window positions"], function()
		UI.ResetPlaces()
		V:Print(L["Done. The windows are back in place."])
	end)
	Settings.RegisterAddOnCategory(category)
end
V:On("LOGIN", build)

function Options:Open()
	if InCombatLockdown() then return V:Print(L["Not possible in combat. Try again afterwards."]) end
	if category then V.Try(Settings.OpenToCategory, category:GetID()) end
	if SettingsPanel and SettingsPanel:IsShown() then return V.Window:Hide() end
	V:Print("%s > %s > Voil\195\160", GAMEMENU_OPTIONS, ADDONS) -- it did not open: the way there by hand
end

V:On("SETTING", function(key)
	if category and Settings.NotifyUpdate then V.Try(Settings.NotifyUpdate, "Voila_" .. key) end
end)

V.commands.options = function() Options:Open() end
