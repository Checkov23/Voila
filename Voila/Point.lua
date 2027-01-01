local _, V = ...
local L = V.L
local UI, Link, Phrases, Targets, Glow = V.UI, V.Link, V.Phrases, V.Targets, V.Glow

-- Pointing. Hold the key, move the mouse onto something, let go: that place lights up for the partner. A short tap keeps
-- the pointer up instead; then a click shows it and a right-click or Escape puts it away. The wheel picks the words.

local Point = { sent = {} }
V.Point = Point

local TAP = 0.25     -- a key held shorter than this was a tap
local LOOK = 0.05    -- seconds between two looks at what is under the mouse
local HINTS = 8      -- so many times the pointer explains itself

local layer, mode, since             -- the overlay, "hold" or "stay", when the key went down
local target, place, region          -- what is under the mouse, the same packed, and its frame
local name, icon, group              -- how it is called and which phrases fit
local wheel, index, turned = {}, 1   -- the phrases, the chosen one, and whether the player chose it
local strange                        -- a frame the addon knows nothing about

-- The tag at the mouse ---------------------------------------------------------------------------

local function write()
	local tag = layer.Tag
	tag.Icon:SetShown(target ~= nil and icon ~= nil)
	if icon then UI.SetIcon(tag.Icon, icon) end
	local left = tag.Icon:IsShown() and 48 or 13
	tag.Name:SetText(target and (name or L["This place"]) or L["Point at something"])
	UI.Tint(tag.Name, target and "bright" or "dim")
	local partner, note = Link.partner, wheel[index] == Phrases.NOTE
	local to = Point.sink and Point.sink.label or note and (not partner or partner == Link.GROUP) and L["Your note"]
		or partner and not note and L["for %s"]:format(Link:Label(partner)) or L["You choose afterwards for whom"]
	tag.To:SetText(to)
	local count = #wheel
	tag.Now:SetText(target and Phrases:Text(wheel[index]) or "")
	tag.Before:SetText(target and count > 2 and Phrases:Text(wheel[(index - 2) % count + 1]) or "")
	tag.After:SetText(target and count > 1 and Phrases:Text(wheel[index % count + 1]) or "")
	local hint = V.db.pointed < HINTS and (mode == "stay" and L["Click: show it. Right-click: cancel. Wheel: other words"]
		or L["Let go: show it. Wheel: other words"] .. "\n" .. L["Escape: cancel"]) or ""
	tag.Hint:SetText((hint:gsub("%. ", "\n"):gsub("。", "\n"))) -- one line for each thing one can do

	local width = math.max(left - 12 + UI.Wide(tag.Name), left - 12 + UI.Wide(tag.To))
	if target then
		width = math.max(width, UI.Wide(tag.Now) + 35, UI.Wide(tag.Before) + 35, UI.Wide(tag.After) + 35)
	end
	if hint ~= "" then width = math.max(width, UI.Wide(tag.Hint)) end
	width = V.Clamp(math.ceil(width) + 28, 170, 330)
	tag.Name:SetPoint("TOPLEFT", left, -9)
	tag.Name:SetWidth(width - left - 12)
	tag.To:SetWidth(width - left - 12)
	tag.Hint:SetWidth(width - 26)
	for _, text in ipairs({ tag.Before, tag.Now, tag.After }) do text:SetWidth(width - 61) end
	tag.Wheel:SetShown(target ~= nil)
	tag.Rule:SetShown(target ~= nil)
	local height = target and 114 or 46
	if hint ~= "" then
		tag.Hint:ClearAllPoints()
		tag.Hint:SetPoint("TOPLEFT", 13, -height)
		height = height + math.ceil(tag.Hint:GetStringHeight()) + 10
	end
	tag:SetSize(width, height)
end

local function fillWheel(wanted)
	local chosen = turned and wheel[index]
	group = wanted
	wheel, index = Phrases:Wheel(group), 1
	for i, phrase in ipairs(wheel) do -- words the player picked stay, if they fit here too
		if phrase == chosen then index = i end
	end
