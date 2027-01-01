local _, V = ...
local L = V.L
local Ask, Get, Try = V.Ask, V.Get, V.Try

-- What there is to know about the game's own windows: which button or key opens what, and which lists hold what. Only
-- names of frames and key bindings, looked up when somebody points; nothing in here touches the game.

local Game = {}
V.Game = Game

-- Doors ------------------------------------------------------------------------------------------
-- Frames that can be hidden and what shows them: a button and its key binding, an entry of the game menu, or only words
-- where the player has to walk up to somebody first. A page behind a tab stands on its own, so a target inside finds its
-- way tab by tab.
--   inside  what has to be open before the button shows, from the outside inward; for "Window.Tab" that is Window anyway
--   twin    a page that takes the place of this one and has the same parts

local TALK = L["Talk to them first"]

local function tab(button, ...) return { button = button, inside = { ... } } end
local function sidebar(number) return tab("PaperDollSidebarTab" .. number, "CharacterFrame", "PaperDollFrame", "CharacterFrame.RightPaneHost") end

Game.DOORS = {
	CharacterFrame = { button = "CharacterMicroButton", key = "TOGGLECHARACTER0" },
	PaperDollFrame = tab("CharacterFrameModeTab1", "CharacterFrame"),
	ReputationFrame = tab("CharacterFrameModeTab2", "CharacterFrame"),
	SkillsFrame = tab("CharacterFrameModeTab3", "CharacterFrame"),
	PVPRankFrame = tab("CharacterFrameModeTab4", "CharacterFrame"),
	TokenFrame = tab("CharacterFrameModeTab5", "CharacterFrame"),
	StatisticsFrame = tab("CharacterFrameModeTab6", "CharacterFrame"),
	["CharacterFrame.RightPaneHost"] = tab("CharacterFrameRightPaneToggleButton", "CharacterFrame", "PaperDollFrame"), -- the right half
	PaperDollItemsFrame = sidebar(1), -- the gear makes room for the page of the pet
	CharacterStatsPaneScrollBox = sidebar(1),
	["PaperDollFrame.EquipmentManagerPane"] = sidebar(2),
	["PaperDollFrame.TitleManagerPane"] = sidebar(3),
	CharacterStatsPanePetScrollBox = sidebar(4),

	-- spells and talents share a window without tabs; each has its own button
	["PlayerSpellsFrame.SpellBookFrame"] = { button = "SpellbookMicroButton", key = "TOGGLESPELLBOOK" },
	["PlayerSpellsFrame.TalentsFrame"] = { button = "TalentMicroButton", key = "TOGGLETALENTS" },

	ProfessionsFrame = { button = "ProfessionMicroButton", key = "TOGGLEPROFESSIONBOOK" },
	["ProfessionsFrame.BookPage"] = { button = "ProfessionsFrame.ProfessionsOverviewTab" },
	["ProfessionsFrame.CraftingPage"] = { button = "ProfessionsFrame.rightProfessionTabs#1" },

	LegacySystemFrame = { button = "LegacyMicroButton", key = "TOGGLELEGACYSYSTEM" },
	["LegacySystemFrame.RewardTrackPage"] = { button = "LegacySystemFrame.LegacyRewardTrackTab" },
	["LegacySystemFrame.ChallengesPage"] = { button = "LegacySystemFrame.LegacyChallengeTab" },
	["LegacySystemFrame.TreePage"] = { button = "LegacySystemFrame.LegacyTreeTab" },

	WorldMapFrame = { button = "MinimapCluster.ZoneTextButton", key = "TOGGLEWORLDMAP" },
	QuestMapFrame = { button = "WorldMapFrame.SidePanelToggle.OpenButton", key = "TOGGLEQUESTLOG" },

	CommunitiesFrame = { button = "GuildMicroButton", key = "TOGGLEGUILDTAB" },
	["CommunitiesFrame.Chat"] = { button = "CommunitiesFrame.ChatTab" },
	["CommunitiesFrame.MemberList"] = { button = "CommunitiesFrame.RosterTab" },
	["CommunitiesFrame.GuildBenefitsFrame"] = { button = "CommunitiesFrame.GuildBenefitsTab" },
	["CommunitiesFrame.GuildDetailsFrame"] = { button = "CommunitiesFrame.GuildInfoTab" },
	["CommunitiesFrame.GuildPreferredPlaySettingsFrame"] = { button = "CommunitiesFrame.GuildPreferredPlaySettingsTab" },

	LFGParentFrame = { button = "LFDMicroButton", key = "TOGGLEGROUPFINDER" },
	LFGListingFrame = { button = "LFGParentFrame.ListingTab" },
	LFGBrowseFrame = { button = "LFGParentFrame.BrowsingTab" },
	LFGWhoListFrame = { button = "LFGParentFrame.WhoListingTab" },

	CollectionsJournal = { button = "CollectionsMicroButton", key = "TOGGLECOLLECTIONS" },
	MountJournal = { button = "CollectionsJournal.TabContainer.MountsTab" },
	PetJournal = { button = "CollectionsJournal.TabContainer.PetsTab" },
	ToyBox = { button = "CollectionsJournal.TabContainer.ToysTab" },
	HeirloomsJournal = { button = "CollectionsJournal.TabContainer.HeirloomsTab" },
	WardrobeCollectionFrame = { button = "CollectionsJournal.TabContainer.WardrobeTab" },

	FriendsFrame = { button = "QuickJoinToastButton", key = "TOGGLESOCIAL" },
	SocialUIFrame = { button = "QuickJoinToastButton", key = "TOGGLESOCIAL" },
	FriendsListFrame = tab("FriendsFrameTab1", "FriendsFrame"),
	RaidFrame = tab("FriendsFrameTab3", "FriendsFrame"),
	QuickJoinFrame = tab("FriendsFrameTab4", "FriendsFrame"),
	RaidInfoFrame = tab("RaidFrameRaidInfoButton", "FriendsFrame", "RaidFrame"),

	GameMenuFrame = { button = "MainMenuMicroButton", key = "TOGGLEGAMEMENU" },
	SettingsPanel = { menu = "GAMEMENU_OPTIONS" },
	EditModeManagerFrame = { menu = "HUD_EDIT_MODE_MENU" },
	AddonList = { menu = "ADDONS" },
	MacroFrame = { menu = "MACROS" },
	HelpFrame = { menu = "GAMEMENU_SUPPORT" },

	ContainerFrameCombinedBags = { button = "MainMenuBarBackpackButton", key = "TOGGLEBACKPACK" },
	ContainerFrame1 = { button = "MainMenuBarBackpackButton", key = "TOGGLEBACKPACK" },
	CalendarFrame = { button = "GameTimeFrame" },
	TimeManagerFrame = { button = "TimeManagerClockButton" },
	ChannelFrame = { button = "ChatFrameChannelButton", key = "TOGGLECHATTAB" },
	ChatConfigFrame = { button = "ChatFrame1Tab", text = L["Right-click here, then choose the settings"] },
	CooldownViewerSettings = { key = "TOGGLECOOLDOWNVIEWERSETTINGS" },
	BattlefieldMapFrame = { key = "TOGGLEBATTLEFIELDMINIMAP" },
	PVPMatchScoreboard = { key = "TOGGLEWORLDSTATESCORES" },

	MerchantFrame = { text = L["Talk to a merchant first"] },
	MailFrame = { text = L["Open a mailbox first"] },
	InboxFrame = tab("MailFrameTab1", "MailFrame"),
	SendMailFrame = tab("MailFrameTab2", "MailFrame"),
	AuctionHouseFrame = { text = L["Talk to an auctioneer first"] },
	["AuctionHouseFrame.BrowseResultsFrame"] = tab("AuctionHouseFrameBuyTab", "AuctionHouseFrame"),
	["AuctionHouseFrame.CategoriesList"] = tab("AuctionHouseFrameBuyTab", "AuctionHouseFrame"),
	["AuctionHouseFrame.SearchBar"] = tab("AuctionHouseFrameBuyTab", "AuctionHouseFrame"),
	["AuctionHouseFrame.ItemSellFrame"] = tab("AuctionHouseFrameSellTab", "AuctionHouseFrame"),
	["AuctionHouseFrame.CommoditiesSellFrame"] = tab("AuctionHouseFrameSellTab", "AuctionHouseFrame"), -- for goods in stacks
	AuctionHouseFrameAuctionsFrame = tab("AuctionHouseFrameAuctionsTab", "AuctionHouseFrame"),
	BankFrame = { text = L["Talk to a banker first"] },
	BankPanel = { text = L["Talk to a banker first"] },
	GuildBankFrame = { text = L["Open the guild bank first"] },
	ClassTrainerFrame = { text = L["Talk to a trainer first"] },
	PetStableFrame = { text = L["Talk to a stable master first"] },
	TaxiFrame = { text = L["Talk to a flight master first"] },
	FlightMapFrame = { text = L["Talk to a flight master first"] },
	TradeFrame = { text = L["Start a trade first"] },
	InspectFrame = { text = L["Inspect somebody first"] },
	GossipFrame = { text = TALK },
	QuestFrame = { text = TALK },
	TabardFrame = { text = TALK },
	GuildRegistrarFrame = { text = TALK },

	VoilaWindow = { button = "VoilaMinimapButton", key = "VOILA_WINDOW" },
}
Game.DOORS["AuctionHouseFrame.ItemSellFrame"].twin = "AuctionHouseFrame.CommoditiesSellFrame"
Game.DOORS["AuctionHouseFrame.CommoditiesSellFrame"].twin = "AuctionHouseFrame.ItemSellFrame"

