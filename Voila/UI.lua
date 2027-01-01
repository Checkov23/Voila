local _, V = ...
local L = V.L

-- The look: quiet dark windows, one warm colour, and the few building blocks every window of the addon is made of.
-- All of it plain frames of the addon's own, nothing of the game's is changed.

local UI = {}
V.UI = UI
local MEDIA, FONTS = V.MEDIA, V.MEDIA:gsub("media", "fonts")

local COLORS = {
	gold = { 0.98, 0.76, 0.36 }, -- the one accent; dark is what stands on it
	dark = { 0.035, 0.045, 0.06 },
	bright = { 0.98, 0.985, 0.99 }, text = { 0.925, 0.94, 0.955 }, dim = { 0.64, 0.69, 0.735 }, faint = { 0.42, 0.47, 0.52 },
	good = { 0.42, 0.86, 0.55 }, warn = { 1, 0.62, 0.28 }, bad = { 0.96, 0.42, 0.38 }, white = { 1, 1, 1 },
}
UI.COLORS = COLORS

-- Text -------------------------------------------------------------------------------------------
-- The addon has a font of its own for Latin and Cyrillic; Korean and Chinese signs come from the game. The game reads the
-- fonts of an addon in the background and refuses one it does not have yet: until then, and where something about it goes
-- wrong, everything stands in the game's fonts.

local GAME = { small = "GameFontHighlightSmall", normal = "GameFontHighlight", large = "GameFontNormalLarge", huge = "GameFontNormalHuge" }
local OWN = { small = { "Regular", 12 }, normal = { "Medium", 13 }, large = { "Bold", 16 }, huge = { "Bold", 24 } }
local family = {}                                  -- [size] = the addon's font, once it is there
local written = setmetatable({}, { __mode = "k" }) -- [text or field] = size

local function dress(text, size)
	written[text] = size
	text:SetFontObject(family[size] or _G[GAME[size]])
end

local KEEPS = { "TextColor", "ShadowColor", "ShadowOffset", "Spacing", "JustifyH" } -- what a new font would take along

local function change(probe)
	local made = {}
	for size, own in pairs(OWN) do
		local members = {}
		for i, alphabet in ipairs({ "roman", "russian", "korean", "simplifiedchinese", "traditionalchinese" }) do
			local file, height, flags = FONTS .. "RobotoSemiCondensed-" .. own[1] .. ".ttf", own[2], ""
			if i > 2 then file, height, flags = V.Ask(V.Ask(_G[GAME[size]], "GetFontObjectForAlphabet", alphabet), "GetFont") end
			if not file or not height then return end
			members[i] = { alphabet = alphabet, file = file, height = height, flags = flags or "" }
		end
		made[size] = V.Try(CreateFontFamily, "VoilaFont" .. size, members)
		if not made[size] then return end
		probe:SetFontObject(made[size])
		if probe:GetStringWidth() <= 0 then return end -- one that draws nothing would take every word away
	end
	family = made
	for text, size in pairs(written) do -- what is there already changes over
		local kept = {}
		for _, what in ipairs(KEEPS) do kept[what] = { text["Get" .. what](text) } end
		text:SetFontObject(family[size])
		for what, values in pairs(kept) do text["Set" .. what](text, unpack(values)) end
	end
	V:Fire("FONTS")
end

local function there(probe)
	if probe:SetFont(probe.file, 12, "") == false then return false end
	probe:SetText("Voila")
	return probe:GetStringWidth() > 0
end

V:On("LOADED", function()
	local locale = GetLocale()
	if locale == "koKR" or locale == "zhCN" or locale == "zhTW" then return end
	local hidden, probes, tries = CreateFrame("Frame"), {}, 0
	hidden:Hide()
	for i, weight in ipairs({ "Regular", "Medium", "Bold" }) do
		probes[i] = hidden:CreateFontString()
		probes[i].file = FONTS .. "RobotoSemiCondensed-" .. weight .. ".ttf"
	end
	local function ask()
		for _, probe in ipairs(probes) do
			if not V.Try(there, probe) then
				tries = tries + 1
				if tries < 60 then C_Timer.After(0.5, ask) end
				return
			end
		end
		change(probes[1])
	end
	ask()
end)

function UI.Text(parent, size, color, justify)
	size = size or "normal"
	local text = parent:CreateFontString(nil, "OVERLAY", GAME[size])
	dress(text, size)
	text:SetShadowColor(0, 0, 0, 0)
	text:SetJustifyH(justify or "LEFT")
	UI.Tint(text, color or "text")
	return text
end

-- How wide a text would like to be. (GetStringWidth only tells how wide it is now, in the room it has.)
function UI.Wide(text) return math.ceil(text:GetUnboundedStringWidth()) end

-- A colour of the look on a text, a picture or a shape.
function UI.Tint(region, color, alpha)
	local c = COLORS[color] or color
	if region.SetTextColor then
		region:SetTextColor(c[1], c[2], c[3], alpha or 1)
	else
		region:SetVertexColor(c[1], c[2], c[3], alpha or 1)
	end
end

-- Pictures ---------------------------------------------------------------------------------------

