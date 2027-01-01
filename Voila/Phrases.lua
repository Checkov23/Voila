local _, V = ...
local L = V.L

-- Ready phrases. Only the number travels, so everybody reads them in the language of their own game. The numbers are
-- part of the protocol: never change or reuse one, new phrases get new numbers.

local Phrases = {}
V.Phrases = Phrases

local TEXT = {
	[1] = L["Click here"],
	[2] = L["Look here"],
	[3] = L["Right-click here"],
	[4] = L["Open this"],
	[5] = L["Read this"],
	[6] = L["Not this one!"],
	[7] = L["Careful with this"],
	[8] = L["This is important"],
	[9] = L["Type something here"],
	[10] = L["Close this"],
	[20] = L["Press this"],
	[21] = L["Use this often"],
	[22] = L["Use this now"],
	[23] = L["Start with this"],
	[24] = L["Save this for emergencies"],
	[25] = L["Don't use this"],
	[26] = L["Put this on your action bar"],
	[27] = L["Use this on yourself"],
	[28] = L["Use this on me"],
	[29] = L["Learn this from the trainer"],
	[30] = L["This one interrupts"],
	[31] = L["Always keep this active"],
	[40] = L["Put a point here"],
	[41] = L["Fill this up first"],
	[42] = L["Skip this one"],
	[50] = L["Equip this"],
	[51] = L["Keep this"],
	[52] = L["You can sell this"],
	[53] = L["Don't sell this!"],
	[54] = L["Use this"],
	[55] = L["Buy this"],
	[56] = L["May I have this?"],
	[57] = L["Roll need on this"],
	[58] = L["Pass on this"],
	[59] = L["Put this in the bank"],
	[60] = L["This is an upgrade"],
	[61] = L["You need this for a quest"],
	[62] = L["Sell this at the auction house"],
	[70] = L["Accept this"],
	[71] = L["Do this first"],
	[72] = L["Track this"],
	[73] = L["Turn this in"],
	[74] = L["Share this with me"],
	[75] = L["You can drop this"],
	[76] = L["Let's do this together"],
	[80] = L["Come here"],
	[81] = L["Go here"],
	[82] = L["I am here"],
	[83] = L["Let's meet here"],
	[84] = L["Danger here"],
	[85] = L["Fly here"],
	[86] = L["The entrance is here"],
	[90] = L["Attack this"],
	[91] = L["Talk to them"],
	[92] = L["Heal them"],
	[93] = L["Follow them"],
	[94] = L["Leave this alone"],
	[95] = L["Wait for them"],
	[110] = L["What is this?"],
	[111] = L["Is this good?"],
	[112] = L["Should I take this?"],
	[113] = L["What do I do here?"],
	[114] = L["Do you have this?"],
	[115] = L["Where do I get this?"],
}

-- What a click or a look settles. Without an entry a click on the place counts as done; these are done once seen. A question
-- is settled by an answer.
local SEEN = {}
for _, number in ipairs({ 2, 5, 6, 7, 8, 21, 23, 24, 25, 29, 30, 31, 42, 51, 53, 58, 60, 61, 84, 94 }) do SEEN[number] = true end

-- Answers to a pointer, also only a number.
local REPLY = {
	[1] = L["Got it"],
	[2] = L["Done"],
	[3] = L["I can't find it"],
	[4] = L["Show me again"],
	[5] = L["I don't have that"],
	[6] = L["Later"],
	[7] = L["Why?"],
	[8] = L["Thank you!"],
	[9] = L["Yes"],
	[10] = L["No"],
}
Phrases.REPLIES = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 }

-- The likely phrases for each kind of place (Targets.lua), the most likely first; the wheel goes through them.
local WHEEL = {
	frame = { 1, 2, 4, 3, 5, 9, 8, 6, 7, 10, 113, 110 },
	spell = { 20, 21, 22, 23, 26, 24, 27, 28, 30, 31, 25, 29, 2, 110, 111, 115 },
	talent = { 40, 41, 42, 2, 111, 110 },
	item = { 54, 50, 51, 52, 53, 60, 55, 61, 59, 62, 56, 57, 58, 2, 111, 112, 110, 115 },
	gear = { 50, 60, 51, 52, 53, 57, 58, 56, 55, 59, 62, 2, 111, 112, 110, 115 },  -- an item one can wear
	goods = { 54, 51, 52, 53, 55, 61, 59, 62, 56, 57, 58, 2, 111, 112, 110, 115 }, -- and one that one cannot
	slot = { 2, 1, 7, 110, 111 },
	quest = { 71, 70, 72, 73, 76, 74, 75, 2, 113, 115 },
	map = { 81, 80, 82, 83, 86, 84, 85, 2, 110 },
	here = { 82, 80, 83, 84, 86, 85, 2, 110 }, -- where the player stands
	unit = { 91, 90, 92, 93, 94, 95, 2, 110 },
}

-- The last two entries of the wheel.
Phrases.WRITE, Phrases.NOTE = {}, {}

-- The text of a phrase as it shows here: a number, or a text somebody wrote.
function Phrases:Text(phrase)
	if phrase == self.WRITE then return L["Write something …"] end
	if phrase == self.NOTE then return L["Leave a note here …"] end
	if type(phrase) == "number" then return TEXT[phrase] end
	return phrase
end

function Phrases:Reply(number)
	return REPLY[number]
end

function Phrases:IsSeen(phrase)
	return type(phrase) ~= "number" or SEEN[phrase] == true
end

function Phrases:IsQuestion(phrase)
	return type(phrase) == "number" and phrase >= 110
end

-- What the wheel offers for a kind of place: the starred ones first, then the likely ones, then the player's own
-- phrases, and last "Write something" and "Leave a note".
function Phrases:Wheel(group)
	local list, stars = {}, V.db.stars
	local likely = WHEEL[group] or WHEEL.frame
	for _, id in ipairs(likely) do
		if stars[id] then list[#list + 1] = id end
	end
	for _, id in ipairs(likely) do
		if not stars[id] then list[#list + 1] = id end
	end
	for _, text in ipairs(V.db.phrases) do list[#list + 1] = text end
	list[#list + 1] = self.WRITE
	list[#list + 1] = self.NOTE
	return list
end

-- All phrases for the page in the window, in the order of the groups.
Phrases.GROUPS = {
	{ "frame", L["Buttons and windows"] }, { "spell", L["Spells"] }, { "talent", L["Talents"] }, { "item", L["Items"] },
	{ "quest", L["Quests"] }, { "map", L["Map"] }, { "unit", L["Characters"] },
}
function Phrases:In(group) return WHEEL[group] end
function Phrases:Known(id) return TEXT[id] ~= nil end