-- The quest log with the map still closed: this button opens both.
Game.QUESTLOG = { button = "QuestLogMicroButton", key = "TOGGLEQUESTLOG" }

-- What the path of a frame starts with, and the picture that stands for it (UI.ICONS, or a sign of the addon). The first one counts.
Game.PICTURES = {
	{ "PlayerSpellsFrame.TalentsFrame", "talents" }, { "TalentMicro", "talents" }, { "PlayerSpellsFrame", "spells" }, { "SpellbookMicro", "spells" },
	{ "ClassTrainer", "spells" }, { "Profession", "craft" }, { "Legacy", "legacy" }, { "Quest", "quest" }, { "ObjectiveTracker", "quest" },
	{ "WorldMap", "map" }, { "Minimap", "map" }, { "BattlefieldMap", "map" }, { "Taxi", "flight" }, { "FlightMap", "flight" },
	{ "ContainerFrame", "bags" }, { "MainMenuBarBackpack", "bags" }, { "CharacterBag", "bags" }, { "CharacterReagent", "bags" }, { "BagItem", "bags" },
	{ "Bank", "bags" }, { "KeyRing", "bags" }, { "Character", "gear" }, { "PaperDoll", "gear" }, { "Inspect", "gear" },
	{ "Merchant", "money" }, { "AuctionHouse", "money" }, { "Trade", "money" }, { "GuildBank", "money" }, { "Mail", "mail" }, { "Inbox", "mail" }, { "SendMail", "mail" },
	{ "LFG", "group" }, { "LFD", "group" }, { "Raid", "group" }, { "Friends", "friends" }, { "Social", "friends" }, { "QuickJoin", "friends" },
	{ "Guild", "friends" }, { "Communities", "friends" }, { "Chat", "chat" }, { "Channel", "chat" }, { "Gossip", "chat" },
	{ "GameMenu", "gear", true }, { "MainMenuMicro", "gear", true }, { "Settings", "gear", true }, { "EditMode", "gear", true }, { "AddonList", "gear", true },
}

