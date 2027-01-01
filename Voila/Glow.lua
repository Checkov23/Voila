local _, V = ...
local L = V.L
local UI = V.UI

-- The light around a place, the pointing hand and the bubble. A mark is laid over the screen as a frame of the addon's
-- own: the button below is never touched, moved or clicked, and clicks go straight through to it.

local Glow = {}
V.Glow = Glow

Glow.COLORS = {
	gold = { 1, 0.8, 0.32 }, blue = { 0.42, 0.76, 1 }, green = { 0.45, 1, 0.5 }, pink = { 1, 0.52, 0.86 }, white = { 1, 1, 1 },
}
local EDGE = { edgeFile = V.MEDIA .. "glow", edgeSize = 32, tileEdge = false }
local PAD = 20         -- the bright line of the light runs this far inside its frame
local LEAST = 26       -- smaller places get a light of this size
local HAND = 46
local GAP = 5
local LOOK = 0.1       -- seconds between two looks at where the place is now
local SEEK = 0.2       -- the same on the way there: looking for a way costs more than looking at a place
local LACK = 0.5       -- and where it cannot be shown at all
local ALONE = 8        -- so many times longer words stay that have no place to light up ("Find them near you …")
local REMIND = 7       -- seconds without a reaction until the light sweeps in again
local SETTLE = 0.6     -- so long the mouse rests on a place until it counts as seen
local READ = 2.5       -- so long the words stay at least, even if everything is done already; longer ones stay longer
local SPEED = 16       -- bytes one reads in a second: as many letters of ours, and five of the Chinese ones

-- Where a region lies, in units of the screen: left, bottom, width, height. Nil where it does not show or the game keeps
-- its place secret.
function Glow.Rect(region)
	if V.Ask(region, "IsVisible") ~= true then return nil end
	local l, b, w, h = V.Ask(region, "GetScaledRect")
	if not (l and b and w and h) or w <= 0 or h <= 0 then return nil end
	local s = UIParent:GetEffectiveScale()
	return l / s, b / s, w / s, h / s
end

-- Where hand and bubble go for a place (l, b, w, h) on a screen (sw, sh): on the first side with room, the bubble behind
-- the hand. Returns the side, the middle of the hand, its turn, and the lower left corner of the bubble.
local SIDES = { "top", "bottom", "right", "left" }
local TURN = { top = math.pi, bottom = 0, right = math.pi / 2, left = -math.pi / 2 }

function Glow.Place(l, b, w, h, sw, sh, bw, bh, hand)
	local reach = hand + GAP * 2
	local room = {
		top = sh - (b + h) - reach - bh, bottom = b - reach - bh,
		right = sw - (l + w) - reach - bw, left = l - reach - bw,
	}
	local side
	for _, s in ipairs(SIDES) do
		if room[s] >= 0 then side = s break end
	end
	if not side then
		side = "top"
		for _, s in ipairs(SIDES) do
			if room[s] > room[side] then side = s end
		end
	end
	local cx, cy = l + w / 2, b + h / 2
	local hx, hy, bx, by
	if side == "top" or side == "bottom" then
		local up = side == "top"
		hx = cx
		hy = up and b + h + GAP + hand / 2 or b - GAP - hand / 2
		bx = cx - bw / 2
		by = up and hy + hand / 2 + GAP or hy - hand / 2 - GAP - bh
	else
		local right = side == "right"
		hx = right and l + w + GAP + hand / 2 or l - GAP - hand / 2
		hy = cy
		bx = right and hx + hand / 2 + GAP or hx - hand / 2 - GAP - bw
		by = cy - bh / 2
	end
	return side, hx, hy, TURN[side], V.Clamp(bx, 4, math.max(4, sw - bw - 4)), V.Clamp(by, 4, math.max(4, sh - bh - 4))
end

-- The light alone: a frame to be laid around a place.
function Glow.Light(parent)
	local light = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	light:SetBackdrop(EDGE)
	if light.SetBorderBlendMode then light:SetBorderBlendMode("ADD") end
	light.Shine = light:CreateTexture(nil, "BACKGROUND")
	light.Shine:SetTexture(V.MEDIA .. "spark")
	light.Shine:SetBlendMode("ADD")
	light.Shine:SetPoint("TOPLEFT", 4, -4)
	light.Shine:SetPoint("BOTTOMRIGHT", -4, 4)

	function light:Color(good)
		local color = good and Glow.COLORS.green or Glow.COLORS[V.db.color] or Glow.COLORS.gold
		self:SetBackdropBorderColor(color[1], color[2], color[3], 1)
		self.Shine:SetVertexColor(color[1], color[2], color[3], 1)
	end
	-- far: how far outside its place it still is, while it comes in
	function light:Lay(l, b, w, h, far)
		local pad = PAD + (far or 0)
		if w < LEAST then l, w = l - (LEAST - w) / 2, LEAST end
		if h < LEAST then b, h = b - (LEAST - h) / 2, LEAST end
		self:ClearAllPoints()
		self:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", l - pad, b - pad)
		self:SetSize(w + pad * 2, h + pad * 2)
	end
	return light
