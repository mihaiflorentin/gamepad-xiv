local _, ns = ...

-- Restricted-environment snippets. These run inside secure handlers, so they work in combat,
-- but may only use frame handles and the whitelisted API; there is no GetTime and no addon code.
ns.Snippets = {}
local S = ns.Snippets

-- Driver: fills both rows and selects what the 8 action keys do for the current layer.
-- The bottom row shows the current set, the top row always shows the two double tap sides.
S.ApplyLayer = [[
	if self:GetAttribute("fc-yield") == 1 then
		return
	end

	local layer = self:GetAttribute("fc-layer")
	local form = self:GetAttribute("fc-form")
	local set = self:GetAttribute("fc-formset-" .. form)
	local left, right = set * 2 - 1, set * 2
	-- Set 0: the game's stance bar for this form. Its 8 slots fill the left side; the right side
	-- stays that of the player's own set.
	if set == 0 then
		left = self:GetAttribute("fc-stanceSides") + form * 2 - 1
		right = self:GetAttribute("fc-formset-0") * 2
		-- Not seen yet, or the form has no stance bar at all: the normal set stays.
		if self:GetAttribute("slot-" .. left .. "-1") == 0 then
			left = right - 1
		end
	end
	local topLeft, topRight = self:GetAttribute("fc-side-WL"), self:GetAttribute("fc-side-WR")
	local active
	local priority = self:GetAttribute("fc-priority") == 1
	local editing = self:GetAttribute("fc-editing") == 1
	local flyout = self:GetAttribute("fc-flyout")
	local clearStage = self:GetAttribute("fc-clear")
	-- The addon's own ring is open: it takes A, B, the D-pad, L1 and R1.
	local ringOpen = self:GetAttribute("fc-ring") == 1
	-- One of Forever's class menus is open: pet commands, pet spells or forms. It closes on any
	-- button, so Circle is left with nothing else to do.
	local classMenuOpen = false
	for n = 1, self:GetAttribute("classPopup-count") or 0 do
		if self:GetFrameRef("classPopup" .. n):IsShown() then
			classMenuOpen = true
		end
	end

	-- Anything else that happens while R1 is held, such as a trigger, L1, the ring, a class menu or a
	-- flyout, makes its release no tap.
	if (layer ~= "SET" and layer ~= "BASE") or ringOpen or classMenuOpen or flyout ~= "" then
		self:SetAttribute("fc-r1Chord", 1)
	end
	-- With the R1 tap on, R1 + L2 goes through a button that marks the press as a chord too.
	local tapChords = layer == "SET" and self:GetAttribute("fc-r1Tap") == 1

	if layer == "L" or layer == "R" or layer == "WL" or layer == "WR" then
		active = layer
	elseif layer == "LR" then
		-- With fc-comboTop the combos show the top row's halves, so they follow the quick set swap too.
		active, left = "L", self:GetAttribute("fc-comboTop") == 1 and topLeft or self:GetAttribute("fc-side-LR")
	elseif layer == "RL" then
		active, right = "R", self:GetAttribute("fc-comboTop") == 1 and topRight or self:GetAttribute("fc-side-RL")
	end

	if editing then
		left, right = self:GetAttribute("fc-edit-left"), self:GetAttribute("fc-edit-right")
	end

	local soft = self:GetAttribute("fc-soft")

	for i = 1, 8 do
		local slotL = self:GetAttribute("slot-" .. left .. "-" .. i)
		local slotR = self:GetAttribute("slot-" .. right .. "-" .. i)
		local slotWL = self:GetAttribute("slot-" .. topLeft .. "-" .. i)
		local slotWR = self:GetAttribute("slot-" .. topRight .. "-" .. i)
		self:GetFrameRef("btnL" .. i):SetAttribute("action", slotL)
		self:GetFrameRef("btnR" .. i):SetAttribute("action", slotR)
		self:GetFrameRef("btnWL" .. i):SetAttribute("action", slotWL)
		self:GetFrameRef("btnWR" .. i):SetAttribute("action", slotWR)
		self:GetFrameRef("castL" .. i):SetAttribute("action", slotL)
		self:GetFrameRef("castR" .. i):SetAttribute("action", slotR)
		self:GetFrameRef("castWL" .. i):SetAttribute("action", slotWL)
		self:GetFrameRef("castWR" .. i):SetAttribute("action", slotWR)

		local key = self:GetAttribute("key" .. i)
		local flyoutPick = flyout ~= "" and self:GetAttribute("flyKey-" .. key)
		local ringKey = ringOpen and self:GetAttribute("ringKey-" .. key)
		local ringBind = ringOpen and self:GetAttribute("ringBind-" .. key)
		-- A highlighted entry that is a key binding, such as the Game Menu, puts that binding on A itself.
		local ringPickBinding = ringOpen and key == "PAD1" and not PlayerInCombat() and self:GetAttribute("fc-ringPickBinding")
		if ringPickBinding then
			self:SetBinding(priority, key, ringPickBinding)
		elseif ringKey then
			self:SetBindingClick(priority, key, ringKey, "LeftButton")
		elseif ringBind then
			self:SetBinding(priority, key, ringBind)
		elseif classMenuOpen and flyout == "" and key == "PAD2" then
			self:SetBinding(priority, key, "NONE")
		elseif clearStage == 2 then
			-- Only the choice answers now: move, replace, remove or cancel.
			if key == "PAD1" then
				self:SetBindingClick(priority, key, "GamepadXIVSlotMove", "LeftButton")
			elseif key == "PAD4" then
				self:SetBindingClick(priority, key, "GamepadXIVSlotReplace", "LeftButton")
			elseif key == "PAD3" then
				self:SetBindingClick(priority, key, "GamepadXIVClearConfirm", "LeftButton")
			elseif key == "PAD2" then
				self:SetBindingClick(priority, key, "GamepadXIVClearCancel", "LeftButton")
			else
				self:ClearBinding(key)
			end
		elseif clearStage == 4 then
			-- The list of what to put in the slot: the D-pad, A and B work it.
			local listButton = self:GetAttribute("assignKey-" .. key)
			if listButton then
				self:SetBindingClick(priority, key, listButton, "LeftButton")
			else
				self:ClearBinding(key)
			end
		elseif (clearStage == 1 or clearStage == 3) and not active and layer ~= "SET" and key == "PAD2" then
			self:SetBindingClick(priority, key, "GamepadXIVClearCancel", "LeftButton")
		elseif flyout ~= "" then
			-- The picker owns the action keys until something is chosen or it is cancelled.
			if key == "PAD2" then
				self:SetBindingClick(priority, key, "GamepadXIVFlyoutCancel", "LeftButton")
			elseif flyoutPick and flyoutPick <= self:GetAttribute("fly-" .. flyout .. "-count") then
				self:SetBindingClick(priority, key, "GamepadXIVFlyoutPick" .. flyoutPick, "LeftButton")
			else
				self:ClearBinding(key)
			end
		elseif active then
			self:SetBindingClick(priority, key, "GamepadXIVCast" .. active .. i, "LeftButton")
		elseif layer == "SET" then
			self:SetBindingClick(priority, key, "GamepadXIVSet" .. i, "LeftButton")
		elseif layer == "L1" then
			self:SetBinding(priority, key, self:GetAttribute("l1-" .. key))
		else
			local action = self:GetAttribute("base-" .. key)
			if soft ~= "" then
				action = self:GetAttribute("soft-" .. key) or action
			end
			-- Forever leaves some popups unfocused, such as death and party invites, so their buttons get pressed directly.
			local popupButton = self:GetAttribute("popup-" .. key)
			-- The tutorial takes three buttons, only here: with a trigger or shoulder held they still
			-- do what it teaches. Never in combat.
			local tutorialButton = self:GetAttribute("fc-tutorial") == 1 and not PlayerInCombat()
				and self:GetAttribute("tutorial-" .. key)
			if popupButton then
				self:SetBindingClick(priority, key, popupButton, "LeftButton")
			elseif tutorialButton then
				self:SetBindingClick(priority, key, tutorialButton, "LeftButton")
			else
				self:SetBinding(priority, key, action)
			end
		end
	end

	-- The selected side grows; the others shrink and dim, like FFXIV.
	local selected = active
	if editing then
		selected = nil
	end
	local dim = self:GetAttribute("fc-dim")
	-- Out of combat with nothing selected or held, the bars can fade: the Idle opacity setting.
	local rest = 1
	local idleAlpha = self:GetAttribute("fc-idleAlpha") or 1
	if idleAlpha < 1 and layer == "BASE" and not editing and not ringOpen and (flyout or "") == ""
			and (clearStage or 0) == 0 and self:GetAttribute("fc-lDown") ~= 1 and self:GetAttribute("fc-rDown") ~= 1
			and self:GetAttribute("state-fccombat") ~= 1 and not PlayerInCombat() then
		rest = idleAlpha
	end
	for n = 1, 4 do
		local row = self:GetAttribute("rowKey" .. n)
		local content = self:GetFrameRef("content" .. row)
		if selected and selected ~= row then
			content:SetScale(0.78)
			content:SetAlpha(dim)
			-- A top bar set to show only when selected stays hidden while another bar is selected.
			if self:GetAttribute("fc-hide-" .. row) == 1 then
				content:SetAlpha(0)
			end
		elseif not selected and not editing and self:GetAttribute("fc-hide-" .. row) == 1 then
			content:SetScale(1)
			content:SetAlpha(0)
		else
			content:SetScale(selected and 1.15 or 1)
			content:SetAlpha(selected and 1 or rest)
		end
	end

	-- R1 + L2 is tab targeting; while R1 is held L2 selects nothing.
	if tapChords then
		self:SetBindingClick(priority, "PADLTRIGGER", "GamepadXIVR1ChordL2", "LeftButton")
	elseif layer == "SET" then
		self:SetBinding(priority, "PADLTRIGGER", "TARGETNEARESTENEMY")
	else
		self:SetBindingClick(priority, "PADLTRIGGER", "GamepadXIVL2", "LeftButton")
	end
	-- L1 + R2 tab targets the next enemy, like R1 + L2: the order of a shoulder and a trigger doesn't matter.
	if layer == "L1" then
		self:SetBinding(priority, "PADRTRIGGER", "TARGETNEARESTENEMY")
	else
		self:SetBindingClick(priority, "PADRTRIGGER", "GamepadXIVR2", "LeftButton")
	end

	if active then
		-- Forever opens its pet menus from R1 + R2 and L1 + L2, so pet classes keep those two free,
		-- unless the player turned that menu's button off.
		local petChords = self:GetAttribute("fc-petChords") == 1
		local rightHeld = active == "R" or active == "WR"
		local leftHeld = active == "L" or active == "WL"
		local rightFree = petChords and rightHeld and self:GetAttribute("fc-petOff-R") ~= 1
		local leftFree = petChords and leftHeld and self:GetAttribute("fc-petOff-L") ~= 1
		self:SetBinding(priority, "PADRSHOULDER", rightFree and "NONE" or "TARGETNEARESTENEMY")
		self:SetBinding(priority, "PADLSHOULDER", leftFree and "NONE" or "TARGETNEARESTENEMY")
		-- Back is always bound at priority, like the base layer's, so one binding replaces the other.
		self:SetBindingClick(true, "PADBACK", "GamepadXIVEditToggle", "LeftButton")
		self:SetBindingClick(priority, "PADFORWARD", "GamepadXIVConfigToggle", "LeftButton")
	elseif layer == "L1" then
		-- FFXIV lands here while flying; dismounting in the air would drop the player.
		local sheathe = "TOGGLESHEATH"
		if IsFlying() then
			sheathe = "SITORSTAND"
		elseif IsMounted() then
			sheathe = "DISMOUNT"
		end
		-- L1 + R1 does what is picked in the settings; by default the sheathe above.
		self:SetBinding(priority, "PADRSHOULDER", self:GetAttribute("fc-l1r1") or sheathe)
		self:SetBindingClick(priority, "PADLSHOULDER", "GamepadXIVL1", "LeftButton")
		self:SetBinding(true, "PADBACK", "TOGGLEUI")
		self:SetBinding(priority, "PADFORWARD", "SCREENSHOT")
	else
		self:SetBindingClick(priority, "PADRSHOULDER", "GamepadXIVR1", "LeftButton")
		-- Already moving forward, L1 starts auto-run instead of its layer, while L1 + forward is auto-run.
		if self:GetAttribute("fc-stickUp") == 1 and self:GetAttribute("fc-l1StickUp") == "TOGGLEAUTORUN" then
			self:SetBinding(priority, "PADLSHOULDER", "TOGGLEAUTORUN")
		else
			self:SetBindingClick(priority, "PADLSHOULDER", "GamepadXIVL1", "LeftButton")
		end
		-- Back cycles like FFXIV, as Input.lua decides each step: Forever's own Back focuses a window, then
		-- each press is Forever's R2 to the next one, and once all were visited it opens chat to type in.
		-- With nothing open it opens chat. Forever sets its own Back again after this addon's, so these
		-- take priority.
		local backAction = self:GetAttribute("fc-backAction")
		if backAction == "chat" then
			self:SetBinding(true, "PADBACK", "OPENCHAT")
		elseif backAction == "chatbox" then
			self:SetBindingClick(true, "PADBACK", "GamepadXIVChatOpenKey", "LeftButton")
		elseif backAction == "next" then
			-- Forever's own R2 while a window is focused: the next window.
			self:SetBindingClick(true, "PADBACK", "InputFunctionBindingButton_PADRTRIGGER", "LeftButton")
		else
			self:ClearBinding("PADBACK")
		end
		self:SetBinding(priority, "PADFORWARD", "OPENRADIAL")
	end
	-- The open ring pages with L1 / R1, like Forever's.
	if ringOpen then
		local ringLeft = self:GetAttribute("ringKey-PADLSHOULDER")
		local ringRight = self:GetAttribute("ringKey-PADRSHOULDER")
		if ringLeft then
			self:SetBindingClick(priority, "PADLSHOULDER", ringLeft, "LeftButton")
		end
		if ringRight then
			self:SetBindingClick(priority, "PADRSHOULDER", ringRight, "LeftButton")
		end
	end

	-- L1 + R3 and R1 + L3 do what is picked in the settings; Forever's class menus by default. A class
	-- menu the class does not have falls back to the stick's own action.
	local leftMenu = layer == "L1" and self:GetAttribute("fc-l1r3")
	local leftKind = self:GetAttribute("fc-l1r3-menu")
	if leftMenu and leftKind and not (self:GetAttribute("classMenu-" .. leftKind) and self:GetFrameRef("classMenu" .. leftKind):IsShown()) then
		leftMenu = nil
	end
	local rightMenu = layer == "SET" and self:GetAttribute("fc-r1l3")
	local rightKind = self:GetAttribute("fc-r1l3-menu")
	if rightMenu and rightKind and not (self:GetAttribute("classMenu-" .. rightKind) and self:GetFrameRef("classMenu" .. rightKind):IsShown()) then
		rightMenu = nil
	end
	if rightMenu then
		self:SetBinding(priority, "PADLSTICK", rightMenu)
	else
		self:SetBinding(priority, "PADLSTICK", self:GetAttribute("base-PADLSTICK"))
	end
	if active then
		-- Trigger + R3 moves or removes an ability, standing in for FFXIV's trigger + touchpad.
		self:SetBindingClick(priority, "PADRSTICK", "GamepadXIVClearStart", "LeftButton")
		self:SetBindingClick(priority, "PADLSTICKUP", "GamepadXIVStickUp", "LeftButton")
	else
		-- R3 does what is picked in the settings; first or third person by default. R1 + R3 has its
		-- own setting, the addon's ring by default.
		local r1r3 = layer == "SET" and self:GetAttribute("fc-r1r3")
		if leftMenu then
			self:SetBinding(priority, "PADRSTICK", leftMenu)
		elseif r1r3 then
			self:SetBinding(priority, "PADRSTICK", r1r3)
		else
			self:SetBinding(priority, "PADRSTICK", self:GetAttribute("fc-r3") or "CLICK GamepadXIVView:LeftButton")
		end
		-- Clicking the right stick in while aiming at the ring closes it, rather than doing R3's action.
		local ringStick = ringOpen and self:GetAttribute("ringKey-PADRSTICK")
		if ringStick then
			self:SetBindingClick(priority, "PADRSTICK", ringStick, "LeftButton")
		end
		if layer == "L1" then
			self:SetBinding(priority, "PADLSTICKUP", self:GetAttribute("fc-l1StickUp") or "TOGGLEAUTORUN")
		else
			self:SetBindingClick(priority, "PADLSTICKUP", "GamepadXIVStickUp", "LeftButton")
		end
	end

	-- The open ring takes the right stick's four directions, which the game makes buttons with the
	-- GamePadStickAxisButtons setting. Letting the stick go is then a key press that uses the entry,
	-- when that setting is on; in combat A reads the held directions to know the segment.
	local release = ringOpen
	-- Each direction has a release button of its own: two releases of one button at the same moment
	-- (letting go from a diagonal) reach it only once.
	for n = 1, 4 do
		local dir = (n == 1 and "Up") or (n == 2 and "Down") or (n == 3 and "Left") or "Right"
		local key = "PADRSTICK" .. dir:upper()
		if release then
			self:SetBindingClick(priority, key, "GamepadXIVRingrelease" .. dir, "LeftButton")
		elseif flyout ~= "" and self:GetAttribute("fc-flyStick") == 1 then
			self:SetBindingClick(priority, key, "GamepadXIVFlyStick" .. dir, "LeftButton")
		else
			self:ClearBinding(key)
		end
	end

	self:CallMethod("OnLayerChanged", layer, left, right, set, form)
]]