-- Action bars --------------------------------------------------------------------------------------
-- The buttons of each bar: name and number. The last ones belong to other addons that bring their own bars.

Game.BARS = {
	{ "ActionButton", 12 }, { "MultiBarBottomLeftButton", 12 }, { "MultiBarBottomRightButton", 12 }, { "MultiBarRightButton", 12 },
	{ "MultiBarLeftButton", 12 }, { "MultiBar5Button", 12 }, { "MultiBar6Button", 12 }, { "MultiBar7Button", 12 },
	{ "OverrideActionBarButton", 6 }, { "StanceButton", 10 }, { "PetActionButton", 10 }, { "PossessButton", 2 },
	{ "MultiCastActionButton", 12 }, { "BT4Button", 180 }, { "DominosActionButton", 168 },
}
for bar = 1, 10 do table.insert(Game.BARS, { "ElvUI_Bar" .. bar .. "Button", 12 }) end

Game.PADBARS = { "topBar", "leftBar", "rightBar", "bottomBar", "stanceBar", "possessBar" } -- the bars in controller mode
Game.PADCLASS = { "LeftClassAction", "RightClassAction" } -- and two buttons for stances, auras and forms

-- Bags and gear ------------------------------------------------------------------------------------

Game.BAGS = {
	[0] = { button = "MainMenuBarBackpackButton", key = "TOGGLEBACKPACK" },
	[1] = { button = "CharacterBag0Slot", key = "TOGGLEBAG4" },
	[2] = { button = "CharacterBag1Slot", key = "TOGGLEBAG3" },
	[3] = { button = "CharacterBag2Slot", key = "TOGGLEBAG2" },
	[4] = { button = "CharacterBag3Slot", key = "TOGGLEBAG1" },
	[5] = { button = "CharacterReagentBag0Slot", key = "TOGGLEREAGENTBAG1" },
	[-1] = { button = "KeyRingButton" },
}
Game.ALLBAGS = { button = "MainMenuBarBackpackButton", key = "OPENALLBAGS" }

