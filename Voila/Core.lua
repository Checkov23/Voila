local ADDON, V = ...
_G.Voila = V -- the key bindings call it (Bindings.xml)

-- Voila: point at something on your screen and the same place lights up on your friend's screen.
-- Core: settings, events and the careful way to read from the game.

local L = V.L

V.version = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version") or "dev"
V.MEDIA = "Interface\\AddOns\\Voila\\media\\"

-- Reading from the game --------------------------------------------------------------------------
-- The game hides some values from addons ("secret values"): they may be kept and shown, but comparing or joining one is
-- an error. Everything read from the game goes through Safe or one of its two helpers below, where a secret counts as
-- unknown (nil).

local issecret = issecretvalue or function() return false end

function V.Safe(value)
	if issecret(value) then return nil end
	return value
end
local Safe = V.Safe

local function results(ok, a, b, c, d, e, f)
	if not ok then return nil end
	return Safe(a), Safe(b), Safe(c), Safe(d), Safe(e), Safe(f)
end

-- Calls a function of the game: nil where it is missing, fails or answers with a secret.
function V.Try(fn, ...)
	if type(fn) ~= "function" then return nil end
	return results(pcall(fn, ...))
end

local function method(object, name, ...) return object[name](object, ...) end
local function field(object, name) return object[name] end

-- A method or a field of one of the game's frames: nil where the frame is off limits or has no such thing.
function V.Ask(object, name, ...)
	if not object then return nil end
	return results(pcall(method, object, name, ...))
end

function V.Get(object, name)
	if not object then return nil end
	return (results(pcall(field, object, name)))
end

-- Small helpers ----------------------------------------------------------------------------------

function V.Clamp(value, low, high)
	return math.max(low, math.min(high, value))
end

-- A text cut to so many bytes, never in the middle of a character.
function V.Cut(text, bytes)
	if #text <= bytes then return text end
	local last = bytes
	while last > 0 and text:byte(last + 1) >= 128 and text:byte(last + 1) < 192 do last = last - 1 end
	return text:sub(1, last)
end

-- A text from another player as plain text: no colours, links, pictures or line breaks of theirs.
function V.Plain(text, bytes)
	if type(text) ~= "string" then return "" end
	text = text:gsub("[%c]", " "):gsub("||", "\1"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:]*:", ""):gsub("|r", "")
		:gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("|K.-|k", ""):gsub("|n", " "):gsub("[|\1]", "")
	return V.Cut(strtrim(text), bytes or 200)
end

function V:Print(text, ...)
	if select("#", ...) > 0 then text = text:format(...) end
	DEFAULT_CHAT_FRAME:AddMessage("|cfffac25cVoil\195\160|r " .. text)
end

-- Events -----------------------------------------------------------------------------------------

-- Each part of the addon runs for itself: an error in one is reported as usual, but does not stop the others.
local function run(fn, ...)
	local ok, problem = pcall(fn, ...)
	if not ok then geterrorhandler()(problem) end
end

local frame = CreateFrame("Frame")
local handlers = {}

function V:OnEvent(event, fn)
	if not handlers[event] then
		handlers[event] = {}
		pcall(frame.RegisterEvent, frame, event) -- an event this client does not know simply never comes
	end
	table.insert(handlers[event], fn)
end

frame:SetScript("OnEvent", function(_, event, ...)
	for _, fn in ipairs(handlers[event]) do run(fn, ...) end
end)

-- The addon's own signals, between its parts.
local listeners = {}

function V:On(signal, fn)
	listeners[signal] = listeners[signal] or {}
	table.insert(listeners[signal], fn)
end

function V:Fire(signal, ...)
	for _, fn in ipairs(listeners[signal] or {}) do run(fn, ...) end
end

-- Runs fn a moment later; many calls before that count as one.
local waiting = {}
function V:Soon(key, seconds, fn)
	if waiting[key] then return end
	waiting[key] = true
	C_Timer.After(seconds, function()
		waiting[key] = nil
		fn()
	end)
