local _, V = ...
local L = V.L
local UI, Link, Targets, Glow, Point = V.UI, V.Link, V.Targets, V.Glow, V.Point

-- Notes: words the player or a friend has left at a place. Where one is, a small sheet shows; with the mouse on the place
-- its words appear beside it. One for a friend waits in the same list until both are online and the friend has got it.

local Notes = {}
V.Notes = Notes

local MOST, FROM_ONE = 100, 40 -- the most notes, and the most of one friend among them
local TEXT = 120               -- bytes of a note; it has to fit into one message
local EVERY = 0.1              -- seconds between two looks
local HIDDEN = 1               -- the same for a place that did not show the last time

-- Keeping ------------------------------------------------------------------------------------------
-- A note: place (packed), text, name (what the place was called), by (the friend it is from), at (when). For one that waits
-- also: to (the friend it is for), refused (that friend's letter for no; it does not go out again by itself).

local trips = {} -- [number] = { note, person, heard, asked, gone }: the notes that went out

local function drop(note) -- it is not to go out any more
	for _, trip in pairs(trips) do trip.gone = trip.gone or trip.note == note end
end

local function save(note)
	local notes, count = V.db.notes, 0
	for i, other in ipairs(notes) do
		if other.place == note.place and other.by == note.by and other.to == note.to then -- takes the place of the old one there
			drop(other)
			notes[i] = note
			V:Fire("NOTES")
			return true
		end
		if note.by and other.by == note.by then count = count + 1 end
	end
	if #notes >= MOST or count >= FROM_ONE then
		V:Print(L["No room for more notes. Delete some first."])
		return false
	end
	table.insert(notes, 1, note)
	V:Fire("NOTES")
	return true
end

function Notes:Delete(note)
	drop(note)
	for i, other in ipairs(V.db.notes) do
		if other == note then table.remove(V.db.notes, i) break end
	end
	V:Fire("NOTES")
end

-- Asks for the words. target: the place, words: what it is called. For whom one would point it is meant first.
function Notes:Write(target, words)
	local place, old = Targets:Pack(target), nil
	for _, note in ipairs(V.db.notes) do
		if note.place == place and not (note.by or note.to) then old = note end
	end
	if not old and #V.db.notes >= MOST then return V:Print(L["No room for more notes. Delete some first."]) end -- before anybody types
	local friend = Link.partner ~= Link.GROUP and Link.partner
	local buttons = {}
	local function add(label, action)
		buttons[#buttons + 1] = { label, function(text)
			text = V.Plain(text, TEXT)
			if text == "" then return true end
			action(text)
		end, #buttons == 0 }
	end
	local function keep() add(L["Keep it for me"], function(text) save({ place = place, text = text, name = words, at = time() }) end) end
	if old then keep() end -- who changes a note of their own keeps it with Enter
	if friend then
		add(L["Leave it for %s"]:format(Link:Short(friend.name)), function(text) self:Send(friend, place, text, words) end)
	end
	if not old then keep() end
	if old then buttons[#buttons + 1] = { L["Delete"], function() self:Delete(old) end } end
	buttons[#buttons + 1] = { L["Cancel"] }
	UI.Ask({ title = words or L["Leave a note"], line = old and old.text or "", most = TEXT, hint = L["What should the note say?"], buttons = buttons })
end

-- Lights up the place of a note on the own screen.
function Notes:Show(note)
	local target = Targets:Unpack(note.place)
	if not target then return end
	V.Inbox:Local(note.by and L["%s left you a note"]:format(Link:Short(note.by)) or L["Your note"], target, note.text, note.name,
		note.by and function(where) V.Inbox:Answer({ person = Link:Person(note.by), id = 0, target = target }, where) end)
end

-- To a friend --------------------------------------------------------------------------------------

local AGAIN = 180   -- seconds until a note without an answer is tried again
local TRIES = 3     -- so often in one session
local SETTLE = 15   -- seconds after somebody shows up: the game over there is still loading
local LOOK = 60     -- seconds between two looks as long as a note waits

local tried = setmetatable({}, { __mode = "k" }) -- [note] = { count, at }

local function waits(person)
	V:Fire("TOLD", L["The note waits for %s and goes out as soon as the two of you are connected."]:format(Link:Short(person.name)))
end

local function send(note)
	local person, try = Link:Person(note.to), tried[note] or { count = 0 }
	local trip = { note = note, person = person }
	note.number = note.number or Link:Number() -- each time the same: an answer may have got lost, and over there a note counts once
	tried[note], trips[note.number] = try, trip
	try.count, try.at = try.count + 1, GetTime()
	Link:Insist(person, function() return trip.heard or trip.gone end, function()
		trip.gone = true
		if person.failed == "offline" then try.at = -AGAIN end -- the next time they are here it goes at once
		if try.count > 1 then return end
		if person.failed == "offline" then waits(person) else V:Fire("TOLD", Link:Silent("both", person)) end
	end, "N", note.place, V.Cut(note.text, 240 - #note.place), note.number) -- 255 bytes are all a message holds
end

-- Sends what waits for somebody who is here, one note after the other.
local function deliver()
	local waiting, here, busy = {}, {}, {}
	for _, note in ipairs(V.db.notes) do
		if note.to and not note.refused then waiting[#waiting + 1] = note end
	end
	if not waiting[1] then return end
	V:Soon("waiting", LOOK, deliver)
	if Link:Locked() then return end
	for _, trip in pairs(trips) do -- the question about one is still open over there
		if trip.asked and GetTime() - trip.asked < 60 then busy[trip.person] = true end
	end
	for _, someone in ipairs(Link:Candidates()) do here[Link:Person(someone.name)] = true end
	for _, note in ipairs(waiting) do
		local person, try = Link:Person(note.to), tried[note]
		if not busy[person] and (person.here or here[person]) and (not try or try.count < TRIES and GetTime() - try.at > AGAIN) then
			busy[person] = true
			send(note)
		end
	end
end
for _, event in ipairs({ "FRIENDLIST_UPDATE", "BN_FRIEND_INFO_CHANGED" }) do
	V:OnEvent(event, function() V:Soon("deliver", SETTLE, deliver) end)
end
V:On("ROSTER", function() V:Soon("deliver", SETTLE, deliver) end)
V:On("PERSON", function(person) if person and person.here then V:Soon("deliver", SETTLE, deliver) end end)

function Notes:Send(person, place, text, words)
	local note = { place = place, text = text, name = words, to = person.name, at = time() }
	if not save(note) then return end
	V:Soon("waiting", LOOK, deliver)
	if Link:Gone(person) then return waits(person) end
	for _, trip in pairs(trips) do -- one question at a time: the next goes out when this one is answered
		if trip.person == person and trip.asked and GetTime() - trip.asked < 60 then return end
	end
	send(note)
end

-- What became of a note: 1 taken, ? being asked, o no answer, 0 no, u not understood.
local TOLD = { ["1"] = L["Note sent to %s"], ["?"] = Point.STATES.w, o = Point.STATES.o, ["0"] = Point.STATES.r, u = Point.STATES.u }

local function told(person, letter, id)
	local trip = trips[tonumber(id) or 0]
	if not trip or trip.person ~= person or not TOLD[letter] then return end
	trip.heard, trip.asked = true, letter == "?" and GetTime() or nil
	if letter == "1" then
		local kept = Link:Kept(person.name)
		kept.took, kept.seen = true, time() -- may answer it, tomorrow as well
		trips[tonumber(id)] = nil
		Notes:Delete(trip.note)
		V:Soon("deliver", 2, deliver) -- the next one
	elseif letter == "0" or letter == "u" then
		trip.note.refused = letter == "0" and "r" or "u"
		V:Fire("NOTES")
	end
	V:Fire("TOLD", TOLD[letter]:format(Link:Short(person.name)))
end

Link:Handle("N", function(person, place, text, id)
	if type(place) ~= "string" or TOLD[place] then return told(person, place, text) end
	id = tonumber(id)
	local may = Link:May(person.name, "note")
	if may == false or not id then return end
	if person.note == id and person.noted ~= "o" then return Link:Reply(person, "N", person.noted, id) end -- once more: the answer got lost
	local target = Targets:Unpack(place)
	text = V.Plain(text, TEXT)
	person.note, person.noted = id, "u"
	if not target or text == "" then return Link:Reply(person, "N", "u", id) end
	local note = { place = Targets:Pack(target), text = text, name = Targets:Describe(target), by = person.name, at = time() }
	local had = (V.db.people[person.name] or {}).note == id
	for _, other in ipairs(V.db.notes) do had = had or other.by == note.by and other.place == note.place and other.text == text end
	if had then -- taken before, and the answer got lost
		person.noted = "1"
		return Link:Reply(person, "N", "1", id)
	end
	local function accept()
		person.noted = save(note) and "1" or "0"
		Link:Send(person, "N", person.noted, id)
		if person.noted ~= "1" then return end
		local kept = Link:Kept(person.name)
		kept.note, kept.seen = id, time()
		V:Calm("note", function() Notes:Show(note) end)
	end
	if may then return accept() end
	local function refuse(letter)
		person.noted = letter == "r" and "0" or letter
		Link:Reply(person, "N", person.noted, id)
	end
	if V.Inbox:Ask({ person = person, kind = "note", once = true, yes = L["Show me"], accept = accept, refuse = refuse,
		ask = function(name) return L["%s wants to leave you a note."]:format(name) end }) then
		person.noted = "?"
		Link:Reply(person, "N", "?", id)
	end
end)

-- The sheets ---------------------------------------------------------------------------------------

local places = setmetatable({}, { __mode = "k" }) -- [note] = the frame it is on right now
local looked = setmetatable({}, { __mode = "k" }) -- [note] = when it was looked for in vain
local sheets, card, turn = {}, nil, 0
local ROWS = 5 -- so many at one place are read there, the others in the list

local function sheet(i)
	local frame = sheets[i]
	if not frame then
		frame = CreateFrame("Frame", nil, UIParent)
		frame.voilaIgnore = true
		frame:SetSize(16, 16)
		frame.Picture = UI.Picture(frame, "sticky")
		frame.Picture:SetAllPoints()
		sheets[i] = frame
	end
	return frame
end

-- Where the card goes: beside the place, and beside what the game itself says about it.
local function beside(l, b, w, h)
	local x, y, hit
	for _ = 1, 3 do
		_, _, _, _, x, y = Glow.Place(l, b, w, h, UIParent:GetWidth(), UIParent:GetHeight(), card:GetWidth(), card:GetHeight(), 0)
		hit = false
		for _, tip in ipairs({ GameTooltip, ShoppingTooltip1, ShoppingTooltip2 }) do
			local tl, tb, tw, th = Glow.Rect(tip)
			if tl and x < tl + tw and tl < x + card:GetWidth() and y < tb + th and tb < y + card:GetHeight() then
				local r, t = math.max(l + w, tl + tw), math.max(b + h, tb + th)
				l, b, hit = math.min(l, tl), math.min(b, tb), true
				w, h = r - l, t - b
			end
		end
		if not hit then break end
	end
	return x, y
end

-- The card with the words of all notes at one place, below one another.
local function read(notes, l, b, w, h)
	if not card then
		card = UI.Panel(UIParent, "card")
		card.voilaIgnore = true
		card:SetFrameStrata("TOOLTIP")
		card.rows, card.notes = {}, {}
	end
	local same = #notes == #card.notes
	for i, note in ipairs(notes) do same = same and card.notes[i] == note end
	if not same then
		card.notes = notes
		local width, y = 0, -11
		for i = 1, math.max(#notes, #card.rows) do
			local note, row = notes[i], card.rows[i]
			if not row then
				row = { UI.Text(card, "normal", "bright"), UI.Text(card, "small", "dim") }
				row[1]:SetSpacing(2)
				card.rows[i] = row
			end
			row[1]:SetShown(note ~= nil)
			row[2]:SetShown(note ~= nil)
			if note then
				row[1]:SetWidth(0)
				row[1]:SetText(note.text)
				row[1]:SetWidth(math.min(240, UI.Wide(row[1]) + 1))
				row[2]:SetText((note.by and L["from %s"]:format(note.by) or L["Your note"]) .. (i == #notes and "  \194\183  /voila notes" or "")) -- there it can be deleted
				row[1]:SetPoint("TOPLEFT", 13, y)
				y = y - math.ceil(row[1]:GetStringHeight()) - 4
				row[2]:SetPoint("TOPLEFT", 13, y)
				y = y - math.ceil(row[2]:GetStringHeight()) - 12
				width = math.max(width, row[1]:GetWidth(), UI.Wide(row[2]))
			end
		end
		card:SetSize(width + 26, -y)
	end
	card:ClearAllPoints()
	card:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", beside(l, b, w, h))
	card:Show()
end

-- One note after the other is looked for, of many some at once: each comes up again within two seconds. Those that are found
-- follow their place all the time.
local function tick(self, elapsed)
	self.wait = self.wait - elapsed
	if self.wait > 0 then return end
	self.wait = EVERY
	local notes = V.db.notes
	for _ = 1, math.ceil(#notes * EVERY / 2) do
		turn = turn % #notes + 1
		local note = notes[turn]
		if not note.to and (places[note] or GetTime() - (looked[note] or -HIDDEN) >= HIDDEN) then
			local target = Targets:Unpack(note.place)
			places[note] = target and Targets:Place(target)
			looked[note] = not places[note] and GetTime() or nil
		end
	end

	local shown, open, box = 0, {}, nil -- open: the notes under the mouse; box: the smallest of their places
	for _, note in ipairs(notes) do
		local region = places[note]
		local l, b, w, h
		if region then l, b, w, h = Glow.Rect(region) end
		if l then
			shown = shown + 1
			local frame = sheet(shown)
			-- it sticks to the place: what lies over that also lies over the sheet
			frame:SetFrameStrata(V.Ask(region, "GetFrameStrata") or "HIGH")
			frame:SetFrameLevel(math.min(9999, (V.Ask(region, "GetFrameLevel") or 1) + 12))
			frame:ClearAllPoints()
			frame:SetPoint("CENTER", UIParent, "BOTTOMLEFT", l + 3, b + h - 3) -- the other corner is where buttons show their key
			frame:Show()
			if #open < ROWS and V.Ask(region, "IsMouseOver") == true then
				open[#open + 1] = note
				if not box or w * h < box[3] * box[4] then box = { l, b, w, h } end
			end
		end
	end
	if box then read(open, unpack(box)) elseif card then card:Hide() end
	for i = shown + 1, #sheets do sheets[i]:Hide() end
end

local walker = CreateFrame("Frame")
walker.wait = 0
walker:Hide()
walker:SetScript("OnUpdate", tick)
walker:SetScript("OnHide", function()
	for _, frame in ipairs(sheets) do frame:Hide() end
	if card then card:Hide() end
end)

local function wake()
	local any = false
	for _, note in ipairs(V.db.notes) do any = any or not note.to end
	walker:SetShown(V.db.noteMarks and any)
end
V:On("LOGIN", wake)
V:On("NOTES", wake)
V:On("SETTING", function(key) if key == "noteMarks" then wake() end end)

V.commands.notes = function() V.Window:Open("notes") end