Game.SLOTS = { -- [number of the slot] = its word in the names of the frames
	[0] = "Ammo", "Head", "Neck", "Shoulder", "Shirt", "Chest", "Waist", "Legs", "Feet", "Wrist", "Hands", "Finger0", "Finger1",
	"Trinket0", "Trinket1", "Back", "MainHand", "SecondaryHand", "Ranged", "Tabard",
}

-- Characters ---------------------------------------------------------------------------------------

Game.UNITS = { "PlayerFrame", "PartyFrame.MemberFrame1", "PartyFrame.MemberFrame2", "PartyFrame.MemberFrame3", "PartyFrame.MemberFrame4" }
for i = 1, 5 do table.insert(Game.UNITS, "CompactPartyFrameMember" .. i) end
for group = 1, 8 do
	for i = 1, 5 do table.insert(Game.UNITS, "CompactRaidGroup" .. group .. "Member" .. i) end
end
for i = 1, 40 do table.insert(Game.UNITS, "CompactRaidFrame" .. i) end
for _, name in ipairs({ "TargetFrame", "FocusFrame", "PetFrame", "TargetFrameToT", "FocusFrameToT" }) do table.insert(Game.UNITS, name) end
for i = 1, 5 do table.insert(Game.UNITS, "Boss" .. i .. "TargetFrame") end

-- The game menu ------------------------------------------------------------------------------------
-- Its buttons have no names, only words, so they are told apart by the name of their text.

Game.MENU = { "GAMEMENU_OPTIONS", "BLIZZARD_STORE", "ADDONS", "GAMEMENU_NEW_BUTTON", "HUD_EDIT_MODE_MENU", "RATINGS_MENU",
	"GAMEMENU_SUPPORT", "MACROS", "LOG_OUT", "EXIT_GAME", "RETURN_TO_GAME" }

-- Lists --------------------------------------------------------------------------------------------
-- Lists whose rows stand for something with a number of its own, the same for every player and language.
--   box      path of the list
--   id       reads that number from the data of a row
--   about    name and icon for a number; a list without it relies on the name that came along
--   above    the row that has to be chosen first where a number is not in the list: its list and number
--   tracker  where it stands at the edge of the screen while the player follows it

local function achievement(id)
	local _, name, _, _, _, _, _, _, _, icon = GetAchievementInfo(id)
	return name, icon
end

-- A value in the character window: its place in the game's own table of them; the resistances come after these.
local function stat(data)
	for group, entry in ipairs(Get(data, "name") and PAPERDOLL_STATCATEGORIES or {}) do
		for i, value in ipairs(entry.unit == Get(data, "unit") and entry.stats or {}) do
			if value.stat == data.name then return group * 100 + i end
		end
	end
	return Get(data, "labelText") and Get(data, "statIndex") and 9900 + data.statIndex or nil