end

-- The overlay --------------------------------------------------------------------------------------

local passes = true -- how the catcher lets the mouse through to what lies below: it passes it on, or (false) it only takes the clicks
local empty = 0     -- so long the mouse has been over nothing but the open world

-- The catcher takes the clicks while the pointer stays up, and the wheel where the overlay itself cannot have it.
local function catch()
	local catcher, stays = layer.Catcher, mode == "stay"
	catcher:SetMouseClickEnabled(stays)
	catcher:SetMouseMotionEnabled(passes or not stays)
	catcher:SetShown(stays or not layer:IsMouseWheelEnabled())
end

local function look()
	local found, frame, own, unknown = Targets:Under()
	strange = unknown
	if own == layer then -- the game counts a frame that only wants the wheel as well, and that one holds the mouse back
		layer:EnableMouseWheel(false)
		catch()
	end
	-- Over the open world nobody can tell whether the catcher hides something: there its two ways take turns until one finds something.
	empty = mode == "stay" and not unknown and (not found or found.own) and empty + LOOK or 0
	if empty > 0.25 then
		empty, passes = 0, not passes
		catch()
	end
	local packed = found and Targets:Pack(found) or nil
	region = frame
	if packed == place and layer.written then return end
	target, place, layer.written = found, packed, true
	if target then
		name, icon = Targets:Words(target)
		if Targets:Group(target) ~= group then fillWheel(Targets:Group(target)) end
	end
	write()
end

local function tick(self, elapsed)
	self.wait = self.wait - elapsed
	if self.wait <= 0 then
		self.wait = LOOK
		look()
	end
	local scale = UIParent:GetEffectiveScale()
	local x, y = GetCursorPosition()
	x, y = x / scale, y / scale
	local tag = self.Tag
	local w, h = tag:GetSize()
	local left = x + 22 + w > UIParent:GetWidth() and x - w - 16 or x + 22
	local bottom = y - h - 14 < 0 and y + 14 or y - h - 14
	tag:ClearAllPoints()
	tag:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left, bottom)
	local l, b, rw, rh
	if target and region then l, b, rw, rh = Glow.Rect(region) end
	self.Light:SetShown(l ~= nil)
	if l then self.Light:Lay(l, b, rw, rh) end
end

local function build()
	layer = CreateFrame("Frame", "VoilaPointer", UIParent)
	layer.voilaIgnore = true
	layer:SetAllPoints(UIParent)
	layer:SetFrameStrata("TOOLTIP")
	layer:EnableMouseWheel(true) -- the wheel only; the mouse itself goes through to what is pointed at
	layer:Hide()
	table.insert(UISpecialFrames, "VoilaPointer") -- Escape puts it away
	layer:SetScript("OnMouseWheel", function(_, delta) Point:Turn(-delta) end)
	layer:SetScript("OnUpdate", tick)
	layer:SetScript("OnHide", function(self) -- also when the whole screen is hidden
		mode = nil
		self:Hide()
	end)

	local ok, catcher = pcall(CreateFrame, "Frame", nil, layer, "InsecureMouseMotionPropagatorTemplate")
	if not ok then catcher = CreateFrame("Frame", nil, layer) end
	catcher:SetAllPoints()
	catcher:EnableMouseWheel(true)
	catcher:SetScript("OnMouseWheel", function(_, delta) Point:Turn(-delta) end)
	catcher:SetScript("OnMouseUp", function(_, button)
		if button == "RightButton" then Point:Cancel() elseif button == "LeftButton" then Point:Release() end
	end)
	layer.Catcher = catcher

	layer.Light = Glow.Light(layer)
	local tag = UI.Panel(layer, "card")
	tag:SetFrameLevel(layer:GetFrameLevel() + 20)
	layer.Tag = tag
	tag.Icon = tag:CreateTexture(nil, "ARTWORK")
	tag.Icon:SetSize(28, 28)
	tag.Icon:SetPoint("TOPLEFT", 11, -10)
	tag.Name = UI.Text(tag, "normal", "bright")
	tag.Name:SetWordWrap(false)
	tag.To = UI.Text(tag, "small", "dim")
	tag.To:SetPoint("TOPLEFT", tag.Name, "BOTTOMLEFT", 0, -3)
	tag.To:SetWordWrap(false)
	tag.Rule = UI.Line(tag, "TOPLEFT", "TOPRIGHT", 11, -47, -11, -47)
	tag.Before = UI.Text(tag, "small", "faint")
	tag.Before:SetPoint("TOPLEFT", 48, -54)
	tag.Now = UI.Text(tag, "normal", "gold")
	tag.Now:SetPoint("TOPLEFT", 48, -71)
	tag.After = UI.Text(tag, "small", "faint")
	tag.After:SetPoint("TOPLEFT", 48, -90)
	for _, text in ipairs({ tag.Before, tag.Now, tag.After }) do text:SetWordWrap(false) end
	tag.Wheel = UI.Picture(tag, "wheel", 18, "gold")
	tag.Wheel:SetPoint("TOPLEFT", 16, -69)
	tag.Hint = UI.Text(tag, "small", "dim")
	tag.Hint:SetSpacing(2)
