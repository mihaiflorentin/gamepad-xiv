-- Offline checks of the loot roll players list (LootRollers.lua): reading the loot chat messages and
-- choosing who to show. Not loaded by the game.
-- Run from the addon folder with: lua5.1 tests/lootrollers.lua

local failed = 0
local function Check(label, got, want)
	if got ~= want then
		failed = failed + 1
		print("FAIL " .. label .. ": expected " .. tostring(want) .. ", got " .. tostring(got))
	end
end

-- Frames: every method does nothing except the few the panels read and the ones checked below.
local scripts = {}
local function Stub(kind, sizes)
	local object = { kind = kind, sizes = sizes or {}, shown = false }
	return setmetatable(object, { __index = function(self, key)
		if key == "CreateTexture" or key == "CreateFontString" then
			return function() return Stub(key == "CreateTexture" and "texture" or "text") end
		elseif key == "SetScript" then
			return function(_, name, fn) scripts[name] = fn end
		elseif key == "Show" then
			return function() self.shown = true end
		elseif key == "Hide" then
			return function() self.shown = false end
		elseif key == "SetShown" then
			return function(_, on) self.shown = on and true or false end
		elseif key == "IsShown" or key == "IsVisible" then
			return function() return self.shown end
		elseif key == "SetText" then
			return function(_, text) self.text = text end
		elseif key == "GetStringWidth" then
			return function() return #(self.text or "") * 5 end
		elseif key == "SetSize" then
			return function(_, w, h) self.sizes.GetWidth, self.sizes.GetHeight = w, h end
		elseif key == "SetPoint" then
			return function(_, ...) self.point = { ... } end
		elseif key == "GetFrameLevel" then
			return function() return 1 end
		elseif key:find("^Get") then
			return function() return self.sizes[key] end
		end
		return function() end
	end })
