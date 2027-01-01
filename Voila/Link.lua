local _, V = ...
local L = V.L

-- The line to other players: who they are, who may do what, and how a message gets across. Small messages that are
-- urgent (pointers, answers) and large ones (a mirror, a tour) go through two lines, so a large one never holds up a
-- small one.
--
-- A message is one letter behind the number of the protocol (in a whisper a small one follows, see Ways), then its fields,
-- parted by tabs:
--   H hello   "?" = please answer, version, language, class
--   P pointer number, phrase number or =text, place (Targets.lua), what it was called
--   A state   number, one letter: what became of the pointer (Inbox.lua)
--   E answer  number, reply number or =text
--   K got it  number of what had ~number as its last field (Link:Sure)
--   C clear   number, or * for all
--   M mirror  ? ask, 1 allowed, 0 refused, o no reaction, + still looking (and what has arrived), - no longer, . ended by
--             the one who shows (Mirror.lua)
--   N note    place, text, number; what became of it: 1 taken, ? being asked, 0 no, each with the number (Notes.lua)
--   T tour    ? offer (key, steps, title, number), 1 send it, what becomes of the offer: w r o u, as with a pointer (Point.STATES),
--             each with the key; > at step (number, of how many), . finished, - ended (Tours.lua)
--   B bye
--   D data    transfer, piece, pieces, kind, data (only in the second line)

local Link = { people = {} }
V.Link = Link

local PREFIX, BULK = "Voila", "VoilaD"
local PROTOCOL = "1"
local PIECE = 220            -- bytes of data in one message (255 is the most the game takes)
local PIECES = 60            -- a larger transfer is refused
local BURST, REFILL = 9, 1.05 -- the game takes ten messages at once, then one a second
local ANSWER = 3.5           -- seconds until another way to the same person is tried
local STALE = 20             -- an urgent message that could not leave for so long is dropped: it would only confuse

local function now() return GetTime() end

-- Names ------------------------------------------------------------------------------------------
-- In Forever a player has a first name and a surname, and no realm. The game writes them with a space or a hyphen,
-- depending on the place, so the addon keeps one spelling of its own.

function Link:Name(name)
	name = V.Plain(V.Safe(name), 100)
	local first, last = name:match("^([^%s%-]+)[%s%-]+([^%s%-]+)")
	if first and V.Try(RegionalUniqueNamesEnabled) ~= false then return first .. " " .. last end
	return first and not name:find("%s") and first or name
end

function Link:Short(name)
	return name and (name:match("^(%S+)") or name) or ""
end

function Link:UnitName(unit)
	local first, last = V.Try(UnitNameUnmodified or UnitName, unit)
	if not first or first == "" or first == UNKNOWNOBJECT then return nil end -- the last: not loaded yet
	return self:Name(last and last ~= "" and first .. " " .. last or first)
end

local function same(a, b)
	if a == b then return true end
	return strcmputf8i ~= nil and V.Try(strcmputf8i, a, b) == 0
end

function Link:IsMe(name)
	return same(name, self:UnitName("player") or "")
end

-- People -----------------------------------------------------------------------------------------

