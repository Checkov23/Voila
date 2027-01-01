local _, V = ...
local L = V.L
local Get, Try, ICONS = V.Get, V.Try, V.UI.ICONS

-- The ready tours for people who are new to the game.
--
-- step(place, text, how). place: the path of a frame, a packed target (Targets.lua), or a list of them, of which the first
-- that can be found counts. how:
--   open   settled once one of these frames shows; left out where one shows already
--   look   settled once the mouse has rested on it
--   stay   a click does not settle it, only Next: for large places where people try things out
--   skip   left out where there is no such place
-- Without how a click on the place settles it. No text is longer than 90 characters.

local function step(place, text, how)
	how = how or {}
	how.place, how.say = place, text
	return how
end

local LOOK, STAY, SKIP = { look = true }, { stay = true }, { skip = true }
local function as(how) -- a table of its own for each step
	local copy = {}
	for key, value in pairs(how) do copy[key] = value end
	return copy
end

local BAGS = "ContainerFrameCombinedBags|ContainerFrame1"
local BAR = "ActionButton1"
local FLIGHTS = "FlightMapFrame|TaxiFrame"

-- The first quest in the log.
local function anyQuest()
	for i = 1, Try(C_QuestLog.GetNumQuestLogEntries) or 0 do
		local info = Try(C_QuestLog.GetInfo, i)
		local id = Get(info, "questID")
		if id and id > 0 and Get(info, "isHeader") == false and Get(info, "isHidden") ~= true then return { k = "q", id = id, at = "l" } end
	end
end

-- The first talent a point can go into.
local function freeTalent()
	for _, node in ipairs(V.Targets.Talents()) do
		if node.free then return { k = "t", node = node.id, spell = node.spell } end
	end
end