function UI.Picture(parent, name, size, color, layer)
	local picture = parent:CreateTexture(nil, layer or "ARTWORK")
	picture:SetTexture(MEDIA .. name)
	if size then picture:SetSize(size, size) end
	if color then UI.Tint(picture, color) end
	return picture
end

local known = {} -- [path or atlas of the game] = whether this client has it

local function has(icon)
	if known[icon] == nil then
		local atlas = icon:match("^atlas:(.+)$")
		if atlas then
			known[icon] = V.Try(C_Texture and C_Texture.GetAtlasInfo, atlas) ~= nil
		else
			known[icon] = (tonumber(V.Try(GetFileIDFromPath, icon)) or 0) > 0
		end
	end
	return known[icon]
end

-- icon: a number or a path of the game, "atlas:" and a name of the game, or the name of one of the addon's own signs.
-- Several in a table: the first one this client has. Tells whether it became one of the own signs.
function UI.SetIcon(texture, icon)
	if type(icon) == "table" then
		local list = icon
		icon = nil
		for _, one in ipairs(list) do
			local own = type(one) == "string" and not one:find("[\\:]")
			if own or type(one) == "number" or has(one) then icon = one break end
		end
	end
	texture:SetVertexColor(1, 1, 1, 1)
	if type(icon) == "string" and icon:find("^atlas:") then
		texture:SetAtlas(icon:sub(7), false, nil, true) -- the whole of it, not the part of the picture before
	elseif type(icon) == "string" and not icon:find("\\") then
		texture:SetTexture(MEDIA .. icon)
		texture:SetTexCoord(0, 1, 0, 1)
		if icon ~= "hand" and icon ~= "sticky" and icon ~= "icon" then UI.Tint(texture, "gold") end -- these have colours of their own
		return true
	else
		texture:SetTexture(icon or 134400) -- the red question mark
		texture:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	end
	return false
end

-- Pictures of the game by what they stand for, each with a sign of the addon's own for a client that does not have it.
local ICON = "Interface\\Icons\\"
UI.ICONS = {
	look = { ICON .. "INV_Misc_Spyglass_03", "eye" }, quest = { "atlas:QuestNormal", "book" }, chat = { ICON .. "UI_Chat", "chat" },
	keys = { ICON .. "INV_Misc_Key_04", "key" }, spells = { ICON .. "INV_Misc_Book_09", "Interface\\Spellbook\\Spellbook-Icon", "book" },
	bags = { ICON .. "INV_Misc_Bag_08", "note" }, gear = { ICON .. "INV_Helmet_08", "people" }, home = { ICON .. "INV_Misc_Rune_01", "pin" },
	craft = { ICON .. "Trade_BlackSmithing", "gear" }, layout = { ICON .. "Trade_Engineering", "gear" }, mail = { ICON .. "INV_Letter_15", "note" },
	money = { ICON .. "INV_Misc_Coin_02", "note" }, talents = { ICON .. "Ability_Marksmanship", "star" }, group = { ICON .. "INV_Misc_GroupLooking", "people" },
	legacy = { ICON .. "Achievement_GuildPerk_HonorableMention", "star" }, friends = { ICON .. "Achievement_GuildPerk_EverybodysFriend", "people" },
	map = { ICON .. "INV_Misc_Map02", "pin" }, place = { "atlas:Waypoint-MapPin-Tracked", "pin" }, flight = { "atlas:Taxi_Frame_Yellow", "pin" },
}

-- The picture of a class ("MAGE").
function UI.ClassIcon(class)
	return class and { "atlas:classicon-" .. class:lower(), "people" } or nil
end

-- Shapes -----------------------------------------------------------------------------------------
-- Windows are square, cards and controls have round corners. A round shape is one picture in nine pieces: the corners keep
-- their size, what lies between them is as long as it has to be. A shape takes a colour like a picture.

local Shape = {}
Shape.__index = Shape
function Shape:SetVertexColor(...)
	for _, piece in ipairs(self) do piece:SetVertexColor(...) end
end

