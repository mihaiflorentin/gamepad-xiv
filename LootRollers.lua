-- Who is rolling on each loot roll: class icon, name, roll number and their pick, beside the item in
-- Forever's roll window. Only the players still in the running are listed: those who picked Need, or
-- with no Need, those who picked Greed. A setting lists everyone instead.
--
-- Each roll has a loot history ID: START_LOOT_ROLL's third value, also in the loot chat messages'
-- lootHistory link. The game's loot history (C_LootHistory) gives every player's class, pick and roll
-- for it; the chat messages are read too, in case that history is empty.
--
-- Your own pick takes the item out of the window, and the roll numbers only come once everyone has
-- picked. So a roll you've picked on stays in a short list under the window until a few seconds after
-- the winner is known.

local _, ns = ...

local R = {}
ns.LootRollers = R

local ROW = 12
local ROWS = 5 -- players per column
local PAD = 4
local ITEM_ICON = 20 -- the item's icon at the front of each list
local COLUMN_GAP = 10
local LINGER = 10 -- seconds a finished roll stays listed
local MAX_STACK = 4

-- C_LootHistory's roll states.
local STATES = {
	[0] = { tier = "need", label = "Need" },
	[1] = { tier = "need", label = "Need OS" },
	[2] = { tier = "greed", label = "Transmog" },
	[3] = { tier = "greed", label = "Greed" },
	[4] = { tier = "waiting", label = "..." },
	[5] = { tier = "pass", label = "Pass" },
}
local CHOICES = {
	Need = { tier = "need", label = "Need" },
	Greed = { tier = "greed", label = "Greed" },
	Transmog = { tier = "greed", label = "Transmog" },
	Disenchant = { tier = "greed", label = "Disenchant" },
}
local TIER_ORDER = { need = 1, greed = 2, pass = 3, waiting = 4 }
local TIER_COLORS = {
	need = { 0.35, 1, 0.35 },
	greed = { 1, 0.82, 0 },
	pass = { 0.6, 0.6, 0.6 },
	waiting = { 0.5, 0.5, 0.5 },
}

-- Names are matched without spaces, dashes or case: the same player can be "Name Surname" in chat and
-- "Name-Surname" elsewhere.
function R.Key(name)
	return name and (name:gsub("[%s%-]", "")):lower() or nil
end