end

-- One mark ---------------------------------------------------------------------------------------

local Mark = {}
local marks, order = {}, 0 -- [source] = its mark; a number for each that starts, so the later ones make room
local ACROSS = { top = { 0, 1 }, bottom = { 0, -1 }, right = { 1, 0 }, left = { -1, 0 } }
local WAYS = { top = { "up", "right", "left" }, bottom = { "down", "right", "left" }, right = { "right", "up", "down" }, left = { "left", "up", "down" } }

-- Two friends may show things side by side: the words of the later one go beyond those of the earlier, the shortest way
-- that does not lead back over the place.
-- ponytail: looks at each other bubble once; with three in one corner two may still touch.
local function yield(self, side, x, y, w, h, sw, sh)
	for _, other in pairs(marks) do
		if other.job and other.began < self.began and other.boxLeft and x < other.boxRight and x + w > other.boxLeft and y < other.boxTop and y + h > other.boxBottom then
			local best, bx, by
			for _, way in ipairs(WAYS[side]) do
				local nx = way == "right" and other.boxRight + GAP or way == "left" and other.boxLeft - GAP - w or x
				local ny = way == "up" and other.boxTop + GAP or way == "down" and other.boxBottom - GAP - h or y
				local far = math.abs(nx - x) + math.abs(ny - y)
				if nx >= 4 and ny >= 4 and nx + w <= sw - 4 and ny + h <= sh - 4 and (not best or far < best) then best, bx, by = far, nx, ny end
			end
			if best then x, y = bx, by end
		end
	end
	return x, y
end

local function build()
	local m = CreateFrame("Frame", nil, UIParent)
	m.voilaIgnore = true -- pointing never means a light (Targets.lua)
	m:SetFrameStrata("FULLSCREEN_DIALOG")
	m:SetSize(1, 1)
	m:SetPoint("CENTER")
	m:Hide()

	m.Light = Glow.Light(m)
	m.Hand = CreateFrame("Frame", nil, m)
	m.Hand:SetFrameLevel(m:GetFrameLevel() + 12)
	m.Hand.Picture = UI.Picture(m.Hand, "hand")
	m.Hand.Picture:SetAllPoints()

	local b = UI.Panel(m, "card")
	b:SetFrameLevel(m:GetFrameLevel() + 8)
	UI.Movable(b, "card")
	m.Bubble = b
	b.Icon = b:CreateTexture(nil, "ARTWORK")
	b.Icon:SetSize(30, 30)
	b.Icon:SetPoint("TOPLEFT", 11, -11)
	b.Who = UI.Text(b, "small", "dim")
	b.Phrase = UI.Text(b, "large", "bright")
	b.Name = UI.Text(b, "normal", "gold")
	b.Step = UI.Text(b, "normal", "warn")
	b.Phrase:SetSpacing(2)
	b.Step:SetSpacing(2)

	b.Close = UI.IconButton(b, "close", 24, L["Close"], function() m:Tell("closed") m:Leave() end)
	b.Ask = UI.IconButton(b, "chat", 24, L["Answer"], function(self) m:Tell("answer", self) end)
	b.Good = UI.IconButton(b, "check", 24, L["Got it"], function() m:Tell("done") m:Finish() end)
	b.Back = UI.IconButton(b, "back", 26, L["Back"], function() m:Tell("back") end)
	b.Next = UI.Button(b, L["Next"], function() m:Tell("next") end, true)
	b.Close:SetPoint("TOPRIGHT", -5, -4)
	b.Ask:SetPoint("RIGHT", b.Close, "LEFT", -1, 0)

	for name, fn in pairs(Mark) do m[name] = fn end
	m:SetScript("OnUpdate", m.Tick)
	-- The press counts, and where it lands: a tap on a touchpad can be over before the next picture, and what it closes is gone by then.
	m:SetScript("OnEvent", function(self) self.struck = self.struck or self:Over() end)
	m:RegisterEvent("GLOBAL_MOUSE_DOWN")
	return m
end