end

-- Lights something up: now, or after the fight if nothing is to light up in one; then the newest of each key.
local after = {}
function V:Calm(key, fn)
	if InCombatLockdown() and not V.db.inCombat then after[key] = fn else fn() end
end
V:OnEvent("PLAYER_REGEN_ENABLED", function()
	local waited = after
	after = {}
	for _, fn in pairs(waited) do fn() end
end)

-- Settings ---------------------------------------------------------------------------------------

V.DEFAULTS = {
	trust = "none",       -- who may point without a question first: "none", "friends", "group" (friends too)
	sound = true,         -- a soft sound when somebody points
	speak = false,        -- reads the phrases aloud
	motion = true,        -- the hand moves and the light pulses
	scale = 1,            -- size of hand and bubble
	color = "gold",       -- colour of the light (Glow.lua, COLORS)
	duration = 25,        -- seconds a pointer stays; 0 = until it is done
	inCombat = true,      -- show pointers in combat too
	badge = true,         -- the small sign on the screen while connected
	minimap = true,       -- button at the minimap
	minimapAngle = 200,
	noteMarks = true,     -- small sheets on what carries a note
	pointed = 0,          -- how often the player has pointed: after a few times the pointer stops explaining itself
	greeted = false,      -- the first start is over
}

local SHAPE = {           -- tables of the saved settings
	windows = {},         -- [window] = { point, relativePoint, x, y }
	people = {},          -- [name] = { trust = "always" | "never", mirror = "always" | "never", seen = time }
	phrases = {},         -- own phrases: { "text", ... }
	stars = {},           -- [phrase id] = true: comes first
	tours = {},           -- own and received tours
	toursDone = {},       -- [key] = true
	notes = {},
	history = {},
	keyless = {},         -- [own character] = true: has no key, and the sign has asked for one
}

local function fill(db, defaults)
	for key, value in pairs(defaults) do
		if type(value) == "table" then
			if type(db[key]) ~= "table" then db[key] = {} end
		elseif type(db[key]) ~= type(value) then
			db[key] = value
		end
	end
end

function V:Set(key, value)
	self.db[key] = value
	self:Fire("SETTING", key, value)
end

V:OnEvent("ADDON_LOADED", function(name)
	if name ~= ADDON then return end
	if type(VoilaDB) ~= "table" then VoilaDB = {} end
	V.db = VoilaDB
	fill(V.db, V.DEFAULTS)
	fill(V.db, SHAPE)
	V:Fire("LOADED")
end)

V:OnEvent("PLAYER_LOGIN", function()
	V:Fire("LOGIN")
end)

-- Slash commands ---------------------------------------------------------------------------------

BINDING_HEADER_VOILA = "Voil\195\160"
BINDING_NAME_VOILA_POINT = L["Point (hold)"]
BINDING_NAME_VOILA_WINDOW = L["Open or close the window"]
BINDING_NAME_VOILA_MIRROR = L["Your friend's bars and bags"]
BINDING_NAME_VOILA_CLEAR = L["Clear all pointers"]

V.commands = {} -- [word] = function(rest); the parts of the addon add theirs

SLASH_VOILA1, SLASH_VOILA2 = "/voila", "/voil\195\160"
SlashCmdList.VOILA = function(text)
	local word, rest = strtrim(text or ""):match("^(%S*)%s*(.-)$")
	local command = V.commands[word:lower()]
	if word == "" then
		V.Window:Toggle()
	elseif command then
		command(rest)
	elseif not V.Link:Invite(strtrim(text)) then -- everything else is a name, or a slip of the pen
		V.commands.help()
	end
end
V.commands.help = function()
	V:Print(L["Commands: /voila (window), /voila name (connect), /voila key (choose the key), /voila demo (try it alone), /voila mirror, /voila tours, /voila notes, /voila options, /voila report, /voila off (end)"])
end