-- Whether two names are the same player: equal, or one is the other plus a surname or realm, as the
-- game may give "Name" for you and "Name Surname" in the roll messages.
function R.SameName(a, b)
	if not (a and b) then
		return false
	end
	local ka, kb = R.Key(a), R.Key(b)
	if ka == kb then
		return true
	end
	local short, long = a, b
	if #short > #long then
		short, long = b, a
	end
	local after = long:sub(#short + 1, #short + 1)
	return long:sub(1, #short):lower() == short:lower() and (after == " " or after == "-")
end

-- One loot chat message: its loot history ID and what it says about whom, or nil for other messages.
function R.ParseChat(message, selfName)
	if type(message) ~= "string" then
		return nil
	end
	local id = tonumber(message:match("|HlootHistory:(%d+)|h"))
	if not id then
		return nil
	end
	local text = message:gsub("^|HlootHistory:%d+|h.-|h:%s*", "", 1)
	-- Item links become a plain word, so names and numbers around them are easy to read.
	text = text:gsub("|c[^|]*|H.-|h.-|h|r", "ITEM"):gsub("|H.-|h.-|h", "ITEM"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	local result = { id = id }
	local choice, name, roll
	if text:match("^Everyone passed on:") then
		result.allPassed = true
		return result
	end
	choice = text:match("^You have selected (%a+) for:")
	if choice then
		name = selfName
	else
		name, choice = text:match("^(.-) has selected (%a+) for:")
	end
	if name and CHOICES[choice] then
		result.name, result.tier, result.label = name, CHOICES[choice].tier, CHOICES[choice].label
		return result
	end
	if text:match("^You passed on:") or text:match("^You automatically passed on:") then
		name = selfName
	else
		name = text:match("^(.-) automatically passed on:") or text:match("^(.-) passed on:")
	end
	if name then
		result.name, result.tier, result.label = name, "pass", "Pass"
		return result
	end
	choice, roll, name = text:match("^(%a+) Roll %- (%d+) for .- by (.+)$")
	if name and CHOICES[choice] then
		result.name, result.tier, result.label, result.roll = name, CHOICES[choice].tier, CHOICES[choice].label, tonumber(roll)
		return result
	end
	if text:match("^You won:") then
		result.name, result.won = selfName, true
		return result
	end
	name = text:match("^(.-) won:")
	if name then
		result.name, result.won = name, true
		return result
	end
	return nil
end

-- Adds a parsed chat message to a roll's players.
function R.ApplyChat(players, parsed)
	if not parsed.name then
		return
	end
	local player
	for _, other in pairs(players) do
		if R.SameName(other.name, parsed.name) then
			player = other
		end
	end
	if not player then
		player = { name = parsed.name }
		players[R.Key(parsed.name)] = player
	elseif #parsed.name > #player.name then
		player.name = parsed.name
	end
	if parsed.tier then
		player.tier, player.label = parsed.tier, parsed.label
	end
	if parsed.roll then
		player.roll = parsed.roll
	end
	if parsed.won then
		player.won = true
	end
end

-- The players to show, best first: everyone with showAll, else those who picked Need, or with no
-- Need, those who picked Greed.
function R.Visible(players, showAll)
	local anyNeed, anyGreed = false, false
	for _, player in pairs(players) do
		anyNeed = anyNeed or player.tier == "need"
		anyGreed = anyGreed or player.tier == "greed"
	end
	local tier = anyNeed and "need" or (anyGreed and "greed" or nil)
	local list = {}
	for _, player in pairs(players) do
		if player.tier and (showAll or player.tier == tier) then
			list[#list + 1] = player
		end
	end
	table.sort(list, function(a, b)
		if (a.roll or -1) ~= (b.roll or -1) then
			return (a.roll or -1) > (b.roll or -1)
		end
		if a.tier ~= b.tier then
			return (TIER_ORDER[a.tier] or 9) < (TIER_ORDER[b.tier] or 9)
		end
		return a.name < b.name
	end)
	return list
end

---------------------------------------------------------------------------------------------------
-- Rolls

local rolls = {} -- by roll ID: { rollID, id, link, started, duration, chat = players, history = players, done, gone }

local function ItemKey(link)
	return type(link) == "string" and link:match("|H(item:[^|]+)|h") or nil
end

local function SelfName()
	return (UnitName("player"))
end

-- The class of a group member, by name.
local function ClassOf(name)
	local units = { "player" }
	for i = 1, 4 do
		units[#units + 1] = "party" .. i
	end
	for i = 1, 40 do
		units[#units + 1] = "raid" .. i
	end
	for _, unit in ipairs(units) do
		if UnitExists(unit) then
			local unitName, realm = UnitName(unit)
			if unitName and (R.SameName(unitName, name) or (realm and realm ~= "" and R.SameName(unitName .. " " .. realm, name))) then
				local _, class = UnitClass(unit)
				return class
			end
		end
	end
end

-- Loot history drops already matched to a roll, so two copies of one item never share a drop.
local claimed = {} -- "encounterID:lootListKey" = rollID

local function Call(fn, ...)
	local ok, result = pcall(fn, ...)
	return ok and result or nil
end

-- The roll's drop in the game's loot history. Forever keeps drops by boss (0 for trash), not under the
-- roll's own ID, so this looks through every encounter: a drop whose key is the roll's ID if there is
-- one, else the newest unclaimed drop of the same item. Two copies of an item go to the rolls in the
-- order they began. The match is kept for the roll's life.
local function FindDrop(roll)
	if roll.drop then
		return Call(C_LootHistory.GetSortedInfoForDrop, roll.drop[1], roll.drop[2])
	end
	local want = ItemKey(roll.link)
	local best, bestStart, how
	for _, info in ipairs(Call(C_LootHistory.GetAllEncounterInfos) or {}) do
		for _, drop in ipairs(Call(C_LootHistory.GetSortedDropsForEncounter, info.encounterID) or {}) do
			local key = info.encounterID .. ":" .. tostring(drop.lootListKey)
			if roll.id and (drop.lootListKey == roll.id or info.encounterID == roll.id) then
				best, bestStart, how = { info.encounterID, drop.lootListKey }, math.huge, "by ID"
			elseif how ~= "by ID" and want and not claimed[key] and ItemKey(drop.itemHyperlink) == want then
				local start = tonumber(drop.startTime) or 0
				-- Newest first; for drops that began together, the lower key (dropped first).
				if not best or start > bestStart or (start == bestStart and drop.lootListKey < best[2]) then
					best, bestStart, how = { info.encounterID, drop.lootListKey }, start, "by item"
				end
			end
		end
	end
	if not best then
		return nil
	end
	-- Rolls on the same item that began earlier pick first.
	if how == "by item" then
		for rollID, other in pairs(rolls) do
			if rollID < roll.rollID and not other.drop and ItemKey(other.link) == want and not other.gone then
				return nil
			end
		end
	end
	roll.drop = best
	claimed[best[1] .. ":" .. tostring(best[2])] = roll.rollID
	ns.PlayLog("loot rollers: roll", roll.rollID, "link ID", tostring(roll.id), "is history drop", best[1], best[2], how)
	return Call(C_LootHistory.GetSortedInfoForDrop, best[1], best[2])
end

-- The roll's players from the game's loot history, or nil when it has none.
local function FromHistory(roll)
	if not (C_LootHistory and C_LootHistory.GetAllEncounterInfos and C_LootHistory.GetSortedDropsForEncounter) then
		return nil
	end
	local drop = FindDrop(roll)
	local infos = drop and type(drop.rollInfos) == "table" and drop.rollInfos or {}
	local rolled, chatCount = 0, 0
	for _, info in ipairs(infos) do
		if info.roll then
			rolled = rolled + 1
		end
	end
	for _ in pairs(roll.chat) do
		chatCount = chatCount + 1
	end
	-- Play log, once per change: the history's players and how many have a roll number, against the
	-- picks seen in chat. Shows whether numbers come before the roll ends.
	local note = #infos .. "/" .. rolled .. "/" .. chatCount
	if roll.logged ~= note then
		roll.logged = note
		ns.PlayLog("loot rollers:", roll.rollID, "history players", #infos, "with a roll", rolled, "chat players", chatCount)
	end
	if #infos == 0 then
		return nil
	end
	local players = {}
	for _, info in ipairs(infos) do
		local state = STATES[info.state] or STATES[4]
		if info.playerName then
			players[R.Key(info.playerName)] = { name = info.playerName, class = info.playerClass, tier = state.tier,
				label = state.label, roll = info.roll, won = info.isWinner, isSelf = info.isSelf }
		end
	end
	if (drop.winner or drop.allPassed) and not roll.done then
		roll.done = GetTime()
	end
	return players
end

local function PlayersOf(roll)
	local players = FromHistory(roll)
	if players then
		return players
	end
	local selfName = SelfName()
	for _, player in pairs(roll.chat) do
		player.class = player.class or ClassOf(player.name)
		player.isSelf = R.SameName(player.name, selfName)
	end
	return roll.chat
end

---------------------------------------------------------------------------------------------------
-- Panels
--
-- Several items can be up at once, each with up to 40 players, so every list is kept to its own
-- item: beside a card it is exactly the card's height and level with it, starts with the item's
-- icon, has a border in the item's quality color and a band of that color joining it to the card.
-- The selected roll's list has the gold border of its card. Players go in columns of five that add
-- up toward the screen edge; whoever doesn't fit is counted in a last "+N more" line.

local panels = {}
local leftWidth = 0
local SELF_COLOR = { 0.3, 0.9, 1 }

local function ClassIcon(texture, class)
	local atlas = class and ("classicon-" .. class:lower())
	if atlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) then
		texture:SetAtlas(atlas)
		texture:SetTexCoord(0, 1, 0, 1)
	elseif class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class] then
		texture:SetTexture("Interface\\TargetingFrame\\UI-Classes-Circles")
		texture:SetTexCoord(unpack(CLASS_ICON_TCOORDS[class]))
	else
		texture:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
		texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	end
end

local function NewPanel()
	local panel = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
	panel:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 2 })
	panel:SetBackdropColor(0.04, 0.04, 0.06, 0.92)
	panel:SetClampedToScreen(true)
	-- The band joining the list to its card.
	panel.link = panel:CreateTexture(nil, "BACKGROUND")
	panel.link:SetTexture("Interface\\Buttons\\WHITE8X8")
	panel.itemIcon = panel:CreateTexture(nil, "ARTWORK")
	panel.itemIcon:SetSize(ITEM_ICON, ITEM_ICON)
	panel.itemName = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	panel.itemName:SetJustifyH("LEFT")
	panel.itemName:SetWordWrap(false)
	panel.divider = panel:CreateTexture(nil, "ARTWORK")
	panel.divider:SetTexture("Interface\\Buttons\\WHITE8X8")
	panel.empty = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	panel.empty:SetText("No picks yet")
	panel.more = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	panel.more:SetJustifyH("LEFT")
	panel.rows = {}
	panel:Hide()
	return panel
end

local function RowOf(panel, index)
	local row = panel.rows[index]
	if not row then
		row = {}
		row.bg = panel:CreateTexture(nil, "BORDER")
		row.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
		row.bg:SetVertexColor(SELF_COLOR[1], SELF_COLOR[2], SELF_COLOR[3], 0.22)
		row.icon = panel:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(12, 12)
		row.name = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.name:SetJustifyH("LEFT")
		row.name:SetWordWrap(false)
		row.roll = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.roll:SetJustifyH("RIGHT")
		row.choice = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.choice:SetJustifyH("LEFT")
		row.check = panel:CreateTexture(nil, "OVERLAY")
		row.check:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
		row.check:SetSize(11, 11)
		row.parts = { row.bg, row.icon, row.name, row.roll, row.choice, row.check }
		panel.rows[index] = row
	end
	return row
end

-- How many players fit: columns of rowsPerColumn, as many columns as maxWidth holds. When some don't
-- fit, the last place is the "+N more" line. Returns the number of players shown and of columns.
function R.Fit(count, rowsPerColumn, columnWidth, maxWidth)
	local maxColumns = math.max(1, math.floor((maxWidth + COLUMN_GAP) / (columnWidth + COLUMN_GAP)))
	if count <= maxColumns * rowsPerColumn then
		return count, math.max(1, math.ceil(count / rowsPerColumn))
	end
	return maxColumns * rowsPerColumn - 1, maxColumns
end

-- Fills a panel with a roll's players. mode "card": beside its card, height cardHeight. mode "stack":
-- under the window, with the item's name on top. maxWidth: room up to the screen edge.
-- Returns false when there is nothing to show beside a card.
local function Fill(panel, roll, mode, cardHeight, maxWidth, selected)
	local list = R.Visible(PlayersOf(roll), ns.db.lootRollersAll)
	if #list == 0 and mode == "card" then
		return false
	end
	local name, _, quality, _, _, _, _, _, _, icon = C_Item.GetItemInfo(roll.link or "")
	local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
	local r, g, b = 0.5, 0.5, 0.5
	if color then
		r, g, b = color.r, color.g, color.b
	end
	if selected then
		panel:SetBackdropBorderColor(1, 0.82, 0, 1)
	else
		panel:SetBackdropBorderColor(r, g, b, 0.9)
	end
	panel.link:SetVertexColor(r, g, b, 0.35)
	panel.itemIcon:SetTexture(icon or roll.texture or "Interface\\Icons\\INV_Misc_QuestionMark")
	panel.itemIcon:ClearAllPoints()

	local left, top = PAD + 2, PAD + 2
	local rowsPerColumn = ROWS
	if mode == "card" then
		-- The item's icon, then a line in its color, then the players.
		panel.itemIcon:SetPoint("LEFT", panel, "LEFT", PAD + 2, 0)
		panel.itemName:Hide()
		panel.divider:Show()
		panel.divider:ClearAllPoints()
		panel.divider:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD + 2 + ITEM_ICON + 4, -PAD - 2)
		panel.divider:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", PAD + 2 + ITEM_ICON + 4, PAD + 2)
		panel.divider:SetWidth(1)
		panel.divider:SetVertexColor(r, g, b, 0.6)
		left = PAD + 2 + ITEM_ICON + 10
		-- A taller list than the card (the combat picker is 64 high) grows to fit five rows.
		cardHeight = math.max(cardHeight, ROWS * ROW + 6)
		top = math.floor((cardHeight - math.min(#list, rowsPerColumn) * ROW) / 2)
	else
		panel.itemIcon:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD + 2, -PAD - 2)
		panel.itemName:Show()
		panel.itemName:ClearAllPoints()
		panel.itemName:SetPoint("LEFT", panel.itemIcon, "RIGHT", 5, 0)
		panel.itemName:SetText(name or roll.name or "")
		panel.itemName:SetTextColor(r, g, b)
		panel.divider:Hide()
		top = PAD + 2 + ITEM_ICON + 4
	end

	local nameWidth, choiceWidth = 30, 24
	for index, player in ipairs(list) do
		local row = RowOf(panel, index)
		row.name:SetWidth(0)
		row.name:SetText(player.name)
		nameWidth = math.max(nameWidth, math.min(84, math.ceil(row.name:GetStringWidth() or 0)))
		row.choice:SetText(player.label or "")
		choiceWidth = math.max(choiceWidth, math.ceil(row.choice:GetStringWidth() or 0))
	end
	local columnWidth = 12 + 3 + nameWidth + 3 + 22 + 5 + choiceWidth + 14
	local shown, columns = R.Fit(#list, rowsPerColumn, columnWidth, (maxWidth or 2000) - left - PAD - 2)

	for index = 1, shown do
		local player, row = list[index], RowOf(panel, index)
		local column = math.floor((index - 1) / rowsPerColumn)
		local x, y = left + column * (columnWidth + COLUMN_GAP), -(top + ((index - 1) % rowsPerColumn) * ROW)
		row.bg:ClearAllPoints()
		row.bg:SetPoint("TOPLEFT", panel, "TOPLEFT", x - 2, y)
		row.bg:SetSize(columnWidth + 2, ROW)
		row.bg:SetShown(player.isSelf and true or false)
		row.icon:ClearAllPoints()
		row.icon:SetPoint("TOPLEFT", panel, "TOPLEFT", x, y - 0.5)
		ClassIcon(row.icon, player.class)
		row.name:ClearAllPoints()
		row.name:SetPoint("LEFT", row.icon, "RIGHT", 3, 0)
		row.name:SetWidth(nameWidth)
		local classColor = player.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[player.class]
		if player.isSelf then
			row.name:SetTextColor(SELF_COLOR[1], SELF_COLOR[2], SELF_COLOR[3])
		elseif classColor then
			row.name:SetTextColor(classColor.r, classColor.g, classColor.b)
		else
			row.name:SetTextColor(1, 1, 1)
		end
		row.roll:ClearAllPoints()
		row.roll:SetPoint("LEFT", row.name, "RIGHT", 3, 0)
		row.roll:SetWidth(22)
		row.roll:SetText(player.roll and tostring(player.roll) or "")
		row.choice:ClearAllPoints()
		row.choice:SetPoint("LEFT", row.roll, "RIGHT", 5, 0)
		row.choice:SetText(player.label or "")
		local tierColor = TIER_COLORS[player.tier] or TIER_COLORS.waiting
		row.choice:SetTextColor(tierColor[1], tierColor[2], tierColor[3])
		row.check:ClearAllPoints()
		row.check:SetPoint("LEFT", row.choice, "LEFT", (row.choice:GetStringWidth() or 24) + 2, 0)
		for _, part in ipairs({ row.icon, row.name, row.roll, row.choice }) do
			part:Show()
		end
		row.check:SetShown(player.won and true or false)
	end
	for index = shown + 1, #panel.rows do
		for _, part in ipairs(panel.rows[index].parts) do
			part:Hide()
		end
	end
	panel.more:SetShown(shown < #list)
	if shown < #list then
		local index = shown + 1
		local column = math.floor((index - 1) / rowsPerColumn)
		panel.more:ClearAllPoints()
		panel.more:SetPoint("TOPLEFT", panel, "TOPLEFT", left + column * (columnWidth + COLUMN_GAP) + 15,
			-(top + ((index - 1) % rowsPerColumn) * ROW))
		panel.more:SetText("+" .. (#list - shown) .. " more")
	end
	panel.empty:SetShown(#list == 0)
	if #list == 0 then
		panel.empty:ClearAllPoints()
		panel.empty:SetPoint("TOPLEFT", panel, "TOPLEFT", left, -top)
	end

	local width = left + columns * columnWidth + (columns - 1) * COLUMN_GAP + PAD + 2
	if mode == "card" then
		panel:SetSize(width, cardHeight)
	else
		local nameRoom = math.ceil(panel.itemName:GetStringWidth() or 0)
		width = math.max(width, PAD + 2 + ITEM_ICON + 5 + math.min(220, nameRoom) + PAD + 2)
		panel.itemName:SetWidth(width - (PAD + 2 + ITEM_ICON + 5) - PAD - 2)
		local lines = #list == 0 and 1 or math.min(#list, rowsPerColumn)
		panel:SetSize(width, top + lines * ROW + PAD + 2)
	end
	return true
end

local function CardFor(lootFrame, rollID)
	local box = lootFrame.ScrollBox
	local ok, frames = pcall(function() return box and box.GetFrames and box:GetFrames() end)
	for _, card in ipairs(ok and frames or {}) do
		if card.rollID == rollID and card:IsVisible() then
			return card
		end
	end
end

-- How far the lists on the window's left reach, so the item details can sit beyond them.
function R.LeftWidth()
	return leftWidth
end

local function SelectedRoll()
	return (ns.PickedLootRoll and ns.PickedLootRoll()) or (ns.SelectedLootRoll and ns.SelectedLootRoll())
end

local function Refresh()
	local lootFrame = GamepadGroupLootRollFrame
	local side = ns.db and ns.db.lootRollers or "right"
	local now = GetTime()
	local used = {}
	local newLeft = 0
	-- A roll has left the window once it was waiting there and no longer is. Forever removes a Need
	-- pick a few seconds after its animation, without CANCEL_LOOT_ROLL.
	if lootFrame and type(lootFrame.waitingRolls) == "table" then
		local waiting = {}
		for _, data in ipairs(lootFrame.waitingRolls) do
			waiting[data.rollID or false] = true
		end
		for rollID, roll in pairs(rolls) do
			if waiting[rollID] then
				roll.seen = true
			elseif roll.seen then
				roll.gone = true
			end
		end
	end
	if lootFrame and side ~= "off" then
		local screenRight = UIParent:GetRight() or 1920
		local selected = SelectedRoll()
		local stack = {}
		for rollID, roll in pairs(rolls) do
			local card = lootFrame:IsShown() and CardFor(lootFrame, rollID)
			local frameRight, frameLeft = lootFrame:GetRight(), lootFrame:GetLeft()
			local cardRight, cardLeft = card and card:GetRight(), card and card:GetLeft()
			if card and frameRight and cardRight then
				local panel = panels[#used + 1] or NewPanel()
				panels[#used + 1] = panel
				local gap = side == "left" and (cardLeft - frameLeft + 6) or (frameRight - cardRight + 6)
				local room = side == "left" and (frameLeft - 6) or (screenRight - frameRight - 6)
				if Fill(panel, roll, "card", card:GetHeight() or 67, room, rollID == selected) then
					used[#used + 1] = panel
					panel:ClearAllPoints()
					panel.link:ClearAllPoints()
					panel.link:SetHeight(card:GetHeight() or 67)
					panel.link:SetWidth(gap)
					if side == "left" then
						panel:SetPoint("TOPRIGHT", card, "TOPLEFT", -gap, 0)
						panel.link:SetPoint("LEFT", panel, "RIGHT", 0, 0)
						newLeft = math.max(newLeft, panel:GetWidth() + 6)
					else
						panel:SetPoint("TOPLEFT", card, "TOPRIGHT", gap, 0)
						panel.link:SetPoint("RIGHT", panel, "LEFT", 0, 0)
					end
					panel.link:Show()
				end
			elseif roll.gone and (not roll.done or now - roll.done < LINGER) and now - roll.started < roll.duration + 30 then
				stack[#stack + 1] = roll
			end
		end
		-- The combat roll picker (RollPicker.lua) shows one roll: its list goes beside the picker, on
		-- the same side, drawn on the picker's layer.
		local picker = GamepadXIVRollPicker
		local pickedID = ns.PickedLootRoll and ns.PickedLootRoll()
		local pickedRoll = pickedID and rolls[pickedID]
		if pickedRoll and picker and picker:IsShown() and picker:GetLeft() then
			local panel = panels[#used + 1] or NewPanel()
			panels[#used + 1] = panel
			local room = side == "left" and (picker:GetLeft() - 6) or (screenRight - picker:GetRight() - 6)
			if Fill(panel, pickedRoll, "card", picker:GetHeight() or 64, room, true) then
				used[#used + 1] = panel
				panel.onPicker = true
				panel:ClearAllPoints()
				if side == "left" then
					panel:SetPoint("TOPRIGHT", picker, "TOPLEFT", -6, 0)
				else
					panel:SetPoint("TOPLEFT", picker, "TOPRIGHT", 6, 0)
				end
				panel.link:Hide()
			end
		end
		-- Rolls you've picked on: under the window, newest first, each with its item's name.
		table.sort(stack, function(a, b) return a.started > b.started end)
		local anchor, point = lootFrame, lootFrame:IsShown() and "BOTTOMLEFT" or "TOPLEFT"
		for index = 1, math.min(#stack, MAX_STACK) do
			local panel = panels[#used + 1] or NewPanel()
			panels[#used + 1] = panel
			Fill(panel, stack[index], "stack", nil, screenRight - (lootFrame:GetLeft() or 0) - 6, false)
			used[#used + 1] = panel
			panel.link:Hide()
			panel:ClearAllPoints()
			panel:SetPoint("TOPLEFT", anchor, point, 0, -4)
			anchor, point = panel, "BOTTOMLEFT"
		end
		for _, panel in ipairs(used) do
			local over = panel.onPicker and picker or lootFrame
			panel:SetFrameStrata(over:GetFrameStrata())
			panel:SetFrameLevel(over:GetFrameLevel() + 30)
			panel.onPicker = nil
			panel:Show()
		end
	end
	for index = #used + 1, #panels do
		panels[index]:Hide()
	end
	-- Forget rolls long over.
	for rollID, roll in pairs(rolls) do
		if (roll.done and now - roll.done > LINGER + 5) or now - roll.started > roll.duration + 60 then
			if roll.drop then
				claimed[roll.drop[1] .. ":" .. tostring(roll.drop[2])] = nil
			end
			rolls[rollID] = nil
		end
	end
	if newLeft ~= leftWidth then
		leftWidth = newLeft
		if ns.RefreshLootDetails then
			ns.RefreshLootDetails()
		end
	end
end
R.Refresh = Refresh

---------------------------------------------------------------------------------------------------
-- Events

local function Track(rollID, duration, id)
	local texture, name = GetLootRollItemInfo(rollID)
	rolls[rollID] = { rollID = rollID, id = id, link = GetLootRollItemLink(rollID), texture = texture, name = name,
		started = GetTime(), duration = (tonumber(duration) or 60000) / 1000, chat = {} }
end

-- A chat message for a roll whose ID is unknown (it began before a reload): the open roll with the
-- same item, if only one has it.
local function RollForMessage(id, message)
	local match
	for _, roll in pairs(rolls) do
		if roll.id == id then
			return roll
		end
	end
	local item = ItemKey(message)
	for _, roll in pairs(rolls) do
		if not roll.id and item and ItemKey(roll.link) == item then
			if match then
				return nil
			end
			match = roll
		end
	end
	if match then
		match.id = id
	end
	return match
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "START_LOOT_ROLL", "CANCEL_LOOT_ROLL", "CHAT_MSG_LOOT", "LOOT_HISTORY_UPDATE_DROP",
	"LOOT_HISTORY_UPDATE_ENCOUNTER", "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD" }) do
	pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event, ...)
	if not ns.db then
		return
	end
	if event == "START_LOOT_ROLL" then
		local rollID, duration, id = ...
		Track(rollID, duration, tonumber(id))
	elseif event == "CANCEL_LOOT_ROLL" then
		local roll = rolls[...]
		if roll then
			roll.gone = true
		end
	elseif event == "CHAT_MSG_LOOT" then
		local message = ...
		local parsed = R.ParseChat(message, SelfName())
		local roll = parsed and RollForMessage(parsed.id, message)
		if roll then
			R.ApplyChat(roll.chat, parsed)
			if (parsed.won or parsed.allPassed) and not roll.done then
				roll.done = GetTime()
			end
		end
	elseif event == "PLAYER_ENTERING_WORLD" then
		-- Rolls already open after a reload: their IDs come from the chat messages.
		local frame = GamepadGroupLootRollFrame
		for _, data in ipairs(frame and type(frame.waitingRolls) == "table" and frame.waitingRolls or {}) do
			if data.rollID and not rolls[data.rollID] and GetLootRollItemLink(data.rollID) then
				Track(data.rollID, data.rollTime)
			end
		end
	end
	-- The window updates on the same events; wait a moment so its cards are in place.
	C_Timer.After(0.1, Refresh)
end)

-- Cards move without events (scrolling, the window being dragged), so the panels follow often while
-- any roll is tracked.
local wait = 0
events:SetScript("OnUpdate", function(_, elapsed)
	wait = wait - elapsed
	if wait > 0 or not ns.db or (next(rolls) == nil and not (panels[1] and panels[1]:IsShown())) then
		return
	end
	wait = 0.25
	Refresh()
end)