end

-- The key ------------------------------------------------------------------------------------------

function Point:Stays() return mode == "stay" end

function Point:Start()
	if not layer then build() end
	mode, since = "hold", GetTime()
	target, place, region, turned, group, empty = nil, nil, nil, nil, nil, 0
	wheel, index = {}, 1
	layer.wait, layer.written = 0, nil
	layer.Light:Color()
	catch()
	layer:Show()
	tick(layer, 0)
end

-- The binding calls this when the key goes down and when it comes up.
function Point:Key(down)
	if down then
		if mode == "stay" then return self:Release() end
		return self:Start()
	end
	if mode ~= "hold" then return end
	if GetTime() - since >= TAP or InCombatLockdown() then return self:Release() end
	mode = "stay" -- in combat never: the clicks belong to the game then
	catch()
	write()
end

function Point:Turn(step)
	if #wheel == 0 then return end
	index = (index - 1 + step) % #wheel + 1
	turned = true
	write()
end

function Point:Cancel()
	if layer then layer:Hide() end
end

function Point:Active()
	return mode ~= nil
end

function Point:Release()
	local t, phrase, words = target, wheel[index], name
	layer:Hide()
	if strange then self.strange = V.Ask(strange, "GetDebugName") end
	if not t or not phrase then return end
	V.db.pointed = math.min(HINTS, V.db.pointed + 1)
	self:Say(t, phrase, words)
end

V:OnEvent("PLAYER_REGEN_DISABLED", function()
	if mode == "stay" then Point:Cancel() end
end)

-- Saying it ----------------------------------------------------------------------------------------
-- Point.sink takes the partner's place for a while: a tour that is being recorded, or the trial without a friend (trial).
-- It has a label for the tag and take(target, phrase, words).

function Point:Say(t, phrase, words)
	local sink, partner = self.sink, Link.partner -- for whom it is: that can change while the words are being written
	local function say(what)
		if sink then return sink.take(t, what, words) end
		if partner then return self:Send(partner, t, what, words) end
		self:Choose(function() self:Say(t, what, words) end, nil, true)
	end
	if phrase == Phrases.NOTE then return V.Notes:Write(t, words) end
	if phrase ~= Phrases.WRITE then return say(phrase) end
	UI.Ask({ title = words or L["Write something …"], line = "", most = 120, hint = L["Your words"], buttons = {
		{ L["Show it"], function(text)
			if text == "" then return true end
			say(text)
		end, true }, { L["Cancel"] } } })
end