end
local made = {}
function CreateFrame(kind)
	local frame = Stub(kind)
	made[#made + 1] = frame
	return frame
end
local ns = {}
assert(loadfile("LootRollers.lua"))("GamepadXIV", ns)
local R = ns.LootRollers

local ITEM = "|cnIQ3:|Hitem:18721::::::::59:1486::1::1:28:5251:::::|h[Test Girdle]|h|r"
local function Message(text)
	return "|HlootHistory:4242|h[Loot]|h: " .. text:gsub("ITEM", function() return ITEM end)
end

local parsed = R.ParseChat(Message("Ada Stone has selected Greed for: ITEM"), "Me")
Check("greed id", parsed.id, 4242)
Check("greed name", parsed.name, "Ada Stone")
Check("greed tier", parsed.tier, "greed")
parsed = R.ParseChat(Message("You have selected Need for: ITEM"), "Me")
Check("self need name", parsed.name, "Me")
Check("self need tier", parsed.tier, "need")
parsed = R.ParseChat(Message("Need Roll - 19 for ITEM by Me Surname"), "Me")
Check("roll name", parsed.name, "Me Surname")
Check("roll number", parsed.roll, 19)
Check("roll tier", parsed.tier, "need")
parsed = R.ParseChat(Message("Bo Vale passed on: ITEM"), "Me")
Check("pass", parsed.tier, "pass")
parsed = R.ParseChat(Message("Cy Moor automatically passed on: ITEM because he cannot loot that item."), "Me")
Check("auto pass name", parsed.name, "Cy Moor")
parsed = R.ParseChat(Message("You won: ITEM"), "Me")
Check("won", parsed.won, true)
parsed = R.ParseChat(Message("Everyone passed on: ITEM"), "Me")
Check("everyone passed", parsed.allPassed, true)
Check("other loot message", R.ParseChat("You receive loot: " .. ITEM, "Me"), nil)

-- You and "You Surname" are one player.
local players = {}
for _, text in ipairs({ "You have selected Need for: ITEM", "Ada Stone has selected Greed for: ITEM",
	"Bo Vale passed on: ITEM", "Need Roll - 19 for ITEM by Me Surname" }) do
	R.ApplyChat(players, R.ParseChat(Message(text), "Me"))
end
local count = 0
for _ in pairs(players) do
	count = count + 1
end
Check("self merged", count, 3)

local list = R.Visible(players, false)
Check("need only: count", #list, 1)
Check("need only: you", list[1].name, "Me Surname")
Check("need only: roll", list[1].roll, 19)
list = R.Visible(players, true)
Check("all: count", #list, 3)
Check("all: roll first", list[1].name, "Me Surname")
Check("all: greed next", list[2].name, "Ada Stone")
Check("all: pass last", list[3].name, "Bo Vale")

-- No Need: the Greed players, highest roll first.
players = {
	a = { name = "Ada", tier = "greed", roll = 40 },
	b = { name = "Bo", tier = "greed", roll = 88 },
	c = { name = "Cy", tier = "pass" },
	d = { name = "Di", tier = "waiting" },
}
list = R.Visible(players, false)
Check("greed only: count", #list, 2)
Check("greed only: best first", list[1].name, "Bo")
Check("everyone passed: nobody", #R.Visible({ c = { name = "Cy", tier = "pass" } }, false), 0)

Check("same name: surname", R.SameName("Me", "Me Surname"), true)
Check("same name: other player", R.SameName("Ann", "Anna Smith"), false)
Check("same name: dash", R.SameName("Ada-Stone", "Ada Stone"), true)

-- Fit: columns up to the room there is, the last place "+N more".
local shown, columns = R.Fit(40, 4, 100, 2000)
Check("fit: all forty in ten columns", shown .. "/" .. columns, "40/10")
shown, columns = R.Fit(40, 4, 100, 650)
Check("fit: six columns, one place for more", shown .. "/" .. columns, "23/6")
shown, columns = R.Fit(3, 4, 100, 50)
Check("fit: one column always", shown .. "/" .. columns, "3/1")

-- A smoke run of the events and panels: three items up in a raid of 40, right, left and off.
local now = 100
function GetTime() return now end
function UnitName() return "Me" end
function UnitExists() return false end
function GetLootRollItemInfo(id) return 134400, "Item " .. id end
function GetLootRollItemLink(id) return "|cnIQ3:|Hitem:" .. id .. "::|h[Item " .. id .. "]|h|r" end
C_Item = { GetItemInfo = function(link) return link:match("%[(.-)%]"), nil, 3, nil, nil, nil, nil, nil, nil, 134400 end }
C_Timer = { After = function(_, fn) fn() end }
ITEM_QUALITY_COLORS = { [3] = { r = 0, g = 0.44, b = 0.87 } }
RAID_CLASS_COLORS = { WARRIOR = { r = 0.78, g = 0.61, b = 0.43 } }
local logged = {}
ns.PlayLog = function(...) logged[#logged + 1] = table.concat({ ... }, " ") end
ns.db = { lootRollers = "right", lootRollersAll = false }
local selectedRoll = 2
ns.SelectedLootRoll = function() return selectedRoll end
local cards = {}
local histories = {}
-- Like Forever: drops kept under a boss encounter, each with its own key, not under the roll's ID.
local encounterDrops = {}
C_LootHistory = {
	GetAllEncounterInfos = function() return { { encounterID = 482, encounterName = "Boss" } } end,
	GetSortedDropsForEncounter = function(id) return id == 482 and encounterDrops or nil end,
	GetSortedInfoForDrop = function(id, key)
		for _, drop in ipairs(encounterDrops) do
			if id == 482 and drop.lootListKey == key then
				return drop
			end
		end
	end,
}
UIParent = Stub("Frame", { GetRight = 900 }) -- narrow, so 40 players overflow
GamepadGroupLootRollFrame = Stub("Frame", { GetLeft = 38, GetRight = 338, GetFrameStrata = "MEDIUM" })
GamepadGroupLootRollFrame.shown = true
GamepadGroupLootRollFrame.waitingRolls = {}
GamepadGroupLootRollFrame.ScrollBox = { GetFrames = function() return cards end }
for id = 1, 3 do
	local card = Stub("Frame", { GetLeft = 44, GetRight = 324, GetHeight = 67 })
	card.shown, card.rollID = true, id
	cards[id] = card
	table.insert(GamepadGroupLootRollFrame.waitingRolls, { rollID = id, rollTime = 60000 })
	scripts.OnEvent(nil, "START_LOOT_ROLL", id, 60000, 900 + id)
end
-- Item 1: the history lists 40 players, all Need. Item 2: two Greed in chat. Item 3: nobody yet.
local infos = {}
for i = 1, 40 do
	infos[i] = { playerName = "Player" .. i, playerClass = "WARRIOR", state = 0, roll = i, isSelf = i == 7 }
end
encounterDrops[1] = { lootListKey = 5, startTime = 10, itemHyperlink = GetLootRollItemLink(1), rollInfos = infos }
scripts.OnEvent(nil, "CHAT_MSG_LOOT", "|HlootHistory:902|h[Loot]|h: Ada Stone has selected Greed for: " .. GetLootRollItemLink(2))
scripts.OnEvent(nil, "CHAT_MSG_LOOT", "|HlootHistory:902|h[Loot]|h: You have selected Greed for: " .. GetLootRollItemLink(2))
R.Refresh()
local function ShownPanels()
	local list = {}
	for _, frame in ipairs(made) do
		if frame.kind == "Frame" and frame.rows and frame.shown then
			list[#list + 1] = frame
		end
	end
	return list
end
local function PanelBeside(card)
	for _, panel in ipairs(ShownPanels()) do
		if panel.point and panel.point[2] == card then
			return panel
		end
	end
end
Check("right: two lists, none for the item nobody picked", #ShownPanels(), 2)
local raid = PanelBeside(cards[1])
Check("right: list beside its card", raid and raid.point[1], "TOPLEFT")
Check("right: as tall as its card", raid and raid.sizes.GetHeight, 67)
Check("right: fits the screen", raid and raid.sizes.GetWidth <= 900 - 338, true)
Check("right: overflow line", raid and raid.more.shown, true)
Check("right: shown plus more is forty", raid and (function() local n = 0; for _, row in ipairs(raid.rows) do if row.name.shown then n = n + 1 end end; return n + tonumber(raid.more.text:match("%d+")) end)(), 40)
Check("right: overflow count", raid and rawget(raid.more, "text") and raid.more.text:match("^%+%d+ more$") ~= nil, true)
Check("right: five per column", raid and raid.rows[5].icon.point[4] == raid.rows[1].icon.point[4], true)
Check("right: sixth starts a column", raid and raid.rows[6].icon.point[4] ~= raid.rows[1].icon.point[4], true)
Check("right: best roll first", raid and raid.rows[1].name.text, "Player40")
local own = PanelBeside(cards[2])
Check("right: your line marked", own and (own.rows[1].bg.shown or own.rows[2].bg.shown), true)
Check("right: only your line marked", own and not (own.rows[1].bg.shown and own.rows[2].bg.shown), true)

-- The combat roll picker on item 1: its list beside the picker, on the picker's layer.
GamepadXIVRollPicker = Stub("Frame", { GetLeft = 300, GetRight = 600, GetHeight = 64, GetFrameStrata = "FULLSCREEN_DIALOG" })
GamepadXIVRollPicker.shown = true
ns.PickedLootRoll = function() return 1 end
for _, frame in ipairs(made) do
	if frame.rows then
		frame.SetFrameStrata = function(self, value) self.strata = value end
	end
end
R.Refresh()
local onPicker = PanelBeside(GamepadXIVRollPicker)
Check("picker: list beside it", onPicker and onPicker.point[1], "TOPLEFT")
Check("picker: five rows tall", onPicker and onPicker.sizes.GetHeight, 66)
Check("picker: on its layer", onPicker and rawget(onPicker, "strata"), "FULLSCREEN_DIALOG")
GamepadXIVRollPicker.shown = false
ns.PickedLootRoll = function() return nil end
R.Refresh()
Check("picker closed: its list goes", PanelBeside(GamepadXIVRollPicker), nil)

ns.db.lootRollers = "left"
R.Refresh()
raid = PanelBeside(cards[1])
Check("left: list beside its card", raid and raid.point[1], "TOPRIGHT")
Check("left: details move past it", R.LeftWidth() > 0, true)

ns.db.lootRollers = "off"
R.Refresh()
Check("off: nothing shown", #ShownPanels(), 0)
Check("off: details back in place", R.LeftWidth(), 0)

-- Your pick takes item 2 out of the window: it goes under the window with its name, until the winner.
ns.db.lootRollers = "right"
table.remove(GamepadGroupLootRollFrame.waitingRolls, 2)
cards[2].shown = false
R.Refresh()
local under
for _, panel in ipairs(ShownPanels()) do
	if panel.point and panel.point[2] == GamepadGroupLootRollFrame then
		under = panel
	end
end
Check("picked: listed under the window", under ~= nil, true)
Check("picked: with its item name", under and under.itemName.text, "Item 2")
scripts.OnEvent(nil, "CHAT_MSG_LOOT", "|HlootHistory:902|h[Loot]|h: Greed Roll - 77 for " .. GetLootRollItemLink(2) .. " by Ada Stone")
scripts.OnEvent(nil, "CHAT_MSG_LOOT", "|HlootHistory:902|h[Loot]|h: Ada Stone won: " .. GetLootRollItemLink(2))
now = now + 11
R.Refresh()
under = nil
for _, panel in ipairs(ShownPanels()) do
	if panel.point and panel.point[2] == GamepadGroupLootRollFrame then
		under = panel
	end
end
Check("picked: gone a while after the winner", under, nil)
scripts.OnUpdate(nil, 1)
Check("history logged", #logged > 0, true)

-- Two copies of one item in one encounter: each roll gets its own drop, the first roll the first drop.
do
	local copy = "|cnIQ3:|Hitem:777::|h[Twin]|h|r"
	GetLootRollItemLink = function() return copy end
	encounterDrops = {
		{ lootListKey = 8, startTime = 50, itemHyperlink = copy, rollInfos = { { playerName = "First", state = 0, roll = 11 } } },
		{ lootListKey = 9, startTime = 50, itemHyperlink = copy, rollInfos = { { playerName = "Second", state = 0, roll = 22 } } },
	}
	cards = {}
	GamepadGroupLootRollFrame.waitingRolls = {}
	for id = 60, 61 do
		local card = Stub("Frame", { GetLeft = 44, GetRight = 324, GetHeight = 67 })
		card.shown, card.rollID = true, id
		cards[#cards + 1] = card
		table.insert(GamepadGroupLootRollFrame.waitingRolls, { rollID = id, rollTime = 60000 })
		scripts.OnEvent(nil, "START_LOOT_ROLL", id, 60000, 7000 + id)
	end
	ns.PickedLootRoll = function() return nil end
	R.Refresh()
	local first, second = PanelBeside(cards[1]), PanelBeside(cards[2])
	Check("twins: first roll, first drop", first and first.rows[1].name.text, "First")
	Check("twins: second roll, second drop", second and second.rows[1].name.text, "Second")
end

if failed > 0 then
	print(failed .. " FAILED")
	os.exit(1)
end
print("lootrollers: all checks passed")
