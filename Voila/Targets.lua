local _, V = ...
local L = V.L
local Ask, Get, Try = V.Ask, V.Get, V.Try
local Game = V.Game

-- What somebody points at. A target is a meaning, not a place on the screen: spell 133, item 6948, the third tab of the
-- character window. So it is found again on another screen, where it lies elsewhere or is not even open yet.
--
--   Under()          the target under the mouse, and the frame it was read from
--   Pack, Unpack     a target as a short text for the line, and back; what comes from others is checked strictly
--   Describe         its name and picture in the language of this game
--   Locate           where it is here: region, words for a step, state. State true: this is the place itself; "done": it is,
--                    and nothing is left to do; nil: a step on the way there; "missing": cannot be shown here, the words
--                    say why
--
-- Reading only: nothing of the game's is called that opens, scrolls or changes something.

local Targets = {}
V.Targets = Targets

-- Reading frames -----------------------------------------------------------------------------------

local function visible(frame)
	return frame ~= nil and Ask(frame, "IsVisible") == true
end

local function isKey(name)
	return type(name) == "string" and name:find("^[%a_][%w_]*$") ~= nil
end

local function allowed(frame)
	return type(frame) == "table" and Ask(frame, "IsForbidden") ~= true and Ask(frame, "CanBeAccessedInContext") ~= false
end

-- Data of a row: in lists that fold, a node holds it.
local function plain(data)
	return data and (Ask(data, "GetData") or data)
end

local function clean(text)
	text = type(text) == "string" and V.Plain(text, 80) or ""
	return text ~= "" and text or nil
end

-- The words on a frame, in the language of this game. Never what somebody typed into a field.
local LABELS = { "Text", "Label", "Name", "Title", "text", "label", "name", "title", "fontString", "ButtonText" }
local TIPS = { "tooltipText", "tooltipTitle", "tooltip" }

local function words(frame)
	local kind = Ask(frame, "GetObjectType")
	if not kind or kind == "EditBox" then return nil end
	local text = clean(Ask(frame, "GetText"))
	for _, key in ipairs(LABELS) do
		if text then return text end
		local label = Get(frame, key)
		if type(label) == "table" and Ask(label, "GetObjectType") == "FontString" then text = clean(Ask(label, "GetText")) end
	end
	local button = Get(frame, "Button") -- a row of the options that is only a button
	if not text and type(button) == "table" and Ask(button, "GetObjectType") == "Button" then text = clean(Ask(button, "GetText")) end
	for _, key in ipairs(TIPS) do text = text or clean(Get(frame, key)) end
	return text or Try(function()
		for _, region in ipairs({ frame:GetRegions() }) do
			local found = region:GetObjectType() == "FontString" and clean(V.Safe(region:GetText()))
			if found then return found end
		end
	end)
end