-- Driver: full (re)binding of everything the addon owns.
S.BindAll = [[
	self:ClearBindings()
	local yielded = self:GetAttribute("fc-yield") == 1

	-- Alpha alone would leave invisible buttons clickable.
	for n = 1, 4 do
		local row = self:GetAttribute("rowKey" .. n)
		for i = 1, 8 do
			self:GetFrameRef("btn" .. row .. i):EnableMouse(not yielded)
		end
	end

	if yielded then
		self:CallMethod("OnYieldChanged", true)
		return
	end

	local priority = self:GetAttribute("fc-priority") == 1

	for i = 1, self:GetAttribute("static-count") do
		self:SetBinding(priority, self:GetAttribute("static-key" .. i), self:GetAttribute("static-action" .. i))
	end

	self:RunAttribute("UpdateTargetBindings")
	self:RunAttribute("ApplyLayer")
	self:CallMethod("OnYieldChanged", false)
]]

-- Driver: buttons whose base action depends on having a target (FFXIV's context-sensitive X and L3).
S.UpdateTargetBindings = [[
	local suffix = UnitExists("target") and "-target" or "-notarget"
	self:SetAttribute("base-PAD3", self:GetAttribute("ctx-PAD3" .. suffix))
	-- Cross on a living enemy target, with nothing else to interact with, can keep attacking or do nothing.
	-- Placing a spell or item on the ground, which Input.lua watches for, Cross confirms the spot with the
	-- game's own screen click, as Forever does for a pet's move order.
	-- With Place under the character on, a spot on the ground, which is 2 (not an item, unit or object), is
	-- confirmed by targeting the player, which puts it at the character's feet.
	local crossEnemy = self:GetAttribute("fc-crossEnemy")
	local spellTargeting = self:GetAttribute("fc-spellTargeting") or 0
	if spellTargeting == 2 and self:GetAttribute("fc-groundSelf") == 1 then
		self:SetAttribute("base-PAD1", "CLICK GamepadXIVGroundSelf:LeftButton")
	elseif spellTargeting > 0 then
		self:SetAttribute("base-PAD1", "CAMERAORSELECTORMOVE")
	elseif crossEnemy and SecureCmdOptionParse("[@softinteract,exists] 0; [@target,harm,nodead] 1; 0") == "1" then
		self:SetAttribute("base-PAD1", crossEnemy)
	else
		self:SetAttribute("base-PAD1", self:GetAttribute("ctx-PAD1"))
	end
	self:SetAttribute("base-PADLSTICK", self:GetAttribute("ctx-PADLSTICK" .. suffix))
	-- Flying or swimming, B descends instead of cancelling; with fc-airClear, only once no target is
	-- left, so the first press clears the target as on land.
	local descend = (IsFlying() or IsSwimming()) and not (self:GetAttribute("fc-airClear") == 1 and UnitExists("target"))
	self:SetAttribute("base-PAD2", descend and "SITORSTAND" or self:GetAttribute("ctx-PAD2-ground"))
	-- D-pad left and right tab target, unless the party selection option takes the whole D-pad.
	local dpadParty = self:GetAttribute("fc-dpadParty")
	local partyMode = dpadParty == "always" or (dpadParty == "raid" and self:GetAttribute("fc-inRaid") == 1)
	local dpadSuffix = partyMode and "-party" or "-target"
	self:SetAttribute("base-PADDLEFT", self:GetAttribute("ctx-PADDLEFT" .. dpadSuffix))
	self:SetAttribute("base-PADDRIGHT", self:GetAttribute("ctx-PADDRIGHT" .. dpadSuffix))
	self:SetAttribute("base-PADDUP", self:GetAttribute("ctx-PADDUP" .. dpadSuffix))
	self:SetAttribute("base-PADDDOWN", self:GetAttribute("ctx-PADDDOWN" .. dpadSuffix))
]]

S.OnStateTarget = [[
	self:RunAttribute("UpdateTargetBindings")
	self:RunAttribute("ApplyLayer")
]]

S.OnStateRaid = [[
	self:SetAttribute("fc-inRaid", newstate)
	self:RunAttribute("UpdateTargetBindings")
	self:RunAttribute("ApplyLayer")
]]

-- Driver: leaves everything to Forever while a vehicle/possess bar or Forever's own editor is up.
S.OnStateVehicle = [[
	self:SetAttribute("fc-vehicle", newstate)
	self:RunAttribute("UpdateYield")
]]

-- Driver: each form or stance remembers its own set, so entering one changes the bottom row.
S.OnStateForm = [[
	self:SetAttribute("fc-rawForm", newstate)
	self:RunAttribute("UpdateForm")
]]

S.UpdateForm = [[
	local form = 0
	if self:GetAttribute("fc-formLink") == 1 then
		form = self:GetAttribute("fc-rawForm")
	end
	-- Leaving a form that a quick swap moved to pair B puts its own set back for next time.
	local old = self:GetAttribute("fc-form")
	if old and old > 0 and old ~= form then
		local home = self:GetAttribute("fc-formhome-" .. old)
		if home then
			self:SetAttribute("fc-formset-" .. old, home)
			self:SetAttribute("fc-formhome-" .. old, nil)
			local top = self:GetAttribute("fc-tapTop") == 1 and self:GetAttribute("fc-tapA-top")
			if top then
				self:SetAttribute("fc-side-WL", top * 2 - 1)
				self:SetAttribute("fc-side-WR", top * 2)
				self:CallMethod("OnTapSwap", "A", top * 2 - 1, top * 2)
			end
		end
	end
	self:SetAttribute("fc-form", form)
	self:RunAttribute("ApplyLayer")
]]

S.UpdateYield = [[
	local yield = (self:GetAttribute("fc-off") == 1 or self:GetAttribute("fc-vehicle") == 1) and 1 or 0
	if yield == 1 and self:GetAttribute("fc-editing") == 1 then
		self:RunAttribute("EndEdit")
	end

	-- Plain rebinds must keep a held trigger's layer; only a real hand-over clears input state.
	if yield ~= self:GetAttribute("fc-yield") then
		self:SetAttribute("fc-yield", yield)
		self:SetAttribute("fc-lDown", 0)
		self:SetAttribute("fc-rDown", 0)
		self:SetAttribute("fc-w", "")
		self:SetAttribute("fc-first", "")
		self:SetAttribute("fc-latch", "")
		self:SetAttribute("fc-consumed", "")
		self:SetAttribute("fc-layer", "BASE")
		self:SetAttribute("fc-flyout", "")
		self:SetAttribute("fc-stickUp", 0)
		if self:GetAttribute("fc-clear") ~= 0 then
			self:RunAttribute("SetClear", 0)
		end
		self:RunAttribute("UpdateTargetBindings")
		self:RunAttribute("SetSoft", "")
	end
	self:RunAttribute("BindAll")
]]

-- Driver: edit state, used while the bars are moved. Every row shows and the slots stop casting.
S.BeginEdit = [[
	self:SetAttribute("fc-editing", 1)
	for n = 1, 4 do
		local row = self:GetAttribute("rowKey" .. n)
		for i = 1, 8 do
			local button = self:GetFrameRef("btn" .. row .. i)
			button:SetAttribute("type", nil)
			button:SetAttribute("typerelease", nil)
			self:GetFrameRef("cast" .. row .. i):SetAttribute("type", nil)
		end
	end
	self:RunAttribute("ApplyLayer")
]]

S.EndEdit = [[
	self:SetAttribute("fc-editing", 0)
	for n = 1, 4 do
		local row = self:GetAttribute("rowKey" .. n)
		for i = 1, 8 do
			local button = self:GetFrameRef("btn" .. row .. i)
			button:SetAttribute("type", "action")
			button:SetAttribute("typerelease", "actionrelease")
			self:GetFrameRef("cast" .. row .. i):SetAttribute("type", "action")
		end
	end
	self:RunAttribute("ApplyLayer")
	self:CallMethod("OnEditEnded")
]]

-- Entering combat always ends edit mode, even with no addon code able to touch the frames.
S.OnStateCombat = [[
	-- A spot picked as the fight starts: the watcher can't drop it in the fight, so the ground clock does.
	if newstate == 1 and (self:GetAttribute("fc-spellTargeting") or 0) > 0 and not self:GetAttribute("fc-groundTicks") then
		self:SetAttribute("fc-groundTicks", 0)
		self:GetFrameRef("groundTicker"):SetAttribute("fc-tick", 0)
	elseif newstate == 0 then
		self:SetAttribute("fc-groundTicks", nil)
	end
	if newstate == 1 and self:GetAttribute("fc-editing") == 1 then
		self:RunAttribute("EndEdit")
	end
	if newstate == 1 and self:GetAttribute("fc-clear") ~= 0 then
		self:RunAttribute("SetClear", 0)
	end
	-- The tutorial's buttons go back to their own actions in combat, and faded bars come back.
	if self:GetAttribute("fc-tutorial") == 1 or (self:GetAttribute("fc-idleAlpha") or 1) < 1 then
		self:RunAttribute("ApplyLayer")
	end
]]

-- Driver: moving or removing an ability. 0 is off, 1 waits for a slot, 2 asks what to do with it,
-- 3 waits for the slot to move it to, 4 shows the list of what to put in it. Slots do not cast from 1 on, so pressing one only selects it.
S.SetClear = [[
	local stage = ...
	self:SetAttribute("fc-clear", stage)
	local castType = "action"
	if stage ~= 0 then
		castType = nil
	end
	for n = 1, 4 do
		local row = self:GetAttribute("rowKey" .. n)
		for i = 1, 8 do
			self:GetFrameRef("cast" .. row .. i):SetAttribute("type", castType)
		end
	end
	self:RunAttribute("ApplyLayer")
	self:CallMethod("OnClearChanged", stage)
]]

S.ClearStartClick = [[
	if not down then
		return
	end
	local driver = self:GetFrameRef("driver")
	if not PlayerInCombat() and driver:GetAttribute("fc-editing") ~= 1 then
		driver:RunAttribute("SetClear", 1)
	end
]]

S.ClearCancelClick = [[
	if down then
		self:GetFrameRef("driver"):RunAttribute("SetClear", 0)
	end
]]

-- Driver: FFXIV's soft target. Actions go to this unit without changing the real target.
-- It ends with the next action, or when A confirms it or B cancels it.
S.SetSoft = [[
	local unit = ...
	local wasSet = (self:GetAttribute("fc-soft") or "") ~= ""
	self:SetAttribute("fc-soft", unit)
	local value = unit
	if unit == "" then
		value = nil
	end
	for n = 1, 4 do
		local row = self:GetAttribute("rowKey" .. n)
		for i = 1, 8 do
			self:GetFrameRef("cast" .. row .. i):SetAttribute("unit", value)
		end
	end
	self:CallMethod("OnSoftChanged", unit)
	-- The bindings only follow whether there is a soft target, so moving it from one unit to another
	-- (a held D-pad does every tick) leaves them alone.
	if not (wasSet and unit ~= "") then
		self:RunAttribute("ApplyLayer")
	end
]]

-- Cast button: a press spends the soft target once the action has gone out. With "Return after the
-- top bar" on, letting go of a top bar (WXHB) button goes back to the bottom bar of that trigger,
-- like FFXIV's "Return to XHB after WXHB input". On the release, so the key is already up when the
-- bindings change.
S.ActionPre = [[
	if not down then
		local driver = self:GetFrameRef("driver")
		local w = driver:GetAttribute("fc-w")
		if self:GetAttribute("fc-topRow") == 1 and driver:GetAttribute("fc-wReturn") == 1 and w and w ~= ""
				and driver:GetAttribute("fc-layer") == "W" .. w and (driver:GetAttribute("fc-flyout") or "") == ""
				and driver:GetAttribute("fc-clear") == 0 and driver:GetAttribute("fc-editing") ~= 1 then
			driver:RunAttribute("ReturnFromTop")
		end
		return
	end
	local driver = self:GetFrameRef("driver")
	-- A trigger press that used a slot is no tap: pressing the trigger again soon after is no double tap.
	driver:SetAttribute("fc-used-L", 1)
	driver:SetAttribute("fc-used-R", 1)
	if driver:GetAttribute("fc-clear") ~= 0 or driver:GetAttribute("fc-editing") == 1 then
		return
	end
	local actionType, flyoutID = GetActionInfo(self:GetAttribute("action"))
	-- In a fight, a ground spell makes Cross place its spot, see S.SetGroundPending; any other slot
	-- replaces a spot still being picked, so Cross goes back.
	if PlayerInCombat() then
		if driver:GetAttribute("fc-ground-" .. tostring(actionType) .. "-" .. tostring(flyoutID)) == 1 then
			driver:RunAttribute("SetGroundPending", true)
		elseif driver:GetAttribute("fc-groundTicks") then
			driver:RunAttribute("SetGroundPending", false)
		end
	end
	-- A flyout opens the controller picker instead of Blizzard's mouse list.
	if actionType == "flyout" then
		driver:RunAttribute("OpenFlyout", flyoutID)
		return false
	end
	local soft = driver:GetAttribute("fc-soft")
	if soft == "" then
		return
	end
	-- A vanished soft target falls back to the real target instead of failing the action.
	if not UnitExists(soft) then
		driver:RunAttribute("SetSoft", "")
		return
	end
	return nil, "soft"
]]

-- Driver: a spell from the crossbar that waits for a spot on the ground, in a fight. Input.lua's
-- watcher makes Cross place the spot, but bindings can't change from there in combat, so the press
-- does it here, for the spells Input.lua has marked (fc-ground-<type>-<id>). Nothing secure sees the
-- spot placed, so Cross goes back when the spell channels, another slot is used, or after 25 ticks
-- of the ground clock (about 5 seconds).
S.SetGroundPending = [[
	local on = ...
	if on then
		self:SetAttribute("fc-groundTicks", 0)
		self:SetAttribute("fc-spellTargeting", 2)
		self:GetFrameRef("groundTicker"):SetAttribute("fc-tick", 0)
	else
		self:SetAttribute("fc-groundTicks", nil)
		self:SetAttribute("fc-spellTargeting", 0)
	end
	self:RunAttribute("UpdateTargetBindings")
	self:RunAttribute("ApplyLayer")
]]

S.OnStateChannel = [[
	if newstate == 1 and self:GetAttribute("fc-groundTicks") then
		self:RunAttribute("SetGroundPending", false)
	end
]]

-- Driver, on each tick of the ground clock: returns whether it goes on.
S.GroundTick = [[
	local ticks = self:GetAttribute("fc-groundTicks")
	if not ticks then
		return false
	end
	if ticks >= 25 then
		self:RunAttribute("SetGroundPending", false)
		return false
	end
	self:SetAttribute("fc-groundTicks", ticks + 1)
	return true
]]

-- The ground clock, like the hold clock below.
S.GroundTickerAttribute = [[
	if name == "fc-tick" and value == 1 and self:GetFrameRef("driver"):RunAttribute("GroundTick") then
		self:SetAttribute("fc-tick", 0)
	end
]]

S.ActionPost = [[
	self:GetFrameRef("driver"):RunAttribute("SetSoft", "")
]]

-- A while a soft target is set: makes it the real target.
S.SoftConfirmPreClick = [[
	if down then
		local driver = self:GetFrameRef("driver")
		self:SetAttribute("unit", driver:GetAttribute("fc-soft"))
		driver:RunAttribute("SetSoft", "")
	end
]]

-- B while a soft target is set.
S.SoftCancelClick = [[
	if down then
		self:GetFrameRef("driver"):RunAttribute("SetSoft", "")
	end
]]

-- Driver: trigger state machine. Arguments: "L"/"R", down (1/0), isDoubleTap (1/0), isQuick (1/0).
-- Layers: L, R, WL, WR (double tap held), LR, RL (second trigger while first is held), BASE.
-- fc-triggerMode: hold; toggle (each press flips the side, a double tap also stays selected without
-- holding); or mixed (a quick tap flips, a hold holds).
S.OnTrigger = [[
	local side, down, isDoubleTap, isQuick = ...
	local mode = self:GetAttribute("fc-triggerMode")
	local latch = self:GetAttribute("fc-latch")
	local consumed = self:GetAttribute("fc-consumed")
	local lDown = self:GetAttribute("fc-lDown")
	local rDown = self:GetAttribute("fc-rDown")
	local w = self:GetAttribute("fc-w")
	local first = self:GetAttribute("fc-first")
	local other = (side == "L") and "R" or "L"

	if down == 1 then
		local otherDown = (side == "L") and rDown or lDown
		if otherDown == 0 and isDoubleTap == 1 then
			w = side
			first = side
		elseif mode ~= "hold" and latch == side then
			latch = ""
			consumed = side
			w = ""
		elseif mode == "toggle" then
			latch = side
			first = side
			w = ""
		elseif otherDown == 1 then
			if first == "" then
				first = other
			end
		else
			first = side
		end
	else
		local otherDown = (side == "L") and rDown or lDown
		if w == side and mode == "toggle" then
			-- Stays selected until the next press.
		elseif w == side then
			w = ""
			latch = ""
		elseif mode == "mixed" and consumed ~= side and isQuick == 1 and otherDown == 0 then
			latch = side
		end
		if consumed == side then
			consumed = ""
		end
		first = ""
	end

	if side == "L" then
		lDown = down
	else
		rDown = down
	end

	self:SetAttribute("fc-lDown", lDown)
	self:SetAttribute("fc-rDown", rDown)
	self:SetAttribute("fc-w", w)
	self:SetAttribute("fc-first", first)
	self:SetAttribute("fc-latch", latch)
	self:SetAttribute("fc-consumed", consumed)
	self:RunAttribute("UpdateTriggerLayer")
]]

-- Driver: the layer from the trigger state that OnTrigger and ReturnFromTop keep.
S.UpdateTriggerLayer = [[
	local mode = self:GetAttribute("fc-triggerMode")
	local latch = self:GetAttribute("fc-latch")
	local consumed = self:GetAttribute("fc-consumed")
	local lDown = self:GetAttribute("fc-lDown")
	local rDown = self:GetAttribute("fc-rDown")
	local w = self:GetAttribute("fc-w")
	local first = self:GetAttribute("fc-first")

	local lHeld = latch == "L" or (lDown == 1 and mode ~= "toggle" and consumed ~= "L")
	local rHeld = latch == "R" or (rDown == 1 and mode ~= "toggle" and consumed ~= "R")

	if first == "" then
		if lHeld and not rHeld then
			first = "L"
		elseif rHeld and not lHeld then
			first = "R"
		end
	end

	local layer = "BASE"
	if w ~= "" then
		layer = "W" .. w
	elseif lHeld and rHeld then
		layer = (first == "L") and "LR" or "RL"
	elseif lHeld then
		layer = "L"
	elseif rHeld then
		layer = "R"
	end

	self:SetAttribute("fc-first", first)
	self:SetAttribute("fc-layer", layer)
	self:RunAttribute("ApplyLayer")
]]

-- Driver: leaves the top bar for the bottom bar of the same trigger. While the trigger is held that
-- is the held side; in toggle mode, or with the trigger already let go, the side stays selected.
S.ReturnFromTop = [[
	local w = self:GetAttribute("fc-w")
	if not w or w == "" then
		return
	end
	self:SetAttribute("fc-w", "")
	local held = self:GetAttribute(w == "L" and "fc-lDown" or "fc-rDown") == 1
	-- A held trigger holds the side, and its release lets go even if a quick first tap in mixed mode
	-- latched it; otherwise the side stays selected.
	if self:GetAttribute("fc-triggerMode") == "toggle" or not held then
		self:SetAttribute("fc-latch", w)
	else
		self:SetAttribute("fc-latch", "")
	end
	self:SetAttribute("fc-consumed", "")
	self:RunAttribute("UpdateTriggerLayer")
]]

-- Trigger button click. The double tap clock is adapted from CrossHotbar (BSD, ChainStratagem):
-- an attribute driver writes "fc-ready" back to 1 on each 0.2s state driver tick, so counting
-- those writes gives a window without GetTime.
S.TriggerClick = [[
	local driver = self:GetFrameRef("driver")
	local isDoubleTap = 0
	local isQuick = 0
	if not down and self:GetAttribute("fc-ready") == 0 then
		isQuick = 1
	end
	if down then
		-- A double tap is a quick second press after a first press that was only a tap: nothing used
		-- from a bar and no press of the other trigger in between. So R2 + L2, then R2 again soon, or
		-- casting from the R2 bar and pressing R2 again, stays on the bottom bar.
		local side = self:GetAttribute("fc-side")
		local other = (side == "L") and "R" or "L"
		local otherDown = driver:GetAttribute("fc-" .. other:lower() .. "Down") == 1
		if self:GetAttribute("fc-ready") == 0 and driver:GetAttribute("fc-used-" .. side) ~= 1 and not otherDown
				and driver:GetAttribute("fc-noDouble-" .. side) ~= 1 then
			isDoubleTap = 1
			self:SetAttribute("fc-ticks", 0)
		else
			self:SetAttribute("fc-ticks", driver:GetAttribute("fc-tapTicks"))
		end
		-- A press made while the other trigger is held is a chord for both.
		driver:SetAttribute("fc-used-" .. side, otherDown and 1 or 0)
		if otherDown then
			driver:SetAttribute("fc-used-" .. other, 1)
		end
	end
	driver:RunAttribute("OnTrigger", self:GetAttribute("fc-side"), down and 1 or 0, isDoubleTap, isQuick)
]]

S.TriggerAttribute = [[
	if name == "fc-ready" then
		if value == 1 and ticksLeft and ticksLeft > 0 then
			ticksLeft = ticksLeft - 1
			if ticksLeft > 0 then
				self:SetAttribute("fc-ready", 0)
			end
		end
	elseif name == "fc-ticks" then
		ticksLeft = value
		self:SetAttribute("fc-ready", (value > 0) and 0 or 1)
	end
]]

-- R1 outside a trigger layer: holds the set selection layer. With the R1 tap on, letting it go
-- quickly without having pressed anything else swaps between the two set pairs, like FFXIV's
-- option. Quick is within 2 ticks of the trigger clock, about 0.2-0.4 seconds, so holding R1 to
-- look at the sets and letting go changes nothing.
S.R1Click = [[
	local driver = self:GetFrameRef("driver")
	if down then
		driver:SetAttribute("fc-r1Chord", 0)
		self:SetAttribute("fc-ticks", 2)
		driver:SetAttribute("fc-layer", "SET")
	elseif driver:GetAttribute("fc-layer") == "SET" then
		driver:SetAttribute("fc-layer", "BASE")
		local quick = self:GetAttribute("fc-ready") == 0
		if quick and driver:GetAttribute("fc-r1Tap") == 1 and driver:GetAttribute("fc-r1Chord") == 0 then
			driver:RunAttribute("SwapTapSets")
		end
	end
	if not down then
		driver:SetAttribute("fc-r1Chord", 1)
	end
	driver:RunAttribute("ApplyLayer")
]]

-- Driver: the R1 tap. The bottom row changes to pair B when it shows pair A's set, else to pair A.
-- With the top row option on, the top row changes with it, to both halves of the pair's top set.
-- In a form or stance, pair A's bottom row is the form's own set: a tap goes to pair B and the next
-- one back to the form's set, which is kept in fc-formhome-<form> meanwhile and never replaced.
S.SwapTapSets = [[
	local form = self:GetAttribute("fc-form")
	local current = self:GetAttribute("fc-formset-" .. form)
	local pair, bottom
	if form > 0 then
		local home = self:GetAttribute("fc-formhome-" .. form)
		if home then
			pair, bottom = "A", home
			self:SetAttribute("fc-formhome-" .. form, nil)
		else
			pair, bottom = "B", self:GetAttribute("fc-tapB-bottom")
			if bottom == current then
				bottom = self:GetAttribute("fc-tapA-bottom")
			end
			self:SetAttribute("fc-formhome-" .. form, current)
		end
	else
		pair = (current == self:GetAttribute("fc-tapA-bottom")) and "B" or "A"
		bottom = self:GetAttribute("fc-tap" .. pair .. "-bottom")
	end
	local top = self:GetAttribute("fc-tapTop") == 1 and self:GetAttribute("fc-tap" .. pair .. "-top")
	if not bottom then
		return
	end
	self:SetAttribute("fc-formset-" .. form, bottom)
	-- The pair's L2 + R2 / R2 + L2 set, when one is chosen: its left and right halves.
	local combo = self:GetAttribute("fc-tap" .. pair .. "-combo")
	if combo and combo > 0 then
		self:SetAttribute("fc-side-LR", combo * 2 - 1)
		self:SetAttribute("fc-side-RL", combo * 2)
		self:CallMethod("OnTapCombo", combo * 2 - 1, combo * 2)
	end
	if top then
		self:SetAttribute("fc-side-WL", top * 2 - 1)
		self:SetAttribute("fc-side-WR", top * 2)
		self:CallMethod("OnTapSwap", pair, top * 2 - 1, top * 2)
	end
]]

-- R1 + L2 with the R1 tap on: marks R1's press as a chord, then the button tab targets.
S.R1ChordPre = [[
	if down then
		self:GetFrameRef("driver"):SetAttribute("fc-r1Chord", 1)
	end
]]

-- Set selection button: R1 + action key.
S.SetClick = [[
	if not down then
		return
	end
	local driver = self:GetFrameRef("driver")
	driver:SetAttribute("fc-r1Chord", 1)
	local set = self:GetAttribute("fc-setIndex")
	local form = driver:GetAttribute("fc-form")
	-- A set picked by hand is the form's own set from now on, not a quick swap to undo.
	if form > 0 then
		driver:SetAttribute("fc-formhome-" .. form, nil)
	end
	-- In a form, picking the normal bar's own set gives the form its own set back, 4 + its number.
	-- Otherwise that form would show the same set as the normal bar and never change it.
	if form > 0 and set == driver:GetAttribute("fc-formset-0") then
		driver:SetAttribute("fc-formset-" .. form, 4 + form)
	else
		driver:SetAttribute("fc-formset-" .. form, set)
	end
	driver:RunAttribute("ApplyLayer")

	-- Sets 1-3 are Forever's pages. Keeping its page on the same number sends the spellbook's bind
	-- flow to this set. With 3 pages, one click forward or back always gets there.
	local page = driver:GetAttribute("fc-page")
	local pages = driver:GetAttribute("fc-numPages")
	if page and set <= pages and set ~= page then
		driver:SetAttribute("fc-page", set)
		self:SetAttribute("type", "click")
		if (set - page) % pages == 1 then
			return "LeftButton"
		end
		return "RightButton"
	end
	self:SetAttribute("type", nil)
]]

-- Driver: a flyout's choices go on the keys. Argument: the flyout's id.
S.OpenFlyout = [[
	local flyoutID = ...
	local count = self:GetAttribute("fly-" .. flyoutID .. "-count")
	if not count or count == 0 then
		return
	end
	-- An entry is a spell, or a pet action slot for pet commands and pet spells, where "fly-<id>-type-<n>" is "pet".
	for n = 1, count do
		local pick = self:GetFrameRef("flyoutPick" .. n)
		local value = self:GetAttribute("fly-" .. flyoutID .. "-" .. n)
		local kind = self:GetAttribute("fly-" .. flyoutID .. "-type-" .. n)
		-- A druid's form you're already in: picking it shifts back to caster form.
		local form = self:GetAttribute("fly-" .. flyoutID .. "-form-" .. n)
		if form and SecureCmdOptionParse("[form:" .. form .. "] 1; 0") == "1" then
			kind = "macro"
			value = "/cancelform"
		end
		if kind == "pet" then
			pick:SetAttribute("type", "pet")
			pick:SetAttribute("action", value)
			pick:SetAttribute("spell", nil)
		elseif kind == "macro" then
			pick:SetAttribute("type", "macro")
			pick:SetAttribute("macrotext", value)
			pick:SetAttribute("spell", nil)
			pick:SetAttribute("action", nil)
		else
			pick:SetAttribute("type", "spell")
			pick:SetAttribute("spell", value)
			pick:SetAttribute("action", nil)
		end
	end
	self:SetAttribute("fc-stickPick", 0)
	self:SetAttribute("fc-flyHeld-Up", 0)
	self:SetAttribute("fc-flyHeld-Down", 0)
	self:SetAttribute("fc-flyHeld-Left", 0)
	self:SetAttribute("fc-flyHeld-Right", 0)
	self:SetAttribute("fc-flyout", flyoutID)
	self:RunAttribute("ApplyLayer")
	self:CallMethod("OnFlyoutChanged", flyoutID)
]]

S.CloseFlyout = [[
	self:SetAttribute("fc-stickPick", 0)
	self:SetAttribute("fc-flyout", "")
	self:RunAttribute("ApplyLayer")
	self:CallMethod("OnFlyoutChanged", "")
]]

S.FlyoutPickPre = [[
	if down then
		return nil, "close"
	end
]]

S.FlyoutPickPost = [[
	self:GetFrameRef("driver"):RunAttribute("CloseFlyout")
]]

-- The Wheel style: the right stick picks, like Forever's own wheels. The game makes the stick's four
-- directions buttons (GamePadStickAxisButtons), one release button per direction. Each direction
-- pressed points the wheel that way, eight ways with the diagonals, clockwise from the top as the
-- wheel is drawn. Letting go of a direction while another is still held keeps the choice, since
-- a diagonal comes back as two releases. Letting go of the last one uses the choice.
S.FlyoutStickPre = [[
	local driver = self:GetFrameRef("driver")
	local flyout = driver:GetAttribute("fc-flyout")
	local key = "fc-flyHeld-" .. self:GetAttribute("fc-dir")
	if flyout == "" then
		driver:SetAttribute(key, 0)
		return false
	end
	if down then
		driver:SetAttribute(key, 1)
		local x = (driver:GetAttribute("fc-flyHeld-Right") or 0) - (driver:GetAttribute("fc-flyHeld-Left") or 0)
		local y = (driver:GetAttribute("fc-flyHeld-Up") or 0) - (driver:GetAttribute("fc-flyHeld-Down") or 0)
		local octant
		if x == 0 and y == 1 then octant = 0
		elseif x == 1 and y == 1 then octant = 1
		elseif x == 1 and y == 0 then octant = 2
		elseif x == 1 and y == -1 then octant = 3
		elseif x == 0 and y == -1 then octant = 4
		elseif x == -1 and y == -1 then octant = 5
		elseif x == -1 and y == 0 then octant = 6
		elseif x == -1 and y == 1 then octant = 7
		end
		local count = driver:GetAttribute("fly-" .. flyout .. "-count") or 0
		if octant and count > 0 then
			local pick = math.floor(octant * count / 8 + 0.5) % count + 1
			driver:SetAttribute("fc-stickPick", pick)
			driver:CallMethod("OnFlyoutStick", pick)
		end
		return false
	end
	if driver:GetAttribute(key) ~= 1 then
		return false
	end
	driver:SetAttribute(key, 0)
	if driver:GetAttribute("fc-flyHeld-Up") == 1 or driver:GetAttribute("fc-flyHeld-Down") == 1
		or driver:GetAttribute("fc-flyHeld-Left") == 1 or driver:GetAttribute("fc-flyHeld-Right") == 1 then
		return false
	end
	local pick = driver:GetAttribute("fc-stickPick") or 0
	if pick == 0 then
		return false
	end
	local source = driver:GetFrameRef("flyoutPick" .. pick)
	self:SetAttribute("type", source:GetAttribute("type"))
	self:SetAttribute("spell", source:GetAttribute("spell"))
	self:SetAttribute("action", source:GetAttribute("action"))
	self:SetAttribute("macrotext", source:GetAttribute("macrotext"))
	return nil, "close"
]]

-- Wrapped on Forever's class menus: their Circle binding follows whether one is open.
S.ClassPopupShown = [[
	control:RunAttribute("ApplyLayer")
]]

-- After a pet menu opens (hunters and warlocks): a menu whose button is Disabled closes again at
-- once. Forever opens it from its own chord, so this is the only way to keep it shut. The side
-- (L for pet commands, R for pet spells) comes from the before part's return, as "local side = message".
-- Before a click on Forever's class button opens its stance, form or aura menu (druids, paladins,
-- warriors, ...): with a trigger held, as from the trigger + shoulder chord, the click is stopped
-- when the menu is turned off, so the shoulder only targets. Forever clicks on the keys alone, so a
-- trigger that is down counts even when it shows no top bar (toggle and mixed modes, both triggers).
-- Clicked any other way, as from L1 + R3 or R1 + L3, it opens. Stopping the click leaves Forever's
-- menu alone: hiding the menu once it has opened leaves it attached to its button, and the next open fails.
S.ClassMenuClick = [[
	-- Clicks from L1 + R3, R1 + L3 or the mouse open the addon's picker instead of Forever's menu: it
	-- shows the same choices and works with the right stick in combat, where Forever's wheels close
	-- on any button and stick directions are buttons. Only the down counts. Forever's own trigger +
	-- shoulder chord skips this wrapper; ClassPopupOpen handles it.
	if not down then
		return false
	end
	if control:GetAttribute("fc-classMenuOff") == 1 and control:GetAttribute("fc-petChords") ~= 1 then
		local layer = control:GetAttribute("fc-layer")
		if layer == "L" or layer == "R" or layer == "WL" or layer == "WR" or layer == "LR" or layer == "RL"
			or control:GetAttribute("fc-lDown") == 1 or control:GetAttribute("fc-rDown") == 1 then
			return false
		end
	end
	if control:GetAttribute("fc-petChords") == 1 and control:GetAttribute("fc-petOff-" .. side) == 1 then
		return false
	end
	local menu = control:GetAttribute("fc-classFlyout-" .. side)
	if menu and (control:GetAttribute("fly-" .. menu .. "-count") or 0) > 0 then
		if control:GetAttribute("fc-flyout") == menu then
			control:RunAttribute("CloseFlyout")
		else
			control:RunAttribute("OpenFlyout", menu)
		end
	end
	return false
]]

