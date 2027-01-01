local _, V = ...
local L = V.L
local UI, Link, Phrases, Targets, Glow = V.UI, V.Link, V.Phrases, V.Targets, V.Glow

-- What others show: asks once whether they may, lights up the place, and tells them what became of it.
--
-- States of a pointer, one letter each: v seen, g on the way (a window has to be opened first), n not to be found here,
-- d done, l only looked at or "Got it", x closed, o over, w waits for an answer to the question, r refused, c later (in
-- combat), u not understood.

local Inbox = {}
V.Inbox = Inbox

local STATE = { seen = "v", guided = "g", missing = "n", done = "d", closed = "x", over = "o" }
local KEEP = 40   -- seconds a question stays
local CALM = 0.7  -- so long a new one takes no clicks: the mouse may be busy with something else
local QUIET = 300 -- seconds without another question from somebody after a no, or after too many in the same time
local MANY = 3    -- questions of one person in that time, and questions that wait at once
local WAITS = 120 -- seconds a question on the screen ("What is this?") waits for its answer at least
local TEXT = 120  -- bytes of a text somebody wrote

-- Sound and voice --------------------------------------------------------------------------------

function V:Sound(name)
	local kit = SOUNDKIT and SOUNDKIT[name]
	if kit and V.db.sound then PlaySound(kit, "SFX") end
end

function V:Speak(text)
	if not V.db.speak or not C_VoiceChat then return end
	local voices = V.Try(C_VoiceChat.GetTtsVoices)
	local voice = voices and voices[1] and voices[1].voiceID
	local chosen = V.Try(C_TTSSettings and C_TTSSettings.GetVoiceOptionID, Enum.TtsVoiceType and Enum.TtsVoiceType.Standard or 0)
	for _, entry in ipairs(voices or {}) do
		if entry.voiceID == chosen then voice = chosen end
	end
	if not voice then return end
	text = text:gsub("[<>&]", " ") -- marks the voice would take as commands
	V.Try(C_VoiceChat.SpeakText, voice, text, V.Try(C_TTSSettings.GetSpeechRate) or 0, V.Try(C_TTSSettings.GetSpeechVolume) or 100, false)
end

-- History ----------------------------------------------------------------------------------------

-- entry: name, place (packed), phrase, mine (true: the player showed it), words (what it was called)
function V:Remember(name, place, phrase, mine, words)
	local history = V.db.history
	table.insert(history, 1, { name = name, place = place, phrase = phrase, mine = mine or nil, words = words, at = time() })
	history[31] = nil
	V:Fire("HISTORY")
end

-- A phrase as it travels: a number, or a text behind an equals sign. most: so many bytes are left for it.
function Phrases:Pack(phrase, most)
	return type(phrase) == "number" and tostring(phrase) or "=" .. V.Cut(phrase, math.min(TEXT, most or TEXT))
end
function Phrases:Unpack(field)
	if type(field) ~= "string" then return nil end
	if field:sub(1, 1) == "=" then
		local text = V.Plain(field:sub(2), TEXT)
		return text ~= "" and text or nil
	end
	local number = tonumber(field)
	return number and self:Known(number) and number or nil
end

-- Showing ----------------------------------------------------------------------------------------

local later = {} -- [person] = the newest pointer of theirs that came in combat, for after it

-- Tells the friend what became of a pointer, and remembers it for the case that the message gets lost.
local function tell(pointer, letter)
	pointer.person.state = letter
	Link:Reply(pointer.person, "A", pointer.id, letter)
end

-- Whether a look is enough. A place on the map or a character cannot be clicked away like a button, and a question is
-- over when it has been answered.
local GROUNDS = { map = true, here = true, unit = true }
local function seen(phrase, target)
	return not Phrases:IsQuestion(phrase) and (Phrases:IsSeen(phrase) or GROUNDS[Targets:Group(target)] == true)
end

local function lasts(phrase)
	local seconds = V.db.duration
	return seconds > 0 and Phrases:IsQuestion(phrase) and math.max(seconds, WAITS) or seconds
end