-- corner: how large the corners are, out: how far it reaches beyond the frame
local function shape(frame, name, corner, out, layer, sub)
	local cut = name == "shadow" and 0.4375 or 0.25
	local from, to, at = { -out, corner - out, out - corner }, { corner - out, out - corner, out }, { 0, cut, 1 - cut, 1 }
	local pieces = setmetatable({}, Shape)
	for y = 1, 3 do
		for x = 1, 3 do
			if x ~= 2 or y ~= 2 or name ~= "round-line" then -- a line has nothing in the middle
				local piece = frame:CreateTexture(nil, layer, nil, sub)
				piece:SetTexture(MEDIA .. name)
				piece:SetTexCoord(at[x], at[x + 1], at[y], at[y + 1])
				piece:SetPoint("TOPLEFT", frame, (y == 3 and "BOTTOM" or "TOP") .. (x == 3 and "RIGHT" or "LEFT"), from[x], -from[y])
				piece:SetPoint("BOTTOMRIGHT", frame, (y == 1 and "TOP" or "BOTTOM") .. (x == 1 and "LEFT" or "RIGHT"), to[x], -to[y])
				pieces[#pieces + 1] = piece
			end
		end
	end
	return pieces
end

-- One dot of the screen at the scale of a frame, so that a line stays sharp.
-- ponytail: measured once, when something is built; after a change of the game's UI scale the lines are exact again with /reload
local function dot(frame)
	return PixelUtil and V.Try(PixelUtil.GetNearestPixelSize, 1, frame:GetEffectiveScale(), 1) or 1
end

-- A thin line between two corners of a frame ("TOPLEFT", "TOPRIGHT"), moved by so much.
function UI.Line(frame, from, to, x1, y1, x2, y2, alpha)
	local line = frame:CreateTexture(nil, "BORDER")
	line:SetColorTexture(1, 1, 1, alpha or 0.085)
	line:SetPoint(from, x1, y1)
	line:SetPoint(to, x2, y2)
	local flat = from:find("LEFT") and to:find("RIGHT")
	line[flat and "SetHeight" or "SetWidth"](line, dot(frame))
	return line
end

-- kind: "window" (square), "card" (round, lies on the game) or "field" (round, lies in a window)
function UI.Box(frame, kind)
	if kind == "field" then
		frame.Ground = shape(frame, "round", 6, 0, "BACKGROUND")
		frame.Ground:SetVertexColor(1, 1, 1, 0.05)
		frame.Edge = shape(frame, "round-line", 6, 0, "BORDER")
		frame.Edge:SetVertexColor(1, 1, 1, 0.13)
		return
	end
	local out = kind == "window" and 17 or 11
	shape(frame, "shadow", out * 1.6, out, "BACKGROUND", -8):SetVertexColor(0, 0, 0, 0.7)
	if kind == "window" then
		local ground = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
		ground:SetAllPoints()
		ground:SetColorTexture(0.043, 0.055, 0.071, 0.985)
		for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
			UI.Line(frame, side[1], side[2], 0, 0, 0, 0, 0.17)
		end
	else
		frame.Ground = shape(frame, "round", 8, 0, "BACKGROUND", -7)
		frame.Ground:SetVertexColor(0.051, 0.067, 0.086, 0.96)
		frame.Edge = shape(frame, "round-line", 8, 0, "BORDER")
		frame.Edge:SetVertexColor(1, 1, 1, 0.2)
	end
end

function UI.Panel(parent, kind, name)
	local panel = CreateFrame("Frame", name, parent)
	UI.Box(panel, kind)
	return panel
end

-- The darker strip at the foot of a window, for its buttons.
function UI.Foot(window, height)
	local foot = CreateFrame("Frame", nil, window)
	foot:SetPoint("BOTTOMLEFT", 1, 1)
	foot:SetPoint("BOTTOMRIGHT", -1, 1)
	foot:SetHeight(height)
	local ground = foot:CreateTexture(nil, "BACKGROUND")
	ground:SetAllPoints()
	ground:SetColorTexture(0.031, 0.041, 0.054, 1)
	UI.Line(foot, "TOPLEFT", "TOPRIGHT", 0, 0, 0, 0)
	return foot
end

-- Tooltips ---------------------------------------------------------------------------------------
-- For the addon's own parts, and in a tooltip of its own: the game's would carry traces of the addon into the game's code.
-- title and text: a string or a function that makes it.

local tip
function UI.Tooltip(owner, title, text, anchor)
	tip = tip or CreateFrame("GameTooltip", "VoilaTooltip", UIParent, "GameTooltipTemplate")
	local head, words = COLORS.gold, COLORS.text
	tip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
	tip:SetText(title, head[1], head[2], head[3])
	if text then tip:AddLine(text, words[1], words[2], words[3], true) end
	tip:Show()
	return tip
end

function UI.HideTooltip()
	if tip then tip:Hide() end
end

local function value(text)
	if type(text) == "function" then return text() end
	return text
end

function UI.Tip(frame, title, text)
	frame:HookScript("OnEnter", function(self)
		local head = value(title)
		if head then UI.Tooltip(self, head, value(text)) end
	end)
	frame:HookScript("OnLeave", UI.HideTooltip)
	frame:HookScript("OnHide", function(self)
		if tip and tip:GetOwner() == self then tip:Hide() end
	end)
end

-- Buttons ----------------------------------------------------------------------------------------
-- plain: with an edge; primary: the one that matters, in the accent; chip: one of a row, of which one is chosen; bare: a sign
-- alone, its ground shows under the mouse.

local function click()
	if SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) end
end