-- A menu of everybody it could be for. The choice stays until another one is made. try: also offers the trial; one: only a
-- person will do.
function Point:Choose(done, owner, try, one)
	local entries = { { L["Who is this for?"], title = true } }
	local function add(text, partner, sign, tip)
		entries[#entries + 1] = { text, function()
			Link:SetPartner(partner)
			if done then done() end
		end, icon = sign, tip = tip }
	end
	if Link:HasGroup() and not one then add(L["The whole group"], Link.GROUP, "people") end
	local seen = {}
	for _, someone in ipairs(Link:Candidates()) do
		if #entries >= 16 then break end
		seen[someone.name] = true
		local person = Link.people[someone.name]
		add(someone.name, Link:Person(someone.name), person and person.here and "check" or nil)
	end
	local known = {}
	for other, kept in pairs(V.db.people) do -- people from before who are not in either list
		if not seen[other] and type(kept) == "table" and kept.seen then known[#known + 1] = other end
	end
	table.sort(known, function(a, b) return V.db.people[a].seen > V.db.people[b].seen end)
	for i = 1, math.min(3, #known) do add(known[i], Link:Person(known[i]), "clock") end
	entries[#entries + 1] = { L["Another name …"], function() self:AskName(done) end, icon = "pen" }
	if try then
		entries[#entries + 1] = { L["Just try it out"], function()
			self:Demo()
			done()
		end, icon = "play" }
	end
	UI.Menu(owner, entries)
end

function Point:AskName(done)
	UI.Ask({ title = L["Who is this for?"], text = L["The full name, as it stands above the character."], line = "", hint = L["Full name"],
		buttons = { { L["Connect"], function(text)
			if Link:Name(text) == "" or Link:IsMe(Link:Name(text)) then return true end
			if not Link:Invite(text) then return true end
			if done then done() end
		end, true }, { L["Cancel"] } } })
end

-- The trial: what is pointed at lights up on the own screen, just as a friend would see it.
function Point:Demo()
	if V.Tours:Recording() then return V.Tours:Record() end -- now everything one points at goes into the tour
	self.sink = { trial = true, label = L["only for you, to try it out"], take = function(t, phrase, words)
		self.sink = nil
		V:Fire("BACK") -- what to do is done
		C_Timer.After(0.6, function()
			V.Inbox:Local(L["This is what your friend sees"], t, phrase, words, nil, function() V:Fire("DEMO") end)
		end)
	end }
	local key = V.Keys:Current()
	if key then V:Fire("TOLD", L["Trial: hold %s, move the mouse onto something and let go."]:format(key), 30) else V.Keys:Choose() end
end
V:On("KEY", function() if Point.sink and Point.sink.trial then Point:Demo() end end)
V.commands.demo = function() Point:Demo() end

local function endTrial()
	if not (Point.sink and Point.sink.trial) then return end
	Point.sink = nil
	V:Fire("BACK")
end
V:On("PARTNER", function(partner) if partner then endTrial() end end) -- now there is a friend

-- What helps to find a mistake, as a text to copy: the last places and what they lead to now, and the one that was not
-- recognized. Without anybody's name.
V.commands.report = function()
	local game, build, _, interface = V.Try(GetBuildInfo)
	local partner, key = Link.partner, GetBindingKey("VOILA_POINT")
	local lines = {
		("Voila %s, WoW %s.%s (%s), %s"):format(V.version, tostring(game), tostring(build), tostring(interface), GetLocale()),
		("%d x %d, %s"):format(math.floor(UIParent:GetWidth()), math.floor(UIParent:GetHeight()), key or "no key"),
	}
	if partner and partner ~= Link.GROUP then
		lines[#lines + 1] = ("friend: %s, %s, %s"):format(partner.version or "no answer yet", partner.language or "?", partner.state or "?")
	end
	local function add(kind, packed)
		local place, t = Targets:Nameless(packed)
		local region, step, state
		if t then region, step, state = Targets:Locate(t) end
		lines[#lines + 1] = ("%s %s > %s, %s, %s"):format(kind, place, region and V.Ask(region, "GetDebugName") or "nothing",
			step and "on the way" or "here", tostring(state)) -- not the words of the step: they may hold a name
	end
	if V.Inbox.shown then add("self", V.Inbox.shown) end
	for i = 1, math.min(10, #V.db.history) do add(V.db.history[i].mine and "to" or "from", V.db.history[i].place) end
	if Point.strange then lines[#lines + 1] = "unknown: " .. Point.strange end
	UI.Ask({ title = "/voila report", text = L["Copy this text with Ctrl+C (Mac: Cmd+C) and add it to your report. No player names are in it."],
		page = table.concat(lines, "\n"), select = true, buttons = { { L["Close"], nil, true } } })
end

-- Sending -----------------------------------------------------------------------------------------

local counter = Link:Number() -- a number for each pointer

local function transmit(pointer)
	local room = 240 - #pointer.place -- 255 bytes are all a message holds
	local words = Phrases:Pack(pointer.phrase, room)
	local label = V.Cut(pointer.words or "", V.Clamp(room - #words, 0, 60))
	local person = pointer.to
	if person == Link.GROUP then
		C_Timer.After(10, function()
			if pointer == Point.last and not next(pointer.states) and not Link:Locked() then
				V:Fire("TOLD", Link:Silent("group"))
			end
		end)
		return Link:SendGroup("P", pointer.id, words, pointer.place, label)
	end
	Link:Insist(person, function() return pointer ~= Point.last or pointer.states[person.name] ~= nil end, function()
		if person.failed == "offline" or Link:Locked() then return end
		-- a guess: the friend may have no addon, or an account that can receive but not send
		pointer.silent = true
		V:Fire("STATE", pointer, person)
	end, "P", pointer.id, words, pointer.place, label)
end

function Point:Send(to, t, phrase, words)
	counter = counter + 1
	local pointer = { id = counter, to = to, place = Targets:Pack(t), phrase = phrase, words = words, states = {} }
	self.sent[counter], self.sent[counter - 10] = pointer, nil
	self.last = pointer
	transmit(pointer)
	V:Sound("MAP_PING")
	V:Remember(Link:Label(to), pointer.place, phrase, true, words)
	V:Fire("SENT", pointer)
	return pointer
end

-- Takes the last one back.
function Point:TakeBack()
	local pointer = self.last
	self.last = nil
	if not pointer then return end
	V:Fire("BACK")
	if pointer.to == Link.GROUP then Link:SendGroup("C", pointer.id) else Link:Send(pointer.to, "C", pointer.id) end
end

-- What became of it --------------------------------------------------------------------------------

Point.STATES = {
	v = L["%s sees it"], g = L["%s is on the way to it"], n = L["%s doesn't have this right now"], d = L["%s has done it"], x = L["%s has closed it"],
	o = L["%s has not reacted"], w = L["%s is being asked first"], r = L["%s doesn't want this right now"],
	c = L["%s is in combat and sees it afterwards"], u = L["%s needs a newer Voilà for this"], l = L["%s: “%s”"]:format("%s", Phrases:Reply(1)),
}

-- The pointer an answer speaks of, if it went to this person.
local function about(person, id)
	local pointer = Point.sent[tonumber(id) or 0]
	return pointer and (pointer.to == person or pointer.to == Link.GROUP and Link:InGroup(person)) and pointer or nil
end

Link:Handle("A", function(person, id, letter)
	local pointer = about(person, id)
	if not pointer or not Point.STATES[letter] then return end
	pointer.states[person.name] = letter
	V:Fire("STATE", pointer, person, letter)
end)

Link:Handle("E", function(person, id, reply)
	local text = type(reply) == "string" and (reply:sub(1, 1) == "=" and Phrases:Unpack(reply) or Phrases:Reply(tonumber(reply)))
	-- only from people one has shown something to, or who may show things here
	if not text or not (about(person, id) or id == "0" and (V.db.people[person.name] or {}).took or person == Link.partner or Link:May(person.name) == true) then return end
	V:Fire("ANSWER", person, text)
	V:Sound("UI_BNET_TOAST")
	V:Speak(text)
	return true
end)

V:On("CLEAR", function()
	Point:Cancel()
	Point:TakeBack()
	wipe(Point.sent)
	endTrial() -- a recording goes on (Tours.lua)
end)