-- The units of the own group without the player.
function Link:Units()
	local list = {}
	local raid = IsInRaid()
	for i = 1, raid and GetNumGroupMembers() or GetNumSubgroupMembers() do
		local unit = (raid and "raid" or "party") .. i
		if UnitExists(unit) and V.Try(UnitIsUnit, unit, "player") ~= true then list[#list + 1] = unit end
	end
	return list
end

function Link:UnitOf(name)
	for _, unit in ipairs(self:Units()) do
		if same(self:UnitName(unit) or "", name) then return unit end
	end
	return nil
end

-- Whether somebody is in the player's group. As long as the game does not know every name there, right after somebody has
-- joined, it counts that they have spoken over its channel.
function Link:InGroup(person)
	if self:UnitOf(person.name) then return true end
	for _, unit in ipairs(person.member and self:Units() or {}) do
		if not self:UnitName(unit) then return true end
	end
	return false
end

-- Friends from Battle.net who are in this game right now: calls fn(name, id of their game, class).
local function eachFriend(fn)
	local count = V.Try(BNGetNumFriends) or 0
	for i = 1, count do
		for j = 1, V.Try(C_BattleNet and C_BattleNet.GetFriendNumGameAccounts, i) or 0 do
			local info = V.Try(C_BattleNet.GetFriendGameAccountInfo, i, j)
			local name = info and V.Get(info, "characterName")
			if name and name ~= "" and V.Get(info, "clientProgram") == (BNET_CLIENT_WOW or "WoW")
				and V.Get(info, "wowProjectID") == WOW_PROJECT_ID then
				if fn(Link:Name(name), V.Get(info, "gameAccountID"), V.Get(info, "classFilename")) then return end
			end
		end
	end
end

-- Everybody one could point things out to: the group first, then friends who are online.
function Link:Candidates()
	local list, seen = {}, {}
	local function add(name, kind, class)
		if not name or name == "" or seen[name] or self:IsMe(name) then return end
		seen[name] = true
		list[#list + 1] = { name = name, kind = kind, class = class }
	end
	for _, unit in ipairs(self:Units()) do
		if V.Try(UnitIsConnected, unit) ~= false then add(self:UnitName(unit), "group", (select(2, V.Try(UnitClass, unit)))) end
	end
	eachFriend(function(name, _, class) add(name, "friend", class) end)
	for i = 1, V.Try(C_FriendList and C_FriendList.GetNumFriends) or 0 do
		local info = V.Try(C_FriendList.GetFriendInfoByIndex, i)
		if info and V.Get(info, "connected") then
			local name = V.Get(info, "name")
			add(name and self:Name(name), "friend", (select(2, V.Try(GetPlayerInfoByGUID, V.Get(info, "guid")))))
		end
	end
	return list
end

-- Whether somebody is a friend, and whether the game says that they are not online.
function Link:IsFriend(name)
	local found = false
	eachFriend(function(other)
		found = found or same(other, name)
		return found
	end)
	if found then return true end
	for i = 1, V.Try(C_FriendList and C_FriendList.GetNumFriends) or 0 do
		local info = V.Try(C_FriendList.GetFriendInfoByIndex, i)
		local other = info and V.Get(info, "name")
		if other and same(self:Name(other), name) then return true, V.Get(info, "connected") == false end
	end
	return false
end

-- Ways -------------------------------------------------------------------------------------------
-- A way to somebody is "BN", over Battle.net, or the name a whisper goes to. How the game wants that name written it does
-- not say; a wrong spelling brings an error, a line in the chat, or nothing at all. So every whisper carries the spelling it
-- went to: whoever has got one knows from then on which is right, for everybody. person.good is the way the last message
-- came, the sure one; person.dead[way] is when a way has failed.

local BN = "BN"
local REST = 30 -- seconds until a way that has failed is tried again, as long as there is another
local proven    -- what whispers need between first name and surname, " " or "-", once one has arrived

local function gameOf(person) -- the number of their game on Battle.net: another one after each login
	if now() >= (person.gameTill or 0) then
		person.game, person.gameTill = nil, now() + 5
		eachFriend(function(name, id)
			if same(name, person.name) then person.game = id end
			return person.game
		end)
	end
	return person.game
end

-- A trial account, or one without game time, gets addon messages, but the game sends none of its own. Of those over Battle.net
-- it does not say so. Returns the words for it, or nil.
function Link:Trial(person)
	return not (person and person.good == BN) and V.Try(GameLimitedMode_IsActive) == true and L["Your trial account can only receive, not send"] or nil
end

-- What to say where nothing comes back.
local SILENT = {
	partner = L["No answer yet: offline, no Voilà, or a trial account"],
	pointer = L["No answer from %s yet: still being asked, no Voilà, or a trial account."],
	group = L["Nobody in the group has answered: no Voilà, or trial accounts."],
	both = L["No answer from %s. Both of you need Voilà and an account with game time for this."],
}
function Link:Silent(what, person)
	return self:Trial(person) or SILENT[what]:format(person and self:Short(person.name))
end

-- The ways that have not failed lately: the sure one first, then the likeliest.
local function ways(person)
	local list = {}
	local function add(way)
		if now() - (person.dead[way] or -REST) >= REST then table.insert(list, way == person.good and 1 or #list + 1, way) end
	end
	if gameOf(person) then add(BN) end
	local first, last = person.name:match("^(%S+) (.+)$")
	if first then
		local consts = Constants and Constants.CharacterNameSeparatorConsts
		local sign = proven or person.sign or consts and consts.CHARACTERNAME_SURNAME_SEPARATOR or " "
		add(first .. sign .. last)
		if not proven then add(first .. (sign == "-" and " " or "-") .. last) end
	else
		add(person.name)
	end
	return list
end

-- The way to use now. Have all failed, it starts again with the first.
local function wayTo(person)
	if not ways(person)[1] then wipe(person.dead) end
	return ways(person)[1]
end

-- What is known of a person in this session. Made on first use.
function Link:Person(name)
	local person = self.people[name]
	if person then return person end
	for other, known in pairs(self.people) do
		if same(other, name) then return known end
	end
	for other in pairs(V.db.people) do -- saved in another spelling
		if same(other, name) then name = other break end
	end
	person = { name = name, dead = {} }
	self.people[name] = person
	return person
end

-- What is kept of a person for good (saved settings).
function Link:Kept(name)
	local people, person = V.db.people, self.people[name]
	if type(people[name]) ~= "table" then people[name] = {} end
	people[name].class = person and person.class or people[name].class -- for the picture in the list
	return people[name]
end

-- Who may point things out here, or look at the mirror, without a question. what: "trust", "mirror" or "note" (as trust, but
-- for something that stays it is not enough to be in the same group).
-- Returns true, false (never, not even a question) or nil (ask).
function Link:May(name, what)
	local kept = V.db.people[name]
	local mirror = what == "mirror"
	local word = type(kept) == "table" and kept[mirror and "mirror" or "trust"] or nil
	if word == "never" then return false end
	if V.Try(C_FriendList and C_FriendList.IsIgnored, name) == true then return false end
	local person = self:Person(name)
	if word == "always" or person[mirror and "maySee" or "mayPoint"] then return true end
	if mirror then return nil end
	if person == self.partner and self.chosen then return true end
	local trust = V.db.trust
	if trust == "none" then return nil end
	if self:IsFriend(name) then return true end
	return trust == "group" and what ~= "note" and self:InGroup(person) or nil
end

-- Whether somebody may hear of this addon without the player's doing: who may point here, the partner, the own group and
-- friends. Everybody else learns nothing before a yes, not even that it is there.
function Link:Known(person)
	local may = self:May(person.name)
	if may ~= nil then return may end
	return person == self.partner or self:InGroup(person) or self:IsFriend(person.name)
end

-- What goes out by itself, without the player having decided anything: only to people who may hear of the addon. As long as no
-- whisper has got there (theirs came through the group) it is open how the game wants the name, so it goes out until one has.
function Link:Reply(person, ...)
	if not self:Known(person) then return end
	if person.good or proven then self:Send(person, ...) else self:Sure(person, nil, ...) end
end

-- Sending ----------------------------------------------------------------------------------------

local RESULT = Enum and Enum.SendAddonMessageResult or {}
local SUCCESS, THROTTLED, CHANNEL, LOCKED = RESULT.Success or 0, RESULT.AddonMessageThrottle or 3, RESULT.ChannelThrottle or 8,
	RESULT.AddOnMessageLockdown or 11
local OFFLINE = RESULT.TargetOffline or 12

local function groupChannel()
	if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
	return IsInRaid() and "RAID" or IsInGroup() and "PARTY" or nil
end

-- Whether the game holds addon messages back right now (boss fights and other places it closes).
function Link:Locked()
	return V.Try(C_ChatInfo and C_ChatInfo.InChatMessagingLockdown) == true
end

local function hand(prefix, person, way, text)
	if way == BN then
		local id = gameOf(person)
		local result = id and V.Try(C_BattleNet.SendGameData, id, prefix, text) or OFFLINE
		if result == SUCCESS then return result end
		person.gameTill = nil -- they may have logged in again since
		if not gameOf(person) or person.game == id then return result end
		return V.Try(C_BattleNet.SendGameData, person.game, prefix, text)
	end
	local channel = person and "WHISPER" or groupChannel()
	if not channel then return OFFLINE end -- the group is gone
	local sign = person and way:match("[ %-]")
	if sign then text = text:gsub("%u", sign == " " and "%0s" or "%0h", 1) end
	return V.Try(C_ChatInfo and C_ChatInfo.SendAddonMessage, prefix, text, channel, way)
end

-- What waits to go out: { text, person or nothing for the group, letter, stale = when it is too late for it, waits (below),
-- what = kind of data, way = the only one it may take, again = runs when that one fails, over() = true: not needed any more,
-- sent = when it went out }.
local lines = {
	[PREFIX] = { prefix = PREFIX, tokens = BURST, at = 0, list = {} },
	[BULK] = { prefix = BULK, tokens = BURST, at = 0, list = {} },
}

-- What waits as long as the game holds messages back, instead of being dropped: by its letter, or that and its first word.
-- True: the player has sent it on purpose and is told that it goes out afterwards. The others the addon sends by itself.
local WAITS = { P = true, N = true, E = true, ["T?"] = true, ["T1"] = true, ["M?"] = true, H = false, C = false, B = false, K = false }
for _, word in ipairs({ "N1", "N?", "No", "N0", "Nu", "Tw", "Tr", "To", "Tu", "M1", "M0", "Mo", "M-", "M." }) do WAITS[word] = false end

local pump
local function later(line, seconds)
	if line.waits then return end
	line.waits = true
	C_Timer.After(seconds, function()
		line.waits = nil
		pump(line)
	end)
end

local said = {} -- [name] = { person, entry, at }: whispers the game has taken; that there is nobody it says a moment later

-- Nobody there: what waits for this person can go. quiet: the player has sent nothing that they wait for.
local function unreachable(person, why, quiet)
	for _, line in pairs(lines) do
		for i = #line.list, 1, -1 do
			if line.list[i].person == person and not line.list[i].again then table.remove(line.list, i) end
		end
	end
	person.failed, person.here = why, false
	if why == "error" and Link:Trial(person) then person.silent = true end -- nothing of ours gets there, so there is no answer to wait for
	V:Fire("PERSON", person)
	if why == "offline" and not quiet then V:Fire("OFFLINE", person) end
end

-- Whether the game itself says that they are not there: then nothing needs to go out to find out.
function Link:Gone(person)
	local _, off = self:IsFriend(person.name)
	if off then unreachable(person, "offline") end
	return off
end

local function failed(person, way, why, entry)
	-- They were here a moment ago, and this way is a good one: of somebody in a loading screen the game may say the same. The
	-- next tries tell, unless the list of friends knows already.
	if why == "offline" and way ~= BN and (proven or way == person.good) and entry.again and person.here and (person.missed or 0) < 2
		and not select(2, Link:IsFriend(person.name)) then
		person.missed, entry.sent = (person.missed or 0) + 1, now()
		return
	end
	person.dead[way] = now()
	if not ways(person)[1] then unreachable(person, why, entry.waits == nil) end
	if entry.again then entry.again() end
end

V:OnEvent("CHAT_MSG_SYSTEM", function(text)
	text = V.Safe(text)
	local words = ERR_CHAT_PLAYER_NOT_FOUND_S
	if not text or type(words) ~= "string" then return end
	for name, whisper in pairs(said) do
		if now() - whisper.at < 5 and strlower(text) == strlower(words:format(name)) then
			said[name] = nil
			return failed(whisper.person, name, "offline", whisper.entry)
		end
	end
end)

function pump(line)
	local t = now()
	line.tokens = math.min(BURST, line.tokens + (t - line.at) / REFILL)
	line.at = t
	while line.list[1] do
		local entry = line.list[1]
		local person = entry.person
		if entry.stale and t > entry.stale or entry.over and entry.over() then
			table.remove(line.list, 1)
		elseif line.tokens < 1 then
			return later(line, 0.35)
		else
			local way = person and (entry.way or wayTo(person))
			local result = hand(line.prefix, person, way, entry.text)
			if result == LOCKED then
				for _, other in ipairs(line.list) do
					if other.stale and other.waits ~= nil and not other.held then
						-- a boss fight is over by then; what was shown longer ago, in a dungeon that is closed as a whole, means nothing any more
						other.held, other.stale = true, other.letter == "P" and t + 600 or nil
						if other.waits then V:Fire("LOCKED") end
					end
				end
				return later(line, 2)
			elseif result == THROTTLED or result == CHANNEL then
				line.tokens = 0
				return later(line, 1)
			end
			line.tokens = line.tokens - 1
			if person and result ~= SUCCESS then
				if entry.again then table.remove(line.list, 1) end -- else it stays for the next way
				failed(person, way, result == OFFLINE and "offline" or "error", entry)
			else
				table.remove(line.list, 1)
				entry.sent = t
				if person then
					if way ~= BN then said[way] = { person = person, entry = entry, at = t } end
					if person.failed then
						person.failed = nil
						V:Fire("PERSON", person)
					end
				end
			end
		end
	end
end

local function put(person, text, way, again, over)
	local line = lines[PREFIX]
	local letter, word = text:match("(%u)\t?([^\t]*)")
	local waits = WAITS[letter .. word]
	if waits == nil then waits = WAITS[letter] end
	-- a newer pointer takes the place of one that still waits, and one taken back stays here
	for i = (letter == "P" or letter == "C" or letter == "B") and #line.list or 0, 1, -1 do
		local other = line.list[i]
		if other.letter == "P" and other.person == person and other.text ~= text then table.remove(line.list, i) end
	end
	local entry = { person = person, text = text, letter = letter, waits = waits, stale = now() + STALE, way = way, again = again, over = over }
	line.list[#line.list + 1] = entry
	pump(line)
	return entry
end

local function join(letter, ...)
	local fields = { PROTOCOL .. letter, ... }
	for i = 2, select("#", ...) + 1 do fields[i] = tostring(fields[i] or ""):gsub("[%z\1-\31]", " ") end
	return table.concat(fields, "\t")
end

function Link:Send(person, letter, ...)
	put(person, join(letter, ...))
end

-- A number for what goes out until an answer comes, eight digits at most. It counts on from the clock: nobody over there has
-- met it before, not even from the time before a reload.
local count = time() % 90000000
function Link:Number()
	count = count + 1
	return count
end

-- Sends something that is to bring an answer. Without one it goes out again: the sure way first, if there is one (its
-- silence may just be a loading screen), then the others, then the first once more; where the game refuses it, the next
-- follows at once. settled(): is it over? silent(): nobody has answered.
function Link:Insist(person, settled, silent, letter, ...)
	local text, turn, used = join(letter, ...), 0, {}
	wayTo(person) -- have all failed before, they count again
	local function try()
		if settled() then return end
		local list, way, tries = ways(person), nil, 0
		for _, other in ipairs(list) do
			used[other] = used[other] or 0
			tries = tries + used[other]
			if not way or used[other] < used[way] then way = other end
		end
		if not way or tries >= math.max(3, #list + 1) then
			-- came over Battle.net the last time, and that says now they are not in the game
			if person.good == BN and not gameOf(person) and not person.failed then unreachable(person, "offline") end
			return silent()
		end
		used[way], turn = used[way] + 1, turn + 1
		local mine, entry = turn, nil
		local function again() if mine == turn then try() end end
		local function wait() -- the time for an answer counts from when it has gone out
			if mine ~= turn then return end
			local waits = tContains(lines[PREFIX].list, entry)
			if not waits and not entry.sent then return settled() or silent() end -- could not leave for too long
			local rest = waits and ANSWER or ANSWER - (now() - entry.sent)
			if rest > 0.05 then C_Timer.After(rest, wait) else try() end
		end
		entry = put(person, text, way, again, settled)
		C_Timer.After(ANSWER, wait)
	end
	try()
end

function Link:SendGroup(letter, ...)
	if not groupChannel() then return false end
	put(nil, join(letter, ...))
	return true
end

function Link:HasGroup()
	return groupChannel() ~= nil
end

-- Large things -----------------------------------------------------------------------------------

local transfers = 0
local takers = {}

local function pack(value)
	local text = V.Try(C_EncodingUtil and C_EncodingUtil.SerializeCBOR, value)
	text = text and V.Try(C_EncodingUtil.CompressString, text)
	return text and V.Try(C_EncodingUtil.EncodeBase64, text)
end

local function unpack64(text)
	if type(text) ~= "string" or #text > PIECE * PIECES or text:find("[^%w%+/=]") then return nil end
	local value = V.Try(C_EncodingUtil and C_EncodingUtil.DecodeBase64, text)
	value = value and V.Try(C_EncodingUtil.DecompressString, value)
	if type(value) ~= "string" or #value > 200000 then return nil end
	value = V.Try(C_EncodingUtil.DeserializeCBOR, value)
	return type(value) == "table" and value or nil
end
Link.Pack, Link.Unpack = pack, unpack64

-- Sends a table (or the text Link.Pack made of one). what: letters for the kind; a newer one of the same kind to the same
-- person replaces what still waits. Returns its number, or false if it is too large.
function Link:SendTable(person, what, value)
	local text = type(value) == "string" and value or pack(value)
	local count = text and math.ceil(#text / PIECE) or 0
	if count == 0 or count > PIECES then return false end
	local line = lines[BULK]
	for i = #line.list, 1, -1 do
		if line.list[i].person == person and line.list[i].what == what then table.remove(line.list, i) end
	end
	transfers = transfers % 9999 + 1
	for i = 1, count do
		line.list[#line.list + 1] = { person = person, what = what,
			text = join("D", transfers, i, count, what, text:sub((i - 1) * PIECE + 1, i * PIECE)) }
	end
	pump(line)
	return transfers
end

function Link:Drop(person, what)
	local list = lines[BULK].list
	for i = #list, 1, -1 do
		if list[i].person == person and list[i].what == what then table.remove(list, i) end
	end
end

-- Whether a part of the last table of this kind still waits to go out.
function Link:Waits(person, what)
	for _, entry in ipairs(lines[BULK].list) do
		if entry.person == person and entry.what == what then return true end
	end
	return false
end

-- Only what was asked for is taken in: person.expects[what] = until when, person.arrives[what] = the pieces so far, with at =
-- when the last one came. fn(person, table, number) gets what they make.
function Link:Expect(person, what, seconds)
	person.expects = person.expects or {}
	person.arrives = person.arrives or {}
	person.expects[what] = now() + seconds
end
function Link:Refuse(person, what)
	if person.expects then person.expects[what], person.arrives[what] = nil, nil end
end
function Link:OnTable(what, fn) takers[what] = fn end

local function data(person, id, index, count, what, piece)
	index, count = tonumber(index), tonumber(count)
	if not (takers[what] and index and count and piece) or count < 1 or count > PIECES or index < 1 or index > count
		or index % 1 ~= 0 or not person.expects or (person.expects[what] or 0) < now() then
		return
	end
	local arriving = person.arrives
	local box = arriving[what]
	if not box or box.id ~= id or box.count ~= count then
		box = { id = id, count = count, have = 0 }
		arriving[what] = box
	end
	if not box[index] then
		box[index] = piece
		box.have, box.at = box.have + 1, now()
	end
	if box.have == count then
		arriving[what] = nil
		local value = unpack64(table.concat(box, "", 1, count))
		if value then takers[what](person, value, tonumber(id)) end
	end
end

-- Receiving --------------------------------------------------------------------------------------

local handlers = {}
function Link:Handle(letter, fn) handlers[letter] = fn end -- fn returns true if it has taken something from a stranger

-- Sends something that brings no answer by itself, and again until the addon over there says that it is there.
local open = {} -- [number] = the person
function Link:Sure(person, silent, letter, ...)
	local number, count, fields = self:Number(), select("#", ...) + 1, { ... }
	open[number], fields[count] = person, "~" .. number
	self:Insist(person, function() return not open[number] end, function()
		open[number] = nil
		if silent then silent() end
	end, letter, unpack(fields, 1, count))
end
Link:Handle("K", function(person, number)
	number = tonumber(number) or 0
	if open[number] == person then open[number] = nil end
end)

-- Nobody may flood: each person has room for some messages at once, then for three a second.
local function room(person)
	local t = now()
	person.room = math.min(20, (person.room or 20) + (t - (person.roomAt or t)) * 3)
	person.roomAt = t
	if person.room < 1 then return false end
	person.room = person.room - 1
	return true
end

-- channel: how it came; game: the number of their game on Battle.net.
local function receive(prefix, text, sender, channel, game)
	if not text or not sender then return end
	local name = Link:Name(sender)
	if name == "" or Link:IsMe(name) then return end
	local protocol, letter, mark = text:match("^(%d+)(%u)([sh]?)")
	if not protocol then return end
	local person, partner = Link:Person(name), Link.partner
	if person.name ~= name then -- typed by hand, in another spelling: the game's counts
		V.db.people[name], V.db.people[person.name] = V.db.people[name] or V.db.people[person.name], nil
		Link.people[name], Link.people[person.name] = person, nil
		person.name = name
		person.here = nil
	end
	local kept = V.db.people[name]
	if type(kept) == "table" and kept.trust == "never" and kept.mirror ~= "always"
		and not (partner and (partner == person or partner == Link.GROUP and Link:InGroup(person))) then -- one's own friend may still answer
		return
	end
	if protocol ~= PROTOCOL then
		if tonumber(protocol) > tonumber(PROTOCOL) and not Link.toldNewer then
			Link.toldNewer = true
			V:Print(L["%s has a newer Voilà. Please update yours."], name)
		end
		return
	end
	-- the way it came is the way back
	person.channel = channel
	person.member = person.member or channel ~= BN and channel ~= "WHISPER"
	if channel == BN then
		person.good, person.game, person.gameTill = BN, game, now() + 5
	elseif channel == "WHISPER" and mark ~= "" then
		person.sign = mark == "s" and " " or "-"
		person.good = name:gsub(" ", person.sign, 1)
		if person.sign ~= proven and Link:Known(person) then proven = person.sign end
	else
		person.sign = sender:match("^[^%s%-]+([ %-])") or person.sign -- only a guess: as the game writes who it is from
	end
	if person.good then person.dead[person.good] = nil end
	if prefix == BULK then
		if letter == "D" then data(person, select(2, strsplit("\t", text))) end
		return
	end
	if not room(person) then return end
	person.failed, person.missed = nil, nil
	if not person.here then
		person.here = true
		if person == Link.partner then Link:Kept(name).seen = time() end
		V:Fire("PERSON", person)
	end
	local fn = handlers[letter]
	if not fn then return end
	local rest, number = text:match("^(.*)\t~(%d+)$")
	if not number then return fn(person, select(2, strsplit("\t", text))) end
	person.got = person.got or {} -- it may come more than once
	if person.got[number] or fn(person, select(2, strsplit("\t", rest))) or Link:Known(person) then
		person.got[number] = true
		Link:Send(person, "K", number)
	end
end

-- Not from the guild or from channels: there one message would reach everybody at once.
local OPEN = { WHISPER = true, PARTY = true, RAID = true, INSTANCE_CHAT = true }

V:OnEvent("CHAT_MSG_ADDON", function(prefix, text, channel, sender)
	prefix, text, channel, sender = V.Safe(prefix), V.Safe(text), V.Safe(channel), V.Safe(sender)
	if prefix ~= PREFIX and prefix ~= BULK or not OPEN[channel or ""] then return end
	receive(prefix, text, sender, channel)
end)
V:OnEvent("BN_CHAT_MSG_ADDON", function(prefix, text, _, id)
	prefix, text, id = V.Safe(prefix), V.Safe(text), V.Safe(id)
	if prefix ~= PREFIX and prefix ~= BULK or not id then return end
	local info = V.Try(C_BattleNet and C_BattleNet.GetGameAccountInfoByID, id)
	receive(prefix, text, info and V.Get(info, "characterName"), BN, id)
end)

-- Partners ---------------------------------------------------------------------------------------
-- The partner is who the next pointer goes to: a person or the whole group. Choosing one asks their addon for a sign of
-- life; pointing works without an answer too, since some accounts can receive but not send.

local GROUP = { name = "", group = true, here = true }
Link.GROUP = GROUP

function Link:Label(partner)
	return partner == GROUP and L["the group"] or partner and partner.name or ""
end

local function myself()
	return V.version, GetLocale(), (select(2, V.Try(UnitClass, "player")))
end

local function knock(person)
	Link:Insist(person, function() return person.here or person ~= Link.partner end, function()
		person.silent = true
		V:Fire("PERSON", person)
	end, "H", "?", myself())
end

-- What somebody was allowed for this session is over.
local function withdraw(person)
	person.mayPoint, person.maySee = nil, nil
end

-- itself: the player has not chosen them, they have just pointed first. That alone allows them nothing.
-- Choosing somebody again who has not answered says hello once more.
function Link:SetPartner(partner, itself)
	if self.partner == partner and (not partner or partner.here or not partner.silent and now() - (partner.knocked or -99) < 15) then
		if not itself then self.chosen = true end
		return
	end
	self.partner, self.chosen = partner, not itself
	if partner and partner ~= GROUP then
		local kept = self:Kept(partner.name)
		if kept.trust == "never" and not itself then -- to choose somebody takes the no back
			kept.trust = nil
			if kept.mirror == "never" then kept.mirror = nil end
		end
		partner.silent = nil
		if itself and partner.here then
			kept.seen = time()
		else -- what was before says nothing about now: they may be gone, or one of the two has said goodbye
			partner.here, partner.knocked = false, now()
			wipe(partner.dead)
			knock(partner)
		end
	end
	V:Fire("PARTNER", partner)
end

-- The partner was not there and shows up among the friends who are online: hello again, and once more if nothing comes, for
-- the game over there may still be loading.
local function back()
	local partner, there = Link.partner, false
	if not partner or partner == GROUP then return end
	for _, someone in ipairs(Link:Candidates()) do there = there or same(someone.name, partner.name) end
	local wait = V.Point.sink and 30 or 30 - (now() - (partner.knocked or -99)) -- not while a tour is being recorded
	if partner.here or not there then
		partner.rounds = nil
	elseif wait > 0 then
		V:Soon("back later", wait, back)
	elseif (partner.rounds or 0) < 3 then
		partner.rounds = (partner.rounds or 0) + 1
		Link:SetPartner(partner, not Link.chosen)
		V:Soon("back later", 30, back)
	end
end
for _, event in ipairs({ "FRIENDLIST_UPDATE", "BN_FRIEND_INFO_CHANGED" }) do
	V:OnEvent(event, function() if Link.partner and not Link.partner.here then V:Soon("back", 2, back) end end)
end
V:On("PERSON", function(person) -- perhaps only for a moment, and no list tells when that is over
	if person and person == Link.partner and person.failed == "offline" then V:Soon("back later", 30, back) end
end)

-- The one person with this first name among those who are here or in the list.
local function whole(first)
	local found = {}
	for _, someone in ipairs(Link:Candidates()) do found[someone.name] = same(Link:Short(someone.name), first) or nil end
	for name, kept in pairs(V.db.people) do
		if type(kept) == "table" and name ~= first and same(Link:Short(name), first) then found[name] = true end
	end
	local only = next(found)
	return only and not next(found, only) and only or nil
end

function Link:Invite(name)
	name = self:Name(name)
	if name == "" then return end
	if self:IsMe(name) then
		V:Print(L["That is you. To try it alone, type /voila demo."])
		return
	end
	if not name:find(" ") and V.Try(RegionalUniqueNamesEnabled) ~= false then
		local found = whole(name)
		if not found then return V:Print(name .. "? " .. L["The full name, as it stands above the character."]) end
		name = found
	end
	self:SetPartner(self:Person(name))
	return true
end

function Link:End()
	local partner = self.partner
	if partner and partner ~= GROUP then
		if partner.here or partner.knocked then self:Send(partner, "B") end
		withdraw(partner)
	end
	self:SetPartner(nil)
	if partner and partner ~= GROUP then V:Fire("PERSON", partner) end
end

V:On("LOADED", function() -- people without a decision of the player are forgotten after a while
	for name, kept in pairs(V.db.people) do
		if type(kept) ~= "table" or not (kept.trust or kept.mirror) and time() - (tonumber(kept.seen) or 0) > 90 * 86400 then
			V.db.people[name] = nil
		end
	end
end)

V:On("LOGIN", function()
	if not (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) then return end
	for _, prefix in ipairs({ PREFIX, BULK }) do
		local result = V.Try(C_ChatInfo.RegisterAddonMessagePrefix, prefix)
		if type(result) == "number" and result > 1 then V:Print("RegisterAddonMessagePrefix %s: %d", prefix, result) end -- refused: nothing would ever arrive here
	end
end)

function Link:Greet(person)
	self:Send(person, "H", "", myself())
end

-- Hello: only people one has something to do with get an answer by itself, so nobody can find out by asking around who uses
-- the addon and is online. For everybody else the player decides.
Link:Handle("H", function(person, asks, version, language, class)
	person.version = V.Plain(version, 20)
	person.language = type(language) == "string" and language:match("^%l%l%u%u$") or nil
	person.class = type(class) == "string" and #class < 20 and class:match("^%u+$") or person.class
	if V.db.people[person.name] then Link:Kept(person.name) end
	if asks ~= "?" then return end
	if not Link:Known(person) then
		if Link:May(person.name) == nil then V.Inbox:Hello(person) end
		return
	end
	if person.channel == BN or person.channel == "WHISPER" then return Link:Greet(person) end
	if not IsInRaid() then V:Soon("greet", 2, function() Link:SendGroup("H", "", myself()) end) end -- one answer for the whole group
end)

Link:Handle("B", function(person)
	person.here = false
	withdraw(person)
	V:Fire("BYE", person)
	if Link.partner == person then Link:SetPartner(nil) end -- over for both
	V:Fire("PERSON", person)
end)

-- In a group of five everybody says hello once, so the list shows who can be pointed to. Raids stay quiet.
local size = 0
local function hello()
	local count = IsInRaid() and 0 or GetNumSubgroupMembers()
	if count > size then
		if Link:Locked() then return V:Soon("hello later", 10, hello) end
		V:Soon("hello", 2 + math.random() * 3, function() Link:SendGroup("H", "?", myself()) end)
	end
	size = count
end
local function roster()
	hello()
	if Link.partner == GROUP and not Link:HasGroup() then Link:SetPartner(nil) end
	V:Fire("ROSTER")
end
V:OnEvent("GROUP_ROSTER_UPDATE", roster)
V:OnEvent("UNIT_NAME_UPDATE", function()
	if IsInGroup() then V:Soon("names of the group", 1, function() V:Fire("ROSTER") end) end
end)
V:On("LOGIN", roster)

V.commands.off = function()
	Link:End()
	for _, person in pairs(Link.people) do withdraw(person) end
	V:Fire("CLEAR")
end