local function paint(button)
	local on, over, down = button:IsEnabled(), button.over, button.down
	local kind, gold, ink = button.primary and "primary" or button.kind, COLORS.gold, "text"
	if kind == "bare" then
		button.Ground:SetVertexColor(1, 1, 1, down and 0.05 or over and 0.115 or 0)
		ink = not on and "faint" or button.chosen and "gold" or over and "bright" or "dim"
	elseif kind == "primary" then
		local by = down and 0.82 or over and 1.02 or 0.94
		button.Ground:SetVertexColor(gold[1] * by, gold[2] * by, gold[3] * by, on and 1 or 0.3)
		button.Edge:SetVertexColor(1, 1, 1, 0)
		ink = "dark"
	elseif button.chosen then
		button.Ground:SetVertexColor(gold[1], gold[2], gold[3], 0.17)
		button.Edge:SetVertexColor(gold[1], gold[2], gold[3], 0.75)
		ink = "bright"
	else
		button.Ground:SetVertexColor(1, 1, 1, down and 0.03 or over and 0.115 or kind == "chip" and 0.025 or 0.055)
		button.Edge:SetVertexColor(1, 1, 1, not on and 0.08 or over and 0.3 or kind == "chip" and 0.1 or 0.17)
		ink = not on and "faint" or over and "bright" or kind == "chip" and "dim" or "text"
	end
	if button.Label then UI.Tint(button.Label, ink) end
	if button.Icon then UI.Tint(button.Icon, ink) end
end

local function base(parent, kind, onClick)
	local button = CreateFrame("Button", nil, parent)
	button.kind = kind
	if kind == "bare" then
		button.Ground = UI.Picture(button, "round", nil, nil, "BACKGROUND")
		button.Ground:SetAllPoints()
	else
		button.Ground = shape(button, "round", 6, 0, "BACKGROUND")
		button.Edge = shape(button, "round-line", 6, 0, "BORDER")
	end
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	button:SetScript("OnEnter", function(self) self.over = true paint(self) end)
	button:SetScript("OnLeave", function(self) self.over, self.down = false, false paint(self) end)
	button:SetScript("OnMouseDown", function(self) self.down = true paint(self) end)
	button:SetScript("OnMouseUp", function(self) self.down = false paint(self) end)
	button:SetScript("OnEnable", paint)
	button:SetScript("OnDisable", paint)
	button:SetScript("OnHide", function(self) self.over, self.down = false, false paint(self) end)
	button:SetScript("OnClick", function(self, mouse)
		click()
		if onClick then onClick(self, mouse) end
	end)
	function button:SetChosen(chosen)
		self.chosen = chosen
		paint(self)
	end
	return button
end

-- A button as wide as its text needs. icon: a sign before the text.
function UI.Button(parent, text, onClick, primary, icon, kind)
	local button = base(parent, kind or "plain", onClick)
	button.primary = primary
	button.Label = UI.Text(button, "normal", "text", "CENTER")
	button.Label:SetWordWrap(false)
	if icon then
		button.Icon = UI.Picture(button, icon, 14)
		button.Icon:SetPoint("LEFT", 10, 0)
		button.Label:SetPoint("LEFT", button.Icon, "RIGHT", 6, 0)
	else
		button.Label:SetPoint("CENTER")
	end
	function button:SetLabel(label)
		self.Label:SetText(label)
		self:SetSize(math.max(icon and 0 or 74, UI.Wide(self.Label) + (icon and 43 or 26)), 26)
	end
	button:SetLabel(text)
	paint(button)
	return button
end

