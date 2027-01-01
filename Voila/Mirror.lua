local _, V = ...
local L = V.L
local Ask, Get, Try = V.Ask, V.Get, V.Try
local UI, Link, Phrases, Targets, Point, Game = V.UI, V.Link, V.Phrases, V.Targets, V.Point, V.Game

-- The mirror: with a friend's permission the helper sees what lies on their action bars and in their bags, what they wear,
-- know and have to do, and points at it there. No gold, no names of other people, nothing from chat or mail, and nothing in
-- it can be moved or used: it is a picture.

local Mirror = {}
V.Mirror = Mirror

local SECTIONS = { "bars", "bags", "gear", "spells", "talents", "quests" }
local LINE = { bars = "Mb", bags = "Mi", gear = "Mg", spells = "Ms", talents = "Mt", quests = "Mq" } -- names for the way
local STAYS = 150 -- seconds the view lasts without a sign that the helper still looks
local AGAIN = 60  -- seconds between two such signs
local FIRST = 20  -- seconds until the first one: until then everything is there, if nothing got lost
local MOST = 400  -- cells of a section; more than any character has

-- What is shown --------------------------------------------------------------------------------------
-- Each section is read into a plain list of numbers and short texts.

local READ = {}

-- A button of an action bar: s or i and a number, x for something else, and behind a colon the key on it.
local function button(frame)
	local kind, id = Targets.Content(frame)
	local key = V.Plain(Ask(Get(frame, "HotKey"), "GetText"), 8)
	if key == RANGE_INDICATOR then key = "" end
	return (kind == "spell" and "s" .. id or kind == "item" and "i" .. id or kind and "x" or "") .. (key ~= "" and ":" .. key or "")
end