function Inbox:Show(pointer)
	local person = pointer.person
	if InCombatLockdown() and not V.db.inCombat then
		later[person] = pointer
		return tell(pointer, "c")
	end
	local name, icon = Targets:Describe(pointer.target)
	local phrase = Phrases:Text(pointer.phrase)
	pointer.job = {
		look = function() return Targets:Locate(pointer.target) end,
		who = L["%s shows you"]:format(Link:Short(person.name)),
		phrase = phrase,
		name = function() return Targets:Describe(pointer.target) or pointer.name end,
		icon = icon,
		seen = seen(pointer.phrase, pointer.target),
		stay = Phrases:IsQuestion(pointer.phrase),
		lasts = lasts(pointer.phrase),
		on = function(what, where)
			if what == "answer" then return self:Answer(pointer, where) end
			local letter = what == "done" and (pointer.job.seen or not where) and "l" or STATE[what]
			if letter and not (what == "over" and pointer.answered) then tell(pointer, letter) end
			if what == "done" then V:Sound("IG_MAINMENU_OPTION_CHECKBOX_ON") end
		end,
	}
	if not Link.partner then Link:SetPartner(person, true) end -- so the own key points back without a question
	Glow:Show(person.name, pointer.job)
	V:Sound("UI_BNET_TOAST")
	V:Speak(name and phrase .. ": " .. name or phrase)
	V:Remember(person.name, Targets:Pack(pointer.target), pointer.phrase, false, name or pointer.name)
end