S.PetPopupShown = [[
	if control:GetAttribute("fc-petChords") == 1 and control:GetAttribute("fc-petOff-" .. side) == 1 and self:IsShown() then
		self:Hide()
	end
]]

-- After one of Forever's class menus opens from its trigger + shoulder chord: the addon's picker
-- opens with the same choices, while Forever's stays invisible until the next button press closes
-- it. A pet menu set to Disabled closes; a stance, form or aura menu set to Disabled opens nothing,
-- since only the chord gets here (L1 + R3 and R1 + L3 go through ClassMenuClick).
S.ClassPopupOpen = S.PetPopupShown .. [[
	if control:GetAttribute("fc-petChords") == 1 then
		if control:GetAttribute("fc-petOff-" .. side) == 1 then
			return
		end
	elseif control:GetAttribute("fc-classMenuOff") == 1 then
		return
	end
	local menu = control:GetAttribute("fc-classFlyout-" .. side)
	if menu and (control:GetAttribute("fly-" .. menu .. "-count") or 0) > 0 and control:GetAttribute("fc-flyout") ~= menu then
		control:RunAttribute("OpenFlyout", menu)
	end
]]

-- R1 + R3, or another button set to it: opens or closes the addon's ring.
S.RingToggleClick = [[
	if not down then
		return
	end
	local driver = self:GetFrameRef("driver")
	local open = 1
	if driver:GetAttribute("fc-ring") == 1 then
		open = 0
	end
	driver:SetAttribute("fc-ring", open)
	driver:SetAttribute("fc-held-Up", 0)
	driver:SetAttribute("fc-held-Down", 0)
	driver:SetAttribute("fc-held-Left", 0)
	driver:SetAttribute("fc-held-Right", 0)
	-- The page the ring opens on, and no emotes or toy pages yet: what A uses in combat follows these.
	driver:SetAttribute("fc-ringPage", driver:GetAttribute("fc-ringStartPage") or 1)
	driver:SetAttribute("fc-ringSub", 0)
	-- Opened with R1 or L1 held, that shoulder is still down. The ring takes L1 and R1
	-- for its pages, so the layer goes back to the base now rather than on the release.
	local layer = driver:GetAttribute("fc-layer")
	if open == 1 and (layer == "SET" or layer == "L1") then
		driver:SetAttribute("fc-layer", "BASE")
	end
	driver:RunAttribute("ApplyLayer")
	if open == 1 then
		driver:CallMethod("OnRing", "open")
	else
		driver:CallMethod("OnRing", "close")
	end
]]