V.Tours.ready = {
	{ key = "windows", icon = ICONS.look, level = 1, title = L["Your windows at a glance"], steps = {
		step("CharacterMicroButton", L["Your character: gear, stats and reputation live here."], as(LOOK)),
		step("SpellbookMicroButton", L["Your spellbook shows every ability you know."], as(LOOK)),
		step("TalentMicroButton", L["Talents make you stronger. They usually start at level 10."], as(LOOK)),
		step("ProfessionMicroButton", L["Professions have their own window. Craft things here."], as(LOOK)),
		step("QuestLogMicroButton", L["Quests and the world map share this one window."], as(LOOK)),
		step("LFDMicroButton", L["Looking for a group? Check the notice board here."], { look = true, skip = true }),
		step("MainMenuBarBackpackButton", L["Your bags. Everything you loot ends up here."], as(LOOK)),
		step("MainMenuMicroButton", L["The game menu: options, keys and moving your interface."], as(LOOK)),
	} },
	{ key = "quests", icon = ICONS.quest, level = 1, title = L["Follow your quests"], steps = {
		step("QuestFrameAcceptButton", L["Read what the quest giver wants, then accept."], as(SKIP)),
		step("QuestLogMicroButton", L["Open your quest log. It sits next to the map."], { open = "QuestMapFrame" }),
		step("QuestScrollFrame", L["All your quests, sorted by area."], as(STAY)),
		step({ anyQuest, "QuestScrollFrame" }, L["Tick the box beside a quest to keep it on your screen."], as(STAY)),
		step({ anyQuest, "QuestScrollFrame" }, L["Click a quest name to read all the details."], { open = "QuestMapFrame.DetailsFrame" }),
		step("WorldMapFrame.ScrollContainer", L["The map beside it shows you where to go."], as(STAY)),
		step("ObjectiveTrackerFrame", L["Your tracked goals are listed here while you play."], { look = true, skip = true }),
		step("QuestFrameCompleteQuestButton|QuestFrameCompleteButton", L["All done? Go back and collect your reward."]),
	} },
	{ key = "social", icon = ICONS.chat, level = 1, title = L["Chat and friends"], steps = {
		step("ChatFrame1EditBox|ChatFrame1", L["Press Enter, type your text, then press Enter again."], as(STAY)),
		step("ChatFrameMenuButton", L["Say, whisper, party: choose who can read you."]),
		step("ChatFrameChannelButton", L["Find and join chat channels here."]),
		step("QuickJoinToastButton", L["Open your friends list."], { open = "FriendsFrame|SocialUIFrame" }),
		step("FriendsFrameAddFriendButton|SocialUIFrame", L["Met someone nice? Add them as a friend."]),
		step("GuildMicroButton", L["Guilds have their own button. You are never alone there."], as(LOOK)),
	} },
	{ key = "keys", icon = ICONS.keys, level = 1, title = L["Set your own keys"], steps = {
		step("MainMenuMicroButton", L["Open the game menu."], { open = "GameMenuFrame|SettingsPanel" }),
		step("m:GAMEMENU_OPTIONS", L["Go to the options."], { open = "SettingsPanel" }),
		step("o:PROXY_CHARACTER_SPECIFIC_BINDINGS:c", L["Choose the page with the key bindings."]),
		step({ function()
			return { k = "f", path = "SettingsPanel.Container.SettingsList.ScrollBox", row = SETTINGS_QUICK_KEYBIND_BUTTON }
		end, "SettingsPanel.Container.SettingsList" }, L["The quick way: start Quick Keybind Mode."], { open = "QuickKeybindFrame" }),
		step(BAR, L["Point at a slot and press the key you want."], as(STAY)),
		step("QuickKeybindFrame.OkayButton", L["Happy with it? Save your keys here."]),
	} },
	{ key = "spells", icon = ICONS.spells, level = 2, title = L["Spells and trainers"], steps = {
		step("SpellbookMicroButton", L["Open your spellbook."], { open = "PlayerSpellsFrame.SpellBookFrame" }),
		step("PlayerSpellsFrame.SpellBookFrame.CategoryTabSystem", L["These tabs sort your spells. Try one."]),
		step("PlayerSpellsFrame.SpellBookFrame.PagedSpellsFrame", L["Hold the left mouse button on a spell and drag it out."], as(STAY)),
		step(BAR, L["Drop the spell on a slot. Now its key will cast it."], as(STAY)),
		step("ClassTrainerFrame", L["Visit your class trainer in town to learn new spells."], { open = "ClassTrainerFrame" }),
		step("ClassTrainerFrame.ScrollBox", L["Spells have ranks. A higher rank is stronger."], as(STAY)),
		step("ClassTrainerTrainButton", L["Pick a spell, check the price, then learn it here."]),
	} },
	{ key = "bags", icon = ICONS.bags, level = 2, title = L["Bags, junk and repairs"], steps = {
		step("MainMenuBarBackpackButton", L["Open your backpack."], { open = BAGS }),
		step("BagItemSearchBox", L["Type a name here to find an item fast."], as(STAY)),
		step("BagItemAutoSortButton", L["One click tidies up all your bags."]),
		step("MerchantFrame", L["Bags full? Talk to any merchant."], { open = "MerchantFrame" }),
		step("MerchantSellAllJunkButton", L["Gray items are junk. Sell them all at once here."], as(SKIP)),
		step("MerchantRepairAllButton", L["This merchant can repair. Mend all your gear here."], as(SKIP)),
		step("MerchantFrameTab2", L["Sold something by mistake? Buy it back on this tab."]),
	} },
	{ key = "gear", icon = ICONS.gear, level = 3, title = L["Wear and compare gear"], steps = {
		step("CharacterMicroButton", L["Open your character window."], { open = "CharacterFrame" }),
		step("CharacterFrameModeTab1", L["This tab shows what you are wearing."]),
		step("CharacterChestSlot", L["Each slot holds one item. Point at it to see its stats."], as(LOOK)),
		step("CharacterFrameRightPaneToggleButton", L["Show or hide your detailed stats here."], as(SKIP)),
		step("MainMenuBarBackpackButton", L["Now open your bags to look for new gear."], { open = BAGS }),
		step(BAGS, L["Hold Shift over an item to compare. A right-click puts it on."], as(STAY)),
	} },
	{ key = "travel", icon = ICONS.home, level = 5, title = L["Map, flights and Hearthstone"], steps = {
		step("WorldMapFrame", L["Open the world map."], { open = "WorldMapFrame" }),
		step("WorldMapFrame.ScrollContainer", L["A right-click zooms out. Click a region to look closer."], as(STAY)),
		step("MinimapCluster.Tracking.Button", L["Choose what your minimap should show you."], as(SKIP)),
		step(FLIGHTS, L["Talk to every flight master you meet to learn new routes."], { open = FLIGHTS }),
		step(FLIGHTS, L["Point at a place to see the price. Click to fly."], as(STAY)),
		step("GossipFrame", L["Ask an innkeeper to make their inn your home."], as(STAY)),
		step("i:6948:b", L["Your Hearthstone takes you back to that inn."], { stay = true, skip = true }),
	} },
	{ key = "professions", icon = ICONS.craft, level = 5, title = L["Learn a profession"], steps = {
		step("ProfessionMicroButton", L["Open your professions."], { open = "ProfessionsFrame" }),
		step("ProfessionsFrame.ProfessionsOverviewTab", L["Two main professions fit. Cooking and fishing are extra."]),
		step("ClassTrainerFrame", L["Find a profession trainer in town to learn one."], { open = "ClassTrainerFrame" }),
		step("ProfessionsFrame.rightProfessionTabs#1", L["Each profession you learn gets its own tab."], as(SKIP)),
		step("ProfessionsFrame.CraftingPage.RecipeList", L["Pick a recipe from this list."], { stay = true, skip = true }),
		step("ProfessionsFrame.CraftingPage.SchematicForm", L["Here you see which materials you need."], { stay = true, skip = true }),
		step("ProfessionsFrame.CraftingPage.CreateButton", L["Got everything? Craft it and your skill can grow."], as(SKIP)),
	} },
	{ key = "layout", icon = ICONS.layout, level = 5, title = L["Move your interface"], steps = {
		step("MainMenuMicroButton", L["Open the game menu. Do this in a safe place."], { open = "GameMenuFrame|EditModeManagerFrame" }),
		step("m:HUD_EDIT_MODE_MENU", L["Start Edit Mode."], { open = "EditModeManagerFrame" }),
		step("EditModeManagerFrame.LayoutDropdown", L["Try a ready-made layout or create your own."], as(STAY)),
		step("EditModeManagerFrame.ShowGridCheckButton", L["The grid helps you line things up neatly."]),
		step("PlayerFrame", L["Drag any marked part to where you want it."], as(STAY)),
		step("EditModeSystemSettingsDialog", L["A click on a part opens its size and other settings."], { stay = true, skip = true }),
		step("EditModeManagerFrame.SaveChangesButton", L["Save when you like it. Then you can close the window."]),
	} },
	{ key = "trade", icon = ICONS.mail, level = 8, title = L["Mail and auctions"], steps = {
		step("MailFrame", L["Click a mailbox in town to read your mail."], { open = "MailFrame" }),
		step("OpenAllMail", L["This button empties your whole inbox."], as(SKIP)),
		step("MailFrameTab2", L["Want to write? Switch to this tab."], { open = "SendMailFrame" }),
		step("SendMailNameEditBox", L["Enter the name. Check the spelling before you send."], as(STAY)),
		step("SendMailAttachment1", L["Drop items here to send them along."], as(STAY)),
		step("AuctionHouseFrame.SearchBar", L["At the auction house you search for goods here."], as(STAY)),
		step("AuctionHouseFrameSellTab", L["Sell your own finds on this tab."]),
		step("AuctionHouseFrame.ItemSellFrame|AuctionHouseFrame.CommoditiesSellFrame", L["Add an item, set a price and check the deposit."], as(STAY)),
		step("AuctionHouseFrameAuctionsTab", L["Your running auctions are listed here."]),
	} },
	{ key = "talents", icon = ICONS.talents, level = 10, title = L["Spend talent points"], steps = {
		step("TalentMicroButton", L["Open your talents."], { open = "PlayerSpellsFrame.TalentsFrame" }),
		step("PlayerSpellsFrame.TalentsFrame", L["Three trees, three play styles. Start with one."], as(STAY)),
		step("PlayerSpellsFrame.TalentsFrame.ClassCurrencyDisplay", L["Your free points are shown here."], { stay = true, skip = true }),
		step({ freeTalent, "PlayerSpellsFrame.TalentsFrame" }, L["Point at a talent to read it, then click to add a point."], as(STAY)),
		step("PlayerSpellsFrame.TalentsFrame.UndoButton", L["Changed your mind? Undo it here before you apply."], { stay = true, skip = true }),
		step("PlayerSpellsFrame.TalentsFrame.ApplyButton", L["Do not forget: your points only count once you apply them."], as(SKIP)),
	} },
	{ key = "groups", icon = ICONS.group, level = 13, title = L["Find a group"], steps = {
		step("LFDMicroButton", L["Open the group finder. It works like a notice board."], { open = "LFGParentFrame" }),
		step("LFGParentFrame.BrowsingTab", L["Here you see who is looking for players."]),
		step("LFGBrowseFrame.CategoryDropdown", L["First choose what you want to do."], as(STAY)),
		step("LFGBrowseFrame.ScrollBox", L["Click an entry that suits your level."], as(STAY)),
		step("LFGBrowseFrame.SendMessageButton", L["Say hello and tell them your class and role."], { stay = true, skip = true }),
		step("LFGParentFrame.ListingTab", L["Nothing there? Put up your own note on this tab."]),
		step("LFGListingFrame.SoloRoleButtons|LFGListingFrame.GroupRoleButtons", L["Protect, heal or deal damage? Choose your role."], as(STAY)),
		step("LFGListingFrame.CategoryView|LFGListingFrame.ActivityView", L["Now pick the places you want to visit."], as(STAY)),
		step("LFGListingFrame.PostButton", L["Post it. Then travel to the entrance together."], as(STAY)),
	} },
	{ key = "legacy", icon = ICONS.legacy, level = 25, title = L["The Legacy system"], steps = {
		step("LegacyMicroButton", L["Your first Legacy Point opens this, often at level 25."], { open = "LegacySystemFrame" }),
		step("LegacySystemFrame.LegacyChallengeTab", L["Challenges earn you points. Have a look."]),
		step("LegacySystemFrame.ChallengesPage.CategoryList", L["Choose a topic, like classes or professions."], as(STAY)),
		step("LegacySystemFrame.LegacyTreeTab", L["Spend your points on this tab."]),
		step("LegacySystemFrame.TreePage.LegacyTreeSelectionPanel", L["Three trees. Each character chooses for itself."], as(STAY)),
		step("LegacySystemFrame.TreePage.LegacyTreeTraitPanel.ApplyButton", L["Apply your choice so it takes effect."], { stay = true, skip = true }),
		step("LegacySystemFrame.LegacyRewardTrackTab", L["See which rewards your points unlock."]),
	} },
}
