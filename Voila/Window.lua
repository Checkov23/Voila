local _, V = ...
local L = V.L
local UI, Link, Phrases, Targets, Point, Tours, Notes = V.UI, V.Link, V.Phrases, V.Targets, V.Point, V.Tours, V.Notes

-- The window: friends, tours, notes, phrases and what was shown lately. Everything in it also works without it.

local Window = {}
V.Window = Window

local WIDTH, HEIGHT = 480, 520
local PAGE = WIDTH - 32
local FOOT = 46
local ROW = 42
local window, tabs
local pages, current = {}, "friends" -- [key] = { build(page), fill(page), foot = true for a page with controls at its foot, frame }

-- Rows -----------------------------------------------------------------------------------------------
-- An entry with title is a heading between the others.

local function heading(row, entry)
	local on = entry.title ~= nil
	row.Light:SetShown(not on)
	if not on then return false end
	row:SetIcon(entry.icon, 18)
	for _, tool in ipairs(row.tools) do tool:Hide() end
	row.Name:SetText(entry.title)
	UI.Tint(row.Name, "gold")
	row:Arrange(false)
	return true
end

local function when(at)
	return at and date(L["%m/%d %H:%M"], at) or "" -- month, day, hour and minute in the order of the language
end

local function join(...)
	local parts = {}
	for i = 1, select("#", ...) do
		local part = select(i, ...)
		if part and part ~= "" then parts[#parts + 1] = part end
	end
	return table.concat(parts, "  \194\183  ")
end

local function confirm(question, word, action)
	UI.Ask({ title = question, buttons = { { word, action, true }, { L["Cancel"] } } })
end

-- To the partner, or first the choice of one. single: only a person will do, not the group.
local function toPartner(owner, action, single)
	local function fits() return Link.partner and not (single and Link.partner == Link.GROUP) end
	if fits() then return action(Link.partner) end
	Point:Choose(function() action(Link.partner) end, owner, nil, single)
end

-- Friends --------------------------------------------------------------------------------------------

local function people()
	local list, seen = {}, {}
	if Link:HasGroup() then list[1] = { partner = Link.GROUP, name = L["The whole group"] } end
	local around, class = Link:Candidates(), {}
	for _, someone in ipairs(around) do class[someone.name] = someone.class end
	local function add(name, kind)
		if seen[name] then return end
		seen[name] = true
		local kept = V.db.people[name]
		list[#list + 1] = { name = name, kind = kind, class = class[name] or type(kept) == "table" and kept.class or nil }
	end
	if Link.partner and Link.partner ~= Link.GROUP then add(Link.partner.name, "partner") end
	for _, someone in ipairs(around) do add(someone.name, someone.kind) end
	local known = {}
	for name, kept in pairs(V.db.people) do
		if not seen[name] and type(kept) == "table" then known[#known + 1] = name end
	end
	table.sort(known, function(a, b) return (V.db.people[a].seen or 0) > (V.db.people[b].seen or 0) end)
	for _, name in ipairs(known) do add(name, "known") end
	return list
end

-- What is known about a person: words and a colour.
local function standing(entry)
	local person, partner = Link.people[entry.name], Link.partner
	if entry.partner then return L["Everyone with Voilà sees what you point at"], "dim" end
	if person and person == partner then
		if person.here then
			local trial = Link:Trial(person)
			return trial or L["Connected. Point at something!"], trial and "warn" or "good"
		end
		if person.failed == "offline" then return L["Not online"], "bad" end
		if person.silent then return Link:Silent("partner", person), "warn" end
		return L["Waiting for a sign of life …"], "dim"
	end
	local kept = V.db.people[entry.name] or {}
	local both = kept.trust and kept.mirror == "always" -- two rights fill the line in most languages
	return join(not both and (entry.kind == "group" and L["In your group"] or entry.kind == "friend" and L["Friend, online"] or kept.seen and L["Seen on %s"]:format(when(kept.seen))),
		not both and person and person.here and L["has Voilà"], kept.trust == "always" and L["may always point"] or kept.trust == "never" and L["blocked"],
		kept.mirror == "always" and L["may see your bags"]), "dim"
end

local function rights(name)
	local kept = type(V.db.people[name]) == "table" and V.db.people[name] or {} -- only looking: nobody is kept for that
	local entries = {}
	for _, right in ipairs({ { "trust", L["Point things out to me"] }, { "mirror", L["See my bars and bags"] } }) do
		local what = right[1]
		entries[#entries + 1] = { right[2], title = true }
		for _, choice in ipairs({ { "always", L["Always"] }, { nil, L["Ask me first"] }, { "never", L["Never"] } }) do
			local word = choice[1]
			entries[#entries + 1] = { choice[2], function()
				Link:Kept(name)[what] = word
				local person = Link:Person(name)
				if what == "trust" then person.mayPoint = nil else person.maySee = nil end
				person.quiet, person.asked = nil, nil
				V:Fire("PERSON", person)
			end, checked = kept[what] == word }
		end
	end
	entries[#entries + 1] = { L["Forget this player"], function()
		local person = Link:Person(name)
		if Link.partner == person then Link:End() end
		V.db.people[name] = nil
		for i = #V.db.history, 1, -1 do
			if V.db.history[i].name == name then table.remove(V.db.history, i) end
		end
		person.mayPoint, person.maySee, person.quiet, person.asked = nil, nil, nil, nil
		V:Fire("PERSON", person)
	end, icon = "trash" }
	return entries
end

pages.friends = {
	foot = true,
	build = function(page)
		local key = UI.Panel(page, "field")
		key:SetPoint("TOPLEFT")
		key:SetPoint("TOPRIGHT")
		key.Text = UI.Text(key, "normal", "bright")
		key.Text:SetPoint("TOPLEFT", 14, -12)
		key.Text:SetWidth(PAGE - 28)
		key.Text:SetSpacing(3)
		key.Use = UI.Button(key, "", function() if not V.Keys:Current() then V.Keys:Set(V.Keys:Suggest()) end end, true) -- once: a second click would take the next key
		key.Use:SetPoint("BOTTOMLEFT", 12, 12)
		key.Other = UI.Button(key, "", function() V.Keys:Choose() end)
		page.Key = key

		page.Add = UI.Button(page, L["Connect"], function()
			local text = page.Name:GetText()
			if strtrim(text) == "" then return page.Name:SetFocus() end
			page.Name:SetText("")
			page.Name:ClearFocus()
			Link:Invite(text)
		end)
		page.Try = UI.Button(page, L["Try it alone"], function()
			Window:Hide()
			Point:Demo()
		end, nil, "play")
		page.Try:SetPoint("BOTTOMRIGHT")
		page.Add:SetPoint("RIGHT", page.Try, "LEFT", -6, 0)
		page.Name = UI.Input(page, L["Full name"], function(text, box)
			box:SetText("")
			box:ClearFocus()
			Link:Invite(text)
		end)
		page.Name:SetPoint("BOTTOMLEFT")
		page.Name:SetPoint("BOTTOMRIGHT", page.Add, "BOTTOMLEFT", -6, 0)

		page.List = UI.List(page, ROW, function(list)
			local row = UI.Row(list, function(_, entry, mouse)
				if mouse == "RightButton" and not entry.partner then return UI.Menu(nil, rights(entry.name)) end
				Link:SetPartner(entry.partner or Link:Person(entry.name))
			end)
			row.End = row:Tool("close", L["End the connection"], function() Link:End() end)
			row.Rights = row:Tool("gear", L["What this player may do"], function(entry) UI.Menu(row.Rights, rights(entry.name)) end)
			row.Mirror = row:Tool("eye", L["See this player's bars and bags"], function(entry) V.Mirror:Open(Link:Person(entry.name)) end)
			return row
		end, function(row, entry)
			local chosen = Link.partner ~= nil and (entry.partner or Link.people[entry.name]) == Link.partner
			local words, color = standing(entry)
			row:SetIcon(entry.partner and UI.ICONS.group or UI.ClassIcon(entry.class) or entry.kind == "known" and "clock" or chosen and "link" or "people")
			row.Icon:SetAlpha(entry.kind == "known" and 0.6 or 1)
			row.Name:SetText(entry.name)
			UI.Tint(row.Name, chosen and "bright" or entry.kind == "known" and "dim" or "text")
			row.Info:SetText(words)
			UI.Tint(row.Info, color)
			row:SetChosen(chosen)
			row.End:SetShown(chosen)
			row.Rights:SetShown(not entry.partner)
			row.Mirror:SetShown(not entry.partner)
			row:Arrange(true)
		end)
		page.List:SetPoint("TOPLEFT", key, "BOTTOMLEFT", 0, -8)
		page.List:SetPoint("BOTTOMRIGHT", 8, FOOT - 6)
		page.List.Empty:SetText(L["Nobody is here yet. Type a name below, or join a group. Friends who are online show up by themselves."])
	end,
	fill = function(page)
		local key, now, free = page.Key, V.Keys:Current(), V.Keys:Suggest()
		if now then
			key.Text:SetText(L["Hold |cfffac25c%s|r, move the mouse onto something and let go. Your friend sees it light up."]:format(now))
			key.Other:SetLabel(L["Change the key"])
		else
			key.Text:SetText(L["First choose the key you want to point with. You hold it, move the mouse onto something and let go."])
			key.Other:SetLabel(L["Another key …"])
		end
		key.Use:SetShown(not now and free ~= nil)
		if free then key.Use:SetLabel(L["Use %s"]:format(GetBindingText(free))) end
		key.Other:ClearAllPoints()
		key.Text:ClearAllPoints()
		if now then -- one look and no more: the sentence, and the button beside it
			key.Other:SetPoint("RIGHT", -12, 0)
			key.Text:SetPoint("LEFT", 14, 0)
			key.Text:SetWidth(PAGE - 40 - key.Other:GetWidth())
		else
			if key.Use:IsShown() then key.Other:SetPoint("LEFT", key.Use, "RIGHT", 6, 0) else key.Other:SetPoint("BOTTOMLEFT", 12, 12) end
			key.Text:SetPoint("TOPLEFT", 14, -12)
			key.Text:SetWidth(PAGE - 28)
		end
		key:SetHeight(math.max(math.ceil(key.Text:GetStringHeight()) + (now and 24 or 61), 50))
		page.Try.primary = now ~= nil and not Link.partner and V.db.pointed == 0
		page.Try:SetChosen(false)
		page.List:Set(people())
	end,
}

-- Tours ----------------------------------------------------------------------------------------------

local editing -- the own tour whose steps show

local function share(tour, owner)
	local entries, partner = {}, Link.partner
	if partner then
		entries[1] = { L["To %s"]:format(Link:Label(partner)), function() Tours:Share(tour, partner) end, icon = "hand" }
	end
	entries[#entries + 1] = { L["To someone else …"], function() Point:Choose(function() if Link.partner then Tours:Share(tour, Link.partner) end end, owner) end, icon = "people" }
	if not tour.key then -- a ready one everybody has already, in their own language
		entries[#entries + 1] = { L["As a text to copy"], function() Tours:Export(tour) end, icon = "note" }
	end
	UI.Menu(owner, entries)
end

local function rename(tour)
	UI.Ask({ title = L["What should the tour be called?"], line = tour.title, most = 60, buttons = { { L["Save"], function(text)
		text = V.Plain(text, 60)
		if text == "" then return true end
		tour.title = text
		V:Fire("TOURS")
	end, true }, { L["Cancel"] } } })
end

-- Other words for a step: a ready phrase or own ones.
local function reword(step, owner)
	local target = Targets:Unpack(step.place)
	if not target then return end
	local entries = {}
	local function set(phrase)
		step.say = phrase
		V:Fire("TOURS")
	end
	for _, phrase in ipairs(Phrases:Wheel(Targets:Group(target))) do
		if phrase ~= Phrases.NOTE then
			entries[#entries + 1] = { Phrases:Text(phrase), phrase ~= Phrases.WRITE and function() set(phrase) end or function()
				UI.Ask({ title = step.name or L["Write something …"], line = type(step.say) == "string" and step.say or "", most = 120, hint = L["Your words"],
					buttons = { { L["Save"], function(text)
						text = V.Plain(text, 120)
						if text == "" then return true end
						set(text)
					end, true }, { L["Cancel"] } } })
			end, checked = phrase == step.say, icon = phrase == Phrases.WRITE and "pen" or nil }
		end
	end
	UI.Menu(owner, entries)
end

-- An own tour shows the picture of its first step that has one.
local function tourIcon(tour)
	if tour.icon then return tour.icon end
	for _, step in ipairs(tour.steps) do
		local target = Targets:Unpack(step.place)
		local icon = target and select(2, Targets:Describe(target))
		if icon then return icon end
	end
	return "play"
end

local function tourRow(row, tour)
	local own = tour.key == nil
	row:SetIcon(tourIcon(tour))
	row:SetDone(not own and V.db.toursDone[tour.key] == true)
	row.Name:SetText(tour.title)
	UI.Tint(row.Name, (own or tour.level <= (V.Try(UnitLevel, "player") or 99)) and "text" or "dim")
	row.Info:SetText(join(V.Tours:Steps(#tour.steps), tour.by and L["from %s"]:format(tour.by), not own and tour.level > 1 and L["from level %d"]:format(tour.level)))
	row.Start:Show()
	row.Share:Show()
	row.Edit:SetShown(own)
	row.Delete:SetShown(own)
	row.Up:Hide()
end

local function stepRow(row, step, index)
	local target = Targets:Unpack(step.place)
	local name, icon
	if target then name, icon = Targets:Describe(target) end
	row:SetIcon(icon or "hand")
	row:SetDone(false)
	row.Name:SetText(index .. ".  " .. (Phrases:Text(step.say) or ""))
	UI.Tint(row.Name, "text")
	row.Info:SetText(name or step.name or L["This place"])
	row.Start:Hide()
	row.Share:Hide()
	row.Edit:Show()
	row.Delete:Show()
	row.Up:SetShown(index > 1)
end

pages.tours = {
	foot = true,
	build = function(page)
		page.List = UI.List(page, ROW, function(list)
			local row = UI.Row(list, function(_, entry)
				if entry.title and not entry.steps then return end
				if editing then
					local target = Targets:Unpack(entry.place)
					if target then V.Inbox:Local(editing.title, target, entry.say, entry.name) end
				else
					Window:Hide()
					Tours:Play(entry)
				end
			end)
			row.Start = row:Tool("play", L["Start"], function(entry)
				Window:Hide()
				Tours:Play(entry)
			end)
			row.Delete = row:Tool("trash", L["Delete"], function(entry)
				if not editing then
					return confirm(L["Delete “%s”?"]:format(entry.title), L["Delete"], function() Tours:Delete(entry) end)
				end
				for i, step in ipairs(editing.steps) do
					if step == entry then table.remove(editing.steps, i) break end
				end
				if #editing.steps == 0 then
					Tours:Delete(editing)
					editing = nil
				end
				V:Fire("TOURS")
			end)
			row.Edit = row:Tool("pen", L["Change"], function(entry)
				if editing then return reword(entry, row.Edit) end
				editing = entry
				page.List.offset = 0
				Window:Refresh()
			end)
			row.Up = row:Tool("up", L["Move up"], function(entry)
				local steps = editing.steps
				for i = 2, #steps do
					if steps[i] == entry then steps[i], steps[i - 1] = steps[i - 1], entry break end
				end
				V:Fire("TOURS")
			end)
			row.Share = row:Tool("share", L["Share"], function(entry) share(entry, row.Share) end)
			local ground = UI.Picture(row, "round", 16, "dark", "OVERLAY") -- a small mark on the picture of a tour that is over
			ground:SetPoint("CENTER", row.Icon, "BOTTOMRIGHT", -2, 3)
			local mark = UI.Picture(row, "check", 10, "good", "OVERLAY")
			mark:SetDrawLayer("OVERLAY", 1)
			mark:SetPoint("CENTER", ground)
			function row:SetDone(done)
				ground:SetShown(done)
				mark:SetShown(done)
			end
			return row
		end, function(row, entry, index)
			if entry.title and not entry.steps then
				row:SetDone(false)
				return heading(row, entry)
			end
			heading(row, {})
			if editing then stepRow(row, entry, index) else tourRow(row, entry) end
			row:Arrange(true)
		end)
		page.List:SetPoint("TOPLEFT")
		page.List:SetPoint("BOTTOMRIGHT", 8, FOOT - 6)
		page.Record = UI.Button(page, L["Record a tour"], function()
			local tour = editing
			editing = nil
			Tours:Record(tour)
		end, nil, "record")
		page.Record:SetPoint("BOTTOMLEFT")
		page.Read = UI.Button(page, L["Import"], function()
			if editing then return rename(editing) end
			Tours:Import()
		end)
		page.Read:SetPoint("LEFT", page.Record, "RIGHT", 6, 0)
		page.Back = UI.Button(page, L["Back"], function()
			editing = nil
			Window:Refresh()
		end)
		page.Back:SetPoint("BOTTOMRIGHT")
	end,
	fill = function(page)
		local list = {}
		if editing then
			for i, step in ipairs(editing.steps) do list[i] = step end
			window:SetTitle(editing.title)
		else
			if #V.db.tours > 0 then list[1] = { title = L["Your tours"] } end
			for _, tour in ipairs(V.db.tours) do list[#list + 1] = tour end
			list[#list + 1] = { title = L["For beginners"] }
			for _, tour in ipairs(Tours.ready) do list[#list + 1] = tour end
		end
		page.Record:SetLabel(editing and L["Add steps"] or L["Record a tour"])
		page.Read:SetLabel(editing and L["Rename"] or L["Import"])
		page.Back:SetShown(editing ~= nil)
		page.List:Set(list)
	end,
}

-- Notes ----------------------------------------------------------------------------------------------

pages.notes = {
	build = function(page)
		page.List = UI.List(page, ROW, function(list)
			local row = UI.Row(list, function(_, note)
				Window:Hide()
				Notes:Show(note)
			end)
			row:Tool("trash", L["Delete"], function(note) Notes:Delete(note) end)
			row.Edit = row:Tool("pen", L["Change"], function(note)
				local target = Targets:Unpack(note.place)
				if target then Notes:Write(target, note.name) end
			end)
			row.Send = row:Tool("share", L["Leave it for a friend too"], function(note)
				toPartner(row.Send, function(partner) Notes:Send(partner, note.place, note.text, note.name) end, true)
			end)
			return row
		end, function(row, note)
			local target = Targets:Unpack(note.place)
			local name, icon
			if target then name, icon = Targets:Describe(target) end
			row:SetIcon(icon or "sticky")
			row.Name:SetText(note.text)
			row.Info:SetText(join(name or note.name, note.by and L["from %s"]:format(note.by) or note.refused and Point.STATES[note.refused]:format(note.to)
				or note.to and L["waits for %s"]:format(note.to) or nil, not note.to and when(note.at)))
			row.Edit:SetShown(not (note.by or note.to))
			row:Arrange(true)
		end)
		page.List:SetPoint("TOPLEFT")
		page.List:SetPoint("BOTTOMRIGHT", 8, 6)
		page.List.Empty:SetText(L["No notes yet. Point at something and turn the wheel up by one: “Leave a note here …”"])
	end,
	fill = function(page) page.List:Set(V.db.notes) end,
}

-- Phrases --------------------------------------------------------------------------------------------

local GROUP_ICONS = { frame = "look", spell = "spells", talent = "talents", item = "bags", quest = "quest", map = "map", unit = "friends" }

pages.phrases = {
	foot = true,
	build = function(page)
		page.Name = UI.Input(page, L["Your own phrase, for example: This way, my friend!"], function(text, box)
			text = V.Plain(text, 120)
			if text == "" then return end
			if #V.db.phrases >= 30 then return V:Print(L["No room for more phrases. Delete some first."]) end
			table.insert(V.db.phrases, text)
			box:SetText("")
			Window:Refresh()
		end, 60, 120)
		page.Name:SetPoint("BOTTOMLEFT")
		page.Name:SetPoint("BOTTOMRIGHT")
		page.List = UI.List(page, 27, function(list)
			local function toggle(entry)
				if not entry.id then return end
				V.db.stars[entry.id] = not V.db.stars[entry.id] or nil
				Window:Refresh()
			end
			local row = UI.Row(list, function(_, entry) toggle(entry) end)
			row.Star = row:Tool("star", L["Comes first on the wheel"], toggle)
			row.Delete = row:Tool("trash", L["Delete"], function(entry)
				table.remove(V.db.phrases, entry.own)
				Window:Refresh()
			end)
			for _, tool in ipairs(row.tools) do tool:SetSize(20, 20) end
			return row
		end, function(row, entry)
			if heading(row, entry) then return end
			row:SetIcon(nil)
			row.Name:SetText(entry.text)
			UI.Tint(row.Name, "text")
			row.Star:SetShown(entry.id ~= nil)
			row.Star:SetChosen(entry.id ~= nil and V.db.stars[entry.id] == true)
			row.Star:SetAlpha(row.Star.chosen and 1 or 0.45)
			row.Delete:SetShown(entry.own ~= nil)
			row:Arrange(false)
		end)
		page.List:SetPoint("TOPLEFT")
		page.List:SetPoint("BOTTOMRIGHT", 8, FOOT - 6)
	end,
	fill = function(page)
		local list = {}
		if #V.db.phrases > 0 then list[1] = { title = L["Your own phrases"], icon = "pen" } end
		for i, text in ipairs(V.db.phrases) do list[#list + 1] = { text = text, own = i } end
		for _, group in ipairs(Phrases.GROUPS) do
			list[#list + 1] = { title = group[2], icon = UI.ICONS[GROUP_ICONS[group[1]]] }
			for _, id in ipairs(Phrases:In(group[1])) do list[#list + 1] = { id = id, text = Phrases:Text(id) } end
		end
		page.List:Set(list)
	end,
}

-- Lately ---------------------------------------------------------------------------------------------

pages.history = {
	build = function(page)
		page.List = UI.List(page, ROW, function(list)
			local row = UI.Row(list, function(_, entry)
				Window:Hide()
				V.Inbox:Replay(entry)
			end)
			row.Again = row:Tool("again", L["Show it to your friend again"], function(entry)
				local target = Targets:Unpack(entry.place)
				if target then toPartner(row.Again, function(partner) Point:Send(partner, target, entry.phrase, entry.words) end) end
			end)
			row.Keep = row:Tool("note", L["Leave a note here …"], function(entry)
				local target = Targets:Unpack(entry.place)
				if target then Notes:Write(target, entry.words) end
			end)
			return row
		end, function(row, entry)
			local target = Targets:Unpack(entry.place)
			local name, icon
			if target then name, icon = Targets:Describe(target) end
			row:SetIcon(icon or "hand")
			name = name or entry.words
			row.Name:SetText((Phrases:Text(entry.phrase) or "") .. (name and "  |cffa3b0bb" .. name .. "|r" or ""))
			row.Info:SetText(join((entry.mine and L["You showed %s"] or L["%s showed you"]):format(entry.name), when(entry.at)))
			row:Arrange(true)
		end)
		page.List:SetPoint("TOPLEFT")
		page.List:SetPoint("BOTTOMRIGHT", 8, 6)
		page.List.Empty:SetText(L["Nothing yet. What you and your friends point at appears here, and a click shows it again."])
	end,
	fill = function(page) page.List:Set(V.db.history) end,
}

-- The window -------------------------------------------------------------------------------------------

function Window:Refresh()
	if not window or not window:IsShown() then return end
	window:SetTitle("Voil\195\160")
	for key, page in pairs(pages) do
		if key == current and not page.frame then
			page.frame = CreateFrame("Frame", nil, window)
			page.frame:SetPoint("TOPLEFT", 16, -90)
			page.frame:SetPoint("BOTTOMRIGHT", -16, 10)
			page.build(page.frame)
		end
		if page.frame then page.frame:SetShown(key == current) end
	end
	tabs:Choose(current)
	window.Foot:SetShown(pages[current].foot == true)
	pages[current].fill(pages[current].frame)
end

local function build()
	window = UI.Window("VoilaWindow", "main", WIDTH, HEIGHT)
	window.Foot = UI.Foot(window, FOOT)
	local options = UI.IconButton(window, "gear", 26, L["Options"], function() V.Options:Open() end)
	options:SetPoint("RIGHT", window.Close, "LEFT", -4, 0)
	tabs = UI.Tabs(window, PAGE, { { "friends", L["Friends"] }, { "tours", L["Tours"] }, { "notes", L["Notes"] }, { "phrases", L["Phrases"] },
		{ "history", L["Recent"] } }, function(key)
		editing = nil
		current = key
		Window:Refresh()
	end)
	tabs:SetPoint("TOPLEFT", 16, -54)
	window:SetScript("OnShow", function() Window:Refresh() end)
	window:SetScript("OnHide", function() UI.CloseMenu() end)
	UI.RestorePlace(window, "main", "CENTER", "CENTER", 0, 40)
end

function Window:Open(page)
	if not window then build() end
	if page and pages[page] then current, editing = page, nil end
	V.db.greeted = true
	if not V.Keys:Current() then V.db.keyless[Link:UnitName("player") or ""] = true end
	if window:IsShown() then self:Refresh() else window:Show() end
	window:Raise()
	V:Fire("GREETED")
end

function Window:Hide()
	if window then window:Hide() end
end

function Window:Toggle()
	if window and window:IsShown() then window:Hide() else self:Open() end
end

for _, signal in ipairs({ "PARTNER", "PERSON", "ROSTER", "HISTORY", "NOTES", "TOURS", "KEY", "FONTS" }) do
	V:On(signal, function() V:Soon("window", 0.1, function() Window:Refresh() end) end)
end
for _, event in ipairs({ "UPDATE_BINDINGS", "FRIENDLIST_UPDATE", "BN_FRIEND_INFO_CHANGED", "ITEM_DATA_LOAD_RESULT", "SPELL_DATA_LOAD_RESULT",
	"QUEST_DATA_LOAD_RESULT" }) do
	V:OnEvent(event, function()
		if window and window:IsShown() then V:Soon("windowEvent", 0.3, function() Window:Refresh() end) end
	end)
end