-- The menu with ready answers.
function Inbox:Answer(pointer, where)
	local person = pointer.person
	local entries = { { L["Answer %s"]:format(Link:Short(person.name)), title = true } }
	-- settled: with this answer nothing is left to do there
	local function answer(reply, settled)
		person.answered = GetTime() -- is nobody there, the player hears of it (Badge.lua)
		if Link:Gone(person) then return true end
		pointer.answered = true
		Link:Sure(person, function()
			if person.failed ~= "offline" then V:Fire("TOLD", L["No answer from %s. Both of you need Voilà for this."]:format(Link:Short(person.name))) end
		end, "E", pointer.id, reply)
		local mark = pointer.job and (settled or Phrases:IsQuestion(pointer.phrase)) and Glow:Get(person.name)
		if mark and mark.job == pointer.job then mark:Finish() end
	end
	for _, number in ipairs(Phrases.REPLIES) do
		entries[#entries + 1] = { Phrases:Reply(number), function() answer(number, number <= 2) end } -- got it, done
	end
	entries[#entries + 1] = { L["Write something …"], function()
		UI.Ask({ title = L["Answer %s"]:format(Link:Short(person.name)), line = "", most = TEXT, hint = L["Your answer"], buttons = { { L["Send"], function(text)
			return text == "" or answer(Phrases:Pack(text)) -- not sent: the words stay there
		end, true }, { L["Cancel"] } } })
	end, icon = "pen" }
	local target = pointer.target
	if target and target.k == "p" and V.Try(C_Map and C_Map.CanSetUserWaypointOnMap, target.map) then
		table.insert(entries, 2, { L["Set a waypoint there"], function()
			pointer.answered = true
			if V.Try(C_Map.SetUserWaypoint, UiMapPoint.CreateFromCoordinates(target.map, target.x / 10000, target.y / 10000)) ~= false then
				V.Try(C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint, true)
			end
		end, icon = "pin" })
	end
	UI.Menu(where, entries)
end

-- The question -----------------------------------------------------------------------------------

local card
local asking = {} -- what waits for an answer, one question for each person and kind; the first one shows

local function close()
	if not card then return end
	card.open = nil
	card:Hide()
end

local function build()
	card = UI.Panel(UIParent, "card", "VoilaRequest")
	card:SetFrameStrata("FULLSCREEN_DIALOG") -- and above the lights of others
	card:SetFrameLevel(100)
	UI.Movable(card, "request")
	card:Hide()
	table.insert(UISpecialFrames, "VoilaRequest") -- Escape puts it away, which is no answer (OnHide)
	local function decide(word)
		return function() if card.age >= CALM then Inbox:Decide(word) end end
	end
	card.Icon = UI.Picture(card, "hand", 40)
	card.Icon:SetPoint("TOPLEFT", 14, -14)
	card.Text = UI.Text(card, "normal", "text")
	card.Text:SetPoint("TOPLEFT", 64, -14)
	card.Text:SetSpacing(3)
	card.Yes = UI.Button(card, L["Show me"], decide("once"), true)
	card.Always = UI.Button(card, L["Always"], decide("always"))
	card.No = UI.Button(card, L["Not now"], decide("no"))
	card.Never = UI.IconButton(card, "block", 26, L["Never again from this player"], decide("never"))
	UI.Tip(card.Always, L["Always"], function()
		return asking[1] and asking[1].kind == "mirror" and L["From now on this player may always look at your bars and bags. You can change it in the window under Friends."]
			or L["From now on this player may always show you things. You can change it in the window under Friends."]
	end)
	card.Yes:SetPoint("BOTTOMLEFT", 14, 13)
	card.Always:SetPoint("LEFT", card.Yes, "RIGHT", 6, 0)
	card.No:SetPoint("LEFT", card.Always, "RIGHT", 6, 0)
	card.Never:SetPoint("LEFT", card.No, "RIGHT", 6, 0)
	card:SetScript("OnUpdate", function(self, elapsed)
		self.age, self.left = self.age + elapsed, self.left - elapsed
		self:SetAlpha(math.min(1, 0.25 + self.age / CALM))
		if self.left <= 0 then Inbox:Decide() end
	end)
	card:SetScript("OnHide", function(self)
		if not self.open or self:IsShown() then return end -- the addon did it, or the whole screen is hidden
		self.open = nil
		C_Timer.After(0, function() Inbox:Decide() end)
	end)
end

-- same: the question that shows has got newer contents.
local function ask(same)
	local pointer = asking[1]
	if not pointer or InCombatLockdown() and not V.db.inCombat then return close() end
	if not card then build() end
	local who = "|cfffac25c" .. pointer.person.name .. "|r"
	card.Text:SetText(pointer.ask and pointer.ask(who) or L["%s wants to show you something on your screen."]:format(who))
	card.Always:SetShown(not pointer.once)
	card.No:ClearAllPoints()
	card.No:SetPoint("LEFT", pointer.once and card.Yes or card.Always, "RIGHT", 6, 0)
	card.Yes:SetLabel(pointer.yes or L["Show me"])
	UI.RestorePlace(card, "request", "TOP", "TOP", 0, -120)
	local width = math.max(340, 14 + card.Yes:GetWidth() + (pointer.once and 0 or card.Always:GetWidth() + 6) + card.No:GetWidth() + 6 + 26 + 6 + 14)
	card.Text:SetWidth(width - 80)
	card:SetSize(width, math.max(58, math.ceil(card.Text:GetStringHeight()) + 28) + 42)
	if not (same and card.open) then
		card.left, card.age = KEEP, 0
		card:SetAlpha(0.25)
	end
	card.open = true
	card:Show()
end

V:OnEvent("PLAYER_REGEN_ENABLED", function()
	local waited = later
	later = {}
	for person, pointer in pairs(waited) do
		if Link:May(person.name) then Inbox:Show(pointer) end
	end
	if asking[1] and not (card and card:IsShown()) then ask() end
end)

-- What somebody has shown or asked is over: all of it, or only what fits(pointer) picks.
local function drop(person, fits)
	local first = asking[1]
	if later[person] and (not fits or fits(later[person])) then later[person] = nil end
	for i = #asking, 1, -1 do
		if asking[i].person == person and (not fits or fits(asking[i])) then table.remove(asking, i) end
	end
	if asking[1] ~= first then ask() end
end

local function class(pointer) return pointer.kind == "mirror" and "mirror" or "trust" end

local function silence(person, kind)
	person.quiet = person.quiet or {}
	person.quiet[kind] = GetTime() + QUIET
end

-- The answer that is no yes. letter: r no, o none came.
local function refuse(pointer, letter)
	if pointer.refuse then pointer.refuse(letter) elseif pointer.target then tell(pointer, letter) end
end

-- Puts a question about a person. pointer: one to show, or for other questions: person, kind, ask(name) for the words, yes
-- for the button, once (no "Always"), accept(always) and refuse(letter).
-- Returns true while it waits for its answer; otherwise the answer was no without a question.
function Inbox:Ask(pointer)
	local person, kind, now = pointer.person, class(pointer), GetTime()
	for i, other in ipairs(asking) do
		if other.person == person and other.kind == pointer.kind then -- only the newest counts
			if other.target and not pointer.target then return true end
			asking[i] = pointer
			if i == 1 then ask(true) end
			return true
		end
	end
	if person.quiet and (person.quiet[kind] or 0) > now then return refuse(pointer, "r") end
	local asked = person.asked
	if not asked or now - asked.from > QUIET then
		asked = { from = now, count = 0 }
		person.asked = asked
	end
	asked.count = asked.count + 1
	if asked.count > MANY then
		silence(person, kind)
		return refuse(pointer, "r")
	end
	if #asking >= MANY then -- somebody known takes the place of a stranger who waits behind the first
		local place = Link:Known(person) and #asking or 1
		while place > 1 and Link:Known(asking[place].person) do place = place - 1 end
		if place == 1 then return refuse(pointer, "o") end
		table.remove(asking, place)
	end
	asking[#asking + 1] = pointer
	if #asking == 1 then
		ask()
		V:Sound("UI_BNET_TOAST")
	end
	return true
end

local function allow(person, always)
	person.mayPoint = true
	if always then Link:Kept(person.name).trust = "always" end
end

-- Somebody who is neither a friend nor in the group wants to connect. Their addon hears of this one only after a yes.
function Inbox:Hello(person)
	if (person.hushed or 0) > GetTime() then return end
	self:Ask({ person = person, yes = L["Connect"],
		ask = function(name) return L["%s would like to connect with you, to show you things on your screen."]:format(name) end,
		accept = function(always)
			allow(person, always)
			if not Link.partner then Link:SetPartner(person, true) end
			Link:Greet(person)
			if Link.partner == person then V:Fire("TOLD", L["Connected. Point at something!"]) end
		end })
end

V:On("PARTNER", function(partner) -- chosen by the player: there is nothing left to ask
	if partner and partner ~= Link.GROUP then drop(partner, function(pointer) return not pointer.target and not pointer.kind end) end
end)

function Inbox:Withdraw(person, kind)
	drop(person, function(pointer) return pointer.kind == kind end)
end

-- Never again: nothing of this person comes through, and what is here of them goes (PERSON below).
function Inbox:Block(person)
	local kept = Link:Kept(person.name)
	kept.trust, kept.mirror = "never", "never"
	person.mayPoint, person.maySee = nil, nil
	if Link.partner == person then Link:End() end
	V:Print(L["You will hear nothing more from %s. You can change that in the window under Friends."], person.name)
end

V:On("PERSON", function(person)
	if not person then return end
	if Link:May(person.name) == false then Glow:Hide(person.name) end
	drop(person, function(pointer) return Link:May(person.name, pointer.kind) == false end)
end)

-- word: "once" (for this session), "always", "no", "never"; nothing: no answer came.
function Inbox:Decide(word)
	local pointer = table.remove(asking, 1)
	if pointer then
		local person = pointer.person
		if word == "once" or word == "always" then
			person.asked = nil
			if person.quiet then person.quiet[class(pointer)] = nil end
			if pointer.accept then
				pointer.accept(word == "always")
			else
				allow(person, word == "always")
				self:Show(pointer)
			end
		elseif word == "never" then
			self:Block(person)
		else
			if word then
				silence(person, class(pointer))
			elseif not pointer.target and not pointer.kind then
				person.hushed = GetTime() + 12 -- the same hello comes three times
			end
			refuse(pointer, word and "r" or "o")
		end
		V:Fire("PERSON", person)
	end
	ask()
end

-- Messages ---------------------------------------------------------------------------------------

Link:Handle("P", function(person, id, phrase, place, name)
	id = tonumber(id)
	if not id or id % 1 ~= 0 or id < 1 or id > 99999999 then return end
	local may = Link:May(person.name)
	if may == false then return end
	phrase = Phrases:Unpack(phrase)
	local target = phrase and Targets:Unpack(place)
	if not target then return Link:Reply(person, "A", id, "u") end
	target.from = person.name
	-- the same pointer again: what was told about it got lost on the way back
	if person.last == id then
		if person.state then Link:Reply(person, "A", id, person.state) end
		return
	end
	person.last, person.state = id, nil
	local pointer = { person = person, id = id, phrase = phrase, target = target, name = V.Plain(name, 60) }
	if pointer.name == "" then pointer.name = nil end
	if may then
		Inbox:Show(pointer)
	elseif Inbox:Ask(pointer) then
		tell(pointer, "w")
	end
end)

Link:Handle("C", function(person, id)
	if id == "*" or tonumber(id) == person.last then Glow:Hide(person.name) end
	drop(person, function(pointer) return pointer.target ~= nil end)
end)

V:On("BYE", function(person)
	Glow:Hide(person.name)
	drop(person)
end)

V:On("CLEAR", function()
	later = {}
	Glow:HideAll()
	wipe(asking)
	close()
end)

-- Only on the own screen: a trial, or something from the history once more. answer: what the answer button does (none
-- without it); done: runs when it is over.
function Inbox:Local(who, target, phrase, words, answer, done)
	self.shown = Targets:Pack(target) -- for /voila report
	local _, icon = Targets:Describe(target)
	Glow:Show("local", {
		look = function() return Targets:Locate(target) end,
		who = who, phrase = Phrases:Text(phrase), icon = icon,
		name = function() return Targets:Describe(target) or words end,
		seen = seen(phrase, target), stay = Phrases:IsQuestion(phrase), lasts = V.db.duration, mute = not answer,
		on = function(what, where)
			if what == "answer" and answer then answer(where) end
			if done and (what == "done" or what == "closed" or what == "over") then done(what) end
		end,
	})
end

function Inbox:Replay(entry)
	local target = Targets:Unpack(entry.place)
	if not target then return end
	self:Local(entry.mine and L["You showed this"] or L["%s showed you this"]:format(Link:Short(entry.name)), target, entry.phrase,
		entry.words, not entry.mine and function(where) self:Answer({ person = Link:Person(entry.name), id = 0, target = target }, where) end)
end
