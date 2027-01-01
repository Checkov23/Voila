local _, V = ...
local L = V.L
local UI, Link, Phrases, Targets, Glow, Point = V.UI, V.Link, V.Phrases, V.Targets, V.Glow, V.Point

-- Tours: places one after the other, with Back and Next. There are ready ones for beginners (TourData.lua), and the
-- player's own, recorded by pointing. A tour can be sent to a friend or passed on as a text.
--
-- A tour has a title and steps, the ready ones also a key and the level they are meant for. A step has a place (a packed
-- target) and say (a phrase number or a text); name is what the place was called where it was recorded.

local Tours = { ready = {} }
V.Tours = Tours

local STEPS, OWN = 60, 60 -- the most steps in a tour, the most tours in the list
local MARK = "!Voila1!"   -- a tour as a text starts with this

-- Playing ------------------------------------------------------------------------------------------

local run -- { tour, at, way, person }: the tour that is running, and who it came from

-- The targets of a step. The ready tours may name several, the first that can be found counts; they may also be frames by
-- their bare path, or functions that look for something suitable.
local function targets(step)
	local list = {}
	for _, place in ipairs(type(step.place) == "table" and step.place or { step.place }) do
		if type(place) == "function" then
			list[#list + 1] = V.Try(place)
		else
			for part in place:gmatch("[^|]+") do
				list[#list + 1] = Targets:Unpack(part:find(":", 1, true) and part or "f:" .. part)
			end
		end
	end
	return list
end

local function locate(list)
	local best, region, words, state = 0, nil, nil, "missing"
	for _, target in ipairs(list) do
		local r, w, s = Targets:Locate(target)
		local rank = (s == true or s == "done") and 3 or s == "missing" and 1 or 2
		if rank > best then best, region, words, state = rank, r, w, s end
	end
	return region, words, state
end

-- Steps with open are about opening something: they are settled once it shows.
local function opened(step)
	for path in (step.open or ""):gmatch("[^|]+") do
		if Targets:Shows(path) then return true end
	end
	return false
end

local go

local function show()
	local tour, at = run.tour, run.at
	local step = tour.steps[at]
	local list = targets(step)
	local icon = list[1] and select(2, Targets:Describe(list[1]))
	if run.person and run.person.here then Link:Send(run.person, "T", ">", at, #tour.steps) end
	local mine = run
	Glow:Show("tour", {
		look = function()
			local region, words, state = locate(list)
			if opened(step) then return region, nil, "done" end
			return region, words, state
		end,
		who = ("%s  %d/%d"):format(tour.title, at, #tour.steps),
		phrase = Phrases:Text(step.say),
		name = not tour.key and function() return list[1] and Targets:Describe(list[1]) or step.name end or nil,
		icon = icon,
		tour = true, first = at == 1, last = at == #tour.steps, lasts = 0,
		seen = step.look or type(step.say) == "number" and (Phrases:IsSeen(step.say) or Phrases:IsQuestion(step.say)),
		stay = step.stay,
		on = function(what)
			if run ~= mine or run.at ~= at then return end
			if what == "next" then
				go(1)
			elseif what == "back" then
				go(-1)
			elseif what == "closed" then
				Tours:Stop()
			elseif what == "missing" and step.skip then
				go(run.way)
			elseif what == "done" then
				V:Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
				C_Timer.After(0.7, function()
					if run == mine and run.at == at then go(1) end
				end)
			end
		end,
	})
end

function go(way)
	local steps = run.tour.steps
	repeat run.at = run.at + way until not steps[run.at] or not opened(steps[run.at])
	if run.at < 1 then
		run.at = 0
		return go(1)
	end
	run.way = way
	if steps[run.at] then return show() end
	if run.tour.key then V.db.toursDone[run.tour.key] = true end
	Tours:Stop(true)
end

-- person: the friend who sent the tour and gets told how far it is.
function Tours:Play(tour, person)
	if run then self:Stop() end
	run = { tour = tour, at = 0, way = 1, person = person }
	go(1)
	V:Fire("TOURS")
end

function Tours:Stop(finished)
	if not run then return end
	if run.person and run.person.here then Link:Send(run.person, "T", finished and "." or "-") end
	run = nil
	Glow:Hide("tour")
	V:Fire("TOURS")
end

function Tours:Running() return run and run.tour end

function Tours:Ready(key)
	for _, tour in ipairs(self.ready) do
		if tour.key == key then return tour end
	end
end

-- Recording ----------------------------------------------------------------------------------------

local bar
local taking -- what is being recorded: { steps = the new ones, original = the tour they are for, if there is one }

local function tell()
	local tour = taking.original
	local count = #taking.steps + (tour and #tour.steps or 0)
	bar.Text:SetText((tour and V.Cut(tour.title, 40) .. "  \194\183  " or "")
		.. (count == 0 and L["Recording: point at the first thing"] or L["Recording: step %d done. Point at the next thing"]:format(count)))
	bar.Undo:SetEnabled(#taking.steps > 0)
	bar.Done:SetEnabled(count > 0)
	bar:SetWidth(UI.Wide(bar.Text) + bar.Done:GetWidth() + 118)
	Point.sink = { label = L["Step %d of your tour"]:format(count + 1), take = function(target, phrase, words)
		if #taking.steps + (tour and #tour.steps or 0) >= STEPS then return V:Print(L["A tour has room for %d steps."], STEPS) end
		table.insert(taking.steps, { place = Targets:Pack(target), say = phrase, name = words })
		V:Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
		tell()
	end }
end

local function stopRecording()
	taking, Point.sink = nil, nil
	UI.CloseDialog() -- words for a step that were still being written
	bar:Hide()
	V:Fire("TOURS")
end

local function buildBar()
	bar = UI.Panel(UIParent, "card", "VoilaRecorder")
	bar:SetFrameStrata("DIALOG")
	bar:SetHeight(44)
	UI.Movable(bar, "recorder")
	bar.Sign = UI.Picture(bar, "record", 16, "bad")
	bar.Sign:SetPoint("LEFT", 13, 0)
	bar.Text = UI.Text(bar, "normal", "bright")
	bar.Text:SetPoint("LEFT", 36, 0)
	bar.Close = UI.IconButton(bar, "close", 26, L["Discard the recording"], function()
		if #taking.steps == 0 then return stopRecording() end
		UI.Ask({ title = L["Discard the recording"], buttons = { { L["Delete"], function() if taking then stopRecording() end end, true },
			{ L["Cancel"] } } })
	end)
	bar.Close:SetPoint("RIGHT", -9, 0)
	bar.Undo = UI.IconButton(bar, "undo", 26, L["Take back the last step"], function()
		table.remove(taking.steps)
		tell()
	end)
	bar.Undo:SetPoint("RIGHT", bar.Close, "LEFT", -2, 0)
	bar.Done = UI.Button(bar, L["Done"], function() Tours:Keep() end, true)
	bar.Done:SetPoint("RIGHT", bar.Undo, "LEFT", -5, 0)
end

-- tour: one of the player's own to go on with, or nothing for a new one.
function Tours:Record(tour)
	if taking then -- one at a time: the bar tells which, and how far it is
		bar:Show()
		if tour ~= taking.original then return V:Print(L["A recording is still running. Finish it first."]) end
		return V.Window:Hide()
	end
	if not tour and #V.db.tours >= OWN then return V:Print(L["Your list is full. Delete a tour first."]) end
	if not bar then buildBar() end
	taking = { original = tour, steps = {} }
	UI.RestorePlace(bar, "recorder", "TOP", "TOP", 0, -70)
	tell()
	bar:Show()
	V.Window:Hide()
	if not V.Keys:Current() then V.Keys:Choose() end
end

function Tours:Recording() return taking ~= nil end

-- Done: an existing tour takes the steps, a new one gets a title.
function Tours:Keep()
	local done, tour = taking, taking.original
	if tour and tContains(V.db.tours, tour) then
		for _, step in ipairs(done.steps) do table.insert(tour.steps, step) end
		stopRecording()
		return V.Window:Open("tours")
	end
	if tour then -- deleted in the meantime: it lives on in the new one
		for i, step in ipairs(tour.steps) do table.insert(done.steps, i, step) end
		done.original = nil
	end
	UI.Ask({ title = L["What should the tour be called?"], line = "", most = 60, hint = L["For example: my first steps at the auction house"], buttons = {
		{ L["Save"], function(text)
			text = V.Plain(text, 60)
			if text == "" or not done.steps[1] then return true end
			if not self:Add({ title = text, steps = done.steps }) then return true end
			stopRecording()
			V.Window:Open("tours")
		end, true }, { L["Cancel"] } } })
end

function Tours:Add(tour)
	if #V.db.tours >= OWN then
		V:Print(L["Your list is full. Delete a tour first."])
		return false
	end
	tour.id = ("%x%04x"):format(time(), math.random(0, 65535))
	table.insert(V.db.tours, 1, tour)
	V:Fire("TOURS")
	return true
end

function Tours:Delete(tour)
	for i, other in ipairs(V.db.tours) do
		if other == tour then table.remove(V.db.tours, i) break end
	end
	V:Fire("TOURS")
end

-- As a text ----------------------------------------------------------------------------------------

local function compact(tour)
	local steps = {}
	for i, step in ipairs(tour.steps) do steps[i] = { step.place, Phrases:Pack(step.say), step.name or "" } end
	return { t = tour.title, s = steps }
end

-- A tour from somewhere else: only what is known and fits is taken over.
local function expand(value)
	local list = type(value) == "table" and value.s
	if type(list) ~= "table" then return nil end
	local steps = {}
	for i = 1, STEPS do
		local step = list[i]
		if type(step) ~= "table" then break end
		local target, say, name = Targets:Unpack(step[1]), Phrases:Unpack(step[2]), V.Plain(step[3], 60)
		if target and say then
			steps[#steps + 1] = { place = Targets:Pack(target), say = say, name = name ~= "" and name or nil }
		end
	end
	if #steps == 0 then return nil end
	local title = V.Plain(value.t, 60)
	return { title = title ~= "" and title or L["Tour"], steps = steps }
end

function Tours:Code(tour)
	local text = Link.Pack(compact(tour))
	return text and MARK .. text
end

function Tours:Read(code)
	code = type(code) == "string" and code:gsub("%s", "") or ""
	if code:sub(1, #MARK) ~= MARK then return nil end
	return expand(Link.Unpack(code:sub(#MARK + 1)))
end

function Tours:Export(tour)
	UI.Ask({ title = tour.title, text = L["Copy this text with Ctrl+C (Mac: Cmd+C) and pass it on. Others import it under Tours."],
		page = self:Code(tour) or "", select = true, buttons = { { L["Close"], nil, true } } })
end

function Tours:Import()
	UI.Ask({ title = L["Import a tour"], text = L["Paste the text of a tour here with Ctrl+V (Mac: Cmd+V)."], page = "", buttons = {
		{ L["Import"], function(text)
			local tour = self:Read(text)
			if not tour then
				V:Print(L["This is not a tour, or a piece is missing."])
				return true
			end
			return not self:Add(tour) -- full: the text stays until there is room
		end, true }, { L["Cancel"] } } })
end

-- To a friend --------------------------------------------------------------------------------------
-- An offer first; the steps only travel once the friend has said yes. Of a ready tour only the key does: the friend has it
-- too, in their own language.

local offered = {} -- [key] = { tour, to = { [person or the group] = { heard } } }
local PAUSE = 5    -- seconds without a new piece until the steps are asked for once more

-- A number of a step or of steps, from somebody else.
local function whole(value)
	value = tonumber(value)
	return value and value >= 1 and value <= STEPS and value % 1 == 0 and value or nil
end

function Tours:Share(tour, to)
	local key = tour.key and "@" .. tour.key or "#" .. tour.id
	local mine, trip, number = offered[key] or { to = {} }, {}, Link:Number()
	offered[key], mine.tour, mine.to[to] = mine, tour, trip
	if to == Link.GROUP then
		Link:SendGroup("T", "?", key, #tour.steps, tour.title, number)
	else
		Link:Insist(to, function() return trip.heard or mine.to[to] ~= trip end, function()
			if to.failed ~= "offline" then V:Fire("TOLD", L["No answer from %s. Both of you need Voilà for this."]:format(Link:Short(to.name))) end
		end, "T", "?", key, #tour.steps, tour.title, number)
		if to.failed or to.missed then return end -- nobody there: that is said already, or it takes another try to tell
	end
	if Link:Locked() then return end -- it waits, and that is said already, too
	V:Fire("TOLD", L["Tour offered to %s"]:format(Link:Label(to)))
end

function Tours:Steps(count)
	return count == 1 and L["1 step"] or L["%d steps"]:format(count)
end

-- Asks for the steps until all of them are here: what gets lost on the way comes again.
local function fetch(person, mine)
	local tries = 0
	Link:Expect(person, "T", 3600) -- a fight over there can hold them back for long
	person.answered = GetTime() -- is nobody there, the player hears of it (Badge.lua)
	local function look()
		if person.offer ~= mine or not person.expects.T then return end -- a newer one, or all there
		local box = person.arrives.T
		if tries == 0 or not Link:Locked() and GetTime() - (box and box.at or 0) > PAUSE then
			if person.failed == "offline" then return end
			if tries == 4 then
				return V:Fire("TOLD", box and L["This is not a tour, or a piece is missing."]
					or L["No answer from %s. Both of you need Voilà for this."]:format(Link:Short(person.name)))
			end
			tries = tries + 1
			Link:Send(person, "T", "1", mine.key)
		end
		C_Timer.After(PAUSE * tries, look) -- more patience each time: a large mirror may be on its way before it
	end
	look()
end

local function offer(person, key, count, title, number)
	key, count, title = type(key) == "string" and key:match("^[@#]%w+$"), whole(count), V.Plain(title, 60)
	if not key or #key > 24 or not count or Link:May(person.name) == false then return end
	local ready = key:sub(1, 1) == "@" and Tours:Ready(key:sub(2))
	if key:sub(1, 1) == "@" and not ready then return Link:Reply(person, "T", "u", key) end -- a newer version has more of them
	if ready then
		title, count = ready.title, #ready.steps
	elseif title == "" or not Link:Known(person) then -- a stranger's words do not get into the question
		title = L["Tour"]
	end
	local last, mine = person.offer, { key = key, number = number }
	if last and number and last.key == key and last.number == number then -- once more: the answer got lost on the way back
		return Link:Reply(person, "T", last.word, key)
	end
	person.offer = mine
	local function answer(word)
		mine.word = word
		Link:Reply(person, "T", word, key)
	end
	if V.Inbox:Ask({ person = person, kind = "tour", once = true, yes = L["Start"],
		ask = function(name) return L["%s has a tour for you: “%s” (%s)"]:format(name, title, Tours:Steps(count)) end,
		accept = function()
			mine.word = "1"
			if ready then return Tours:Play(ready, person) end
			fetch(person, mine)
		end,
		refuse = answer }) then
		answer("w")
	end
end

Link:Handle("T", function(person, word, a, b, c, d)
	if word == "?" then return offer(person, a, b, c, d) end
	if word == "1" or word == "w" or word == "r" or word == "o" or word == "u" then
		local mine = offered[a or ""]
		local trip = mine and mine.to[person]
		if not trip and not (mine and mine.to[Link.GROUP] and Link:InGroup(person)) then return end
		if trip then trip.heard = true end
		if word ~= "1" then
			-- that each one in a group is being asked is no news
			if trip or word ~= "w" then V:Fire("TOLD", Point.STATES[word]:format(Link:Short(person.name))) end
		elseif not mine.tour.key and not (person.gets == a and Link:Waits(person, "T")) then -- else it is still going out
			person.gets = a
			if not Link:SendTable(person, "T", compact(mine.tour)) then V:Print(L["This tour is too long to send. Pass it on as a text."]) end
		end
	elseif word == ">" and person == Link.partner then
		local at, count = whole(a), whole(b)
		if at and count then V:Fire("TOLD", L["%s: step %d of %d"]:format(Link:Short(person.name), at, count)) end
	elseif word == "." and person == Link.partner then
		V:Fire("TOLD", L["%s has finished the tour"]:format(Link:Short(person.name)))
	elseif word == "-" and person == Link.partner then
		V:Fire("TOLD", L["%s has ended the tour"]:format(Link:Short(person.name)))
	end
end)

Link:OnTable("T", function(person, value)
	Link:Refuse(person, "T") -- one yes, one tour
	local tour = expand(value)
	if not tour then return end
	tour.by = person.name
	Tours:Add(tour)
	V:Calm("tour", function() Tours:Play(tour, person) end)
end)

V:On("PERSON", function(person) -- blocked: the tour goes on, but nobody hears of it any more
	if run and run.person == person and Link:May(person.name) == false then run.person = nil end
end)
V:On("CLEAR", function() Tours:Stop() end)

V.commands.tours = function() V.Window:Open("tours") end