end

Game.LISTS = {
	reputation = { box = "ReputationFrame.ScrollBox", id = function(data) return Get(data, "factionID") end,
		about = function(id) return Get(Try(C_Reputation.GetFactionDataByID, id), "name") end },
	skill = { box = "SkillsFrame.ScrollBox", id = function(data) return Get(data, "skillID") end,
		about = function(id) return Get(Try(C_SkillInfo.GetSkillLineInfoByID, id), "name") end },
	currency = { box = "TokenFrame.ScrollBox", id = function(data) return Get(data, "currencyID") end,
		about = function(id)
			local info = Try(C_CurrencyInfo.GetCurrencyInfo, id)
			return Get(info, "name"), Get(info, "iconFileID")
		end },
	statistic = { box = "StatisticsFrame.ScrollBox", id = function(data) return Get(data, "statID") end, about = achievement },
	achievement = { box = "LegacySystemFrame.ChallengesPage.DetailPane.ScrollBox", id = function(data) return Get(data, "id") end,
		about = achievement, tracker = "AchievementObjectiveTracker",
		above = function(id)
			local topic, page = Try(GetAchievementCategory, id), Get(_G.LegacySystemFrame, "ChallengesPage")
			if topic ~= Get(Get(Get(page, "CategoryList"), "selectedInfo"), "id") then return "topic", topic end
		end },
	topic = { box = "LegacySystemFrame.ChallengesPage.CategoryList.ScrollBox", id = function(data) return Get(Get(data, "categoryInfo"), "id") end,
		about = function(id) return (Try(GetCategoryInfo, id)) end },
	auction = { -- the categories of the auction house: number of the group, of the kind and of the part, two digits each
		box = "AuctionHouseFrame.CategoriesList.ScrollBox",
		id = function(data)
			local kind, group, sort = Get(data, "type"), Ask(Get(_G.AuctionHouseFrame, "CategoriesList"), "GetSelectedCategory")
			if kind == "category" then return (Get(data, "categoryIndex") or 0) * 10000 end
			if kind == "subCategory" then return (group or 0) * 10000 + (Get(data, "subCategoryIndex") or 0) * 100 end
			return kind == "subSubCategory" and (group or 0) * 10000 + (sort or 0) * 100 + (Get(data, "subSubCategoryIndex") or 0) or nil
		end,
		above = function(id)
			local rest = id % 100 ~= 0 and id % 100 or id % 10000
			if rest ~= 0 then return "auction", id - rest end
		end,
		about = function(id)
			local name
			local list = _G.AuctionCategories
			for _, index in ipairs({ math.floor(id / 10000), math.floor(id / 100) % 100, id % 100 }) do
				local entry = Get(list, index)
				name, list = Get(entry, "name") or name, Get(entry, "subCategories")
			end
			return name
		end },
	recipe = { box = "ProfessionsFrame.CraftingPage.RecipeList.ScrollBox", tracker = "ProfessionsRecipeTracker",
		id = function(data) return Get(Get(data, "recipeInfo"), "recipeID") end,
		about = function(id) return Try(C_Spell.GetSpellName, id), (Try(C_Spell.GetSpellTexture, id)) end },
	mount = { box = "MountJournal.ScrollBox", id = function(data) return Get(data, "mountID") end,
		about = function(id)
			local name, _, icon = Try(C_MountJournal.GetMountInfoByID, id)
			return name, icon
		end },
	pet = { box = "PetJournal.ScrollBox", id = function(data) return Get(data, "speciesID") end,
		about = function(id) return Try(C_PetJournal.GetPetInfoBySpeciesID, id) end },
	gossip = { box = "GossipFrame.GreetingPanel.ScrollBox", id = function(data) return Get(Get(data, "info"), "gossipOptionID") end },
	title = { box = "PaperDollFrame.TitleManagerPane.ScrollBox", id = function(data) return Get(Get(data, "playerTitle"), "id") end,
		about = function(id) return strtrim((GetTitleName(id))) end },
	stat = { box = "CharacterStatsPaneScrollBox.ScrollBox", id = stat },
	petstat = { box = "CharacterStatsPanePetScrollBox.ScrollBox", id = stat },
}