function Mark:Tell(what, ...)
	if self.job and self.job.on then self.job.on(what, ...) end
end

-- job:
--   look()   region, step, state (Targets:Locate): what to light up now, the words for a step on the way, and whether this
--            is the place itself (true, or "done" where nothing is left to do), a step (nil) or nothing that can be shown
--            here ("missing", step says why)
--   who, phrase, name(), icon   the words of the bubble; the name is asked for again when the game has loaded more of them
--   tour     true for a step of a tour: with Back and Next; first, last
--   seen     a look settles it, not only a click
--   stay     a click does not settle it (large places in a tour, where people click around; questions)
--   mute     there is nobody to answer
--   lasts    seconds until it goes by itself; 0 = never
--   on(what, ...)   what happened: "seen", "guided", "missing", "done", "closed", "answer", "over", "next", "back"
function Mark:Start(job)
	self.job = job
	self.age, self.left, self.since, self.sweep, self.rest, self.leaving, self.good = 0, 0, 0, 0, 0, nil, nil
	self.region, self.final, self.step, self.state, self.l, self.pushed, self.side = nil, nil, nil, nil, nil, nil, nil
	self.hit, self.low, self.struck = nil, nil, nil
	order = order + 1
	self.began, self.boxLeft = order, nil
	self:SetAlpha(1)
	self:SetScale(1)
	self:Write()
	self:Look()
	if self.job ~= job then return end
	self:Show()
	self:Draw(0)
end

-- A card that is free goes below every other one it would lie on, or above them once there is no room below.
local function part(mark)
	local up = false
	for _ = 1, 18 do
		local l, b, w, h = Glow.Rect(mark.Bubble)
		local bottom
		for _, other in pairs(marks) do
			if l and other ~= mark and other.job and other.side then
				local ol, ob, ow, oh = Glow.Rect(other.Bubble)
				if ol and l < ol + ow and ol < l + w and b < ob + oh and ob < b + h then bottom = up and ob + oh + GAP or ob - GAP - h end
			end
		end
		if not bottom then return end
		if bottom < 0 and not up then
			up = true
		else
			local point, relative, to, x, y = mark.Bubble:GetPoint()
			mark.Bubble:SetPoint(point, relative, to, x, y + (bottom - b) / V.db.scale)
		end
	end
end

