local _, V = ...
local L = V.L
local UI, Link, Point = V.UI, V.Link, V.Point

-- The small sign on the screen while connected: with whom, and what becomes of the things one points at. Also the
-- button at the minimap and the entries in the game's addon menu and in broker bars.

local Badge = {}
V.Badge = Badge

local pill
local message, color, till -- the newest news, and until when it shows

-- The menu ------------------------------------------------------------------------------------------

function Badge.Menu(owner)
	local partner, entries = Link.partner, {}
	local function add(text, action, icon) entries[#entries + 1] = { text, action, icon = icon } end
	entries[1] = { partner and Link:Label(partner) or "Voil\195\160", title = true }
	if #V.Mirror:Watchers() > 0 then add(L["Stop showing my bars and bags"], function() V.Mirror:EndWatching() end, "stop") end
	if partner and partner ~= Link.GROUP then
		add(L["See this player's bars and bags"], function() V.Mirror:Open(partner) end, "eye")
	end
	if Point.last then add(L["Take back the last pointer"], function() Point:TakeBack() end, "undo") end
	add(partner and L["Someone else …"] or L["Choose a friend …"], function() Point:Choose(nil, owner) end, "people")
	if not V.Keys:Current() then add(L["Choose the key"], function() V.Keys:Choose() end, "key") end
	add(L["Tours"], function() V.Window:Open("tours") end, "book")
	add(L["Window"], function() V.Window:Open() end, "hand")
	add(L["Options"], function() V.Options:Open() end, "gear")
	if partner then add(L["End the connection"], function() V.commands.off() end, "close") end
	UI.Menu(owner, entries)
end

-- The pill -------------------------------------------------------------------------------------------

local function build()
	pill = UI.Panel(UIParent, "card", "VoilaBadge")
	pill:SetFrameStrata("MEDIUM")
	pill:Hide()
	UI.Movable(pill, "badge")
	pill.Icon = pill:CreateTexture(nil, "ARTWORK")
	pill.Icon:SetSize(16, 16)
	pill.Icon:SetPoint("LEFT", 12, 0)
	pill.Name = UI.Text(pill, "normal", "bright")
	pill.Name:SetWordWrap(false)
	pill.Info = UI.Text(pill, "small", "dim")
	pill.Info:SetPoint("TOPLEFT", pill.Name, "BOTTOMLEFT", 0, -2)
	pill.Info:SetWordWrap(false)
	pill:SetScript("OnMouseUp", function(self, mouse)
		if self.dragged then self.dragged = nil return end
		UI.HideTooltip()
		if self.greets then return V.Window:Open("friends") end -- the key is chosen there
		if mouse == "RightButton" then return V.Window:Toggle() end
		Badge.Menu(self)
	end)
	pill:HookScript("OnDragStart", function(self) self.dragged = true end)
	pill:HookScript("OnDragStop", function(self) C_Timer.After(0, function() self.dragged = nil end) end)
	UI.Tip(pill, "Voil\195\160", function()
		local lines = V.Mirror:Watchers()
		for i, name in ipairs(lines) do lines[i] = L["%s sees your bars and bags"]:format(name) end
		lines[#lines + 1] = pill.greets or L["Click: menu. Right-click: window. Drag: move."]
		return table.concat(lines, "\n")
	end)
	UI.RestorePlace(pill, "badge", "TOP", "TOP", 0, -24)
end

local HELD = L["The game holds back addon messages here right now. Yours goes out afterwards."]

-- Without a key nothing would happen and nobody would know why: the game can lose it, and another character may have keys of its
-- own. Then the sign asks for one, until the window has been open there.
local loaded -- the keys may come later than the rest
local function lacking()
	return loaded and not V.Keys:Current() and not V.db.keyless[Link:UnitName("player") or ""]
end

local function update()
	if message and GetTime() >= till then message = nil end
	local partner, watchers = Link.partner, V.Mirror:Watchers()
	local greets = not partner and not watchers[1] and (not V.db.greeted and L["Click here to start"] or lacking() and L["Choose the key"])
	if not (greets or watchers[1] or V.db.badge and (partner or message)) then -- that somebody looks always shows
		if pill then pill:Hide() end
		return
	end
	if not pill then build() end
	local name, icon, info, tint
	pill.greets = greets
	if partner then
		name, icon = Link:Label(partner), partner == Link.GROUP and "people" or partner.here and "link" or "clock"
		if not partner.here then
			info = partner.failed == "offline" and L["Not online"] or partner.silent and Link:Silent("partner", partner)
				or Link:Locked() and HELD or L["Waiting for a sign of life …"]
		end
	elseif greets then
		name, icon, info = V.db.greeted and "Voil\195\160" or L["Voilà is ready"], "hand", greets
	else
		name, icon = "Voil\195\160", "hand"
	end
	if watchers[1] then
		icon, info, tint = "eye", L["%s sees your bars and bags"]:format(Link:Short(watchers[1]) .. (watchers[2] and " +" .. #watchers - 1 or "")), "warn"
	end
	if message then info, tint = message, color end
	UI.SetIcon(pill.Icon, icon)
	pill.Name:SetText(name)
	local side = info and icon == "hand" and 22 or 16
	pill.Icon:SetSize(side, side)
	pill.Icon:SetPoint("LEFT", 20 - side / 2, 0)
	pill.Info:SetText(info or "")
	UI.Tint(pill.Info, tint or "dim")
	pill.Name:ClearAllPoints()
	pill.Name:SetPoint("LEFT", 36, info and 8 or 0)
	pill:SetSize(math.max(UI.Wide(pill.Name), info and UI.Wide(pill.Info) or 0) + 50, info and 46 or 30)
	pill:Show()
end

-- News for some seconds under the name; in the chat where the player wants no sign.
function Badge:Tell(text, tint, seconds)
	if not V.db.badge then return V:Print(text) end
	seconds = seconds or 7
	message, color, till = text, tint or "text", GetTime() + seconds
	update()
	C_Timer.After(seconds + 0.05, update)
end

for _, signal in ipairs({ "PARTNER", "PERSON", "WATCHED", "GREETED", "LOGIN", "FONTS" }) do V:On(signal, update) end
V:On("SETTING", function(key) if key == "badge" then update() end end)

local function keys()
	if V.Keys:Current() then V.db.keyless[Link:UnitName("player") or ""] = nil end -- if that one gets lost, it is asked again
	update()
end
V:On("KEY", keys)
V:On("LOGIN", function() C_Timer.After(10, function() loaded = true keys() end) end)
V:OnEvent("UPDATE_BINDINGS", function() if loaded then V:Soon("keys", 0.5, keys) end end) -- chosen or taken away in the game's own list

local TINT = { d = "good", l = "good", n = "warn", u = "warn", r = "bad", o = "dim", x = "dim" }
local QUIET = { v = true, g = true, x = true, o = true } -- too little to say it in the chat

V:On("STATE", function(pointer, person, letter)
	if not V.db.badge and QUIET[letter] then return end
	local text = letter and Point.STATES[letter]:format(Link:Short(person.name)) or Link:Silent("pointer", person)
	Badge:Tell(text, letter and TINT[letter] or not letter and "warn" or nil)
end)
V:On("ANSWER", function(person, text) Badge:Tell(L["%s: “%s”"]:format(Link:Short(person.name), text), "bright", 14) end)
V:On("TOLD", function(text, seconds) Badge:Tell(text, nil, seconds) end)
V:On("OFFLINE", function(person)
	local other = person ~= Link.partner
	if other and GetTime() - (person.answered or -9) > 9 then return end -- nothing the player has sent
	if other or not V.db.badge then return Badge:Tell(("%s  \194\183  %s"):format(person.name, L["Not online"])) end
	message = nil -- this counts more than what was last said
	update()
end)
V:On("BACK", function()
	message = nil
	update()
end)
V:On("BYE", function(person)
	if person == Link.partner then Badge:Tell(L["%s has ended the connection"]:format(Link:Short(person.name)), "dim") end
end)
V:On("LOCKED", function() Badge:Tell(HELD, "warn") end)
V:On("DEMO", function() Badge:Tell(L["That is all there is to it. Now with a friend!"], "good", 12) end)

-- At the minimap -------------------------------------------------------------------------------------
-- Ring, ground and light are the game's own pictures. Where another addon brought LibDBIcon, the button is one of that
-- library's, so that collectors of such buttons find it; Voila brings no library along.

local ICON = V.MEDIA .. "icon"
local RING, GROUND, LIGHT = 136430, 136467, 136477
local LIBRARY = "LibDBIcon-1.0"
local button, icons

-- Which quarters of the minimap are round, as addons that change its shape tell it.
local ROUND = {
	ROUND = "tl tr bl br", SQUARE = "", ["CORNER-TOPLEFT"] = "tl", ["CORNER-TOPRIGHT"] = "tr", ["CORNER-BOTTOMLEFT"] = "bl",
	["CORNER-BOTTOMRIGHT"] = "br", ["SIDE-LEFT"] = "tl bl", ["SIDE-RIGHT"] = "tr br", ["SIDE-TOP"] = "tl tr", ["SIDE-BOTTOM"] = "bl br",
	["TRICORNER-TOPLEFT"] = "tl tr bl", ["TRICORNER-TOPRIGHT"] = "tl tr br", ["TRICORNER-BOTTOMLEFT"] = "tl bl br", ["TRICORNER-BOTTOMRIGHT"] = "tr bl br",
}

local function place()
	local angle = math.rad(V.db.minimapAngle)
	local x, y = math.cos(angle), math.sin(angle)
	local round = ROUND[V.Try(GetMinimapShape) or "ROUND"] or ROUND.ROUND
	if not round:find((y > 0 and "t" or "b") .. (x < 0 and "l" or "r")) then
		local edge = math.max(math.abs(x), math.abs(y))
		x, y = x / edge, y / edge
	end
	local reach = Minimap:GetWidth() / 2 + 5
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", x * reach, y * reach)
end

local function follow()
	local mx, my = Minimap:GetCenter()
	local x, y = GetCursorPosition()
	local scale = Minimap:GetEffectiveScale()
	V.db.minimapAngle = math.deg(math.atan2(y / scale - my, x / scale - mx)) % 360
	place()
end

local function press(owner, mouse)
	UI.HideTooltip()
	if mouse == "RightButton" then Badge.Menu(owner) else V.Window:Toggle() end
end

local function buildButton()
	button = CreateFrame("Button", "VoilaMinimapButton", Minimap)
	button:SetSize(31, 31)
	button:SetFrameStrata("MEDIUM")
	button:SetFrameLevel(Minimap:GetFrameLevel() + 8)
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	button:RegisterForDrag("LeftButton")
	button:SetHighlightTexture(LIGHT)
	local ground = button:CreateTexture(nil, "BACKGROUND")
	ground:SetTexture(GROUND)
	ground:SetSize(24, 24)
	ground:SetPoint("CENTER")
	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetTexture(ICON)
	icon:SetTexCoord(0.1, 0.9, 0.1, 0.9)
	icon:SetSize(18, 18)
	icon:SetPoint("CENTER")
	local ring = button:CreateTexture(nil, "OVERLAY")
	ring:SetTexture(RING)
	ring:SetSize(50, 50)
	ring:SetPoint("TOPLEFT")
	button:SetScript("OnClick", press)
	button:SetScript("OnDragStart", function(self)
		UI.HideTooltip()
		self:SetScript("OnUpdate", follow)
	end)
	button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
	UI.Tip(button, "Voil\195\160", L["Click: window. Right-click: menu. Drag: move."])
end

local function showButton()
	if not Minimap then return end
	if icons then
		V.db.minimapIcon.hide = not V.db.minimap
		V.Try(V.db.minimap and icons.Show or icons.Hide, icons, "Voila")
	elseif V.db.minimap then
		if not button then buildButton() end
		place()
		button:Show()
	elseif button then
		button:Hide()
	end
end

V:On("LOGIN", function() -- after all addons are loaded: is there a broker, is there the library?
	local broker = V.Ask(LibStub, "GetLibrary", "LibDataBroker-1.1", true)
	local object = broker and V.Try(broker.NewDataObject, broker, "Voila", {
		type = "launcher", label = "Voil\195\160", icon = ICON, OnClick = press,
		OnTooltipShow = function(tip)
			tip:AddLine("Voil\195\160", unpack(UI.COLORS.gold))
			tip:AddLine(L["Click: window. Right-click: menu."], unpack(UI.COLORS.text))
		end,
	})
	local library = object and V.Ask(LibStub, "GetLibrary", LIBRARY, true)
	if not library then return end
	local saved = type(V.db.minimapIcon) == "table" and V.db.minimapIcon or { minimapPos = V.db.minimapAngle }
	V.db.minimapIcon = saved
	saved.hide = not V.db.minimap
	if pcall(library.Register, library, "Voila", object, saved) then icons = library end
end)
V:OnEvent("PLAYER_ENTERING_WORLD", showButton)
V:On("SETTING", function(key) if key == "minimap" then showButton() end end)

-- The entry in the game's own list of addons at the minimap (named in the TOC file).
function Voila_OnAddonCompartmentClick(_, mouse)
	press(UIParent, mouse)
end