-- Cards --------------------------------------------------------------------------------------------
-- Frames the game fills anew all the time: which one it is says nothing, what it shows does.
--   id      the number of what a frame shows; nil for any other frame
--   all     the frames that may be such a card; box: a list whose rows may be
--   window  what has to be open for them
--   turn    the button that leads toward a number that does not show, and whether it lies further on
--   about   name and icon for a number
--   none    the words for "there is no such card here"

local function named(name, count)
	local list = {}
	for i = 1, count do list[i] = _G[name .. i] end
	return list
end

Game.CARDS = {
	roll = { box = "GamepadGroupLootRollFrame.ScrollBox", -- loot that is rolled for, by the item
		id = function(frame)
			local roll = Get(frame, "rollID")
			local link = roll and Try(GetLootRollItemLink, roll)
			return link and Try(C_Item.GetItemIDForItemInfo, link)
		end,
		all = function() return named("GroupLootFrame", 4) end,
		about = function(id) return Try(C_Item.GetItemNameByID, id), (Try(C_Item.GetItemIconByID, id)) end },
	craft = { window = "ProfessionsFrame.BookPage", none = L["You don't have this profession"], -- a profession, by its line of skill
		id = function(frame) return Get(frame, "professionInitialized") == true and Get(frame, "skillLine") or nil end,
		all = function()
			local list, page = {}, Get(Get(_G.ProfessionsFrame, "BookPage"), "ProfessionsContentFrame")
			for _, key in ipairs({ "PrimaryProfession1", "PrimaryProfession2", "SecondaryProfession1", "SecondaryProfession2", "SecondaryProfession3" }) do
				list[#list + 1] = Get(page, key)
			end
			return list
		end,
		about = function(id) return Get(Try(C_SkillInfo.GetSkillLineInfoByID, id), "name"), V.UI.ICONS.craft end },
	day = { window = "CalendarFrame", -- a day of the calendar, as 20270115; in other languages the week begins with another day
		id = function(frame)
			local day, offset = Get(frame, "day"), Get(frame, "monthOffset")
			local month = day and offset and Try(C_Calendar.GetMonthInfo, offset)
			return month and month.year * 10000 + month.month * 100 + day
		end,
		all = function() return named("CalendarDayButton", 42) end,
		turn = function(id)
			local month = C_Calendar.GetMonthInfo(0)
			local want, now = math.floor(id / 100), month.year * 100 + month.month
			if want ~= now then return want > now and CalendarNextMonthButton or CalendarPrevMonthButton, want > now end
		end,
		about = function(id) return (Try(FormatShortDate, id % 100, math.floor(id / 100) % 100, math.floor(id / 10000))) end },
	look = { window = "WardrobeCollectionFrame.ItemsCollectionFrame", none = L["This is not in your list"], -- a look in the wardrobe
		id = function(frame) return Get(Get(frame, "visualInfo"), "visualID") end,
		all = function() return Get(Get(_G.WardrobeCollectionFrame, "ItemsCollectionFrame"), "Models") or {} end,
		turn = function(id)
			local page = WardrobeCollectionFrame.ItemsCollectionFrame
			local now = page.PagingFrame:GetCurrentPage()
			for i, entry in ipairs(page:GetFilteredVisualsList()) do
				local want = math.ceil(i / page.PAGE_SIZE)
				if entry.visualID == id and want ~= now then return page.PagingFrame[want > now and "NextPageButton" or "PrevPageButton"], want > now end
			end
		end },
	zone = { window = "WorldMapFrame", -- a part of the line above the world map, by its map
		id = function(frame)
			local bar = Get(_G.WorldMapFrame, "NavBar")
			return bar and Ask(frame, "GetParent") == bar and Get(Get(frame, "data"), "id") or nil
		end,
		all = function() return Get(Get(_G.WorldMapFrame, "NavBar"), "navList") or {} end,
		about = function(id) return Get(Try(C_Map.GetMapInfo, id), "name"), V.UI.ICONS.map end },
}