-- The words of the bubble and its size.
function Mark:Write()
	local job, b = self.job, self.Bubble
	local tour = job.tour
	local size = V.db.scale
	b:SetScale(size)
	self.Hand:SetSize(HAND * size, HAND * size)
	self.Light:Color(self.good)

	local left = 13
	b.Icon:SetShown(job.icon ~= nil)
	if job.icon then
		UI.SetIcon(b.Icon, job.icon)
		left = 51
	end
	local tools = tour and 29 or job.mute and 54 or 79
	b.Ask:SetShown(not (tour or job.mute))
	b.Good:SetShown(not tour)
	b.Good:SetPoint("RIGHT", job.mute and b.Close or b.Ask, "LEFT", -1, 0)
	b.Who:SetText(job.who or "")
	b.Phrase:SetText(job.phrase or "")
	b.Name:SetText(job.name and job.name() or "")
	b.Step:SetText(self.step or "")
	self.read = V.Clamp(1 + #(job.phrase or "") / SPEED + #(self.step or "") / SPEED, READ, 10)
	-- as wide as the words need, but never wider than reads well; then they wrap
	local need = math.max(UI.Wide(b.Who) + tools, UI.Wide(b.Phrase), UI.Wide(b.Name), UI.Wide(b.Step))
	local width = V.Clamp(math.ceil(need) + 2, tour and 210 or 96, 270)
	local y = -10
	for _, text in ipairs({ b.Who, b.Phrase, b.Name, b.Step }) do
		local shows = (text:GetText() or "") ~= ""
		text:SetShown(shows)
		if shows then
			text:ClearAllPoints()
			text:SetWidth(text == b.Who and math.max(20, width - tools) or width)
			text:SetPoint("TOPLEFT", left, y)
			y = y - math.ceil(text:GetStringHeight()) - 4
		end
	end
	b.Next:SetShown(tour)
	b.Back:SetShown(tour)
	if tour then
		b.Next:SetLabel(job.last and L["Finish"] or L["Next"])
		b.Next:ClearAllPoints()
		b.Next:SetPoint("BOTTOMRIGHT", -11, 11)
		b.Back:ClearAllPoints()
		b.Back:SetPoint("RIGHT", b.Next, "LEFT", -4, 0)
		b.Back:SetEnabled(not job.first)
		y = y - 35
	end
	b:SetSize(left + width + 13, math.max(job.icon and 52 or 32, -y + 7))
	for _, other in pairs(self.side == "free" and marks or {}) do -- it may have grown
		if other ~= self and other.job and other.side == "free" then part(other) end
	end
end

-- Where the place is now, and whether the next step changed.
function Mark:Look()
	local job = self.job
	local region, step, state = job.look()
	if self.job ~= job then return end -- a step of a tour can lead straight to the next one
	if self.hit and state ~= true and state ~= "done" then region, step = nil, nil end -- clicked already: nothing leads back there
	local l, b, w, h
	if region then l, b, w, h = Glow.Rect(region) end
	if not l then region = nil end
	if region ~= self.region then self.pushed = nil end -- the button of a window that is open stays pushed
	self.region, self.final, self.ready = region, region ~= nil and (state == true or state == "done"), state == "done"
	if step ~= self.step then
		self.step = step
		self:Write()
		self.sweep, self.left = 0, 0
		self.pushed = nil -- what happened in the last step does not count for this one
	end
	local now = (self.final or self.hit) and "seen" or state == "missing" and "missing" or "guided"
	if now ~= self.state then
		self.state = now
		self:Tell(now)
		if self.job ~= job then return end
	end
	-- an open menu of the game lies above everything else, so a light on it has to go higher still
	local strata = l and V.Ask(region, "GetFrameStrata")
	strata = (strata == "FULLSCREEN_DIALOG" or strata == "TOOLTIP") and "TOOLTIP" or "FULLSCREEN_DIALOG"
	if strata ~= self.strata then
		self.strata = strata
		self:SetFrameStrata(strata)
	end
	if l and not self.l then self.sweep = 0 end
	self.l, self.b, self.w, self.h = l, b, w, h
end

local function out(t) return 1 - (1 - t) ^ 3 end

-- The room its words take up, for those that come later.
function Mark:Take(l, b, w, h)
	self.boxLeft, self.boxBottom, self.boxRight, self.boxTop = l, b, l and l + w, l and b + h
end

function Mark:Draw(elapsed)
	local motion = V.db.motion
	self.sweep = self.sweep + elapsed
	local bubble, size = self.Bubble, V.db.scale
	local bw, bh = bubble:GetWidth() * size, bubble:GetHeight() * size
	local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
	self.Light:SetShown(self.l ~= nil)
	self.Hand:SetShown(self.l ~= nil)
	bubble:EnableMouse(self.l == nil) -- only the free card can be dragged, else clicks go through it
	if not self.l then
		local question = _G.VoilaRequest -- (Inbox.lua) the card goes below it
		local low = question ~= nil and question:IsShown()
		if (self.side ~= "free" or low and not self.low) and self:IsVisible() then -- on a hidden screen nothing tells where the others lie
			self.side, self.low = "free", low
			UI.RestorePlace(bubble, "card", "TOP", "TOP", 0, (low and -290 or -130) / size)
			part(self)
		end
		self:Take(Glow.Rect(bubble))
		return
	end
	-- the light comes in from outside and settles on the place
	local far = motion and self.sweep < 0.45 and (1 - out(self.sweep / 0.45)) * 90 or 0
	self.Light:Lay(self.l, self.b, self.w, self.h, far)
	local pulse = motion and 0.5 + 0.5 * math.sin(self.age * 4.4) or 1
	self.Light:SetAlpha(0.66 + 0.34 * pulse)
	self.Light.Shine:SetAlpha(self.good and 0.5 or 0.08 + 0.12 * pulse)

	local hand = HAND * size
	local side, hx, hy, turn, bx, by = Glow.Place(self.l, self.b, self.w, self.h, sw, sh, bw, bh, hand)
	local push = motion and not self.good and math.abs(math.sin(self.age * 3.3)) * 7 or 0
	self.Hand:ClearAllPoints()
	self.Hand:SetPoint("CENTER", UIParent, "BOTTOMLEFT", hx + ACROSS[side][1] * push, hy + ACROSS[side][2] * push)
	if side ~= self.side then
		self.side = side
		self.Hand.Picture:SetRotation(turn)
	end
	bx, by = yield(self, side, bx, by, bw, bh, sw, sh)
	self:Take(bx, by, bw, bh)
	bubble:ClearAllPoints()
	bubble:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", bx / size, by / size)
end

-- The piece of the addon that a frame belongs to: a window, a card, a menu.
local function piece(frame)
	local found
	frame = V.Get(frame, "within") or frame -- only a spot in it (Targets.lua)
	while frame do
		if V.Get(frame, "voilaIgnore") or (V.Ask(frame, "GetName") or ""):find("^Voila") then found = frame end
		frame = V.Ask(frame, "GetParent")
	end
	return found
end

-- Does another piece of the addon lie over the place under the mouse? Then a click is meant for that. While the pointer stays
-- up every click is, even where the game does not say so (Point.lua, catch).
local function covered(region)
	if V.Point:Stays() then return true end
	local top = piece((V.Try(GetMouseFoci) or {})[1])
	return top ~= nil and top ~= piece(region)
end

function Mark:Over()
	return V.Ask(self.region, "IsMouseOver") == true and not covered(self.region)
end

-- Whether the player has done it: a click on the place or its key, or the mouse resting on it where a look is enough.
function Mark:Watch(elapsed)
	local clicked = self.struck
	self.struck = nil
	if self.good or not (self.region or self.ready or self.hit) then return end
	local pushed = V.Ask(self.region, "GetButtonState") == "PUSHED"
	clicked = clicked or pushed and self.pushed == false
	self.pushed = pushed
	if self.ready and self.age >= self.read then
		self:Tell("done", "state")
		self:Finish()
		return
	end
	if not (self.final or self.hit) then return end
	self.hit = self.hit or clicked and not self.job.stay
	if self.hit and (not self.job.seen or self.age >= self.read) then -- own words stay until they can have been read
		self:Tell("done", "click")
		self:Finish()
		return
	end
	self.rest = self:Over() and self.rest + elapsed or 0
	if self.job.seen and self.rest >= SETTLE and self.age >= self.read then
		self:Tell("done", "look")
		self:Finish()
	end
end

function Mark:Tick(elapsed)
	self.age, self.left = self.age + elapsed, self.left + elapsed
	if self.leaving then
		self.leaving = self.leaving - elapsed
		if self.leaving <= 0 then self:Stop() return end
		self:SetAlpha(math.min(1, self.leaving / 0.35))
	else
		self.since = self.since + elapsed
		-- a click first: what it was on may be gone already
		if not self.struck and self.since >= (self.final and LOOK or self.state == "missing" and LACK or SEEK) then
			self.since = 0
			self:Look()
			if not self.job then return end
		end
		self:Watch(elapsed)
		if not self.job then return end
		if self.sweep > REMIND then self.sweep = 0 end
		local lasts = (self.job.lasts or 0) * (self.state == "guided" and not self.l and ALONE or 1)
		if lasts > 0 and self.left > lasts and not self.leaving then
			self:Tell("over")
			self:Leave()
		end
	end
	if self.job then self:Draw(elapsed) end
end

-- Done: the light turns green for a moment.
function Mark:Finish()
	if not self.job or self.good then return end
	self.good = true
	self:Write()
	self.leaving = 0.8
end

function Mark:Leave()
	if self.job and not self.leaving then self.leaving = 0.35 end
end

function Mark:Stop()
	self.job, self.region = nil, nil
	self:Hide()
end

-- All marks --------------------------------------------------------------------------------------
-- One mark for each source: a friend's newest pointer takes the place of the one before.

function Glow:Show(source, job)
	local mark = marks[source]
	if not mark then
		for key, other in pairs(marks) do -- one that is free
			if not other.job then
				mark = other
				marks[key] = nil
				break
			end
		end
		mark = mark or build()
		marks[source] = mark
	end
	mark:Start(job)
	return mark
end

function Glow:Get(source)
	local mark = marks[source]
	return mark and mark.job and mark or nil
end

function Glow:Hide(source)
	local mark = self:Get(source)
	if mark then mark:Leave() end
end

function Glow:HideAll()
	for _, mark in pairs(marks) do mark:Leave() end
end

function Glow:Any()
	for _, mark in pairs(marks) do
		if mark.job and not mark.leaving then return true end
	end
	return false
end

for _, event in ipairs({ "ITEM_DATA_LOAD_RESULT", "SPELL_DATA_LOAD_RESULT", "QUEST_DATA_LOAD_RESULT" }) do
	V:OnEvent(event, function()
		V:Soon("names", 0.2, function()
			for _, mark in pairs(marks) do
				if mark.job then mark:Write() end
			end
		end)
	end)
end

V:On("PLACES", function() -- the free cards were put onto one another
	for _, mark in pairs(marks) do
		if mark.side == "free" then mark.side = nil end
	end
end)

V:On("SETTING", function(key)
	if key ~= "scale" and key ~= "color" then return end
	for _, mark in pairs(marks) do
		if mark.job then mark:Write() end
	end
end)