local function children(frame, fits, depth, list)
	list = list or {}
	for _, child in ipairs(Try(function() return { frame:GetChildren() } end) or {}) do
		child = V.Safe(child)
		if child and fits(child) then
			list[#list + 1] = child
		elseif child and depth > 1 then
			children(child, fits, depth - 1, list)
		end
	end
	return list
end

-- A place inside a frame, answering like a frame. x, y: from its upper left corner, 0 to 1; size in units of the screen.
local function spot(frame, x, y, size)
	local place = { within = frame }
	function place.GetScaledRect()
		local l, b, w, h = Ask(frame, "GetScaledRect")
		if not (l and b and w and h) then return nil end
		local s = size * UIParent:GetEffectiveScale()
		return l + w * x - s / 2, b + h * (1 - y) - s / 2, s, s
	end
	function place.IsVisible() return visible(frame) end
	function place.IsMouseOver()
		local l, b, w, h = place.GetScaledRect()
		if not l then return false end
		local cx, cy = GetCursorPosition()
		return cx >= l and cx <= l + w and cy >= b and cy <= b + h
	end
	return place
end

-- Where on a frame the mouse is, 0 to 1 from its upper left corner.
local function mouseOn(frame)
	local l, b, w, h = Ask(frame, "GetScaledRect")
	if not (l and b and w and h) or w <= 0 or h <= 0 then return nil end
	local cx, cy = GetCursorPosition()
	return V.Clamp((cx - l) / w, 0, 1), V.Clamp(1 - (cy - b) / h, 0, 1)
end

-- Paths --------------------------------------------------------------------------------------------
-- Everything without a meaning of its own goes by its path: the name of a frame, then the keys that lead inward. "Tabs#3"
-- is the third entry of a list.

-- from: the frame the path leads inward from; without it, it begins with the name of a frame.
local function resolve(path, from)
	local object, depth = from or _G, 0
	for part in path:gmatch("[^.]+") do
		depth = depth + 1
		local key, index = part:match("^([%a_][%w_]*)#(%d+)$")
		key = key or part
		if not isKey(key) or depth > 16 then return nil end
		object = Get(object, key)
		if index then object = Get(object, tonumber(index)) end
		if type(object) ~= "table" then return nil end
	end
	return type(Ask(object, "GetObjectType")) == "string" and object or nil
end

local keys = setmetatable({}, { __mode = "k" }) -- [frame] = its key in the frame around it, once searched for

local function keyIn(parent, frame)
	local key = Ask(frame, "GetParentKey")
	if isKey(key) and Get(parent, key) == frame then return key end
	-- windows hand out their tabs and buttons anew all the time: what was found once may lead to another one by now
	if keys[frame] and resolve(keys[frame], parent) ~= frame then keys[frame] = nil end
	if keys[frame] == nil then
		keys[frame] = Try(function()
			for name, value in pairs(parent) do
				if value == frame and isKey(name) then return name end
			end
			for name, list in pairs(parent) do
				if type(list) == "table" and isKey(name) and not Get(list, "GetObjectType") then
					for i = 1, 60 do
						local entry = Get(list, i)
						if entry == nil then break end
						if entry == frame then return name .. "#" .. i end
					end
				end
			end
		end) or false
	end
	return keys[frame] or nil
end

-- The path of a frame, and the frame it leads to: one that has no key is left out, then the path ends at the part around.
-- root: a frame around it that the path is to begin in; empty for that frame itself.
local function pathOf(frame, root)
	local parts, base = {}, frame
	for _ = 1, 16 do
		if frame == root then return table.concat(parts, "."), base end
		local name = Ask(frame, "GetName")
		if not root and isKey(name) and Get(_G, name) == frame then
			table.insert(parts, 1, name)
			return table.concat(parts, "."), base
		end
		local parent = Ask(frame, "GetParent")
		if not parent then return nil end
		local key = keyIn(parent, frame)
		if key then
			table.insert(parts, 1, key)
		else
			parts, base = {}, parent
		end
		frame = parent
	end
end

-- Finding the way ----------------------------------------------------------------------------------

local locateMenu -- below: a button of the game menu

local function keyText(command)
	local key = command and Try(GetBindingKey, command)
	return key and (Try(GetBindingText, key) or key)
end

-- The step through a door (Windows.lua).
local function through(door)
	if door.menu then
		local button, step, state = locateMenu(door.menu)
		return button, step or L["Open this first"], state ~= true and state or nil
	end
	-- what the button itself lies in comes first
	for _, path in ipairs(door.inside or { door.button and door.button:match("^[^.]+") }) do
		local outer = Game.DOORS[path]
		if outer and outer ~= door and not visible(resolve(path)) then return through(outer) end
	end
	local button, key = door.button and resolve(door.button), keyText(door.key)
	if visible(button) then
		if Ask(button, "IsEnabled") == false then
			-- the game locks its small buttons as long as one of these two is open
			local block = door.button:find("MicroButton$") and (visible(_G.SettingsPanel) and Get(SettingsPanel, "CloseButton")
				or visible(_G.GameMenuFrame) and locateMenu("RETURN_TO_GAME"))
			if visible(block) then return block, L["Close this first"] end
			return nil, clean(Get(button, "disabledTooltip")) or L["You can't open this yet"], "missing"
		end
		return button, door.text or key and L["Open this, or press %s"]:format(key) or L["Open this first"]
	end
	-- the button is not on this screen, as in controller mode or with another addon in its place
	if key then return nil, L["Press %s"]:format(key) end
	local name = button and words(button)
	if button and not (door.text or name) then return nil, L["This is not on your screen"], "missing" end -- a tab only others have
	return nil, door.text or name and L["Open: %s"]:format(name) or L["Open the window for this"]
end

local quick -- true while only the place itself counts (Targets:Place): then nobody looks for a way there

-- The door of the outermost part around a frame that does not show.
local function doorOf(region)
	local doors = {}
	for path, door in pairs(Game.DOORS) do
		local frame = resolve(path)
		if frame then doors[frame] = door end
	end
	local found
	local frame = region
	for _ = 1, 20 do
		if not frame then break end
		if doors[frame] and not visible(frame) then found = doors[frame] end
		frame = Ask(frame, "GetParent")
	end
	return found
end

local function locatePath(path, window)
	local frame = resolve(path)
	if frame and (frame == UIParent or frame == WorldFrame) then return nil, L["This is not on your screen"], "missing" end -- that is all of it
	local page = window and window:find(".", 1, true) and not visible(resolve(window)) -- two pages share the window of this
	if visible(frame) and not page then return frame, nil, true end
	if quick then return nil, "" end -- a step without words, so that nothing else takes its place
	if page and Game.DOORS[window] then return through(Game.DOORS[window]) end
	for name, page in pairs(Game.DOORS) do -- another page in its place has the same part
		if page.twin and path:find(name, 1, true) == 1 and visible(resolve(page.twin)) then return locatePath(page.twin .. path:sub(#name + 1)) end
	end
	local door = frame and doorOf(frame)
	if door then return through(door) end
	-- not there yet: many windows are loaded only when they open for the first time
	door = window and Game.DOORS[window]
	if door and not visible(resolve(window)) then return through(door) end
	local whole
	for part in path:gmatch("[^.]+") do
		whole = whole and whole .. "." .. part or part
		door = Game.DOORS[whole]
		if door and not visible(resolve(whole)) then return through(door) end
	end
	-- a button that opens something, on a screen without it: its key does the same
	for _, other in pairs(Game.DOORS) do
		local key = other.button == path and keyText(other.key)
		if key then return nil, L["Press %s"]:format(key) end
	end
	return nil, frame and L["This is not open on your screen"] or L["This is not on your screen"], "missing"
end

-- A heading whose rows are left out of the list: reputations, skills and currencies fold that way.
local function folded(data)
	return Get(data, "isCollapsed") == true or Get(data, "isHeader") == true and Get(data, "isHeaderExpanded") == false
end

-- A row in one of the game's lists. Only the rows in view exist as frames; for the others there is the way to scroll.
-- name: what to look for where the list keeps to itself what it has folded up.
local function inList(path, fits, name)
	local box, step, state = locatePath(path)
	if state ~= true then return box, step, state end
	local function match(data) return fits(plain(data)) == true end
	local row = Ask(box, "FindFrameByPredicate", function(_, data) return match(data) end)
	if visible(row) then return row, nil, true end
	local index = Ask(box, "FindElementDataIndexByPredicate", match)
	if index then
		return box, index < (Ask(box, "GetDataIndexBegin") or 1) and L["Scroll up here"] or L["Scroll down here"]
	end
	-- in a group that is folded up: the row of that group
	local node = Try(function()
		local provider = box:GetDataProvider()
		return provider.GetChildrenNodes and provider:FindElementDataByPredicate(match, TreeDataProviderConstants.IncludeCollapsed)
	end)
	for _ = 1, 6 do
		node = node and Ask(node, "GetParent")
		row = node and Ask(box, "FindFrame", node)
		if visible(row) then return row, L["Open this first"] end
	end
	if name and Ask(box, "FindElementDataIndexByPredicate", function(data) return folded(plain(data)) end) then
		return box, L["Look for “%s” in here"]:format(name)
	end
	return nil, L["This is not in your list"], "missing"
end

-- The card (Windows.lua) that shows a number right now.
local function cardOf(card, id)
	local function fits(frame) return visible(frame) and Try(card.id, frame) == id end
	for _, frame in pairs(card.all()) do
		if fits(frame) then return frame end
	end
	local row = card.box and Ask(resolve(card.box), "FindFrameByPredicate", fits)
	return visible(row) and row or nil
end

-- A frame that has been scrolled out of view: the part that cuts it off, and the way to scroll.
local function outside(region)
	local _, b, _, h = Ask(region, "GetScaledRect")
	local frame = b and h and Ask(region, "GetParent")
	for _ = 1, 12 do
		if not frame then return nil end
		if Ask(frame, "DoesClipChildren") == true or Ask(frame, "GetObjectType") == "ScrollFrame" then
			local _, low, _, room = Ask(frame, "GetScaledRect")
			if low and room and room > 0 then
				if b + h / 2 > low + room then return frame, L["Scroll up here"] end
				if b + h / 2 < low then return frame, L["Scroll down here"] end
			end
		end
		frame = Ask(frame, "GetParent")
	end
end

-- Kinds --------------------------------------------------------------------------------------------
-- fields: what travels, in this order. about(target): name, picture. find(target): as Locate. group: the phrases that fit.

local KINDS = {}

-- Spells -------------------------------------------------------------------------------------------

local function spellName(id)
	return id and Try(C_Spell and C_Spell.GetSpellName, id)
end

local function aboutSpell(id)
	local name = spellName(id)
	if not name then Try(C_Spell and C_Spell.RequestLoadSpellData, id) end
	return name, (Try(C_Spell and C_Spell.GetSpellTexture, id))
end

-- Any rank of a spell will do: the friend may have learned another one. Ranks share their name.
local function sameSpell(a, b)
	if a == b then return true end
	local name = spellName(a)
	return name ~= nil and name == spellName(b)
end

local function petSpell(button)
	local name = Ask(button, "GetName")
	if not (name and name:find("^PetActionButton%d") or Get(button, "isGamepadPossessBarButton")) then return nil end
	return Try(function() return (select(7, GetPetActionInfo(button:GetID()))) end)
end

-- What a slot of the bars holds: "spell", "item", "flyout", "summonmount" or something else of the game's, and its number.
local function held(slot)
	local kind, id, sub = Try(GetActionInfo, slot)
	if kind ~= "macro" then return kind, id end
	if sub == "spell" then return "spell", id end
	local data, types = Try(C_TooltipInfo and C_TooltipInfo.GetAction, slot), Enum.TooltipDataType
	kind, id = Get(data, "type"), Get(data, "id") -- a macro for a thing: its tooltip says for which
	return kind and (kind == types.Item and "item" or kind == types.Spell and "spell") or "macro", id
end

-- The same for a button of an action bar.
local function content(button)
	local slot = Get(button, "action") or Get(button, "_state_action")
	if type(slot) == "number" and slot > 0 then
		if Get(button, "_state_type") == "spell" then return "spell", slot end
		return held(slot)
	end
	local flyout = Get(button, "flyoutID")
	if type(flyout) == "number" then return "flyout", flyout end
	local spell = petSpell(button)
	if not spell then
		local name = Ask(button, "GetName")
		spell = name and name:find("^StanceButton%d") and Get(button, "spellID") or nil
	end
	if type(spell) == "number" and spell > 0 then return "spell", spell end
end

Targets.Content, Targets.Held = content, held

local last = {} -- [what] = the button it was found on: that one is asked first the next time, a light looks ten times a second
V:OnEvent("ACTIONBAR_SLOT_CHANGED", function() wipe(last) end) -- there may be a better one now

-- The first button that shows on any bar and suits fn.
local function buttonWith(what, fn)
	local function suits(button)
		if not (visible(button) and fn(button)) then return false end
		last[what] = button
		return true
	end
	if suits(last[what]) then return last[what] end
	for _, bar in ipairs(Game.BARS) do
		for i = 1, bar[2] do
			local button = _G[bar[1] .. i]
			if not button then break end
			if suits(button) then return button end
		end
	end
	local unit = Get(_G.GamepadMainActionBarFrame, "PageUnit")
	for _, name in ipairs(Game.PADBARS) do
		local buttons = Get(Get(Get(unit, "actionBars"), name), "actionButtons")
		for i = 1, 8 do
			local button = Get(buttons, i)
			if suits(button) then return button end
		end
	end
	for _, name in ipairs(Game.PADCLASS) do
		local button = Get(unit, name)
		if suits(button) then return button end
	end
end

-- Something on a bar that does not show: the button that turns to its page of the main bar, or only the words where it is.
local function onHiddenBar(fits)
	if quick then return nil end
	local words
	local now = Try(C_ActionBar and C_ActionBar.GetActionBarPage)
	for slot = 1, 180 do
		local kind, what = held(slot)
		if fits(kind, what, slot) then
			local page = math.ceil(slot / 12)
			if Try(C_ActionBar and C_ActionBar.GetBonusBarIndexForSlot, slot) or page == now and visible(_G.MainActionBar) then
				words = words or L["On your bar in another stance or form."]
			elseif now and page ~= now and Get(_G.VIEWABLE_ACTION_BAR_PAGES, page) then
				local button = Get(Get(_G.MainActionBar, "ActionBarPageNumber"), page > now and "UpButton" or "DownButton")
				if visible(button) then return button, page > now and L["Next page"] or L["Previous page"] end
			end
			words = words or L["On an action bar that is hidden right now."]
		end
	end
	return nil, words
end

-- Something on the bars. what: a name to remember its button by.
local function onBars(what, fits)
	local button = buttonWith(what, function(button) return fits(content(button)) end)
	if button then return button, nil, true end
	return onHiddenBar(fits)
end

-- A spell in the row of buttons that opens out of another button.
local function inPopup(id)
	for _, name in ipairs({ "SpellFlyout", "GamepadSpellFlyout" }) do
		local popup = _G[name]
		for i = 1, visible(popup) and 30 or 0 do
			local button = Get(Get(popup, "buttons"), i)
			if visible(button) and sameSpell(Get(button, "spellID"), id) then return button end
		end
	end
end

local function spellOnBars(id)
	local name, flyout = spellName(id), nil
	local function this(kind, what) return kind == "spell" and what == id end
	-- The very rank that was meant; another one, or what stands in for it, only where that one lies on no bar. The game names
	-- the slots of a spell, but not whether macros are among them: so every button is asked as well, until another rank is known.
	local slots, named, exact = Try(C_ActionBar and C_ActionBar.FindSpellActionButtons, id) or {}, false, false
	local pad = visible(_G.GamepadMainActionBarFrame) -- with a controller the other bars do not show
	for _, slot in ipairs(slots) do
		if this(held(slot)) then named, exact = true, exact or slot <= 180 and not pad end
	end
	local button = (named or not last["s" .. id]) and buttonWith("x" .. id, function(button) return this(content(button)) end)
	if button then return button, nil, true end
	local function fits(kind, what, slot)
		return this(kind, what) or not exact and (kind == "spell" and name ~= nil and spellName(what) == name or tContains(slots, slot))
	end
	local found = buttonWith("s" .. id, function(button)
		local kind, what = content(button)
		if kind == "flyout" and Try(C_Flyout and C_Flyout.FlyoutHasSpell, what, id) == true then flyout = flyout or button end
		return fits(kind, what, Get(button, "action") or Get(button, "_state_action"))
	end) or inPopup(id)
	if found then return found, nil, true end
	if flyout then return flyout, L["Open this first"] end
	return onHiddenBar(fits)
end

-- The spellbook ------------------------------------------------------------------------------------

-- The first place in the spellbook that suits: slot and bank.
local function bookItem(fits)
	return Try(function()
		local bank = Enum.SpellBookSpellBank.Player
		for i = 1, C_SpellBook.GetNumSpellBookSkillLines() do
			local line = C_SpellBook.GetSpellBookSkillLineInfo(i)
			for slot = line.itemIndexOffset + 1, line.itemIndexOffset + line.numSpellBookItems do
				if fits(slot, bank) then return slot, bank end
			end
		end
	end)
end

-- Where a spell stands. Another rank is found by its name; lower ranks show only where the player wants them to.
local function bookSlot(id)
	local slot, bank = Try(C_SpellBook and C_SpellBook.FindSpellBookSlotForSpell, id, false, true, true, false)
	local function lower(s, b) return Try(C_SpellBook.IsSpellBookItemLowRank, s, b) == true end
	if slot and bank and (not lower(slot, bank) or Try(GetCVarBool, "ShowAllSpellRanks") == true) then return slot, bank end
	local name = spellName(id)
	if name then
		local s, b = bookItem(function(s, b) return C_SpellBook.GetSpellBookItemName(s, b) == name and not lower(s, b) end)
		if s then return s, b end
	end
	return slot, bank
end

-- What comes with a profession stands in the window of the professions: line of skill, and which button there.
local function craftOf(slot, bank)
	for _, index in pairs(bank == Enum.SpellBookSpellBank.Player and { Try(GetProfessions) } or {}) do
		local line, button = Try(function()
			local _, _, _, _, count, offset, skill = GetProfessionInfo(index)
			if slot > offset and slot <= offset + count then return skill, slot - offset end
		end)
		if line then return line, button end
	end
end

local function turnPage(controls, want, now)
	if not (want and now) or want == now then return nil end
	local button = Get(controls, want > now and "NextPageButton" or "PrevPageButton")
	if visible(button) then return button, want > now and L["Next page"] or L["Previous page"] end
end

-- One place in the spellbook: its button, or the way through tabs and pages.
local function cellInBook(slot, bank, name)
	local page, step, state = locatePath("PlayerSpellsFrame.SpellBookFrame")
	if state ~= true then return page, step, state end
	for _, category in pairs(Get(page, "categoryMixins") or {}) do
		if Ask(category, "ContainsSlot", slot, bank) == true then
			local tab = Ask(category, "GetTabID")
			local button = tab and Ask(page, "GetTab") ~= tab and Ask(Get(page, "CategoryTabSystem"), "GetTabButton", tab)
			if visible(button) then return button, L["Open this first"] end
			break
		end
	end
	local function match(data) return Get(data, "slotIndex") == slot and Get(data, "spellBank") == bank end
	local book = Get(page, "PagedSpellsFrame")
	local cell = Ask(book, "GetElementFrameByPredicate", match)
	local button = cell and Get(cell, "Button") or cell
	if visible(button) then return button, nil, true end
	local view = Try(function() -- the columns of all the pages, one after the other
		for i, column in ipairs(book.viewDataList) do
			for _, data in ipairs(column) do
				if match(data) then return i end
			end
		end
	end)
	local controls = Get(book, "PagingControls")
	button, step = turnPage(controls, view and Ask(book, "GetPageForViewDataIndex", view), Ask(controls, "GetCurrentPage"))
	if button then return button, step end
	return page, L["Look for “%s” in here"]:format(name or "")
end

local FLYOUT = Get(Enum and Enum.SpellBookItemType, "Flyout") or 4

local function spellInBook(id)
	local open = inPopup(id)
	if open then return open, nil, true end
	local slot, bank = bookSlot(id)
	if not slot then return nil end
	local line, number = craftOf(slot, bank)
	if line then return KINDS.c.find({ card = "craft", id = line, part = "SpellButton" .. number }) end
	local cell, step, state = cellInBook(slot, bank, spellName(id))
	-- it may lie in a button that opens a row of others
	if state == true and (Try(C_SpellBook.GetSpellBookItemType, slot, bank)) == FLYOUT then return cell, L["Open this first"] end
	return cell, step, state
end

local function spellAtTrainer(id)
	local name = spellName(id)
	local function lesson(exact)
		return inList("ClassTrainerFrame.ScrollBox", function(data)
			local index = Get(data, "skillIndex")
			return index ~= nil and name ~= nil and Try(GetTrainerServiceInfo, index) == name
				and (not exact or Get(Try(C_TooltipInfo and C_TooltipInfo.GetTrainerService, index), "id") == id)
		end)
	end
	local row, step, state = lesson(true)
	if state == "missing" then return lesson(false) end -- another rank
	return row, step, state
end

-- What lies on the bars or in the spellbook, in the order in which it was pointed at.
local function ability(at, onTheBars, inTheBook)
	local region, note, state
	if at ~= "b" then
		region, note, state = onTheBars()
		if region then return region, note, state end
	end
	local step
	region, step, state = inTheBook()
	if state == "missing" or not (region or step) then
		if at == "b" then
			region, note, state = onTheBars()
			if region then return region, note, state end
		end
		return nil, note or step or L["You don't have this spell yet"], "missing"
	end
	if at ~= "b" then
		note = note or L["Not on your action bars yet."]
		step = step and note .. "\n" .. step or note
	end
	return region, step, state
end

-- at: "a" on an action bar, "b" in the spellbook, "t" at the trainer
KINDS.s = {
	fields = { { "id", "number" }, { "at", "word" } }, group = "spell",
	same = function(a, b) return sameSpell(a.id, b.id) end,
	about = function(t) return aboutSpell(t.id) end,
	find = function(t)
		if t.at == "t" then return spellAtTrainer(t.id) end
		return ability(t.at, function() return spellOnBars(t.id) end, function() return spellInBook(t.id) end)
	end,
}

KINDS.g = { -- a button that opens a row of others: stances, portals, aspects
	fields = { { "id", "number" }, { "at", "word" } }, group = "spell",
	same = function(a, b) return a.id == b.id end,
	about = function(t) return Get(Try(C_Flyout and C_Flyout.GetFlyoutInfo, t.id), "name"), (Try(C_Flyout and C_Flyout.GetFlyoutTexture, t.id)) end,
	find = function(t)
		return ability(t.at, function()
			return onBars("g" .. t.id, function(kind, id) return kind == "flyout" and id == t.id end)
		end, function()
			local slot, bank = bookItem(function(slot, bank)
				local kind, id = C_SpellBook.GetSpellBookItemType(slot, bank)
				return kind == FLYOUT and id == t.id
			end)
			if slot then return cellInBook(slot, bank, (KINDS.g.about(t))) end
		end)
	end,
}

-- Items --------------------------------------------------------------------------------------------

local function itemOf(link)
	return link and Try(C_Item and C_Item.GetItemIDForItemInfo, link)
end

local function aboutItem(id)
	local name = Try(C_Item and C_Item.GetItemNameByID, id)
	if not name then Try(C_Item and C_Item.RequestLoadItemDataByID, id) end
	return name, (Try(C_Item and C_Item.GetItemIconByID, id))
end

local function slotsOf(bag)
	return Try(C_Container and C_Container.GetContainerNumSlots, bag) or 0
end

local function bagButton(bag, slot)
	for i = 0, 7 do
		local frame = _G[i == 0 and "ContainerFrameCombinedBags" or "ContainerFrame" .. i]
		local button = visible(frame) and Try(function()
			for _, entry in frame:EnumerateValidItems() do
				if entry:GetBagID() == bag and entry:GetID() == slot then return entry end
			end
		end)
		if visible(button) and Ask(button, "GetScaledRect") then return button end -- in a bag that is folded up it has no place
	end
end

local function itemInBags(id)
	local closed
	for _, bag in ipairs({ 0, 1, 2, 3, 4, 5, -1 }) do
		for slot = 1, slotsOf(bag) do
			if Try(C_Container.GetContainerItemID, bag, slot) == id then
				local button = bagButton(bag, slot)
				if button then return button, nil, true end
				closed = closed or bag
				break
			end
		end
	end
	if not closed then return nil end
	local section = Ask(_G.GamepadBagBar, "GetBagButton", closed) -- controller mode folds the bags inside their window
	if visible(section) then return section, L["Open this first"] end
	local door = Game.BAGS[closed]
	return through(visible(resolve(door.button)) and door or Game.ALLBAGS)
end

local function itemOnBody(id)
	for slot = 0, 19 do
		if Try(GetInventoryItemID, "player", slot) == id then return locatePath("Character" .. Game.SLOTS[slot] .. "Slot") end
	end
end

local function itemOnBars(id)
	local button, step, state = onBars("i" .. id, function(kind, what) return kind == "item" and what == id end)
	if button then return button, step, state end
end

local function itemAtMerchant(id)
	if not visible(_G.MerchantFrame) then return through(Game.DOORS.MerchantFrame) end
	local size = MERCHANT_ITEMS_PER_PAGE or 10
	for i = 1, Try(GetMerchantNumItems) or 0 do
		if Try(GetMerchantItemID, i) == id then
			if Get(MerchantFrame, "selectedTab") == 2 then return _G.MerchantFrameTab1, L["Open this first"] end
			local want, now = math.ceil(i / size), Get(MerchantFrame, "page") or 1
			local button, step = _G["MerchantItem" .. (i - 1) % size + 1 .. "ItemButton"], nil
			if want > now then button, step = _G.MerchantNextPageButton, L["Next page"] end
			if want < now then button, step = _G.MerchantPrevPageButton, L["Previous page"] end
			if visible(button) then return button, step, not step or nil end
			return MerchantFrame, L["Look for “%s” in here"]:format(aboutItem(id) or "") -- controller mode turns pages without buttons
		end
	end
	return nil, L["This merchant doesn't sell it"], "missing"
end

local function itemInLoot(id)
	local card = cardOf(Game.CARDS.roll, id)
	if card then return card, nil, true end
	local row = visible(_G.LootFrame) and Ask(Get(LootFrame, "ScrollBox"), "FindFrameByPredicate", function(frame)
		return itemOf(Try(GetLootSlotLink, Ask(frame, "GetSlotIndex"))) == id
	end)
	if visible(row) then return row, nil, true end
end

local function rewardOf(button)
	local kind, index = Get(button, "type"), Ask(button, "GetID")
	if Get(button, "objectType") ~= "item" or not (kind and index) then return nil end
	return itemOf(Try(Get(_G.QuestInfoFrame, "questLog") and GetQuestLogItemLink or GetQuestItemLink, kind, index))
end

local function itemAsReward(id)
	local frame = Get(_G.QuestInfoFrame, "rewardsFrame")
	for i = 1, visible(frame) and 20 or 0 do
		local button = Get(Get(frame, "RewardButtons"), i)
		if visible(button) and rewardOf(button) == id then return button, nil, true end
	end
end

local function itemInBank(id)
	if not visible(_G.BankPanel) then return nil end
	local tabs = Get(_G.BankFrame, "bankPageTabPool") -- until 1.60.1
	for _, kind in pairs(Enum and Enum.BankType or {}) do
		local before = 0
		for _, bag in ipairs(Try(C_Bank and C_Bank.FetchPurchasedBankTabIDs, kind) or {}) do
			for slot = 1, slotsOf(bag) do
				if Try(C_Container.GetContainerItemID, bag, slot) == id then
					local button = Ask(BankPanel, "FindItemButtonByBankTabAndContainerSlotID", bag, slot)
					if visible(button) then return button, nil, true end
					local page = math.ceil((before + slot) / (Ask(BankPanel, "GetMaximumTotalSlotsPerPage") or 88))
					local tab = tabs and Try(function()
						for entry in tabs:EnumerateActive() do
							if entry.bankType == kind and entry.pageNumber == page then return entry end
						end
					end)
					if visible(tab) then return tab, L["Open this first"] end
					-- since 1.60.2 one turns pages: onward, unless all that shows comes after it
					local controls = resolve("PaginatedContainerGrid.PagingControls", BankPanel)
					local passed = Try(function()
						for entry in BankPanel:EnumerateValidItems() do
							local place = entry:GetBankTabID()
							if place < bag or place == bag and entry:GetContainerSlotID() < slot then return false end
						end
						return true
					end)
					local now = Ask(controls, "GetCurrentPage")
					local turn, step = turnPage(controls, now and (passed and now - 1 or now + 1), now)
					if turn then return turn, step end
					return BankPanel, L["Look for “%s” in here"]:format(aboutItem(id) or "")
				end
			end
			before = before + slotsOf(bag)
		end
	end
end

local function itemInGuildBank(id) -- only what lies in the tab that is open: the game sends the others when one looks into them
	local tab = visible(_G.GuildBankFrame) and Try(GetCurrentGuildBankTab)
	for slot = 1, tab and 98 or 0 do
		if itemOf(Try(GetGuildBankItemLink, tab, slot)) == id then
			local column = Get(Get(GuildBankFrame, "Columns"), math.ceil(slot / 14))
			local button = Get(Get(column, "Buttons"), (slot - 1) % 14 + 1)
			if visible(button) then return button, nil, true end
		end
	end
end

local function itemInTrade(id) -- on either side
	for i = 1, visible(_G.TradeFrame) and 7 or 0 do
		for side, link in pairs({ Player = GetTradePlayerItemLink, Recipient = GetTradeTargetItemLink }) do
			local button = itemOf(Try(link, i)) == id and _G["Trade" .. side .. "Item" .. i .. "ItemButton"]
			if button and visible(button) then return button, nil, true end
		end
	end
end

local function auctionItem(row)
	local data = Get(row, "rowData")
	return Get(data, "itemID") or Get(Get(data, "itemKey"), "itemID")
end

local function itemAtAuction(id)
	local house = _G.AuctionHouseFrame
	if not visible(house) then return through(Game.DOORS.AuctionHouseFrame) end
	local row = Ask(resolve("AuctionHouseFrame.BrowseResultsFrame.ItemList.ScrollBox"), "FindFrameByPredicate", function(frame)
		return auctionItem(frame) == id
	end)
	if visible(row) then return row, nil, true end
	local field = resolve("AuctionHouseFrame.SearchBar.SearchBox")
	if visible(field) then return field, L["Search for “%s” here"]:format(aboutItem(id) or "") end
	return locatePath("AuctionHouseFrame.BrowseResultsFrame")
end

local function itemInToys(id)
	local box, step, state = locatePath("ToyBox")
	if state ~= true then return box, step, state end
	for i = 1, 18 do
		local button = Get(Get(box, "iconsFrame"), "spellButton" .. i)
		if visible(button) and Get(button, "itemID") == id then return button, nil, true end
	end
	local controls = Get(box, "PagingFrame")
	return turnPage(controls, Try(ToyBox_FindPageForToyID, id), Ask(controls, "GetCurrentPage"))
end

-- at: where it was pointed at. It is looked for there first, then wherever this player may have it.
local PLACES = { b = itemInBags, e = itemOnBody, a = itemOnBars, m = itemAtMerchant, l = itemInLoot, q = itemAsReward, k = itemInBank,
	g = itemInGuildBank, r = itemInTrade, h = itemAtAuction, y = itemInToys }
local ELSEWHERE = { "q", "l", "b", "e", "a" }
local FAR = { k = "BankPanel", g = "GuildBankFrame" } -- one has to go there: only if it is nowhere near

KINDS.i = {
	fields = { { "id", "number" }, { "at", "word" } }, group = "item",
	same = function(a, b) return a.id == b.id end,
	about = function(t) return aboutItem(t.id) end,
	find = function(t)
		if PLACES[t.at] then
			local region, step, state = PLACES[t.at](t.id)
			if region or step then return region, step, state end
		end
		for _, at in ipairs(ELSEWHERE) do
			local region, step, state = PLACES[at](t.id)
			if region or step then return region, step, state end
		end
		local far = FAR[t.at]
		if far and not visible(_G[far]) then return through(Game.DOORS[far]) end
		return nil, L["You don't have this item"], "missing"
	end,
}

KINDS.e = { -- a slot for gear
	fields = { { "slot", "word" } }, group = "slot",
	about = function(t)
		return clean(_G[t.slot:upper() .. "SLOT"]), (select(2, Try(C_PaperDollInfo and C_PaperDollInfo.GetInventorySlotInfo or
			GetInventorySlotInfo, t.slot .. "Slot")))
	end,
	find = function(t) return locatePath("Character" .. t.slot .. "Slot") end,
}

-- Talents ------------------------------------------------------------------------------------------

local LEGACY = "LegacySystemFrame.TreePage.LegacyTreeTraitPanel"

KINDS.t = { -- tree: only for the legacy trees
	fields = { { "node", "number" }, { "spell", "number" }, { "tree", "number" } }, group = "talent",
	about = function(t) return aboutSpell(t.spell or 0) end,
	find = function(t)
		local panel, step, state = locatePath(t.tree and LEGACY or "PlayerSpellsFrame.TalentsFrame")
		if state ~= true then return panel, step, state end
		if t.tree and Ask(panel, "GetTalentTreeID") ~= t.tree then
			for i = 1, 10 do
				local button = resolve("LegacySystemFrame.TreePage.LegacyTreeSelectionPanel.treeButtons#" .. i)
				if visible(button) and Get(Get(button, "treeData"), "treeID") == t.tree then return button, L["Open this first"] end
			end
		end
		local button = Ask(panel, "GetTalentButtonByNodeID", t.node)
		if visible(button) then return button, nil, true end
		return nil, L["This talent is not in your tree"], "missing"
	end,
}

-- The talents of this character, also with their window closed: a list of { id, x, y, rank, max, spell, free }; free: a
-- point can go in right now.
function Targets.Talents()
	local config = Try(function()
		return C_Traits and (C_ClassTalents.GetActiveConfigID() or C_SpecializationInfo.GetCombatConfigIDForSpecGroup(C_SpecializationInfo.GetActiveSpecGroup()))
	end)
	local trees, list = config and Get(Try(C_Traits.GetConfigInfo, config), "treeIDs"), {}
	for i = 1, 5 do
		local nodes = Get(trees, i) and Try(C_Traits.GetTreeNodes, trees[i])
		for j = 1, 300 do
			local id = Get(nodes, j)
			if not id then break end
			local node = Try(C_Traits.GetNodeInfo, config, id)
			local entry = Get(Get(node, "activeEntry"), "entryID") or Get(Get(node, "entryIDs"), 1)
			local definition = entry and Get(Try(C_Traits.GetEntryInfo, config, entry), "definitionID")
			local spell = definition and Get(Try(C_Traits.GetDefinitionInfo, definition), "spellID")
			if spell and Get(node, "isVisible") ~= false then
				list[#list + 1] = { id = id, x = Get(node, "posX") or 0, y = Get(node, "posY") or 0, rank = Get(node, "currentRank") or 0,
					max = Get(node, "maxRanks") or 1, spell = spell, free = Get(node, "canPurchaseRank") == true }
			end
		end
	end
	return list
end

-- Quests -------------------------------------------------------------------------------------------

local TRACKERS = { "CampaignQuestObjectiveTracker", "QuestObjectiveTracker", "WorldQuestObjectiveTracker", "BonusObjectiveTracker" }

local function questInLog(id, title)
	if not visible(_G.WorldMapFrame) then return through(Game.QUESTLOG) end
	if not visible(_G.QuestMapFrame) then return through(Game.DOORS.QuestMapFrame) end
	local details = Get(QuestMapFrame, "DetailsFrame")
	if visible(details) then
		if Try(QuestMapFrame_GetDetailQuestID) == id then return details, nil, true end
		return Get(Get(details, "BackFrame"), "BackButton"), L["Go back"]
	end
	local row = Try(QuestLogQuests_GetQuestButton, id)
	if visible(row) then return row, nil, true end
	local header = Try(C_QuestLog.GetHeaderIndexForQuest, id)
	for _, pool in ipairs(header and { "headerFramePool", "campaignHeaderFramePool", "campaignHeaderMinimalFramePool" } or {}) do
		row = Try(function()
			for entry in QuestScrollFrame[pool]:EnumerateActive() do
				if entry.questLogIndex == header then return entry end
			end
		end)
		if visible(row) then return row, L["Open this first"] end
	end
	return QuestMapFrame, L["Look for “%s” in here"]:format(title or "")
end

-- The quest right in front of the player: offered or handed in.
local function questAtGiver(id)
	if visible(_G.GossipFrame) then
		local row = Ask(resolve("GossipFrame.GreetingPanel.ScrollBox"), "FindFrameByPredicate", function(_, data)
			return Get(Get(plain(data), "info"), "questID") == id
		end)
		if visible(row) then return row end
	end
	if not visible(_G.QuestFrame) then return nil end
	if visible(_G.QuestFrameGreetingPanel) then
		return Try(function()
			for button in QuestFrameGreetingPanel.titleButtonPool:EnumerateActive() do
				if Targets.GreetingQuest(button) == id then return button end
			end
		end)
	end
	if Try(GetQuestID) ~= id then return nil end
	for _, name in ipairs({ "QuestFrameAcceptButton", "QuestFrameCompleteButton", "QuestFrameCompleteQuestButton" }) do
		if visible(_G[name]) then return _G[name] end
	end
end

function Targets.GreetingQuest(button)
	local active, index = Get(button, "isActive"), Ask(button, "GetID")
	if active == 1 then return Try(GetActiveQuestID, index) end
	return active == 0 and Try(function() return (select(5, GetAvailableQuestInfo(index))) end) or nil
end

-- at: "t" in the tracker, "l" in the log, "g" at the character who gives it
KINDS.q = {
	fields = { { "id", "number" }, { "at", "word" } }, group = "quest",
	same = function(a, b) return a.id == b.id end,
	about = function(t)
		local title = Try(C_QuestLog and C_QuestLog.GetTitleForQuestID, t.id)
		if not title then Try(C_QuestLog and C_QuestLog.RequestLoadQuestByID, t.id) end
		return title, V.UI.ICONS.quest
	end,
	find = function(t)
		local here = questAtGiver(t.id)
		if visible(here) then return here, nil, true end
		if Try(C_QuestLog.IsOnQuest, t.id) ~= true then
			local done = Try(C_QuestLog.IsQuestFlaggedCompleted, t.id) == true
			if t.at == "g" and not done and not visible(_G.QuestFrame) and not visible(_G.GossipFrame) then return through(Game.DOORS.QuestFrame) end
			return nil, done and L["You have already done this quest"] or L["You don't have this quest"], "missing"
		end
		if t.at ~= "l" then
			for _, name in ipairs(TRACKERS) do
				local block = Ask(_G[name], "GetExistingBlock", t.id)
				if visible(block) then return block, nil, true end
			end
		end
		return questInLog(t.id, (KINDS.q.about(t)))
	end,
}

-- The map ------------------------------------------------------------------------------------------

KINDS.p = { -- x, y: in ten thousandths of the map
	fields = { { "map", "number" }, { "x", "number" }, { "y", "number" } }, group = "map",
	about = function(t)
		local name = Get(Try(C_Map and C_Map.GetMapInfo, t.map), "name")
		return name and ("%s  %.1f, %.1f"):format(name, t.x / 100, t.y / 100), V.UI.ICONS.place
	end,
	find = function(t)
		local frame = _G.WorldMapFrame
		if not visible(frame) then return through(Game.DOORS.WorldMapFrame) end
		local now, canvas, view = Ask(frame, "GetMapID"), Ask(frame, "GetCanvas"), Get(frame, "ScrollContainer")
		if not (now and canvas and view) then return frame, L["Look at the map"] end
		if now ~= t.map then
			-- one level at a time: into the part of this map that holds the place, or out again
			local id = t.map
			for _ = 1, 8 do
				local parent = Get(Try(C_Map.GetMapInfo, id), "parentMapID")
				if not parent or parent == 0 then break end
				if parent == now then
					local left, right, top, bottom = Try(C_Map.GetMapRectOnMap, id, now)
					if left and right and top and bottom and right > left then
						return spot(canvas, (left + right) / 2, (top + bottom) / 2, 56), L["Click this region"]
					end
					break
				end
				id = parent
			end
			return view, L["Right-click the map to zoom out"]
		end
		local place = spot(canvas, t.x / 10000, t.y / 10000, 34)
		local l, b, w, h = place.GetScaledRect()
		local vl, vb, vw, vh = Ask(view, "GetScaledRect")
		if l and vl and (l + w / 2 < vl or l + w / 2 > vl + vw or b + h / 2 < vb or b + h / 2 > vb + vh) then
			return view, L["Zoom out with the mouse wheel"]
		end
		return place, nil, true
	end,
}

KINDS.x = { -- a flight point
	fields = { { "id", "number" } }, group = "map",
	about = function() return nil, V.UI.ICONS.flight end,
	find = function(t)
		if visible(_G.FlightMapFrame) then
			local pin = Try(function()
				for entry in FlightMapFrame:EnumeratePinsByTemplate("FlightMap_FlightPointPinTemplate") do
					if entry.taxiNodeData.nodeID == t.id then return entry end
				end
			end)
			if visible(pin) then return pin, nil, true end
		elseif visible(_G.TaxiFrame) then
			for _, node in ipairs(Try(C_TaxiMap.GetAllTaxiNodes, Try(GetTaxiMapID)) or {}) do
				local button = Get(node, "nodeID") == t.id and _G["TaxiButton" .. (Get(node, "slotIndex") or 0)]
				if visible(button) then return button, nil, true end
			end
		else
			return through(Game.DOORS.FlightMapFrame)
		end
		return nil, L["You don't know this flight point yet"], "missing"
	end,
}

-- Characters ---------------------------------------------------------------------------------------

local function npcOf(unit)
	local id = Try(UnitCreatureID, unit)
	if id then return id end
	local guid = Try(UnitGUID, unit)
	return guid and Try(C_CreatureInfo and C_CreatureInfo.GetCreatureID, guid)
end

local function unitFrame(fits)
	for _, path in ipairs(Game.UNITS) do
		local frame = resolve(path)
		if visible(frame) then
			local unit = Get(frame, "unit") or Get(frame, "unitToken")
			if type(unit) == "string" and fits(unit) then return frame end
		end
	end
end -- no nameplates: the game does not tell where they are

KINDS.u = { -- a player
	fields = { { "name", "text" } }, group = "unit",
	about = function(t)
		local unit = V.Link:IsMe(t.name) and "player" or V.Link:UnitOf(t.name)
		return t.name, unit and V.UI.ClassIcon((select(2, Try(UnitClass, unit)))) or "people"
	end,
	find = function(t)
		local me = V.Link:IsMe(t.name)
		local frame = me and _G.PlayerFrame or unitFrame(function(unit) return V.Link:UnitName(unit) == t.name end)
		if visible(frame) then return frame, nil, true end
		return nil, L["Look for %s near you"]:format(t.name)
	end,
}

KINDS.n = { -- a creature or a character of the game
	fields = { { "id", "number" } }, group = "unit",
	about = function(t)
		for _, unit in ipairs({ "target", "mouseover" }) do
			if npcOf(unit) == t.id then return V.Safe(UnitName(unit)), "people" end
		end
		return nil, "people"
	end,
	find = function(t)
		if npcOf("target") == t.id and visible(_G.TargetFrame) then return TargetFrame, nil, "done" end
		local frame = unitFrame(function(unit) return npcOf(unit) == t.id end)
		if frame then return frame, nil, true end
		return nil, L["Find them near you and select them"]
	end,
}

KINDS.b = { -- an effect on oneself
	fields = { { "id", "number" } }, group = "spell",
	about = function(t) return aboutSpell(t.id) end,
	find = function(t)
		local aura = Try(C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID, t.id)
		local instance = aura and Get(aura, "auraInstanceID")
		for _, name in ipairs(instance and { "BuffFrame", "DebuffFrame" } or {}) do
			for i = 1, 40 do
				local button = Get(Get(_G[name], "auraFrames"), i)
				if not button then break end
				if visible(button) and Get(Get(button, "buttonInfo"), "auraInstanceID") == instance then return button, nil, true end
			end
		end
		-- in a fight the game keeps most effects to itself, so it may well be there
		if instance or Try(C_Secrets and C_Secrets.ShouldSpellAuraBeSecret, t.id) == true then
			return _G.BuffFrame, L["Look for “%s” in here"]:format(spellName(t.id) or "")
		end
		return nil, L["You don't have this effect right now"], "missing"
	end,
}

-- Settings, menus and messages ---------------------------------------------------------------------

function locateMenu(word)
	local menu, step, state = locatePath("GameMenuFrame")
	if state ~= true then return menu, step, state end
	for i = 1, 30 do
		local button = Get(Get(menu, "buttons"), i)
		if not button then break end
		if visible(button) and Ask(button, "GetText") == _G[word] then return button, nil, true end
	end
	return nil, L["This is not on your screen"], "missing"
end

KINDS.m = { -- a button of the game menu, by the name of its text
	fields = { { "word", "word" } }, group = "frame",
	about = function(t) return clean(_G[t.word]), "gear" end,
	find = function(t) return locateMenu(t.word) end,
}

local SETTINGS = "SettingsPanel.Container.SettingsList.ScrollBox"

-- The setting a row of the options stands for. All the settings for the quality of the graphics share one tall row.
local function settingOf(row)
	local data = Get(row, "data") or row
	return Ask(row, "GetSetting") or Get(data, "setting") or Get(data, "cbSetting") or Get(data, "sliderSetting") or
		Get(data, "dropdownSetting") or Get(Get(data, "settings"), "graphicsQuality")
end

-- The rows of a page of the options: first the page itself. here: the page is what was pointed at.
local function optionsPage(category, here)
	local panel, step, state = locatePath("SettingsPanel")
	if state ~= true then return panel, step, state end
	if not category then return nil, L["You don't have this setting"], "missing" end
	local set = Ask(category, "GetCategorySet")
	if set ~= nil and set ~= Ask(Get(panel, "CategoryList"), "GetCategorySet") then
		for _, key in ipairs({ "GameTab", "AddOnsTab" }) do
			local tab = Get(panel, key)
			if visible(tab) and Get(tab, "categorySet") == set then return tab, L["Open this first"] end
		end
	end
	if Ask(panel, "GetCurrentCategory") ~= category or here then
		local region
		region, step, state = inList("SettingsPanel.CategoryList.ScrollBox", function(data)
			return Get(Get(data, "data") or data, "category") == category
		end)
		if here then return region, step, state end
		return region, step or L["Open this first"], state ~= true and state or nil
	end
	return panel, nil, true
end

local function categoryOf(variable)
	local setting = Try(Settings and Settings.GetSetting, variable)
	return setting and Get(Get(_G.SettingsPanel, "settings"), setting), setting
end

-- A setting of the game, by its variable. At "c": the page it is on; at "r": another row of that page, by its words.
-- part: one of the many in the row for the quality of the graphics
KINDS.o = {
	fields = { { "setting", "path" }, { "at", "word" }, { "part", "path" }, { "text", "text" } }, group = "frame",
	about = function(t)
		if t.at == "r" then return t.text, "gear" end
		local category, setting = categoryOf(t.setting)
		if t.part then
			local part, _, state = KINDS.o.find(t)
			return state == true and words(part) or nil, "gear"
		end
		return clean(Ask(t.at == "c" and category or setting, "GetName")), "gear"
	end,
	find = function(t)
		local category = categoryOf(t.setting)
		local region, step, state = optionsPage(category, t.at == "c")
		if state ~= true or t.at == "c" then return region, step, state end
		if t.at == "r" then return KINDS.f.find({ path = SETTINGS, row = t.text }) end
		region, step, state = inList(SETTINGS, function(row) return Ask(settingOf(row), "GetVariable") == t.setting end)
		if state ~= true or not t.part then return region, step, state end
		local part = resolve(t.part, region)
		if visible(part) then return part, nil, true end
		local tab = part and not visible(resolve(t.part:match("^[^.]+"), region)) and Get(region, t.part:find("^Raid") and "RaidTab" or "BaseTab")
		if visible(tab) then return tab, L["Open this first"] end
		return nil, L["This is not on your screen"], "missing"
	end,
}

KINDS.k = { -- a key binding
	fields = { { "action", "text" } }, group = "frame",
	about = function(t) return clean(Try(GetBindingName, t.action)), "key" end,
	find = function(t)
		local category = Try(Settings and Settings.GetCategory, Get(_G.Settings, "KEYBINDINGS_CATEGORY_ID"))
		local panel, step, state = optionsPage(category)
		if state ~= true then return panel, step, state end
		local section
		section, step, state = inList(SETTINGS, function(row)
			local list = Get(Get(row, "data") or row, "bindingsCategories")
			return list and Try(function()
				for _, entry in ipairs(list) do
					if entry[2] == t.action then return true end
				end
			end)
		end)
		if state ~= true then return section, step, state end
		for i = 1, 400 do
			local row = Get(Get(section, "Controls"), i)
			if not row then break end
			local index = Get(Get(Get(row, "initializer"), "data"), "bindingIndex")
			if visible(row) and index and Try(GetBinding, index) == t.action then return row, nil, true end
		end
		return Get(section, "Button") or section, L["Open this first"]
	end,
}

KINDS.w = { -- a button of a message in the middle of the screen
	fields = { { "which", "word" }, { "button", "number" } }, group = "frame",
	about = function(t) return words((KINDS.w.find(t))) end,
	find = function(t)
		for i = 1, 4 do
			local frame = _G["StaticPopup" .. i]
			if visible(frame) and Get(frame, "which") == t.which then
				local button = _G["StaticPopup" .. i .. "Button" .. t.button]
				return visible(button) and button or frame, nil, true
			end
		end
		return nil, L["This is not open on your screen"], "missing"
	end,
}

-- The entries of an open menu from top to bottom.
local function isEntry(frame)
	return type(Get(frame, "GetElementDescription")) == "function"
end
local function menuEntries(menu)
	local list = children(menu, isEntry, 5)
	local top = {}
	for _, entry in ipairs(list) do top[entry] = Ask(entry, "GetTop") or 0 end
	table.sort(list, function(a, b) return top[a] > top[b] end)
	return list
end

-- The menu that is open, the path of what it opened on, and the menus that have opened out of it.
local function openMenu()
	local menu = Try(function() return Menu.GetManager():GetOpenMenu() end)
	if not visible(menu) then return nil end
	local owner = Ask(menu, "GetOwnerRegion")
	return menu, owner and pathOf(owner) or nil, children(UIParent, function(frame)
		return frame ~= menu and Get(frame, "isMenuProxy") == true and visible(frame)
	end, 1)
end

KINDS.y = { -- an entry of a menu that opens on something else: that frame, then the entry; sub: in a menu that opened out of it
	fields = { { "path", "path" }, { "index", "number" }, { "count", "number" }, { "text", "text" }, { "sub", "number" } }, group = "frame",
	about = function(t) return t.text ~= "" and t.text or nil end,
	find = function(t)
		local menu, path, others = openMenu()
		if menu and path == t.path then
			local lists = { menuEntries(menu) }
			for _, other in ipairs(others) do lists[#lists + 1] = menuEntries(other) end
			for _, list in ipairs(lists) do
				for _, entry in ipairs(list) do
					if words(entry) == t.text then return entry, nil, true end
				end
			end
			-- another language: the same place, if the menu is as long as the friend's
			for i, list in ipairs(lists) do
				if (i > 1) == (t.sub ~= nil) and #list == t.count and list[t.index] then return list[t.index], nil, true end
			end
			return menu, L["Look for “%s” in here"]:format(t.text)
		end
		local owner, step, state = locatePath(t.path)
		return owner, step or L["Open the menu here with a click or right-click"], state ~= true and state or nil
	end,
}

-- Rows of lists and everything else ----------------------------------------------------------------

KINDS.l = {
	fields = { { "list", "word" }, { "id", "number" } }, group = "frame",
	about = function(t)
		local list = Game.LISTS[t.list]
		if list and list.about then return Try(list.about, t.id) end
	end,
	find = function(t)
		local list = Game.LISTS[t.list]
		if not list then return nil, L["Your version of Voilà doesn't know this yet"], "missing" end
		-- at the edge of the screen, as long as it is followed; a recipe for a thing one has already stands there with a minus
		local tracker = list.tracker and _G[list.tracker]
		local block = tracker and (Ask(tracker, "GetExistingBlock", t.id) or Ask(tracker, "GetExistingBlock", -t.id))
		if visible(block) then return block, nil, true end
		if t.list == "mount" then
			local button, step, state = onBars("m" .. t.id, function(kind, id) return kind == "summonmount" and id == t.id end)
			if button then return button, step, state end
		elseif t.list == "recipe" then
			-- the right profession first
			local info = Try(C_TradeSkillUI and C_TradeSkillUI.GetProfessionInfoByRecipeID, t.id)
			local line = Get(info, "parentProfessionID") or Get(info, "professionID")
			local page = resolve("ProfessionsFrame.CraftingPage")
			for i = 1, visible(_G.ProfessionsFrame) and 8 or 0 do
				local tab = Get(Get(ProfessionsFrame, "rightProfessionTabs"), i)
				if visible(tab) and Get(tab, "skillLine") == line then
					if not visible(page) or Ask(Get(tab, "SelectedTexture"), "IsShown") == false then return tab, L["Open this first"] end
				end
			end
		end
		local row, step, state = inList(list.box, function(data) return list.id(data) == t.id end, (KINDS.l.about(t)))
		if state == "missing" and list.above then
			local above, id = list.above(t.id)
			if id then
				local upper, way, found = KINDS.l.find({ list = above, id = id })
				if found == true then return upper, L["Open this first"] end
				if found ~= "missing" then return upper, way, found end
			end
		end
		return row, step, state
	end,
}

KINDS.c = { -- a card or a part of it: a frame that goes by what it shows
	fields = { { "card", "word" }, { "id", "number" }, { "part", "path" } }, group = "frame",
	about = function(t)
		local card = Game.CARDS[t.card]
		if not card then return nil end
		local name, icon = Try(card.about, t.id)
		local frame = t.part and cardOf(card, t.id)
		local part = frame and resolve(t.part, frame)
		part = part and words(part)
		return name and part and name .. ": " .. part or name or part, icon
	end,
	find = function(t)
		local card = Game.CARDS[t.card]
		if not card then return nil, L["Your version of Voilà doesn't know this yet"], "missing" end
		if card.window then
			local window, step, state = locatePath(card.window)
			if state ~= true then return window, step, state end
		end
		local frame = cardOf(card, t.id)
		if frame then
			local part = t.part and resolve(t.part, frame)
			return visible(part) and part or frame, nil, true
		end
		local button, onward = Try(card.turn, t.id)
		if visible(button) then return button, onward and L["Next page"] or L["Previous page"] end
		if t.card == "zone" then return KINDS.p.find({ map = t.id, x = 5000, y = 5000 }) end -- the way to that map
		return nil, card.none or L["This is not open on your screen"], "missing"
	end,
}

KINDS.j = { -- the page of one profession
	fields = { { "line", "number" } }, group = "frame",
	about = function(t) return Get(Try(C_SkillInfo and C_SkillInfo.GetSkillLineInfoByID, t.line), "name") end,
	find = function(t)
		local window, step, state = locatePath("ProfessionsFrame")
		if state ~= true then return window, step, state end
		for i = 1, 8 do
			local tab = Get(Get(window, "rightProfessionTabs"), i)
			if visible(tab) and Get(tab, "skillLine") == t.line then return tab, nil, true end
		end
		return nil, L["You don't have this profession"], "missing"
	end,
}

-- In a trade everybody has the own half on the left. What the partner points at lies on the other side here.
local MIRRORED = { { "^TradePlayerItem", "TradeRecipientItem" }, { "^TradeRecipientItem", "TradePlayerItem" },
	{ "^TradePlayerInputMoneyFrame.*", "TradeRecipientMoneyFrame" }, { "^TradeRecipientMoneyFrame.*", "TradePlayerInputMoneyFrame" } }
local function mirrored(path)
	for _, pair in ipairs(MIRRORED) do
		if path:find(pair[1]) then return (path:gsub(pair[1], pair[2])) end
	end
	return path
end

KINDS.f = { -- a frame by its path; x, y: a place on a large one, in thousandths; row: the words on a row of a list
	fields = { { "path", "path" }, { "window", "path" }, { "x", "number" }, { "y", "number" }, { "row", "text" } }, group = "frame",
	about = function(t)
		local icon
		for _, entry in ipairs(Game.PICTURES) do
			if t.path:find(entry[1], 1, true) == 1 then icon = entry[3] and entry[2] or V.UI.ICONS[entry[2]] break end
		end
		if t.row then return t.row, icon end
		local frame = resolve(t.path)
		if not frame then return nil, icon end
		local command = Get(frame, "commandName") -- a place on a bar: "Action Button 5", whatever lies on it
		return type(command) == "string" and command:find("BUTTON%d") and clean(Try(GetBindingName, command)) or words(frame)
			or clean(Ask(resolve(t.path .. ".TitleContainer.TitleText"), "GetText")), icon
	end,
	find = function(t)
		local partner = t.from and t.path:find("^Trade") and t.from == V.Link:UnitName("NPC")
		local frame, step, state = locatePath(partner and mirrored(t.path) or t.path, t.window)
		if state ~= true then return frame, step, state end
		if t.row then
			local function fits(entry) return visible(entry) and words(entry) == t.row end
			local row = Ask(frame, "FindFrameByPredicate", fits) or children(frame, fits, 3)[1]
			if visible(row) then return row, nil, true end
			return frame, L["Look for “%s” in here"]:format(t.row)
		end
		if t.x and t.y then return spot(frame, t.x / 1000, t.y / 1000, 40), nil, true end
		return frame, nil, true
	end,
}

-- For the line -------------------------------------------------------------------------------------

local READ = {
	number = function(text)
		return text:find("^%d+$") and #text <= 10 and tonumber(text) or nil
	end,
	word = function(text) return isKey(text) and #text <= 60 and text or nil end,
	path = function(text) return text:find("^[%w_.#]+$") and #text <= 130 and text or nil end,
	text = function(text)
		text = text:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end)
		return V.Plain(text, 80)
	end,
}

function Targets:Pack(t)
	local parts = { t.k }
	for i, field in ipairs(KINDS[t.k].fields) do
		local value = t[field[1]]
		if value == nil then value = "" end
		parts[i + 1] = tostring(value):gsub("[%%:%c]", function(sign) return ("%%%02x"):format(sign:byte()) end)
	end
	while parts[#parts] == "" do parts[#parts] = nil end
	return table.concat(parts, ":")
end

-- The first field is what the target stands for, so it has to be there; the others may be missing, but never wrong.
function Targets:Unpack(text)
	if type(text) ~= "string" or #text > 220 then return nil end
	local parts = { strsplit(":", text) }
	local kind = KINDS[parts[1]]
	if not kind or #parts > #kind.fields + 1 then return nil end
	local t = { k = parts[1] }
	for i, field in ipairs(kind.fields) do
		local part = parts[i + 1]
		if part and part ~= "" then
			local value = READ[field[2]](part)
			if value == nil then return nil end
			t[field[1]] = value
		elseif i == 1 then
			return nil
		end
	end
	if t.k == "p" and not (t.x and t.y and t.x <= 10000 and t.y <= 10000) or t.k == "f" and ((t.x or 0) > 1000 or (t.y or 0) > 1000)
		or t.k == "y" and not (t.index and t.count and t.text) or t.k == "w" and not t.button or (t.k == "l" or t.k == "c") and not t.id
		or t.k == "o" and t.at == "r" and not t.text
		or t.k == "e" and not tContains(Game.SLOTS, t.slot) and t.slot ~= "Ammo"
		or t.k == "m" and not tContains(Game.MENU, t.word) then
		return nil
	end
	return t
end

-- For a report: the same without words, which could be somebody's name.
function Targets:Nameless(packed)
	local t = self:Unpack(packed)
	if not t then return "?" end
	local bare = {}
	for key, value in pairs(t) do bare[key] = value end
	for _, field in ipairs(KINDS[t.k].fields) do
		if field[2] == "text" and bare[field[1]] then bare[field[1]] = "*" end
	end
	return self:Pack(bare), t
end

function Targets:Same(a, b)
	if a.k ~= b.k then return false end
	local same = KINDS[a.k].same
	if same then return same(a, b) end
	return self:Pack(a) == self:Pack(b)
end

function Targets:Group(t)
	if t.own then return "here" end
	local group = KINDS[t.k].group
	if group == "item" and t.id then
		local wear = Try(C_Item and C_Item.IsEquippableItem, t.id)
		return wear == true and "gear" or wear == false and "goods" or group
	end
	return group
end

function Targets:Describe(t)
	local name, icon = Try(KINDS[t.k].about, t)
	return name, icon
end

function Targets:Locate(t)
	local region, step, state = Try(KINDS[t.k].find, t)
	if region and (state == true or state == "done") then
		if not Ask(region, "GetScaledRect") then return nil, L["This is not on your screen"], "missing" end -- shown, but nowhere
		local clip, scroll = outside(region)
		if clip then return clip, scroll end
		return region, step, state
	end
	-- Another addon may show the same thing in a window of its own: then it lights up once the mouse is on it.
	local under, frame = self:Under()
	if under and frame and self:Same(under, t) then return frame, nil, true end
	if not region and not step then return nil, L["This can't be shown here"], "missing" end
	return region, step, state
end

-- Only where the place itself shows right now (for the sheets of the notes).
function Targets:Place(t)
	quick = true
	local region, _, state = Try(KINDS[t.k].find, t)
	quick = nil
	if region and (state == true or state == "done") and Ask(region, "GetScaledRect") and not outside(region) then return region end
end

-- Whether the frame of a path shows.
function Targets:Shows(path)
	return visible(resolve(path))
end

-- What is under the mouse --------------------------------------------------------------------------
-- Each rule looks at one frame, from the mouse outward, and says what it stands for. The first answer counts. A rule may
-- also return the frame to light up, if not the one it looked at.

local RULES = {}
local function rule(fn) RULES[#RULES + 1] = fn end

local function item(id, at)
	return type(id) == "number" and id > 0 and { k = "i", id = id, at = at } or nil
end
local function spell(id, at)
	return type(id) == "number" and id > 0 and { k = "s", id = id, at = at } or nil
end

rule(function(frame) return Get(frame, "voilaTarget") end) -- a cell of the mirror

-- What hangs in these is not what they are there for.
local BUTTONS = { MerchantBuyBackItemItemButton = true }
for _, bag in pairs(Game.BAGS) do BUTTONS[bag.button] = true end
rule(function(frame)
	local name = Ask(frame, "GetName")
	return name and BUTTONS[name] and { k = "f", path = name } or nil
end)

rule(function(frame) -- action bars
	local kind, id = content(frame)
	if kind == "flyout" then return { k = "g", id = id, at = "a" } end
	if kind == "summonmount" and id < 2 ^ 24 then return { k = "l", list = "mount", id = id } end -- beyond: any of the favourites
	return kind == "spell" and spell(id, "a") or kind == "item" and item(id, "a") or nil
end)

rule(function(frame) -- spellbook
	local info = Get(frame, "spellBookItemInfo")
	local flyout = Get(info, "itemType") == FLYOUT and Get(info, "actionID")
	return flyout and { k = "g", id = flyout, at = "b" } or spell(Get(info, "spellID"), "b"), Get(frame, "Button") or frame
end)

rule(function(frame) -- the spells that come with a profession
	local offset, number = Get(Ask(frame, "GetParent"), "spellOffset"), Ask(frame, "GetID")
	if not offset or not number or number == 0 then return nil end
	return spell(Get(Try(C_SpellBook.GetSpellBookItemInfo, offset + number, Enum.SpellBookSpellBank.Player), "spellID"), "b")
end)

rule(function(frame, focus) -- cards
	for name, card in pairs(Game.CARDS) do
		local id = Try(card.id, frame)
		if type(id) == "number" and id > 0 then
			local part, base = pathOf(focus, frame)
			-- of a roll for loot only the buttons are parts: need, greed, pass; all the rest is the thing itself
			if name == "roll" and not (part and part:find("Button$")) then return item(id, "l") end
			return { k = "c", card = name, id = id, part = part ~= "" and part or nil }, base
		end
	end
end)

rule(function(frame) -- talents and the legacy trees
	local node = Ask(frame, "GetNodeID")
	if type(node) ~= "number" or node <= 0 then return nil end
	local panel = Ask(frame, "GetTalentFrame")
	return { k = "t", node = node, spell = Ask(frame, "GetSpellID"),
		tree = panel and panel == resolve(LEGACY) and Ask(panel, "GetTalentTreeID") or nil }
end)

rule(function(frame) -- bank
	local bag, slot = Ask(frame, "GetBankTabID"), Ask(frame, "GetContainerSlotID")
	return bag and slot and item(Try(C_Container.GetContainerItemID, bag, slot), "k")
end)

rule(function(frame) -- the guild bank
	local column = visible(_G.GuildBankFrame) and Ask(frame, "GetParent")
	if not (column and Get(column, "Buttons") and Ask(column, "GetParent") == GuildBankFrame) then return nil end
	return item(itemOf(Try(GetGuildBankItemLink, Try(GetCurrentGuildBankTab), Ask(frame, "GetID"))), "g")
end)

rule(function(frame) -- a trade
	local side, slot = (Ask(frame, "GetName") or ""):match("^Trade(%a-)Item(%d)")
	return side and item(itemOf(Try(side == "Player" and GetTradePlayerItemLink or GetTradeTargetItemLink, tonumber(slot))), "r")
end)

rule(function(frame) -- bags, merchants
	local context = Get(frame, "buttonContext")
	if context == "ButtonContext_MerchantItemButton" then
		local buyback = Get(_G.MerchantFrame, "selectedTab") == 2
		return item(Try(buyback and C_MerchantFrame.GetBuybackItemID or GetMerchantItemID, Ask(frame, "GetID")), not buyback and "m" or nil)
	elseif context == "ButtonContext_ContainerFrameItemButton" or context == "ButtonContext_ItemButton" then -- the second one since 1.60.2
		return item(Try(C_Container.GetContainerItemID, Ask(frame, "GetBagID"), Ask(frame, "GetID")), "b")
	end
end)

rule(function(frame) -- loot
	local slot = Get(frame, "GetItemSlotType") and Ask(frame, "GetSlotIndex")
	if slot then return item(itemOf(Try(GetLootSlotLink, slot)), "l") end
end)

rule(function(frame) return item(rewardOf(frame), "q") end) -- rewards of a quest

rule(function(frame) -- gear, one's own and that of somebody inspected
	local name = Ask(frame, "GetName")
	local slot = name and name:match("^Character(%a+%d?)Slot$")
	if slot and (slot == "Ammo" or tContains(Game.SLOTS, slot)) then return { k = "e", slot = slot } end
	if name and name:find("^Inspect%a+%d?Slot$") then
		return item(itemOf(Try(GetInventoryItemLink, Get(_G.InspectFrame, "unit"), Ask(frame, "GetID"))))
	end
end)

rule(function(frame) return item(auctionItem(frame), "h") end)

rule(function(frame) -- what is followed at the edge of the screen
	local module, id = Get(frame, "parentModule"), Get(frame, "id")
	if not module or type(id) ~= "number" then return nil end
	for _, name in ipairs(TRACKERS) do
		if module == _G[name] then return { k = "q", id = id, at = "t" } end
	end
	for name, list in pairs(Game.LISTS) do
		if list.tracker and module == _G[list.tracker] then return { k = "l", list = name, id = math.abs(id) } end
	end
end)

rule(function(frame) -- the quest log, and quests in the window of the character who gives them
	local parent = Ask(frame, "GetParent")
	if Get(frame, "isActive") ~= nil and parent and parent == _G.QuestFrameGreetingPanel then
		local id = Targets.GreetingQuest(frame)
		return id and { k = "q", id = id, at = "g" }
	end
	if not parent or parent ~= Get(_G.QuestScrollFrame, "Contents") then return nil end
	local id = Get(frame, "questID")
	return type(id) == "number" and id > 0 and { k = "q", id = id, at = "l" }
end)

rule(function(frame) -- maps: pins, then the place itself
	local map = Get(frame, "owningMap") or frame == Get(_G.WorldMapFrame, "ScrollContainer") and WorldMapFrame
		or frame == Get(_G.BattlefieldMapFrame, "ScrollContainer") and BattlefieldMapFrame
	if not map then return nil end
	-- on the map of the world the place counts, whatever is there: a flight master, a quest nobody has taken yet
	local node = Get(Get(frame, "taxiNodeData"), "nodeID")
	if type(node) == "number" then return { k = "x", id = node } end
	local id, canvas = Ask(map, "GetMapID"), Ask(map, "GetCanvas")
	local x, y = Ask(map, "GetNormalizedCursorPosition")
	if not (id and canvas and x and y) or Ask(Get(map, "ScrollContainer"), "IsMouseOver") ~= true then return nil end
	return { k = "p", map = id, x = math.floor(x * 10000 + 0.5), y = math.floor(y * 10000 + 0.5) }, spot(canvas, x, y, 34)
end)

-- The place on the map that lies under the mouse on the small map, which shows what is around the player.
local function aroundMe()
	local map = C_Map.GetBestMapForUnit("player")
	local at = map and C_Map.GetPlayerMapPosition(map, "player")
	if not at then return nil end
	local x, y = at:GetXY()
	local width, height = C_Map.GetMapWorldSize(map)
	local right, down = mouseOn(Minimap)
	local yards = 2 * C_Minimap.GetViewRadius()
	local east, north = (right - 0.5) * yards, (0.5 - down) * yards
	if GetCVarBool("rotateMinimap") then -- up is where the player looks
		local sin, cos = math.sin(GetPlayerFacing()), math.cos(GetPlayerFacing())
		east, north = east * cos - north * sin, east * sin + north * cos
	end
	x, y = x + east / width, y - north / height
	if x < 0 or x > 1 or y < 0 or y > 1 then return nil end
	return { k = "p", map = map, x = math.floor(x * 10000 + 0.5), y = math.floor(y * 10000 + 0.5) }, spot(Minimap, right, down, 34)
end

rule(function(frame) -- the small map: that place, or the map as a whole where the game does not say where the player is
	if frame ~= _G.Minimap then return nil end
	local target, region = Try(aroundMe)
	return target or { k = "f", path = "Minimap" }, region
end)

rule(function(frame) -- the older flight map
	local slot = (Ask(frame, "GetName") or ""):match("^TaxiButton(%d+)$")
	for _, node in ipairs(slot and Try(C_TaxiMap.GetAllTaxiNodes, Try(GetTaxiMapID)) or {}) do
		if Get(node, "slotIndex") == tonumber(slot) then return { k = "x", id = Get(node, "nodeID") } end
	end
end)

local function unitTarget(unit)
	if Try(UnitExists, unit) ~= true then return nil end
	if Try(UnitIsPlayer, unit) == true then
		local name = V.Link:UnitName(unit)
		return name and { k = "u", name = name }
	end
	local id = npcOf(unit)
	return id and { k = "n", id = id }
end

rule(function(frame) -- characters: only the frames that stand for one, not every bar that belongs to one
	local unit = Ask(frame, "GetAttribute", "unit") or Get(frame, "displayedUnit") or Get(frame, "unitToken")
	return type(unit) == "string" and unitTarget(unit)
end)

rule(function(frame) -- one's own effects
	local instance = Get(Get(frame, "buttonInfo"), "auraInstanceID")
	local id = instance and Get(Try(C_UnitAuras.GetAuraDataByAuraInstanceID, "player", instance), "spellId")
	if id then return { k = "b", id = id } end
	-- in a fight the game does not say which one it is: then the whole bar
	local bar = instance and Ask(Ask(frame, "GetParent"), "GetParent")
	local name = bar ~= UIParent and Ask(bar, "GetName") -- the large warning in the middle of the screen lies on no bar
	if isKey(name) then return { k = "f", path = name }, bar end
end)

-- The list a row belongs to.
local function boxOf(row)
	local frame = Ask(row, "GetParent")
	for _ = 1, 4 do
		if not frame then return nil end
		if Get(frame, "FindFrameByPredicate") then return frame end
		frame = Ask(frame, "GetParent")
	end
end

rule(function(frame, focus) -- rows of the options, key bindings, pages of the options
	local index = Get(Get(Get(frame, "initializer"), "data"), "bindingIndex")
	if index then
		local action = Try(GetBinding, index)
		return action and { k = "k", action = action }
	end
	local row = Ask(frame, "GetElementData")
	if not row or not visible(_G.SettingsPanel) then return nil end
	local variable = Ask(settingOf(row), "GetVariable")
	if type(variable) == "string" and READ.path(variable) then
		local inner = Get(Get(row, "data"), "settings") and pathOf(focus, frame) or ""
		local part = inner:match("^[^.]+%.[^.]+") or inner:match("^[^.]+")
		return { k = "o", setting = variable, part = part }, part and resolve(part, frame) or frame
	end
	local category, at, text = Get(Get(row, "data") or plain(row), "category"), "c", nil
	if not category and boxOf(frame) == resolve(SETTINGS) then -- a heading, or a row that is only a button
		category, at, text = Ask(SettingsPanel, "GetCurrentCategory"), "r", words(frame)
	end
	return category and (at == "c" or text) and Try(function() -- a page has no name of its own: one of its settings stands for it
		for setting, on in pairs(SettingsPanel.settings) do
			local name = on == category and setting:GetVariable()
			if name and READ.path(name) then return { k = "o", setting = name, at = at, text = text } end
		end
	end)
end)

rule(function(frame) -- the trainer
	local box = resolve("ClassTrainerFrame.ScrollBox")
	local index = visible(box) and Get(plain(Ask(frame, "GetElementData")), "skillIndex")
	local info = index and Try(C_TooltipInfo and C_TooltipInfo.GetTrainerService, index)
	return info and spell(Get(info, "id"), "t")
end)

rule(function(frame) -- rows of lists: by their number where one is known, else by their words
	local data = plain(Ask(frame, "GetElementData"))
	local box = data and boxOf(frame)
	if not box then return nil end
	for name, list in pairs(Game.LISTS) do
		if box == resolve(list.box) then
			local id = list.id(data)
			if type(id) == "number" and id > 0 then return { k = "l", list = name, id = id } end
		end
	end
	local quest = Get(Get(data, "info"), "questID")
	if type(quest) == "number" and visible(_G.GossipFrame) then return { k = "q", id = quest, at = "g" } end
	local path, base = pathOf(box)
	local row = words(frame)
	if path and base == box and row and #path <= 100 then return { k = "f", path = path, row = row } end
end)

rule(function(frame) -- a profession
	local line = Get(frame, "skillLine")
	if type(line) == "number" and line > 0 and Ask(frame, "GetParent") == _G.ProfessionsFrame then return { k = "j", line = line } end
end)

rule(function(frame) -- the game menu
	if Ask(frame, "GetParent") ~= _G.GameMenuFrame then return nil end
	local text = Ask(frame, "GetText")
	for _, word in ipairs(text and Game.MENU or {}) do
		if _G[word] == text then return { k = "m", word = word } end
	end
end)

rule(function(frame) -- messages
	local number, button = (Ask(frame, "GetName") or ""):match("^StaticPopup(%d)Button(%d)$")
	local which = number and Get(_G["StaticPopup" .. number], "which")
	return isKey(which) and { k = "w", which = which, button = tonumber(button) } or nil
end)

rule(function(frame) -- menus
	if not isEntry(frame) then return nil end
	local menu = frame
	for _ = 1, 6 do
		menu = Ask(menu, "GetParent")
		if not menu or Get(menu, "isMenuProxy") then break end
	end
	local first, path = openMenu()
	local text = words(frame)
	if not (path and text) or #path > 100 then return nil end
	local list = menuEntries(menu)
	for i, entry in ipairs(list) do
		if entry == frame then return { k = "y", path = path, index = i, count = #list, text = text, sub = menu ~= first and 1 or nil } end
	end
end)

rule(function(frame, focus) -- anything else that carries a number: toys, spells in flyouts
	if frame ~= focus and Ask(focus, "IsObjectType", "Button") then return nil end -- but not "Buy" in a window about a thing
	local id = Get(frame, "itemID")
	if type(id) == "number" and id > 0 then return item(id, visible(_G.ToyBox) and "y" or nil) end
	return spell(Get(frame, "spellID"))
end)

-- What the game's tooltip shows for the frame under the mouse: covers windows and addons without a rule of their own.
local function byTooltip(focus)
	local link = Ask(focus, "GetItemLink")
	if link then return item(itemOf(link)), focus end
	if not visible(_G.GameTooltip) then return nil end
	local owner = Ask(GameTooltip, "GetOwner")
	if not owner or owner ~= focus and owner ~= Ask(focus, "GetParent") then return nil end
	local data, types = Ask(GameTooltip, "GetPrimaryTooltipData"), Enum and Enum.TooltipDataType or {}
	local kind, id = Get(data, "type"), Get(data, "id")
	if kind == types.Item then return item(id), focus end
	if kind == types.Spell then return spell(id), focus end
end

local function byPath(focus)
	local path, base = pathOf(focus)
	-- what lies in a list that scrolls goes by its words: the friend's list is another one
	local around = base ~= focus and Ask(base, "GetParent")
	local list = around and (Get(base, "FindFrameByPredicate") and base
		or (Get(around, "FindFrameByPredicate") or Ask(around, "GetScrollChild") == base) and around)
	local row, lit
	if list then
		local frame = focus
		for _ = 1, 16 do
			if not frame or frame == base then break end
			local text = words(frame)
			if text then row, lit = text, frame end
			frame = Ask(frame, "GetParent")
		end
		path, base = pathOf(list)
	end
	if not path or #path > 130 or base == UIParent or base == WorldFrame then return nil end
	local target = { k = "f", path = path, row = row }
	-- a window that is only loaded when it opens has to be named, or the friend could not be led to it
	local first = path:match("^[^.]+")
	local frame = base
	for _ = 1, 16 do
		if not frame or target.window then break end
		local name = Ask(frame, "GetName")
		if isKey(name) and name ~= first and Game.DOORS[name] then target.window = name end
		frame = Ask(frame, "GetParent")
	end
	-- spells and talents share a window that no button opens as such: the page that shows says which one is meant
	local page
	for name in pairs(not target.window and not Game.DOORS[first] and Game.DOORS or {}) do
		if path:find(name, 1, true) == 1 then -- it lies on one of the pages: that says it
			page = nil
			break
		end
		if name:find(first .. ".", 1, true) == 1 and visible(resolve(name)) then page = name end
	end
	target.window = target.window or page
	if list then return target, lit or base end
	-- on something large the very place counts
	local _, _, w, h = V.Glow.Rect(base)
	if w and (w > 150 or h > 60) then
		local x, y = mouseOn(base)
		if x then
			target.x, target.y = math.floor(x * 1000 + 0.5), math.floor(y * 1000 + 0.5)
			return target, spot(base, x, y, 40)
		end
	end
	return target, base
end

-- Where the player stands: what counts when somebody points into the world and there is nobody there.
local function here()
	local map = Try(C_Map and C_Map.GetBestMapForUnit, "player")
	local x, y = Ask(map and Try(C_Map.GetPlayerMapPosition, map, "player"), "GetXY")
	if not x or not y or x <= 0 and y <= 0 then return nil end
	return { k = "p", own = true, map = map, x = math.floor(x * 10000 + 0.5), y = math.floor(y * 10000 + 0.5) }
end

-- Whether a target is short enough to travel.
local function fits(target)
	return type(target) == "table" and target.k ~= nil and #Targets:Pack(target) <= 200
end

function Targets:Of(focus)
	local frame = focus
	for _ = 1, 14 do
		if not frame or frame == UIParent or frame == WorldFrame or not allowed(frame) then break end
		for _, fn in ipairs(RULES) do
			local target, region = Try(fn, frame, focus)
			if fits(target) then return target, region or frame end
		end
		frame = Ask(frame, "GetParent")
	end
	local target, region = byTooltip(focus)
	if target then return target, region end
	target, region = byPath(focus)
	if fits(target) then return target, region end
end

-- One of the frames the addon lays over the screen while pointing, or a light.
local function overlay(frame)
	for _ = 1, 6 do
		if not frame then return false end
		if Get(frame, "voilaIgnore") then return true end
		frame = Ask(frame, "GetParent")
	end
	return false
end

-- Third result: the lowest frame of the addon itself where nothing else was found. Fourth: a frame nothing is known about.
function Targets:Under()
	local other, own, shut = nil, nil, false
	for _, focus in ipairs(Try(GetMouseFoci) or {}) do
		if overlay(focus) then
			own = focus
		elseif focus ~= WorldFrame and not allowed(focus) then
			shut = true -- a window the game closes to addons
		elseif focus ~= WorldFrame then
			other = other or focus
			local target, region = self:Of(focus)
			if target then return target, region end
		end
	end
	if other then return nil, nil, nil, other end
	local target = unitTarget("mouseover")
	if target then return target, unitFrame(function(unit) return Try(UnitIsUnit, unit, "mouseover") == true end) end
	if shut or Try(UnitExists, "mouseover") == true then return nil end -- there is something, but the game does not say what
	return here(), nil, own
end

-- The words the game shows for the frame under the mouse, for friends whose game has no words for it.
function Targets:Words(t)
	local name, icon = self:Describe(t)
	if not name and visible(_G.GameTooltip) then name = clean(Ask(_G.GameTooltipTextLeft1, "GetText")) end
	if not name and t.k == "n" then name = clean((Try(UnitName, "mouseover"))) end
	return name, icon
end