-- A uses the highlighted entry. Built-in entries are a secure click on Forever's own button, which
-- the addon sets on this button while the highlight moves. That can't change in combat, so there
-- the click is dropped and the addon handles the entry (or says it can't).
S.RingPickPre = [[
	if not down then
		return false
	end
	local driver = self:GetFrameRef("driver")
	if PlayerInCombat() then
		-- The ring can't point A at an entry in combat, so it set up every segment of every page
		-- beforehand, as p2s3-type and so on. The stick directions the game reports as held say
		-- which segment: right is 1, then counterclockwise, as the ring draws them.
		local up = driver:GetAttribute("fc-held-Up") == 1
		local down = driver:GetAttribute("fc-held-Down") == 1
		local segment = 0
		if driver:GetAttribute("fc-held-Right") == 1 then
			segment = (up and 2) or (down and 8) or 1
		elseif driver:GetAttribute("fc-held-Left") == 1 then
			segment = (up and 4) or (down and 6) or 5
		elseif up then
			segment = 3
		elseif down then
			segment = 7
		end
		local prefix = "p" .. (driver:GetAttribute("fc-ringPage") or 0) .. "s" .. segment .. "-"
		if segment == 0 or driver:GetAttribute("fc-ringSub") == 1 then
			prefix = "none-"
		end
		self:SetAttribute("type", self:GetAttribute(prefix .. "type"))
		self:SetAttribute("macro", self:GetAttribute(prefix .. "macro"))
		self:SetAttribute("macrotext", self:GetAttribute(prefix .. "macrotext"))
		self:SetAttribute("spell", self:GetAttribute(prefix .. "spell"))
		self:SetAttribute("item", self:GetAttribute(prefix .. "item"))
		self:SetAttribute("toy", self:GetAttribute(prefix .. "toy"))
	elseif self:GetAttribute("fc-keep") == 1 then
		return nil, "pick"
	end
	driver:SetAttribute("fc-ring", 0)
	driver:RunAttribute("ApplyLayer")
	return nil, "pick"
]]

-- The same as A, when the right stick is let go. Each direction the stick passes presses and
-- releases one of the four stick buttons, each bound to its own release button (fc-dir); which ones
-- are held is kept on the driver. The entry is used when a direction that was pressed comes up and
-- none is held any more. Moving round from one entry to the next always keeps one held. A release
-- without its press (the stick was already pushed when the ring opened) is ignored.
S.RingReleasePre = [[
	local driver = self:GetFrameRef("driver")
	local key = "fc-held-" .. self:GetAttribute("fc-dir")
	if down then
		driver:SetAttribute(key, 1)
		return false
	end
	if driver:GetAttribute(key) ~= 1 then
		return false
	end
	driver:SetAttribute(key, 0)
	if driver:GetAttribute("fc-held-Up") == 1 or driver:GetAttribute("fc-held-Down") == 1
		or driver:GetAttribute("fc-held-Left") == 1 or driver:GetAttribute("fc-held-Right") == 1 then
		return false
	end
	-- With the setting off, the directions are only kept for A in combat. In combat, letting go
	-- can't tell which segment it was: a diagonal comes back as two releases, one after the other.
	-- A uses the entry there.
	if driver:GetAttribute("fc-ringRelease") ~= 1 then
		return false
	end
	if PlayerInCombat() then
		return false
	elseif self:GetAttribute("fc-keep") == 1 then
		return nil, "pick"
	end
	driver:SetAttribute("fc-ring", 0)
	driver:RunAttribute("ApplyLayer")
	return nil, "pick"
]]

S.RingPickPost = [[
	self:GetFrameRef("driver"):CallMethod("OnRing", message)
]]

-- A key the open ring took: close, change page or show the emotes. Closing hands the keys back.
S.RingKeyClick = [[
	if not down then
		return
	end
	local driver = self:GetFrameRef("driver")
	local action = self:GetAttribute("fc-ringAction")
	-- The page and the emotes are followed here too, for what A uses in combat.
	if driver:GetAttribute("fc-ringSub") ~= 1 and (action == "prev" or action == "next") then
		local count = driver:GetAttribute("fc-ringPages") or 0
		local step = 1
		if action == "prev" then
			step = -1
		end
		if count > 1 then
			driver:SetAttribute("fc-ringPage", ((driver:GetAttribute("fc-ringPage") or 1) - 1 + step) % count + 1)
		end
	elseif action == "emotes" then
		if driver:GetAttribute("fc-ringSub") == 1 then
			driver:SetAttribute("fc-ringSub", 0)
		else
			driver:SetAttribute("fc-ringSub", 1)
		end
	end
	if action == "pick" or action == "close" then
		driver:SetAttribute("fc-ring", 0)
		driver:RunAttribute("ApplyLayer")
	end
	driver:CallMethod("OnRing", action)
]]

S.FlyoutCancelClick = [[
	if down then
		self:GetFrameRef("driver"):RunAttribute("CloseFlyout")
	end
]]

-- L1 held is a layer, like the triggers; a double tap steps through the party or raid.
S.L1Click = [[
	local driver = self:GetFrameRef("driver")
	-- Only a double tap with party selection on targets anything; a plain press is only the layer.
	self:SetAttribute("type", nil)
	self:SetAttribute("unit", nil)
	if not down then
		if driver:GetAttribute("fc-layer") == "L1" then
			driver:SetAttribute("fc-layer", "BASE")
			driver:RunAttribute("ApplyLayer")
		end
		return
	end
	if driver:GetAttribute("fc-layer") == "BASE" then
		driver:SetAttribute("fc-layer", "L1")
		driver:RunAttribute("ApplyLayer")
	end
	if self:GetAttribute("fc-ready") == 0 then
		self:SetAttribute("fc-ticks", 0)
		if driver:GetAttribute("fc-l1Party") == 1 then
			self:SetAttribute("type", "target")
			driver:RunAttribute("CycleGroup", 1, 1)
			self:SetAttribute("unit", driver:GetAttribute("fc-realPick"))
			driver:SetAttribute("fc-realPick", nil)
		end
	else
		self:SetAttribute("fc-ticks", driver:GetAttribute("fc-tapTicks"))
	end
]]

-- Left stick pushed forward: only tracked, so L1 can start auto-run while already moving.
S.StickUpClick = [[
	local driver = self:GetFrameRef("driver")
	local value = down and 1 or 0
	if driver:GetAttribute("fc-stickUp") ~= value then
		driver:SetAttribute("fc-stickUp", value)
		driver:RunAttribute("ApplyLayer")
	end
]]

-- D-pad up/down and L1 + left/right: soft target through the party or raid list. Held, it keeps
-- stepping (HoldStart); the release only ends that and never targets.
S.CyclePreClick = [[
	local driver = self:GetFrameRef("driver")
	if down then
		driver:RunAttribute("CycleGroup", self:GetAttribute("fc-step"), self:GetAttribute("fc-raidOnly"))
		self:SetAttribute("unit", driver:GetAttribute("fc-realPick"))
		driver:SetAttribute("fc-realPick", nil)
		driver:RunAttribute("HoldStart", self:GetName(), "cycle", self:GetAttribute("fc-step"), self:GetAttribute("fc-raidOnly"))
	else
		self:SetAttribute("unit", nil)
		driver:RunAttribute("HoldStop", self:GetName())
	end
]]

-- D-pad left/right: enemy tab targeting, friend tab targeting, or turns between the two, since neither
-- of WoW's bindings covers both. Secure code cannot tell enemies from friends around the player.
S.TargetCyclePreClick = [[
	if not down then
		return
	end
	local driver = self:GetFrameRef("driver")
	local mode = driver:GetAttribute("fc-dpadTarget")
	-- In combat the D-pad can step through other targets than out of combat.
	local combatMode = driver:GetAttribute("fc-dpadTargetCombat")
	if PlayerInCombat() and combatMode and combatMode ~= "same" then
		mode = combatMode
	end
	local command
	if mode == "enemy" then
		command = "/targetenemy"
	elseif mode == "friend" then
		command = "/targetfriend"
	else
		command = driver:GetAttribute("fc-targetCycle") == "/targetenemy" and "/targetfriend" or "/targetenemy"
		driver:SetAttribute("fc-targetCycle", command)
	end
	if self:GetAttribute("fc-step") < 0 then
		command = command .. " 1"
	end
	self:SetAttribute("macrotext", command)
]]

-- D-pad with party selection active: moves over the party or raid frames on screen. Held, it keeps
-- moving (HoldStart); the release only ends that and never targets.
S.FrameMovePreClick = [[
	local driver = self:GetFrameRef("driver")
	if down then
		driver:RunAttribute("MoveFrameCursor", self:GetAttribute("fc-dx"), self:GetAttribute("fc-dy"))
		self:SetAttribute("unit", driver:GetAttribute("fc-realPick"))
		driver:SetAttribute("fc-realPick", nil)
		driver:RunAttribute("HoldStart", self:GetName(), "frame", self:GetAttribute("fc-dx"), self:GetAttribute("fc-dy"))
	else
		self:SetAttribute("unit", nil)
		driver:RunAttribute("HoldStop", self:GetName())
	end
]]

-- Driver: a D-pad press on party selection starts a hold. Arguments: the button's name, "cycle" or
-- "frame", and its two numbers (step and raid only, or dx and dy). Only with Party targeting on Soft:
-- on Hard each step changes the real target, which only a button press can do, so there a held
-- D-pad moves once.
S.HoldStart = [[
	local name, kind, a, b = ...
	self:SetAttribute("fc-holdKind", nil)
	if self:GetAttribute("fc-partyTargeting") == "hard" or (self:GetAttribute("fc-soft") or "") == "" then
		return
	end
	self:SetAttribute("fc-holdButton", name)
	self:SetAttribute("fc-holdA", a)
	self:SetAttribute("fc-holdB", b)
	self:SetAttribute("fc-holdLayer", self:GetAttribute("fc-layer"))
	self:SetAttribute("fc-holdTicks", 0)
	self:SetAttribute("fc-holdKind", kind)
	-- Wakes the clock: the state driver writes 1 back on its next tick.
	self:GetFrameRef("holdTicker"):SetAttribute("fc-tick", 0)
]]

S.HoldStop = [[
	local name = ...
	if self:GetAttribute("fc-holdButton") == name then
		self:SetAttribute("fc-holdKind", nil)
	end
]]

-- Driver, on each tick of the hold clock (the state driver's, about every 0.2 s; secure code has no
-- faster one): the first two ticks are the wait after the press (0.2 to 0.4 s, or sooner when an
-- event wakes the clock, would turn a slow tap into two steps), then one step per tick. Returns whether
-- the hold goes on. Besides the release, it ends when the key no longer clicks the button (a trigger,
-- L1 let go, the ring; its release then goes elsewhere), when the soft target was used or cancelled,
-- and after 60 ticks (about 12 seconds) in case a release was lost anyway.
S.HoldTick = [[
	local kind = self:GetAttribute("fc-holdKind")
	if not kind then
		return false
	end
	local ticks = (self:GetAttribute("fc-holdTicks") or 0) + 1
	local layer = self:GetAttribute("fc-layer")
	local soft = self:GetAttribute("fc-soft") or ""
	local bound = false
	if ticks <= 60 and soft ~= "" and self:GetAttribute("fc-partyTargeting") ~= "hard"
			and layer == self:GetAttribute("fc-holdLayer") and self:GetAttribute("fc-yield") ~= 1
			and self:GetAttribute("fc-ring") ~= 1 and (self:GetAttribute("fc-flyout") or "") == ""
			and (self:GetAttribute("fc-clear") or 0) == 0 then
		-- What ApplyLayer binds each key to, in the layers this button is used in.
		local command = "CLICK " .. self:GetAttribute("fc-holdButton") .. ":LeftButton"
		local tutorial = self:GetAttribute("fc-tutorial") == 1 and not PlayerInCombat()
		for i = 1, 8 do
			local key = self:GetAttribute("key" .. i)
			local action
			if layer == "L1" then
				action = self:GetAttribute("l1-" .. key)
			elseif layer == "BASE" and not self:GetAttribute("popup-" .. key)
					and not (tutorial and self:GetAttribute("tutorial-" .. key)) then
				action = self:GetAttribute("soft-" .. key) or self:GetAttribute("base-" .. key)
			end
			if action == command then
				bound = true
			end
		end
	end
	if not bound then
		self:SetAttribute("fc-holdKind", nil)
		return false
	end
	self:SetAttribute("fc-holdTicks", ticks)
	if ticks > 2 then
		if kind == "frame" then
			self:RunAttribute("MoveFrameCursor", self:GetAttribute("fc-holdA"), self:GetAttribute("fc-holdB"))
		else
			self:RunAttribute("CycleGroup", self:GetAttribute("fc-holdA"), self:GetAttribute("fc-holdB"))
		end
		self:SetAttribute("fc-realPick", nil)
	end
	return true
]]

-- The hold clock: an attribute driver writes "fc-tick" back to 1 on each state driver tick; while a
-- hold goes on, this sets it to 0 again so the next tick comes too.
S.HoldTickerAttribute = [[
	if name == "fc-tick" and value == 1 and self:GetFrameRef("driver"):RunAttribute("HoldTick") then
		self:SetAttribute("fc-tick", 0)
	end
]]

-- Driver: party selection's result. With Party targeting on Hard, the button that was pressed sets
-- the real target, since only a click can do that.
S.SelectGroupUnit = [[
	local unit = ...
	if self:GetAttribute("fc-partyTargeting") == "hard" then
		self:SetAttribute("fc-realPick", unit)
	else
		self:RunAttribute("SetSoft", unit)
	end
]]

-- Driver: a press with no soft target selects the frame the cursor was last on (or the top left one).
-- On Hard there is no selection to lose, so every press moves.
-- Otherwise the nearest frame in that direction on the same row or column wins, then the far end of
-- that row or column, then the nearest frame on another one. Without frames, it steps through the list.
S.MoveFrameCursor = [[
	local dx, dy = ...
	if self:RunAttribute("ReturnToGroupUnit") then
		return
	end
	local real = self:GetAttribute("fc-partyTargeting") == "hard"
	local cursor = self:GetAttribute("fc-ufCursor")
	local cursorUnit
	local currentX, currentY, tolerance
	if cursor then
		local frame = self:GetFrameRef("uf" .. cursor)
		local unit = frame and frame:IsVisible() and frame:GetAttribute("unit")
		local left, bottom, width, height
		if unit and UnitExists(unit) then
			left, bottom, width, height = frame:GetRect()
		end
		if left then
			if self:GetAttribute("fc-soft") == "" and not real then
				self:RunAttribute("SelectGroupUnit", unit)
				return
			end
			cursorUnit = unit
			currentX, currentY = left + width / 2, bottom + height / 2
			tolerance = (dx ~= 0 and height or width) / 2
		end
	end

	local bestIndex, bestUnit, bestScore
	for index = 1, self:GetAttribute("fc-ufCount") or 0 do
		local frame = self:GetFrameRef("uf" .. index)
		local unit = frame and frame:IsVisible() and frame:GetAttribute("unit")
		local left, bottom, width, height
		if unit and UnitExists(unit) then
			left, bottom, width, height = frame:GetRect()
		end
		if left then
			local x, y = left + width / 2, bottom + height / 2
			local score
			if not currentX then
				score = x - y
			elseif index ~= cursor then
				local along = (x - currentX) * dx + (y - currentY) * dy
				local across = abs((x - currentX) * dy) + abs((y - currentY) * dx)
				if across <= tolerance then
					score = along > 0 and along or 100000 + along
				elseif along > 0 then
					score = 200000 + along + across
				end
			end
			if score and (not bestScore or score < bestScore) then
				bestIndex, bestUnit, bestScore = index, unit, score
			end
		end
	end

	if bestUnit then
		self:SetAttribute("fc-ufCursor", bestIndex)
		self:SetAttribute("fc-cycleFrame", bestIndex)
		self:SetAttribute("fc-cycleUnit", bestUnit)
		self:RunAttribute("SelectGroupUnit", bestUnit)
	elseif not currentX then
		self:RunAttribute("CycleGroup", dx - dy, dx ~= 0 and 1 or 0)
	elseif real then
		self:RunAttribute("SelectGroupUnit", cursorUnit)
	end
]]

-- Driver: the unit at a step of the party cycle, with each member followed by their pet.
S.PartyCycleUnit = [[
	local index = ...
	local member = (index - index % 2) / 2
	if index % 2 == 0 then
		return member == 0 and "player" or ("party" .. member)
	end
	return member == 0 and "pet" or ("partypet" .. member)
]]

-- Driver, Party targeting on Hard: with no target or an enemy targeted, the next D-pad press goes
-- back to the group member selected last, and only the press after that moves on. Returns true
-- when it did.
S.ReturnToGroupUnit = [[
	if self:GetAttribute("fc-partyTargeting") ~= "hard" then
		return false
	end
	local lastUnit = self:GetAttribute("fc-cycleUnit")
	if not lastUnit or not UnitExists(lastUnit) then
		return false
	end
	if UnitExists("target") and SecureCmdOptionParse("[@target,harm] 1") ~= "1" then
		return false
	end
	-- A mind controlled member is hostile: going back to them would pick them again on every press.
	if SecureCmdOptionParse("[@" .. lastUnit .. ",harm] 1") == "1" then
		return false
	end
	self:RunAttribute("SelectGroupUnit", lastUnit)
	return true
]]

-- Driver: moves the soft target. The first step in a party starts on the player, like FFXIV.
S.CycleGroup = [[
	local step, raidOnly = ...
	if self:RunAttribute("ReturnToGroupUnit") then
		return
	end
	local inRaid = UnitExists("raid1")
	local useRaid = raidOnly == 1 and inRaid
	-- Optionally the player is left out, in a group of more than one: with no target or an enemy
	-- targeted, a heal already lands on yourself. Raid frames name the player raidN, so it applies
	-- to the party.
	local skipSelf = self:GetAttribute("fc-skipSelf") == 1 and UnitExists("party1")
	-- Optionally pets are left out too, like FFXIV.
	local skipPets = self:GetAttribute("fc-skipPets") == 1

	-- With party or raid frames on screen, the list follows them as drawn: column by column, top to
	-- bottom. Pets shown below the members then come after them, and frames sorted by role keep their order.
	if useRaid or not inRaid then
		local current = self:GetAttribute("fc-cycleFrame")
		-- The last selected unit is kept by name, so a rebuilt or reordered set of frames still
		-- steps on from that player instead of starting over at the top.
		local lastUnit = self:GetAttribute("fc-cycleUnit")
		if current and current > (self:GetAttribute("fc-ufCount") or 0) then
			current = nil
		end
		if lastUnit then
			local frame = current and self:GetFrameRef("uf" .. current)
			if not (frame and frame:IsVisible() and frame:GetAttribute("unit") == lastUnit) then
				current = nil
				for index = 1, self:GetAttribute("fc-ufCount") or 0 do
					local other = self:GetFrameRef("uf" .. index)
					if not current and other and other:IsVisible() and other:GetAttribute("unit") == lastUnit then
						current = index
					end
				end
			end
		end
		local fresh = self:GetAttribute("fc-soft") == ""
		if self:GetAttribute("fc-partyTargeting") == "hard" then
			fresh = not current
		end
		local currentKey
		if current and not fresh then
			local frame = self:GetFrameRef("uf" .. current)
			local unit = frame and frame:IsVisible() and frame:GetAttribute("unit")
			if unit and UnitExists(unit) then
				local left, bottom, width, height = frame:GetRect()
				if left then
					local x = left + width / 2
					currentKey = (x - x % 1) * 10000 - (bottom + height / 2)
				end
			end
		end
		local firstIndex, firstKey, lastIndex, lastKey, nextIndex, nextKey
		for index = 1, self:GetAttribute("fc-ufCount") or 0 do
			local frame = self:GetFrameRef("uf" .. index)
			local unit = frame and frame:IsVisible() and frame:GetAttribute("unit")
			local left, bottom, width, height
			-- pet, partypetN or raidpetN; the party pets are named too, in case strfind is missing.
			local isPet = unit and (unit == "pet" or unit == "partypet1" or unit == "partypet2" or unit == "partypet3"
				or unit == "partypet4" or (strfind and strfind(unit, "pet", 1, true)))
			if unit and UnitExists(unit) and not (skipSelf and unit == "player") and not (skipPets and isPet) then
				left, bottom, width, height = frame:GetRect()
			end
			if left then
				local x = left + width / 2
				local key = (x - x % 1) * 10000 - (bottom + height / 2)
				if not firstKey or key < firstKey then
					firstIndex, firstKey = index, key
				end
				if not lastKey or key > lastKey then
					lastIndex, lastKey = index, key
				end
				if currentKey and step > 0 and key > currentKey and (not nextKey or key < nextKey) then
					nextIndex, nextKey = index, key
				elseif currentKey and step < 0 and key < currentKey and (not nextKey or key > nextKey) then
					nextIndex, nextKey = index, key
				end
			end
		end
		if firstIndex then
			local pick = firstIndex
			if nextIndex then
				pick = nextIndex
			elseif currentKey and step < 0 then
				pick = lastIndex
			end
			local unit = self:GetFrameRef("uf" .. pick):GetAttribute("unit")
			self:SetAttribute("fc-cycleFrame", pick)
			self:SetAttribute("fc-ufCursor", pick)
			self:SetAttribute("fc-cycleUnit", unit)
			self:RunAttribute("SelectGroupUnit", unit)
			return
		end
	end

	-- Without frames on screen: the unit list, in a party with each member followed by their pet.
	local prefix = useRaid and "raid" or "party"
	-- 0 player, 1 pet, 2 party1, 3 partypet1, and so on.
	local count = useRaid and 40 or 9
	local stored = self:GetAttribute("fc-cycle-" .. prefix)
	local index = stored or 0
	local restart = self:GetAttribute("fc-soft") == ""
	if self:GetAttribute("fc-partyTargeting") == "hard" then
		restart = not stored
	end

	if restart and not useRaid and not skipSelf then
		index = 0
	else
		if restart and not useRaid then
			index = step > 0 and 0 or 10 -- from the top, past the player; or from the bottom
		end
		for _ = 0, count do
			index = index + step
			if index > count then
				index = 0
			elseif index < 0 then
				index = count
			end
			if useRaid then
				if index > 0 and UnitExists("raid" .. index) then
					break
				end
			elseif UnitExists(self:RunAttribute("PartyCycleUnit", index)) and not (skipSelf and index == 0)
					and not (skipPets and index % 2 == 1) then
				break
			end
		end
	end

	self:SetAttribute("fc-cycle-" .. prefix, index)
	local unit
	if useRaid then
		unit = (index == 0) and "player" or ("raid" .. index)
	else
		unit = self:RunAttribute("PartyCycleUnit", index)
	end
	self:SetAttribute("fc-cycleUnit", unit)
	self:RunAttribute("SelectGroupUnit", unit)
]]