-- A row of buttons of which one is chosen, together as wide as said. entries: { { key, text }, ... }
function UI.Tabs(parent, width, entries, onPick)
	local tabs = CreateFrame("Frame", nil, parent)
	tabs:SetSize(width, 26)
	tabs.list = {}
	for i, entry in ipairs(entries) do
		tabs.list[i] = UI.Button(tabs, entry[2], function() onPick(entry[1]) end, nil, nil, "chip")
		tabs.list[i].key = entry[1]
	end
	function tabs:Arrange()
		local x, room = 0, width - (#self.list - 1) * 6
		for _, tab in ipairs(self.list) do room = room - UI.Wide(tab.Label) end
		for _, tab in ipairs(self.list) do -- what is left over goes to all of them alike
			tab:SetSize(UI.Wide(tab.Label) + room / #self.list, 26)
			tab:SetPoint("LEFT", x, 0)
			x = x + tab:GetWidth() + 6
		end
	end
	function tabs:Choose(key)
		for _, tab in ipairs(self.list) do tab:SetChosen(tab.key == key) end
	end
	tabs:Arrange()
	V:On("FONTS", function() tabs:Arrange() end)
	return tabs
end

-- A sign to click; its name shows as a tooltip.
function UI.IconButton(parent, icon, size, title, onClick, text)
	local button = base(parent, "bare", onClick)
	button:SetSize(size, size)
	button.Icon = UI.Picture(button, icon, math.floor(size * 0.58))
	button.Icon:SetPoint("CENTER")
	UI.Tip(button, title, text)
	paint(button)
	return button
end

-- letters, bytes: the most it takes; what does not fit cannot be typed, instead of being cut off later.
function UI.Input(parent, hint, onEnter, letters, bytes)
	local box = CreateFrame("EditBox", nil, parent)
	UI.Box(box, "field")
	dress(box, "normal")
	UI.Tint(box, "bright")
	box:SetTextInsets(9, 9, 0, 0)
	box:SetHeight(26)
	box:SetAutoFocus(false)
	box:SetMaxLetters(letters or 100)
	box:SetMaxBytes((bytes or 400) + 1) -- the game counts the end of the text, too
	box.Hint = UI.Text(box, "normal", "faint")
	box.Hint:SetPoint("LEFT", 10, 0)
	box.Hint:SetPoint("RIGHT", -8, 0)
	box.Hint:SetWordWrap(false)
	box.Hint:SetText(hint or "")
	local function showHint(self) self.Hint:SetShown(self:GetText() == "") end
	box:SetScript("OnTextChanged", function(self)
		showHint(self)
		if self.changed then self.changed(self:GetText()) end
	end)
	box:SetScript("OnEditFocusGained", function(self) UI.Tint(self.Edge, "gold", 0.75) end)
	box:SetScript("OnEditFocusLost", function(self) UI.Tint(self.Edge, "white", 0.13) end)
	box:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
		if self.escaped then self.escaped() end
	end)
	box:SetScript("OnEnterPressed", function(self)
		local text = strtrim(self:GetText())
		if text == "" then self:ClearFocus() return end
		if onEnter then onEnter(text, self) end
	end)
	return box
end

-- Lists --------------------------------------------------------------------------------------------
-- A list that keeps only as many rows as fit; the wheel moves it, the slim bar at its right side tells where it stands.
-- create(list) makes a row frame, fill(row, entry, index) shows an entry on it.

function UI.List(parent, height, create, fill) -- it reaches 8 beyond its rows: there is the bar, in the margin of the window
	local list = CreateFrame("Frame", nil, parent)
	list.rows, list.data, list.offset = {}, {}, 0
	list:SetClipsChildren(true)
	list:EnableMouseWheel(true)
	list.Bar = list:CreateTexture(nil, "OVERLAY")
	list.Bar:SetColorTexture(1, 1, 1, 0.26)
	list.Bar:SetWidth(3)
	list.Empty = UI.Text(list, "normal", "dim", "CENTER")
	list.Empty:SetPoint("TOPLEFT", 26, -34)
	list.Empty:SetPoint("TOPRIGHT", -26, -34)
	list.Empty:SetSpacing(4)

	function list:Refresh()
		local shown = math.max(1, math.floor(self:GetHeight() / height + 0.01))
		local most = math.max(0, #self.data - shown)
		self.offset = V.Clamp(self.offset, 0, most)
		for i = 1, math.max(shown, #self.rows) do
			local entry = i <= shown and self.data[i + self.offset] or nil
			local row = self.rows[i]
			if entry and not row then
				row = create(self)
				row:SetHeight(height)
				row:SetPoint("TOPLEFT", 0, -(i - 1) * height)
				row:SetPoint("TOPRIGHT", -8, -(i - 1) * height)
				self.rows[i] = row
			end
			if row then
				row:SetShown(entry ~= nil)
				row.entry = entry
				if entry then fill(row, entry, i + self.offset) end
			end
		end
		self.Bar:SetShown(most > 0)
		if most > 0 then
			local room = self:GetHeight()
			local size = math.max(18, room * shown / #self.data)
			self.Bar:SetHeight(size)
			self.Bar:ClearAllPoints()
			self.Bar:SetPoint("TOPRIGHT", 0, -(room - size) * self.offset / most)
		end
		self.Empty:SetShown(#self.data == 0)
	end

	function list:Set(data)
		self.data = data
		self:Refresh()
	end

	list:SetScript("OnMouseWheel", function(self, delta)
		self.offset = self.offset - delta * 2
		self:Refresh()
	end)
	list:SetScript("OnSizeChanged", function(self) self:Refresh() end)
	return list
end

-- A row: picture, name, a second line, and signs to click at its right side.
function UI.Row(list, onClick)
	local row = CreateFrame("Button", nil, list)
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row.Ground = row:CreateTexture(nil, "BACKGROUND")
	row.Ground:SetAllPoints()
	row.Ground:SetColorTexture(1, 1, 1, 0.06)
	row.Side = row:CreateTexture(nil, "BORDER")
	row.Side:SetPoint("TOPLEFT")
	row.Side:SetPoint("BOTTOMLEFT")
	row.Side:SetWidth(3)
	row.Side:SetColorTexture(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 1)
	row.Light = row:CreateTexture(nil, "HIGHLIGHT")
	row.Light:SetAllPoints()
	row.Light:SetColorTexture(1, 1, 1, 0.055)
	row.Line = UI.Line(row, "BOTTOMLEFT", "BOTTOMRIGHT", 0, 0, 0, 0, 0.06)
	row.Icon = row:CreateTexture(nil, "ARTWORK")
	row.Icon:SetPoint("LEFT", 9, 0)
	row.Name = UI.Text(row, "normal", "text")
	row.Name:SetWordWrap(false)
	row.Info = UI.Text(row, "small", "dim")
	row.Info:SetWordWrap(false)
	row.tools = {}
	row:SetScript("OnClick", function(self, mouse)
		if onClick and self.entry then onClick(self, self.entry, mouse) end
	end)

	function row:SetChosen(chosen)
		self.Ground:SetShown(chosen)
		self.Side:SetShown(chosen)
	end
	row:SetChosen(false)

	-- nil: a row without one. An own sign stands a little smaller than a picture of the game in the same room.
	function row:SetIcon(icon, room)
		self.Icon:SetShown(icon ~= nil)
		if not icon then return end
		room = room or 28
		local size = UI.SetIcon(self.Icon, icon) and math.floor(room * 0.72) or room
		self.Icon:SetSize(size, size)
		self.Icon:SetPoint("LEFT", 9 + (room - size) / 2, 0)
		self.left = 19 + room
	end

	-- lays out the texts between the picture and the signs that show
	function row:Arrange(twoLines)
		local right = -6
		for _, tool in ipairs(self.tools) do
			if tool:IsShown() then
				tool:ClearAllPoints()
				tool:SetPoint("RIGHT", right, 0)
				right = right - tool:GetWidth() - 2
			end
		end
		right = right - 4
		local left = self.Icon:IsShown() and self.left or 10
		self.Name:ClearAllPoints()
		self.Info:ClearAllPoints()
		self.Name:SetPoint("LEFT", left, twoLines and 8 or 0)
		self.Name:SetPoint("RIGHT", right, twoLines and 8 or 0)
		self.Info:SetShown(twoLines)
		if twoLines then
			self.Info:SetPoint("LEFT", left, -8)
			self.Info:SetPoint("RIGHT", right, -8)
		end
	end

	function row:Tool(icon, title, action)
		local tool = UI.IconButton(self, icon, 24, title, function() action(self.entry, self) end)
		table.insert(self.tools, tool)
		return tool
	end
	return row
end

-- Windows ------------------------------------------------------------------------------------------

function UI.SavePlace(frame, key)
	local point, _, relative, x, y = frame:GetPoint(1)
	V.db.windows[key] = { point, relative, x, y }
end

local placed = {} -- [frame] = where it belongs when the player has not moved it

function UI.RestorePlace(frame, key, point, relative, x, y)
	placed[frame] = { key, point, relative, x, y }
	local place = V.db.windows[key]
	frame:ClearAllPoints()
	if type(place) == "table" and type(place[1]) == "string" and type(place[3]) == "number" and type(place[4]) == "number"
		and pcall(frame.SetPoint, frame, place[1], UIParent, place[2], place[3], place[4]) then
		return
	end
	V.db.windows[key] = nil
	frame:ClearAllPoints()
	frame:SetPoint(point, UIParent, relative, x, y)
end

function UI.ResetPlaces()
	wipe(V.db.windows)
	for frame, place in pairs(placed) do UI.RestorePlace(frame, unpack(place)) end
	V:Fire("PLACES")
end

-- Lets a frame be dragged; where it lands is kept.
function UI.Movable(frame, key, handle)
	handle = handle or frame
	frame:SetMovable(true)
	frame:SetClampedToScreen(true)
	frame:SetDontSavePosition(true)
	handle:EnableMouse(true)
	handle:RegisterForDrag("LeftButton")
	handle:SetScript("OnDragStart", function() frame:StartMoving() end)
	handle:SetScript("OnDragStop", function()
		frame:StopMovingOrSizing()
		UI.SavePlace(frame, key)
	end)
end

-- A window with its name at the top left. Escape and the X close it.
function UI.Window(name, key, width, height)
	local window = UI.Panel(UIParent, "window", name)
	window:SetSize(width, height)
	window:SetFrameStrata("HIGH")
	window:SetToplevel(true)
	window:Hide()
	UI.Movable(window, key)
	table.insert(UISpecialFrames, name)
	UI.Line(window, "TOPLEFT", "TOPRIGHT", 0, -44, 0, -44)
	window.Hand = UI.Picture(window, "hand", 26)
	window.Hand:SetPoint("CENTER", window, "TOPLEFT", 27, -22)
	window.Title = UI.Text(window, "large", "bright")
	window.Title:SetPoint("LEFT", window, "TOPLEFT", 46, -22)
	window.Title:SetPoint("RIGHT", window, "TOPRIGHT", -76, -22)
	window.Title:SetWordWrap(false)
	window.Close = UI.IconButton(window, "close", 26, CLOSE or L["Close"], function() window:Hide() end)
	window.Close:SetPoint("TOPRIGHT", -9, -9)
	function window:SetTitle(title) self.Title:SetText(title) end
	function window:Toggle() self:SetShown(not self:IsShown()) end
	return window
end

-- A menu -------------------------------------------------------------------------------------------
-- The addon's own small menu, also in the game's controller mode (there the game steers its own menus itself and
-- blames an addon that opened one). entries: { text, action } with title = true, checked = true/false, icon, tip, disabled.

local menu
local MENU_ROW = 23

local function buildMenu()
	menu = UI.Panel(UIParent, "card", "VoilaMenu")
	menu.Ground:SetVertexColor(0.051, 0.067, 0.086, 1) -- it often lies on another card
	menu:SetFrameStrata("FULLSCREEN_DIALOG")
	menu:SetToplevel(true)
	menu:SetClampedToScreen(true)
	menu:EnableMouse(true)
	menu:Hide()
	menu.rows = {}
	table.insert(UISpecialFrames, "VoilaMenu")
	menu:SetScript("OnEvent", function(self) -- a click anywhere else closes it
		if not self:IsMouseOver() and not (self.owner and self.owner:IsMouseOver()) then self:Hide() end
	end)
	menu:SetScript("OnShow", function(self) self:RegisterEvent("GLOBAL_MOUSE_DOWN") end)
	menu:SetScript("OnHide", function(self) self:UnregisterEvent("GLOBAL_MOUSE_DOWN") end)
end

-- owner: what it belongs to; without one (or with the whole screen) it opens at the mouse.
function UI.Menu(owner, entries, atCursor)
	if not menu then buildMenu() end
	if not owner or owner == UIParent then owner, atCursor = nil, true end
	if menu:IsShown() and menu.owner == owner and not atCursor then menu:Hide() return end
	menu.owner = owner
	local width, room = 130, UIParent:GetHeight()
	local step = math.min(MENU_ROW, (room - 14) / #entries) -- with many phrases of one's own it still fits on the screen
	for i = 1, math.max(#entries, #menu.rows) do
		local entry, row = entries[i], menu.rows[i]
		if entry and not row then
			row = CreateFrame("Button", nil, menu)
			row.Light = row:CreateTexture(nil, "HIGHLIGHT")
			row.Light:SetAllPoints()
			row.Light:SetColorTexture(1, 1, 1, 0.09)
			row.Mark = row:CreateTexture(nil, "ARTWORK")
			row.Mark:SetSize(13, 13)
			row.Mark:SetPoint("LEFT", 7, 0)
			row.Name = UI.Text(row, "normal")
			row.Name:SetPoint("LEFT", 28, 0)
			row.Name:SetWordWrap(false)
			row:SetScript("OnClick", function(self)
				local chosen = self.entry
				if chosen.title or chosen.disabled then return end
				click()
				menu:Hide()
				if chosen[2] then chosen[2]() end
			end)
			UI.Tip(row, function() return row.entry and row.entry.tip and row.entry[1] or nil end, function() return row.entry.tip end)
			menu.rows[i] = row
		end
		if row then
			row:SetShown(entry ~= nil)
			row.entry = entry
			if entry then
				row:SetHeight(step)
				row:SetPoint("TOPLEFT", 6, -7 - (i - 1) * step)
				row:SetPoint("TOPRIGHT", -6, -7 - (i - 1) * step)
				row.Name:SetText(entry[1])
				row.Name:SetPoint("LEFT", entry.title and 8 or 28, 0)
				UI.Tint(row.Name, entry.title and "gold" or entry.disabled and "faint" or "text")
				local mark = entry.checked and "check" or entry.icon
				row.Mark:SetShown(mark ~= nil and mark ~= false)
				if mark then UI.SetIcon(row.Mark, mark) end
				row.Light:SetShown(not entry.title and not entry.disabled)
				width = math.max(width, UI.Wide(row.Name) + 54)
			end
		end
	end
	UI.HideTooltip()
	local height, middle = #entries * step + 14, room / 2
	menu:SetFrameStrata(owner and owner:GetFrameStrata() == "TOOLTIP" and "TOOLTIP" or "FULLSCREEN_DIALOG") -- above what it came from
	menu:SetSize(width, height)
	menu:ClearAllPoints()
	if atCursor then
		local x, y = GetCursorPosition()
		local scale = UIParent:GetEffectiveScale()
		x, y = x / scale - 12, y / scale
		local up = y < height and y < middle -- no room below: upwards, or it would lie over what it is about
		menu:SetPoint(up and "BOTTOMLEFT" or "TOPLEFT", UIParent, "BOTTOMLEFT", x, up and y + 14 or y + 8)
	else
		local _, bottom = V.Glow.Rect(owner)
		local up = bottom and bottom < height and bottom < middle
		menu:SetPoint(up and "BOTTOMLEFT" or "TOPLEFT", owner, up and "TOPLEFT" or "BOTTOMLEFT", 0, up and 3 or -3)
	end
	menu:Show()
	menu:Raise()
end

function UI.CloseMenu()
	if menu then menu:Hide() end
end

-- Questions ----------------------------------------------------------------------------------------
-- One small dialog for questions, one line of text, or a long text to copy or paste.

local dialog

local function buildDialog()
	dialog = UI.Panel(UIParent, "window", "VoilaDialog")
	dialog:SetFrameStrata("FULLSCREEN_DIALOG") -- above the lights and their words, below a question
	dialog:SetFrameLevel(50)
	UI.Movable(dialog, "dialog")
	dialog:Hide()
	table.insert(UISpecialFrames, "VoilaDialog")
	dialog.Title = UI.Text(dialog, "large", "bright")
	dialog.Title:SetPoint("TOPLEFT", 18, -16)
	dialog.Text = UI.Text(dialog, "normal", "dim")
	dialog.Text:SetPoint("TOPLEFT", dialog.Title, "BOTTOMLEFT", 0, -9)
	dialog.Text:SetSpacing(3)
	dialog.Close = UI.IconButton(dialog, "close", 26, CLOSE or L["Close"], function() dialog:Hide() end)
	dialog.Close:SetPoint("TOPRIGHT", -9, -9)
	dialog.Foot = UI.Foot(dialog, 46)
	dialog.buttons = {}
	dialog.Line = UI.Input(dialog, "", function(text) if dialog.submit then dialog.submit(text) end end)
	dialog.Line.escaped = function() dialog:Hide() end

	local scroll = CreateFrame("ScrollFrame", nil, dialog)
	UI.Box(scroll, "field")
	scroll:SetHeight(150)
	scroll:EnableMouseWheel(true)
	local page = CreateFrame("EditBox", nil, scroll)
	page:SetMultiLine(true)
	dress(page, "normal")
	UI.Tint(page, "text")
	page:SetAutoFocus(false)
	page:SetMaxLetters(0)
	page:SetTextInsets(9, 9, 7, 7)
	page:SetScript("OnEscapePressed", function() dialog:Hide() end)
	page:SetScript("OnCursorChanged", function(_, _, y, _, h)
		local offset, room = scroll:GetVerticalScroll(), scroll:GetHeight()
		if -y < offset then
			scroll:SetVerticalScroll(-y)
		elseif -y + h > offset + room then
			scroll:SetVerticalScroll(-y + h - room)
		end
	end)
	scroll:SetScrollChild(page)
	scroll:SetScript("OnMouseDown", function() page:SetFocus() end)
	scroll:SetScript("OnMouseWheel", function(self, delta)
		self:SetVerticalScroll(V.Clamp(self:GetVerticalScroll() - delta * 30, 0, self:GetVerticalScrollRange()))
	end)
	dialog.Scroll, dialog.Page = scroll, page

	dialog:SetScript("OnHide", function(self)
		if self:IsShown() then return end -- the whole screen is hidden
		local closed = self.closed
		self.closed, self.submit, self.opts = nil, nil, nil
		if closed then closed() end
	end)
end

-- opts: title, text, line (first text of a one-line input), most (bytes it takes), hint, page (a long text), select, buttons = { { text, action,
-- primary }, ... }, closed (called when it closes without an answer). An action gets the text of the input; one that
-- returns true leaves the dialog open.
function UI.Ask(opts)
	if not dialog then buildDialog() end
	if dialog:IsShown() then dialog:Hide() end
	local function answer(action)
		local text = opts.line ~= nil and strtrim(dialog.Line:GetText()) or opts.page ~= nil and dialog.Page:GetText() or nil
		local closed = dialog.closed
		dialog.closed = nil
		if action and action(text) == true then
			dialog.closed = closed
			return
		end
		dialog:Hide()
	end
	local buttons = opts.buttons or {}
	local right = -14
	for i = 1, math.max(#buttons, #dialog.buttons) do
		local entry, button = buttons[i], dialog.buttons[i]
		if entry and not button then
			button = UI.Button(dialog.Foot, "", function(self) self.act() end)
			dialog.buttons[i] = button
		end
		if button then
			button:SetShown(entry ~= nil)
			if entry then
				button.primary = entry[3]
				button.act = function() answer(entry[2]) end
				button:SetLabel(entry[1])
				paint(button)
				button:ClearAllPoints()
				button:SetPoint("RIGHT", right, 0)
				right = right - button:GetWidth() - 8
			end
		end
	end
	dialog.Foot:SetShown(#buttons > 0)

	-- it grows with its buttons (long words in some languages); only then is known how tall its texts are
	local width = math.max(430, 14 - right)
	dialog:SetWidth(width)
	dialog.Title:SetWidth(width - 62)
	dialog.Text:SetWidth(width - 36)
	dialog.Title:SetText(opts.title or "")
	dialog.Text:SetText(opts.text or "")
	local last, height = dialog.Title, 16 + math.ceil(dialog.Title:GetStringHeight()) + 18 + (#buttons > 0 and 46 or 0)
	if (opts.text or "") ~= "" then last, height = dialog.Text, height + 9 + math.ceil(dialog.Text:GetStringHeight()) end
	dialog.Line:SetShown(opts.line ~= nil)
	dialog.Scroll:SetShown(opts.page ~= nil)
	local input = opts.line ~= nil and dialog.Line or opts.page ~= nil and dialog.Scroll or nil
	if input then
		input:ClearAllPoints()
		input:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, -12)
		input:SetWidth(width - 36)
		dialog.Page:SetWidth(width - 36)
		height = height + 12 + input:GetHeight()
	end
	dialog:SetHeight(height)
	dialog.submit = function() answer(buttons[1] and buttons[1][2]) end
	dialog.closed, dialog.opts = opts.closed, opts
	UI.RestorePlace(dialog, "dialog", "CENTER", "CENTER", 0, -120)
	dialog:Show()

	local field = opts.line ~= nil and dialog.Line or opts.page ~= nil and dialog.Page or nil
	if not field then return end
	dialog.Line.Hint:SetText(opts.hint or "")
	dialog.Line:SetMaxBytes((opts.most or 400) + 1)
	field:SetText(opts.line or opts.page)
	dialog.Scroll:SetVerticalScroll(0)
	C_Timer.After(0, function() -- not at once: the letter of the key that opened the dialog would land in it
		if dialog.opts ~= opts then return end
		field:SetFocus()
		if opts.line ~= nil or opts.select then field:HighlightText() end
	end)
end

function UI.CloseDialog()
	if dialog then dialog:Hide() end
end