-- { { name, button, ... }, ... }; "-": this one does not show. Last one with the name "-": the spells that lie only where
-- nothing shows right now, on another page or in the bar of another stance.
function READ.bars()
	local list, seen = {}, {}
	local function add(name, count, at)
		local bar, last = { name }, 0
		for i = 1, count do
			local frame = at(i)
			if not frame then break end
			local shows = Ask(frame, "IsVisible") == true
			bar[i + 1] = shows and button(frame) or "-"
			if shows then last, seen[bar[i + 1]:match("^s%d+") or ""] = i, true end
		end
		for i = #bar, last + 2, -1 do bar[i] = nil end
		if last > 0 then list[#list + 1] = bar end
	end
	for _, bar in ipairs(Game.BARS) do add(bar[1], bar[2], function(i) return _G[bar[1] .. i] end) end
	local pad = Get(Get(_G.GamepadMainActionBarFrame, "PageUnit"), "actionBars")
	for _, name in ipairs(Game.PADBARS) do
		local buttons = Get(Get(pad, name), "actionButtons")
		add("GamepadMainActionBarFrame.PageUnit.actionBars." .. name .. ".actionButtons#", 8, function(i) return Get(buttons, i) end)
	end
	local hidden = { "-" }
	for slot = 1, 180 do
		local kind, id = Targets.Held(slot)
		if kind == "spell" and id and not seen["s" .. id] then hidden[#hidden + 1], seen["s" .. id] = id, true end
	end
	if hidden[2] then list[#list + 1] = hidden end
	return list
end

function READ.bags() -- { { size, "item" or "item*count" or "", ... }, ... }
	local list = {}
	for bag = 0, 5 do
		local size = Try(C_Container and C_Container.GetContainerNumSlots, bag) or 0
		local entry, last = { size }, 1
		for slot = 1, size do
			local info = Try(C_Container.GetContainerItemInfo, bag, slot)
			local id, count = Get(info, "itemID"), Get(info, "stackCount") or 1
			entry[slot + 1] = id and (count > 1 and id .. "*" .. count or tostring(id)) or ""
			if id then last = slot + 1 end
		end
		for i = #entry, last + 1, -1 do entry[i] = nil end
		if size > 0 then list[#list + 1] = entry end
	end
	return list
end

function READ.gear() -- the items of the slots 0 to 19
	local list = {}
	for slot = 0, 19 do list[slot + 1] = Try(GetInventoryItemID, "player", slot) or 0 end
	return list
end

function READ.spells() -- numbers, in the order of the spellbook, without passive ones
	return Try(function()
		local list, bank = {}, Enum.SpellBookSpellBank.Player
		for i = 1, C_SpellBook.GetNumSpellBookSkillLines() do
			local line = C_SpellBook.GetSpellBookSkillLineInfo(i)
			for slot = line.itemIndexOffset + 1, line.itemIndexOffset + line.numSpellBookItems do
				local info = C_SpellBook.GetSpellBookItemInfo(slot, bank)
				local id = Get(info, "spellID")
				if id and info.itemType == Enum.SpellBookItemType.Spell and not info.isPassive and #list < 200 then list[#list + 1] = id end
			end
		end
		return list
	end) or {}
end

function READ.talents() -- number, x, y, rank, highest rank, spell; again and again
	local list = {}
	for _, node in ipairs(Targets.Talents()) do
		for _, value in ipairs({ node.id, math.floor(node.x / 10), math.floor(node.y / 10), node.rank, node.max, node.spell }) do
			list[#list + 1] = value
		end
	end
	return list
end

function READ.quests() -- { { number, 1 when it is complete, title }, ... }
	local list = {}
	for i = 1, Try(C_QuestLog and C_QuestLog.GetNumQuestLogEntries) or 0 do
		local info = Try(C_QuestLog.GetInfo, i)
		local id = Get(info, "questID")
		if id and id > 0 and Get(info, "isHeader") == false and Get(info, "isHidden") ~= true and #list < 50 then
			list[#list + 1] = { id, Try(C_QuestLog.IsComplete, id) == true and 1 or 0, V.Plain(Get(info, "title"), 50) }
		end
	end
	return list
end
Mirror.READ = READ

-- Showing it ------------------------------------------------------------------------------------------

local watchers = {} -- [person] = { till = until when, sent, ids = { [section] = the text that went out last, and its number } }

-- Reads everything again and sends what has changed: one section in each picture, so nobody feels it.
local function refresh(at)
	if not next(watchers) or InCombatLockdown() then return end -- after the fight (below)
	if not UIParent:IsVisible() then return V:Soon("mirror", 3, refresh) end -- with the whole screen hidden no bar shows
	at = at or 1
	local section = SECTIONS[at]
	local text = Link.Pack(READ[section]())
	for person, watcher in pairs(text and watchers or {}) do
		if text ~= watcher.sent[section] then
			if watcher.sent[section] and Link:Waits(person, LINE[section]) then -- the last one first, or none would ever get there
				V:Soon("mirror", 3, refresh)
			else
				watcher.sent[section] = text
				watcher.ids[section] = Link:SendTable(person, LINE[section], text)
			end
		end
	end
	if SECTIONS[at + 1] then C_Timer.After(0, function() refresh(at + 1) end) end
end

-- Whatever it is that happens, all of it is read: what changed without a word of the game goes along then.
for _, event in ipairs({ "ACTIONBAR_SLOT_CHANGED", "ACTIONBAR_PAGE_CHANGED", "UPDATE_BONUS_ACTIONBAR", "UPDATE_BINDINGS", "BAG_UPDATE_DELAYED",
	"PLAYER_EQUIPMENT_CHANGED", "SPELLS_CHANGED", "TRAIT_CONFIG_UPDATED", "TRAIT_NODE_CHANGED", "QUEST_LOG_UPDATE", "PLAYER_REGEN_ENABLED" }) do
	V:OnEvent(event, function()
		if next(watchers) then V:Soon("mirror", 3, refresh) end
	end)
end

local function empty(person) -- nothing more goes out
	for _, name in ipairs(SECTIONS) do Link:Drop(person, LINE[name]) end
end

local function stop(person)
	if not watchers[person] then return end
	watchers[person] = nil
	empty(person)
	V:Fire("WATCHED")
end

local function stay(person)
	watchers[person].till = GetTime() + STAYS
	C_Timer.After(STAYS + 1, function()
		if not watchers[person] or watchers[person].till >= GetTime() then return end
		stop(person)
		person.looked = nil -- their next sign lets it go on: a long fight holds all of them back
	end)
end

local function start(person)
	if Link:Trial(person) then
		person.looked = true -- said once, not at each sign that they still look
		return V:Fire("TOLD", Link:Trial(person))
	end
	watchers[person] = { sent = {}, ids = {} }
	stay(person)
	Link:Send(person, "M", "1")
	refresh()
	V:Fire("WATCHED")
end

-- What has arrived over there, as their sign of life tells: a number for each section. What got lost goes out once more.
local function check(person, arrived)
	local watcher, i = watchers[person], 0
	for id in tostring(arrived or ""):gmatch("%d+") do
		i = i + 1
		local section = SECTIONS[i]
		if section and watcher.ids[section] and watcher.ids[section] ~= tonumber(id) and not Link:Waits(person, LINE[section]) then
			watcher.sent[section] = nil
			V:Soon("mirror", 1, refresh)
		end
	end
end

-- The names of those who look right now.
function Mirror:Watchers()
	local names = {}
	for person in pairs(watchers) do names[#names + 1] = person.name end
	table.sort(names)
	return names
end

function Mirror:EndWatching()
	for person in pairs(watchers) do
		person.maySee = nil
		empty(person)
		Link:Send(person, "M", ".")
	end
	wipe(watchers)
	V:Fire("WATCHED")
end

V:On("BYE", stop)
V:On("PERSON", function(person) -- gone, or the permission was taken back
	if not (person and watchers[person]) then return end
	if person.failed == "offline" then
		person.looked = nil -- perhaps only for a moment: their next sign lets it go on
	else
		if Link:May(person.name, "mirror") then return end
		Link:Send(person, "M", ".")
	end
	stop(person)
end)

-- What the helper sees ---------------------------------------------------------------------------------
-- Everything that arrives is checked and copied into lists of the addon's own.

local function number(value, most)
	return type(value) == "number" and value >= 0 and value <= (most or 2147483647) and value % 1 == 0 and value or nil
end

local CHECK = {}

function CHECK.bars(value)
	local bars, count = {}, 0
	for i = 1, 40 do
		local bar = value[i]
		if type(bar) ~= "table" or count > MOST then break end
		local name, cells = bar[1], {}
		if name == "-" then
			bars.hidden = {}
			for j = 2, 181 do bars.hidden[j - 1] = number(bar[j]) end
		end
		if type(name) == "string" and #name <= 100 and name:find("^[%w_.#]+$") then
			for j = 1, 180 do
				local text = bar[j + 1]
				if type(text) ~= "string" then break end
				local kind, id, key = text:match("^([six]?)(%d*):?(.*)$")
				if text ~= "-" and kind then
					id = tonumber(id)
					local target = kind == "s" and id and { k = "s", id = id, at = "a" } or kind == "i" and id and { k = "i", id = id, at = "a" }
						or { k = "f", path = name .. j }
					cells[#cells + 1] = { target = target, key = V.Plain(key, 8), other = kind == "x" }
				end
			end
		end
		if cells[1] then bars[#bars + 1] = cells end
		count = count + #cells
	end
	return bars
end

function CHECK.bags(value)
	local bags, count = {}, 0
	for i = 1, 8 do
		local bag = value[i]
		if type(bag) ~= "table" or count > MOST then break end
		local size, cells = number(bag[1], 200), {}
		for slot = 1, size or 0 do
			local id, count = tostring(bag[slot + 1] or ""):match("^(%d+)%*?(%d*)$")
			id = number(tonumber(id))
			cells[slot] = { target = id and { k = "i", id = id, at = "b" } or nil, count = tonumber(count) }
		end
		count = count + #cells
		if cells[1] then bags[#bags + 1] = cells end
	end
	return bags
end

function CHECK.gear(value)
	local slots = {}
	for slot = 0, 19 do
		local id = number(value[slot + 1])
		slots[slot] = { target = { k = "e", slot = Game.SLOTS[slot] }, item = id ~= 0 and id or nil }
	end
	return slots
end

function CHECK.spells(value)
	local spells = {}
	for i = 1, 200 do
		local id = number(value[i])
		if not id then break end
		spells[i] = { target = { k = "s", id = id, at = "b" } }
	end
	return spells
end

local function within(value) return type(value) == "number" and value >= -1e6 and value <= 1e6 end

function CHECK.talents(value)
	local nodes = {}
	for i = 1, 1200, 6 do
		local id, x, y, rank, max, spell = number(value[i]), value[i + 1], value[i + 2], number(value[i + 3], 100), number(value[i + 4], 100),
			number(value[i + 5])
		if not (id and rank and max and spell and within(x) and within(y)) then break end
		nodes[#nodes + 1] = { target = { k = "t", node = id, spell = spell }, x = x, y = y, rank = rank, max = max }
	end
	return nodes
end

function CHECK.quests(value)
	local quests = {}
	for i = 1, 50 do
		local quest = value[i]
		local id = type(quest) == "table" and number(quest[1])
		if not id then break end
		quests[i] = { target = { k = "q", id = id, at = "l" }, done = quest[2] == 1, title = V.Plain(quest[3], 50) }
	end
	return quests
end
Mirror.CHECK = CHECK

-- The window -------------------------------------------------------------------------------------------

local WIDTH, HEIGHT = 520, 380 -- of the picture
local STEP, CELL = 43, 38
local window, tabs, scroll, canvas
local cells, used = {}, 0
local data, section, state = {}, "bars", nil
local heard = 0 -- when the other addon last gave a sign
local begun     -- whether they have said yes to this view
local arrived   -- [section] = the number of what came last

-- The words for a cell when somebody clicks it: the fitting phrases as a menu.
local function pick(cell)
	local target, name, person = cell.voilaTarget, cell.name, Mirror.person
	local entries = { { name or L["This place"], title = true } }
	for _, phrase in ipairs(Phrases:Wheel(Targets:Group(target))) do
		entries[#entries + 1] = { Phrases:Text(phrase), function()
			if Mirror.person == person then Point:Say(target, phrase, name) end -- else the view is over
		end, icon = phrase == Phrases.WRITE and "pen" or phrase == Phrases.NOTE and "note" or nil }
	end
	UI.Menu(cell, entries, true)
end

local function enter(cell)
	if not cell.voilaTarget then return end
	local item = cell.voilaTarget.k == "i" and cell.voilaTarget.id or cell.item
	local id = item or cell.voilaTarget.spell or cell.voilaTarget.k == "s" and cell.voilaTarget.id
	local tip = UI.Tooltip(cell, cell.name or L["Empty"])
	if id then V.Ask(tip, item and "SetItemByID" or "SetSpellByID", id) end
	tip:AddLine(L["Click: show it to your friend"], unpack(UI.COLORS.good))
	tip:Show()
end

local function cell(x, y, width, height)
	used = used + 1
	local c = cells[used]
	if not c then
		c = CreateFrame("Button", nil, canvas)
		c.Back = c:CreateTexture(nil, "BACKGROUND")
		c.Back:SetAllPoints()
		c.Edge = c:CreateTexture(nil, "BORDER")
		c.Edge:SetPoint("TOPLEFT", 1, -1)
		c.Icon = c:CreateTexture(nil, "ARTWORK")
		c.Icon:SetPoint("TOPLEFT", 2, -2)
		c.Light = c:CreateTexture(nil, "HIGHLIGHT")
		c.Light:SetAllPoints()
		c.Light:SetColorTexture(1, 1, 1, 0.12)
		c.Corner = UI.Text(c, "small", "white", "RIGHT") -- the key on it
		c.Corner:SetPoint("TOPRIGHT", c.Icon, "TOPRIGHT", -1, -1)
		c.Count = UI.Text(c, "small", "white", "RIGHT")
		c.Count:SetPoint("BOTTOMRIGHT", c.Icon, "BOTTOMRIGHT", -1, 1)
		for _, text in ipairs({ c.Corner, c.Count }) do -- they stand on a picture
			text:SetShadowColor(0, 0, 0, 1)
			text:SetShadowOffset(1, -1)
		end
		c.Label = UI.Text(c, "normal")
		c.Label:SetPoint("LEFT", c.Icon, "RIGHT", 8, 0)
		c.Label:SetPoint("RIGHT", -6, 0)
		c.Label:SetWordWrap(false)
		c:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		c:SetScript("OnClick", function(self) if self.voilaTarget then pick(self) end end)
		c:SetScript("OnEnter", enter)
		c:SetScript("OnLeave", UI.HideTooltip)
		cells[used] = c
	end
	c:ClearAllPoints()
	c:SetPoint("TOPLEFT", x, -y)
	c:SetSize(width or CELL, height or CELL)
	local size = height or CELL
	c.Edge:SetSize(size - 2, size - 2)
	c.Icon:SetSize(size - 4, size - 4)
	c.Back:SetColorTexture(1, 1, 1, width and 0.035 or 0)
	c.Edge:SetColorTexture(1, 1, 1, 0.13)
	c.Icon:SetAlpha(1)
	c.voilaTarget, c.name, c.item = nil, nil, nil
	c.Corner:SetText("")
	c.Count:SetText("")
	c.Label:SetText("")
	c:Show()
	return c
end

local function edge(c, color) c.Edge:SetColorTexture(color[1] or color.r, color[2] or color.g, color[3] or color.b, 1) end

local function empty(c) c.Icon:SetColorTexture(0.031, 0.041, 0.054, 1) end

local function put(c, target, icon)
	c.voilaTarget = target
	if not target then return empty(c) end
	local name, own = Targets:Describe(target)
	c.name = name
	if icon or own then UI.SetIcon(c.Icon, icon or own) else empty(c) end
end

local function quality(c, id)
	local value = Try(C_Item and C_Item.GetItemQualityByID, id)
	local color = value and value ~= 1 and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[value]
	if color then edge(c, color) end
	return color
end

local DRAW = {}

function DRAW.bars(bars)
	local y = 0
	for _, bar in ipairs(bars) do
		for i, entry in ipairs(bar) do
			local column = (i - 1) % 12
			if i > 1 and column == 0 then y = y + STEP end
			local c = cell(column * STEP, y)
			put(c, entry.target, entry.target.k == "f" and entry.other and "gear" or nil)
			if entry.target.k == "f" and not entry.other then
				empty(c)
				c.name = L["Empty slot"]
			end
			c.Corner:SetText(entry.key)
		end
		y = y + STEP + 9
	end
	return y
end

function DRAW.bags(bags)
	local y = 0
	for _, bag in ipairs(bags) do
		for i, entry in ipairs(bag) do
			local column = (i - 1) % 12
			if i > 1 and column == 0 then y = y + STEP end
			local c = cell(column * STEP, y)
			put(c, entry.target)
			if entry.target then quality(c, entry.target.id) end
			c.Count:SetText(entry.count or "")
		end
		y = y + STEP + 9
	end
	return y
end

local WORN = { 1, 2, 3, 15, 5, 4, 19, 9, 16, 17, 10, 6, 7, 8, 11, 12, 13, 14, 18, 0 } -- left column, right column

function DRAW.gear(slots)
	for i, slot in ipairs(WORN) do
		local entry = slots[slot]
		local row = (i - 1) % 10
		local c = cell(i > 10 and WIDTH / 2 + 3 or 0, row * 38, WIDTH / 2 - 3, 34)
		put(c, entry.target)
		c.item = entry.item
		if entry.item then
			local item = { k = "i", id = entry.item }
			local name, icon = Targets:Describe(item)
			UI.SetIcon(c.Icon, icon)
			c.Label:SetText(name or c.name or "")
			c.name = name or c.name
			local color = quality(c, entry.item)
			UI.Tint(c.Label, color and { color.r, color.g, color.b } or "text")
		else
			c.Icon:SetAlpha(0.35)
			c.Label:SetText(c.name or "")
			UI.Tint(c.Label, "dim")
		end
	end
	return 380
end

function DRAW.spells(spells)
	-- what is on no action bar gets an edge: often the very thing to talk about
	local onBars = {}
	local function add(id) onBars[Try(C_Spell.GetSpellName, id) or ""] = true end
	for _, bar in ipairs(data.bars or {}) do
		for _, entry in ipairs(bar) do
			if entry.target.k == "s" then add(entry.target.id) end
		end
	end
	for _, id in ipairs(data.bars and data.bars.hidden or {}) do add(id) end
	for i, entry in ipairs(spells) do
		local c = cell((i - 1) % 12 * STEP, math.floor((i - 1) / 12) * STEP)
		put(c, entry.target)
		if data.bars and c.name and not onBars[c.name] then edge(c, UI.COLORS.warn) end
	end
	return math.ceil(#spells / 12) * STEP
end

function DRAW.talents(nodes)
	local left, right, top, bottom = math.huge, -math.huge, math.huge, -math.huge
	for _, node in ipairs(nodes) do
		left, right, top, bottom = math.min(left, node.x), math.max(right, node.x), math.min(top, node.y), math.max(bottom, node.y)
	end
	local size = 30
	local wide = right > left and (WIDTH - size - 6) / (right - left) or 1
	local high = bottom > top and (HEIGHT - size - 6) / (bottom - top) or 1
	for _, node in ipairs(nodes) do
		local c = cell((node.x - left) * wide, (node.y - top) * high, nil, size)
		c:SetWidth(size)
		put(c, node.target)
		c.Count:SetText(node.rank > 0 and node.rank .. "/" .. node.max or "")
		c.Icon:SetAlpha(node.rank > 0 and 1 or 0.4)
		if node.rank > 0 then edge(c, node.rank == node.max and UI.COLORS.gold or UI.COLORS.good) end
	end
	return HEIGHT
end

function DRAW.quests(quests)
	for i, quest in ipairs(quests) do
		local c = cell(0, (i - 1) * 32, WIDTH, 28)
		put(c, quest.target, quest.done and "check" or nil)
		c.name = c.name or quest.title
		c.Label:SetText(c.name or "")
		UI.Tint(c.Label, quest.done and "good" or "text")
	end
	return #quests * 32
end

local WORDS = {
	asking = L["Waiting until %s says yes …"], loading = L["Loading …"], refused = L["%s would rather not right now."],
	offline = L["Not online"], idle = Point.STATES.o, ended = L["%s has ended this view."], empty = L["Nothing here"],
}

local function draw()
	if not window or not window:IsShown() or not Mirror.person then return end
	used = 0
	local list = not state and data[section] or nil
	local height = 0
	if list then height = DRAW[section](list) end
	for i = used + 1, #cells do cells[i]:Hide() end
	canvas:SetHeight(math.max(1, height))
	scroll:SetVerticalScroll(math.min(scroll:GetVerticalScroll(), math.max(0, height - HEIGHT)))
	local word = state or not list and "loading" or used == 0 and "empty" or nil
	window.State:SetText(word and (word == "silent" and Link:Silent("both", Mirror.person) or WORDS[word]:format(Link:Short(Mirror.person.name))) or "")
	window.Hint:SetText(not word and (section == "spells" and L["Orange edge: not on any action bar yet"] or L["Click something to show it"]) or "")
	tabs:Choose(section)
end

local function build()
	window = UI.Window("VoilaMirror", "mirror", WIDTH + 32, HEIGHT + 134)
	local foot = UI.Foot(window, 34)
	tabs = UI.Tabs(window, WIDTH, { { "bars", L["Bars"] }, { "bags", L["Bags"] }, { "gear", L["Gear"] }, { "spells", L["Spells"] },
		{ "talents", L["Talents"] }, { "quests", L["Quests"] } }, function(key)
		section = key
		scroll:SetVerticalScroll(0)
		draw()
	end)
	tabs:SetPoint("TOPLEFT", 16, -54)
	scroll = CreateFrame("ScrollFrame", nil, window)
	scroll:SetSize(WIDTH, HEIGHT)
	scroll:SetPoint("TOPLEFT", 16, -92)
	scroll:EnableMouseWheel(true)
	scroll:SetScript("OnMouseWheel", function(self, delta)
		self:SetVerticalScroll(V.Clamp(self:GetVerticalScroll() - delta * STEP, 0, math.max(0, canvas:GetHeight() - HEIGHT)))
	end)
	canvas = CreateFrame("Frame", nil, scroll)
	canvas:SetSize(WIDTH, 1)
	scroll:SetScrollChild(canvas)
	window.State = UI.Text(window, "large", "dim", "CENTER")
	window.State:SetPoint("TOPLEFT", scroll, "TOPLEFT", 40, -HEIGHT / 2 + 30)
	window.State:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", -40, -HEIGHT / 2 + 30)
	window.Hint = UI.Text(foot, "small", "dim")
	window.Hint:SetPoint("LEFT", 16, 0)
	window:SetScript("OnHide", function(self)
		if not self:IsShown() then Mirror:Leave() end -- else the whole screen is hidden
	end)
end

-- Nothing (more) to see: word says why.
local function over(word)
	data, state = {}, word
	for _, name in ipairs(SECTIONS) do Link:Refuse(Mirror.person, LINE[name]) end
	draw()
end

local function expect(person)
	for _, name in ipairs(SECTIONS) do Link:Expect(person, LINE[name], STAYS) end
end

local function looking(person)
	local ids = {}
	for i, name in ipairs(SECTIONS) do ids[i] = arrived[name] or 0 end
	expect(person)
	Link:Send(person, "M", "+", table.concat(ids, "."))
end

function Mirror:Open(person)
	if self.person == person and window:IsShown() and (not state or state == "asking") then return end
	if not window then build() end
	if self.person then self:Leave() end
	Link:SetPartner(person)
	self.person, data, state, heard, begun, arrived = person, {}, "asking", GetTime(), nil, {}
	local mine = data
	expect(person)
	if person.failed == "offline" then state = "offline" else Link:Send(person, "M", "?") end -- that has just been found out
	window:SetTitle(person.name)
	UI.RestorePlace(window, "mirror", "CENTER", "CENTER", 0, 60)
	window:Show()
	draw()
	local function sign()
		if self.person ~= person or data ~= mine then return end
		if not window:IsShown() then return self:Leave() end -- closed while the whole screen was hidden
		if Link:Locked() then heard = GetTime() end -- nothing can come now
		if (not state or state == "asking") and GetTime() - heard > STAYS then -- a long fight over there, or the interface was loaded anew
			state = "silent"
			draw()
		end
		if state ~= "offline" or GetTime() - heard < STAYS then looking(person) end -- so long they may only have been gone for a moment
		C_Timer.After(AGAIN, sign)
	end
	C_Timer.After(FIRST, sign)
	local function quiet() -- no sign of the other addon after a while, or no answer of the player
		if self.person ~= person or data ~= mine or state ~= "asking" then return end
		if Link:Locked() then heard = GetTime() end
		if GetTime() - heard < (person.here and not Link:Trial(person) and 45 or 12) then return C_Timer.After(3, quiet) end
		state = "silent"
		draw()
	end
	quiet()
end

function Mirror:Leave()
	local person = self.person
	if not person then return end
	self.person = nil
	for _, name in ipairs(SECTIONS) do Link:Refuse(person, LINE[name]) end
	Link:Send(person, "M", "-")
end

function Mirror:Data() return data end

for _, name in ipairs(SECTIONS) do
	Link:OnTable(LINE[name], function(person, value, id)
		if person ~= Mirror.person then return end
		data[name], arrived[name] = CHECK[name](value), id
		state, heard, begun = nil, GetTime(), true
		if name == section or name == "bars" then draw() end
	end)
end

-- Names and pictures the game still had to load.
for _, event in ipairs({ "ITEM_DATA_LOAD_RESULT", "SPELL_DATA_LOAD_RESULT", "QUEST_DATA_LOAD_RESULT" }) do
	V:OnEvent(event, function()
		if Mirror.person then V:Soon("mirrorDraw", 0.3, draw) end
	end)
end

Link:Handle("M", function(person, word, more)
	if word == "?" then
		person.looked = true
		local may = Link:May(person.name, "mirror")
		if may == false then return end
		if may then return start(person) end
		V.Inbox:Ask({ person = person, kind = "mirror", yes = L["Let them look"],
			ask = function(name) return L["%s would like to see your action bars, bags, gear, spells, talents and quests, to point at them. Gold and messages are not shown."]:format(name) end,
			accept = function(always)
				if always then Link:Kept(person.name).mirror = "always" end
				person.maySee = true
				start(person)
			end,
			refuse = function(letter) Link:Reply(person, "M", letter == "o" and "o" or "0") end })
	elseif word == "+" then
		if watchers[person] then
			stay(person)
			Link:Send(person, "M", "1")
			check(person, more)
		elseif not person.looked then -- the interface has been loaded anew since, or the view ran out
			if Link:May(person.name, "mirror") then start(person) else Link:Reply(person, "M", ".") end
		end
	elseif word == "-" then
		stop(person)
		V.Inbox:Withdraw(person, "mirror")
	elseif person == Mirror.person then
		if word == "0" then
			over("refused")
		elseif word == "o" then
			over("idle")
		elseif word == "." and begun then
			over("ended")
		elseif word == "." then -- the question has never got there
			state, heard = "asking", GetTime()
			Link:Send(person, "M", "?")
			draw()
		elseif word == "1" then
			state, heard, begun = nil, GetTime(), true
			draw()
		end
	end
end)

V:On("PERSON", function(person)
	if not person or person ~= Mirror.person then return end
	if person.failed == "offline" and state ~= "offline" then
		state = "offline" -- what has come stays: only what changes goes out over there
		draw()
	elseif person.here and state == "offline" then
		looking(person)
	end
end)
local function shut()
	Mirror:Leave() -- by itself: with the whole screen hidden the window does not tell
	if window then window:Hide() end
end
V:On("PARTNER", function(partner) if Mirror.person and partner ~= Mirror.person then shut() end end)
V:On("CLEAR", function()
	Mirror:EndWatching()
	shut()
end)

V.commands.mirror = function()
	local partner = Link.partner
	if partner and partner ~= Link.GROUP then return Mirror:Open(partner) end
	V:Print(L["First choose whose bars and bags you want to see."])
	V.Window:Open("friends")
end
