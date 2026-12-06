-- Offline simulation of the secure state machine. Not loaded by the game.
-- Run from the addon folder with: lua5.1 tests/sim.lua
-- It runs the real snippets in a strict environment: any API the restricted
-- environment does not offer fails the run. It cannot prove in-game behaviour.

local ns = {}
local chunk = assert(loadfile("Snippets.lua"))
chunk("GamepadXIV", ns)
local S = ns.Snippets

local unitsThatExist = { player = true }

local ALLOWED = {
	UnitExists = function(unit) return unitsThatExist[unit] and 1 or nil end,
	UnitIsDead = function(unit) return unitsThatExist["dead-" .. unit] end,
	abs = math.abs,
	math = math,
	strfind = string.find,
	tostring = tostring,
	GetActionInfo = function(slot)
		if unitsThatExist["flyout" .. tostring(slot)] then
			return "flyout", 77
		end
		return "spell", slot
	end,
	IsMounted = function() return unitsThatExist.mounted end,
	IsFlying = function() return unitsThatExist.flying end,
	IsSwimming = function() return unitsThatExist.swimming end,
	PlayerInCombat = function() return unitsThatExist.combat end,
	SecureCmdOptionParse = function(text)
		local form = text:match("^%[form:(%d+)%]")
		if form then
			return unitsThatExist.form == tonumber(form) and "1" or "0"
		end
		local unit, conditions = text:match("%[@([%w]+)(.-)%]")
		-- Like the game: a missing unit satisfies nodead, but never harm.
		local plate = unitsThatExist[unit]
		if conditions:find("harm", 1, true) and plate ~= "enemy" then return nil end
		-- Cross's check: the soft interact target, then a living enemy target.
		if unit == "softinteract" then
			if unitsThatExist.softinteract then return "0" end
			if unitsThatExist.target ~= "enemy" or unitsThatExist["dead-target"] then return "0" end
		end
		return "1"
	end,
}

local function Compile(source, params)
	local fn = assert(loadstring("local " .. params .. " = ...\n" .. source))
	local env = {}
	setmetatable(env, {
		__index = function(_, key)
			if ALLOWED[key] then
				return ALLOWED[key]
			end
			return nil
		end,
	})
	setfenv(fn, env)
	return fn, env
end

-- Global reads of unknown names are only allowed for the one snippet variable we expect.
local function CheckGlobals(name, source)
	for line in source:gmatch("[^\n]+") do
		for word in line:gmatch("([%a_][%w_]*)%s*%(") do
			local isCall = not line:find("[:.]" .. word .. "%s*%(")
			local keyword = word == "if" or word == "elseif" or word == "function" or word == "and" or word == "or" or word == "not"
			if isCall and not keyword and not ALLOWED[word] then
				error(name .. ": call to non-whitelisted " .. word .. "\n" .. line)
			end
		end
	end
end

for name, source in pairs(S) do
	CheckGlobals(name, source)
end

local function NewFrame(name)
	local frame = { name = name, attrs = {}, refs = {}, bindings = {}, methods = {}, calls = {} }
	function frame:GetName() return self.name end
	function frame:GetAttribute(key) return self.attrs[key] end
	function frame:IsVisible() return not self.hidden end
	function frame:IsShown() return not self.hidden end
	function frame:GetRect() return unpack(self.rect) end
	function frame:GetFrameRef(key) return assert(self.refs[key], "missing frame ref " .. key) end
	function frame:SetBinding(_, key, action)
		assert(action ~= nil, "nil action for " .. key)
		self.bindings[key] = action
	end
	function frame:SetBindingClick(_, key, target, button)
		self.bindings[key] = "CLICK " .. target .. ":" .. button
	end
	function frame:ClearBindings() self.bindings = {} end
	function frame:ClearBinding(key) self.bindings[key] = nil end
	function frame:EnableMouse(enable) self.mouseEnabled = enable end
	function frame:SetScale(scale) self.scale = scale end
	function frame:SetAlpha(alpha) self.alpha = alpha end
	function frame:CallMethod(method, ...)
		self.calls[method] = { ... }
	end
	function frame:RunAttribute(key, ...)
		local source = assert(self.attrs[key], "missing snippet " .. key)
		local fn = Compile(source, "self_placeholder")
		-- Snippets read their arguments with `...`, so run them with the frame as `self`.
		local wrapped = assert(loadstring("local self = ...; return (function(...)\n" .. source .. "\nend)(select(2, ...))"))
		setfenv(wrapped, setmetatable({ select = select }, { __index = ALLOWED }))
		return wrapped(self, ...)
	end
	function frame:SetAttribute(key, value)
		self.attrs[key] = value
		if self.onAttribute then
			self.onAttribute(key, value)
		end
	end
	return frame
end

local driver = NewFrame("GamepadXIVDriver")
for _, key in ipairs({ "ApplyLayer", "BindAll", "UpdateTargetBindings", "UpdateYield", "OnTrigger", "UpdateTriggerLayer", "ReturnFromTop", "BeginEdit", "EndEdit", "SetSoft", "ReturnToGroupUnit", "UpdateForm", "CycleGroup", "PartyCycleUnit", "SelectGroupUnit", "MoveFrameCursor", "OpenFlyout", "CloseFlyout", "SetClear", "HoldStart", "HoldStop", "HoldTick", "SetGroundPending", "GroundTick" }) do
	driver.attrs[key] = S[key]
end

-- The hold clock for party selection: the state driver writes "fc-tick" back to 1 on each 0.2s tick.
local holdTicker = NewFrame("GamepadXIVHoldTicker")
holdTicker.refs.driver = driver
holdTicker.attrs["fc-tick"] = 1
driver.refs.holdTicker = holdTicker
do
	local attrFn = assert(loadstring("local self, name, value = ...\n" .. S.HoldTickerAttribute))
	setfenv(attrFn, setmetatable({}, { __index = ALLOWED }))
	holdTicker.onAttribute = function(key, value) attrFn(holdTicker, key, value) end
	holdTicker.tick = function()
		if holdTicker.attrs["fc-tick"] ~= 1 then
			holdTicker:SetAttribute("fc-tick", 1)
		end
	end
end

local KEYS = { "PADDLEFT", "PADDUP", "PADDRIGHT", "PADDDOWN", "PAD3", "PAD4", "PAD2", "PAD1" }
local actionButtons = {}
local castButtons = {}
for i, key in ipairs(KEYS) do
	driver.attrs["key" .. i] = key
	driver.attrs["base-" .. key] = "BASE_" .. key
	driver.attrs["l1-" .. key] = "L1_" .. key
	for _, row in ipairs({ "L", "R", "WL", "WR" }) do
		actionButtons[row .. i] = NewFrame("GamepadXIVBtn" .. row .. i)
		driver.refs["btn" .. row .. i] = actionButtons[row .. i]
		castButtons[row .. i] = NewFrame("GamepadXIVCast" .. row .. i)
		driver.refs["cast" .. row .. i] = castButtons[row .. i]
	end
end
local contents = {}
for n, row in ipairs({ "L", "R", "WL", "WR" }) do
	driver.attrs["rowKey" .. n] = row
	contents[row] = NewFrame("content" .. row)
	driver.refs["content" .. row] = contents[row]
end
for side = 1, 16 do
	for i = 1, 8 do
		driver.attrs["slot-" .. side .. "-" .. i] = side * 100 + i
	end
end
driver.attrs["static-count"] = 1
driver.attrs["fc-l1StickUp"] = "TOGGLEAUTORUN"
driver.attrs["static-key1"] = "PADFORWARD"
driver.attrs["static-action1"] = "OPENRADIAL"
driver.attrs["ctx-PAD3-target"] = "INSPECT"
driver.attrs["ctx-PAD3-notarget"] = "TOGGLEWORLDMAP"
driver.attrs["ctx-PADLSTICK-target"] = "LOCK"
driver.attrs["ctx-PADLSTICK-notarget"] = "TOGGLESHEATH"
driver.attrs["ctx-PAD2-ground"] = "BACK"
driver.attrs["ctx-PADDLEFT-target"] = "BASE_PADDLEFT"
driver.attrs["ctx-PADDRIGHT-target"] = "BASE_PADDRIGHT"
driver.attrs["ctx-PADDUP-target"] = "BASE_PADDUP"
driver.attrs["ctx-PADDDOWN-target"] = "BASE_PADDDOWN"
driver.attrs["ctx-PADDLEFT-party"] = "FRAME_LEFT"
driver.attrs["ctx-PADDRIGHT-party"] = "FRAME_RIGHT"
driver.attrs["ctx-PADDUP-party"] = "FRAME_UP"
driver.attrs["ctx-PADDDOWN-party"] = "FRAME_DOWN"
driver.attrs["ctx-PAD1"] = "BASE_PAD1"
driver.attrs["soft-PAD1"] = "SOFT_CONFIRM"
driver.attrs["soft-PAD2"] = "SOFT_CANCEL"
driver.attrs["fc-soft"] = ""
driver.attrs["fc-clear"] = 0
driver.attrs["fc-latch"] = ""
driver.attrs["fc-consumed"] = ""
driver.attrs["fc-triggerMode"] = "hold"
for key, value in pairs({
	["fc-off"] = 0, ["fc-vehicle"] = 0, ["fc-tapTicks"] = 2, ["fc-dim"] = 0.55,
	["fc-form"] = 0, ["fc-rawForm"] = 0, ["fc-formLink"] = 1,
	["fc-formset-0"] = 1, ["fc-formset-1"] = 5, ["fc-formset-2"] = 6, ["fc-formset-3"] = 7, ["fc-formset-4"] = 8,
	["fc-side-WL"] = 3, ["fc-side-WR"] = 4, ["fc-side-LR"] = 5, ["fc-side-RL"] = 6,
}) do
	driver.attrs[key] = value
end

driver:RunAttribute("UpdateYield")

-- Trigger buttons run the real click and attribute snippets.
local function NewTrigger(side)
	local trigger = NewFrame("GamepadXIV" .. side .. "2")
	trigger.attrs["fc-side"] = side
	trigger.attrs["fc-ready"] = 1
	trigger.attrs["fc-ticks"] = 0
	trigger.refs.driver = driver

	local attrEnv = setmetatable({}, { __index = ALLOWED })
	local attrFn = assert(loadstring("local self, name, value = ...\n" .. S.TriggerAttribute))
	setfenv(attrFn, attrEnv)
	trigger.onAttribute = function(key, value) attrFn(trigger, key, value) end

	local clickFn = assert(loadstring("local self, button, down = ...\n" .. S.TriggerClick))
	setfenv(clickFn, setmetatable({}, { __index = ALLOWED }))
	trigger.press = function() clickFn(trigger, "LeftButton", true) end
	trigger.release = function() clickFn(trigger, "LeftButton", false) end
	-- The state driver writes the fixed value 1 back on each 0.2s tick when it differs.
	trigger.tick = function()
		if trigger.attrs["fc-ready"] ~= 1 then
			trigger:SetAttribute("fc-ready", 1)
		end
	end
	return trigger
end

local L2, R2 = NewTrigger("L"), NewTrigger("R")

local failures = 0
local function Check(label, actual, expected)
	if actual == expected then
		print("ok   " .. label)
	else
		failures = failures + 1
		print("FAIL " .. label .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
	end
end

local function Layer() return driver.attrs["fc-layer"] end
local function SlotL(i) return actionButtons["L" .. i].attrs["action"] end
local function SlotR(i) return actionButtons["R" .. i].attrs["action"] end
local function SlotWL(i) return actionButtons["WL" .. i].attrs["action"] end
local function SlotWR(i) return actionButtons["WR" .. i].attrs["action"] end
local function Wait(trigger, ticks)
	for _ = 1, ticks do
		trigger.tick()
	end
end

Check("idle: base layer", Layer(), "BASE")
Check("idle: PAD1 has its base action", driver.bindings.PAD1, "BASE_PAD1")
Check("idle: triggers bound", driver.bindings.PADRTRIGGER, "CLICK GamepadXIVR2:LeftButton")
Check("idle: X opens the map without a target", driver.bindings.PAD3, "TOGGLEWORLDMAP")
Check("idle: L1 is its layer button", driver.bindings.PADLSHOULDER, "CLICK GamepadXIVL1:LeftButton")
Check("idle: both rows filled", SlotWR(1), 401)

R2.press()
Check("R2 hold: right layer", Layer(), "R")
Check("R2 hold: PAD1 fires right button 8", driver.bindings.PAD1, "CLICK GamepadXIVCastR8:LeftButton")
Check("R2 hold: right side shows set 1 right", SlotR(1), 201)
Check("R2 hold: bottom right grows", contents.R.scale, 1.15)
Check("R2 hold: the rest shrinks", contents.WR.scale, 0.78)
Check("R2 hold: R1 targets next enemy", driver.bindings.PADRSHOULDER, "TARGETNEARESTENEMY")
R2.release()
Check("R2 release: base layer", Layer(), "BASE")
Check("R2 release: PAD1 back to base", driver.bindings.PAD1, "BASE_PAD1")
Wait(R2, 3)

-- Casting from the R2 bar and pressing R2 again quickly is no double tap: it stays on the bottom bar.
R2.press()
driver.attrs["fc-used-L"], driver.attrs["fc-used-R"] = 1, 1 -- what a cast button's press does
R2.release()
R2.press()
Check("R2 cast, quick R2 again: bottom bar", Layer(), "R")
R2.release()
Wait(R2, 3)

-- A chord is no tap either: R2 + L2, let go, then R2 again soon stays on the bottom bar.
R2.press(); L2.press(); L2.release(); R2.release()
R2.press()
Check("R2 + L2, quick R2 again: bottom bar", Layer(), "R")
R2.release()
Wait(R2, 3); Wait(L2, 3)
L2.press(); R2.press(); R2.release(); L2.release()
R2.press()
Check("L2 + R2, quick R2 again: bottom bar", Layer(), "R")
R2.release()
L2.press()
Check("L2 + R2, quick L2 again: bottom bar", Layer(), "L")
L2.release()
Wait(R2, 3); Wait(L2, 3)

-- The user's main case: double tap and hold, cast several spells, release returns.
R2.press(); R2.release()
R2.press()
Check("double tap R2 hold: WXHB right", Layer(), "WR")
Check("top row: shows configured side", SlotWR(1), 401)
Check("WXHB: same keys, on the top row", driver.bindings.PAD1, "CLICK GamepadXIVCastWR8:LeftButton")
Check("bottom row untouched", SlotR(1), 201)
Check("selected bar grows", contents.WR.scale, 1.15)
Check("other bars shrink", contents.R.scale, 0.78)
Check("other bars dim", contents.L.alpha, 0.55)
Wait(R2, 5)
Check("WXHB: long hold stays on the bar", Layer(), "WR")
R2.release()
Check("WXHB release: back to base", Layer(), "BASE")
Check("WXHB release: all bars full size", contents.R.scale, 1)
Check("WXHB release: all bars full alpha", contents.L.alpha, 1)
Wait(R2, 3)

-- A top bar set to show only when selected is hidden until its double tap.
driver.attrs["fc-hide-WR"] = 1
driver:RunAttribute("ApplyLayer")
Check("hidden top bar: invisible at rest", contents.WR.alpha, 0)
R2.press(); R2.release(); R2.press()
Check("hidden top bar: shows when selected", contents.WR.alpha, 1)
R2.release()
Check("hidden top bar: hidden again", contents.WR.alpha, 0)
Wait(R2, 3)
driver.attrs["fc-hide-WR"] = 0
driver:RunAttribute("ApplyLayer")

-- Idle opacity: the bars fade at rest out of combat and come back on a trigger or in combat.
driver.attrs["fc-idleAlpha"] = 0.3
driver:RunAttribute("ApplyLayer")
Check("idle: bars fade at rest", contents.L.alpha, 0.3)
Check("idle: top bars fade too", contents.WR.alpha, 0.3)
R2.press()
Check("idle: trigger held shows the selected bar", contents.R.alpha, 1)
Check("idle: other bars keep the inactive dim", contents.L.alpha, 0.55)
R2.release()
Check("idle: fades again on release", contents.R.alpha, 0.3)
Wait(R2, 3)
unitsThatExist.combat = true
driver:RunAttribute("ApplyLayer")
Check("idle: full in combat", contents.L.alpha, 1)
unitsThatExist.combat = nil
driver:RunAttribute("ApplyLayer")
Check("idle: fades after combat", contents.L.alpha, 0.3)
driver.attrs["fc-hide-WR"] = 1
driver:RunAttribute("ApplyLayer")
Check("idle: hidden top bar stays hidden", contents.WR.alpha, 0)
driver.attrs["fc-hide-WR"] = 0
driver.attrs["fc-idleAlpha"] = 1
driver:RunAttribute("ApplyLayer")
Check("idle off: full at rest", contents.L.alpha, 1)

-- A top bar turned off: a double tap is two plain presses of the bottom bar.
driver.attrs["fc-noDouble-R"] = 1
R2.press(); R2.release(); R2.press()
Check("top bar off: double tap stays on the bottom bar", Layer(), "R")
R2.release()
Check("top bar off: release back to base", Layer(), "BASE")
Wait(R2, 3)
L2.press(); L2.release(); L2.press()
Check("top bar off: the other trigger still double taps", Layer(), "WL")
L2.release()
Wait(L2, 3)
driver.attrs["fc-noDouble-R"] = nil

L2.press(); L2.release(); L2.press()
Check("double tap L2 hold: WXHB left", Layer(), "WL")
Check("WXHB left: top left bar", driver.bindings.PAD1, "CLICK GamepadXIVCastWL8:LeftButton")
Check("top left shows configured side", SlotWL(1), 301)
L2.release()
Wait(L2, 3)

-- Slow second press is a normal hold.
R2.press(); R2.release()
Wait(R2, 2)
R2.press()
Check("slow second press: normal right layer", Layer(), "R")
R2.release()
Wait(R2, 3)

-- One tick left: still a double tap (window spans 2 ticks).
R2.press(); R2.release()
Wait(R2, 1)
R2.press()
Check("press within window: WXHB", Layer(), "WR")
R2.release()
Wait(R2, 3)

-- Triple tap must not count the third press as a new double tap.
R2.press(); R2.release(); R2.press(); R2.release(); R2.press()
Check("third quick press: normal layer", Layer(), "R")
R2.release()
Wait(R2, 3)

L2.press(); R2.press()
Check("L2 then R2: expanded LR", Layer(), "LR")
Check("LR: shows configured side", SlotL(1), 501)
R2.release()
Check("releasing R2 returns to L", Layer(), "L")
Check("L: side restored", SlotL(1), 101)
L2.release()
Wait(L2, 3); Wait(R2, 3)

R2.press(); L2.press()
Check("R2 then L2: expanded RL", Layer(), "RL")
Check("RL: shows configured side", SlotR(1), 601)
L2.release()
Check("releasing L2 returns to R", Layer(), "R")
R2.release()
Wait(L2, 3); Wait(R2, 3)

-- With the combos showing the top bars, they show the double tap halves (sides 3 and 4).
driver.attrs["fc-comboTop"] = 1
L2.press(); R2.press()
Check("combos show the top bars: L2 then R2", SlotL(1), 301)
R2.release(); L2.release()
Wait(L2, 3); Wait(R2, 3)
R2.press(); L2.press()
Check("combos show the top bars: R2 then L2", SlotR(1), 401)
L2.release(); R2.release()
Wait(L2, 3); Wait(R2, 3)
driver.attrs["fc-comboTop"] = 0


L2.press(); R2.press(); L2.release()
Check("releasing the first trigger keeps the other", Layer(), "R")
R2.release()
Wait(L2, 3); Wait(R2, 3)

-- R1 set selection.
local function RunButton(snippet, attrs)
	local button = NewFrame("button")
	button.refs.driver = driver
	for key, value in pairs(attrs or {}) do
		button.attrs[key] = value
	end
	local fn = assert(loadstring("local self, button, down = ...\n" .. snippet))
	setfenv(fn, setmetatable({}, { __index = ALLOWED }))
	return button, fn
end

local r1, r1Fn = RunButton(S.R1Click)
r1Fn(r1, "LeftButton", true)
Check("R1 hold: set layer", Layer(), "SET")
Check("R1 hold: PAD1 picks set 8", driver.bindings.PAD1, "CLICK GamepadXIVSet8:LeftButton")
local setButton, setFn = RunButton(S.SetClick, { ["fc-setIndex"] = 4 })
setFn(setButton, "LeftButton", true)
Check("set 4 selected", driver.attrs["fc-formset-0"], 4)
Check("R1 hold: L2 is tab target", driver.bindings.PADLTRIGGER, "TARGETNEARESTENEMY")
Check("set 4: left side", SlotL(1), 701)
r1Fn(r1, "LeftButton", false)
Check("R1 release: base layer", Layer(), "BASE")
Check("R1 release: L2 selects again", driver.bindings.PADLTRIGGER, "CLICK GamepadXIVL2:LeftButton")
Check("top row does not follow the set", SlotWL(1), 301)
R2.press()
Check("set 4: R2 layer uses its right side", SlotR(1), 801)
R2.release()
driver.attrs["fc-formset-0"] = 1
driver:RunAttribute("ApplyLayer")
Wait(R2, 3)

-- Forms and stances change the bottom row and remember their own set.
local formFn = assert(loadstring("local self, stateid, newstate = ...\n" .. S.OnStateForm))
setfenv(formFn, setmetatable({}, { __index = ALLOWED }))
formFn(driver, "fcform", 1)
Check("form 1: bottom row uses its set", SlotL(1), 901)
Check("form 1: top row unchanged", SlotWL(1), 301)
r1Fn(r1, "LeftButton", true)
setFn(setButton, "LeftButton", true)
r1Fn(r1, "LeftButton", false)
Check("form 1: R1 changes its own set", driver.attrs["fc-formset-1"], 4)
Check("form 1: normal set kept", driver.attrs["fc-formset-0"], 1)
Check("form 1: bottom row follows", SlotL(1), 701)
driver.attrs["fc-formLink"] = 0
driver:RunAttribute("UpdateForm")
Check("link off: normal set", SlotL(1), 101)
driver.attrs["fc-formLink"] = 1
driver:RunAttribute("UpdateForm")
Check("link on: form set again", SlotL(1), 701)
formFn(driver, "fcform", 0)
Check("no form: normal set back", SlotL(1), 101)
driver.attrs["fc-formset-1"] = 5

-- Set 0: the form uses the game's stance bar. Sides 17 / 18 are form 1's stance bar here.
driver.attrs["fc-stanceSides"] = 16
for i = 1, 8 do
	driver.attrs["slot-17-" .. i] = 500 + i
	driver.attrs["slot-18-" .. i] = 0
end
driver.attrs["fc-formset-1"] = 0
formFn(driver, "fcform", 1)
Check("stance bar: left side is the gamepad stance storage", SlotL(1), 501)
Check("stance bar: left side end", SlotL(8), 508)
Check("stance bar: right side is the own set", SlotR(1), 201)
Check("stance bar: right side end", SlotR(8), 208)
formFn(driver, "fcform", 0)
Check("stance bar: leaving the form restores the set", SlotL(1), 101)
-- A stance bar not seen yet keeps the normal set.
for i = 1, 8 do
	driver.attrs["slot-17-" .. i] = 0
end
formFn(driver, "fcform", 1)
Check("stance bar not seen yet: normal left side", SlotL(1), 101)
Check("stance bar not seen yet: normal right side", SlotR(1), 201)
formFn(driver, "fcform", 0)
for i = 1, 8 do
	driver.attrs["slot-17-" .. i] = 500 + i
end
-- In a form, R1 + the normal bar's own set gives the form its own set; any other set is kept.
do
	formFn(driver, "fcform", 1)
	local function PickInForm(set)
		local button, fn = RunButton(S.SetClick, { ["fc-setIndex"] = set })
		fn(button, "LeftButton", true)
	end
	PickInForm(1)
	Check("form: the normal set gives the form its own set", driver.attrs["fc-formset-1"], 5)
	PickInForm(4)
	Check("form: another set is kept", driver.attrs["fc-formset-1"], 4)
	Check("form: normal set unchanged", driver.attrs["fc-formset-0"], 1)
	formFn(driver, "fcform", 0)
	Check("form: normal bar back", SlotL(1), 101)
end
driver.attrs["fc-formset-1"] = 5

-- Target-dependent bindings.
unitsThatExist.target = true
driver:RunAttribute("UpdateTargetBindings")
driver:RunAttribute("ApplyLayer")
Check("with target: X is the inspect button", driver.bindings.PAD3, "INSPECT")
Check("with target: L3 locks on", driver.bindings.PADLSTICK, "LOCK")
unitsThatExist.target = nil
driver:RunAttribute("UpdateTargetBindings")
driver:RunAttribute("ApplyLayer")
Check("no target: L3 sheathes", driver.bindings.PADLSTICK, "TOGGLESHEATH")

-- A plain rebind while a trigger is held keeps the layer.
R2.press(); R2.release(); R2.press()
Check("rebind setup: WXHB held", Layer(), "WR")
driver:RunAttribute("UpdateYield")
Check("rebind keeps WXHB", Layer(), "WR")
Check("rebind keeps its keys", driver.bindings.PAD1, "CLICK GamepadXIVCastWR8:LeftButton")
R2.release()
Wait(R2, 3)

-- R1 released while a trigger is held does not cancel the trigger layer.
r1Fn(r1, "LeftButton", true)
R2.press()
r1Fn(r1, "LeftButton", false)
Check("R1 up under R2 keeps the right layer", Layer(), "R")
R2.release()
Wait(R2, 3)

-- Trigger + Start opens the settings, Start alone the radial.
Check("Start: radial", driver.bindings.PADFORWARD, "OPENRADIAL")
R2.press()
Check("R2 + Start: settings", driver.bindings.PADFORWARD, "CLICK GamepadXIVConfigToggle:LeftButton")
R2.release()
Wait(R2, 3)

-- Edit mode shows any side on the bar and stops the slots from casting.
actionButtons.L1.attrs.type = "action"
driver.attrs["fc-edit-left"] = 3
driver.attrs["fc-edit-right"] = 4
driver:RunAttribute("BeginEdit")
Check("edit: left shows chosen side", SlotL(1), 301)
Check("edit: right shows chosen side", SlotR(1), 401)
Check("edit: slots do not cast", actionButtons.L1.attrs.type, nil)
Check("edit: keys do not cast", castButtons.WR8.attrs.type, nil)
driver.attrs["fc-edit-left"] = 9
driver:RunAttribute("ApplyLayer")
Check("edit: side can change", SlotL(1), 901)
R2.press()
Check("edit: a held trigger does not change the shown side", SlotR(1), 401)
R2.release()
Wait(R2, 3)

-- Entering combat always ends edit mode and restores casting.
local combatFn = assert(loadstring("local self, stateid, newstate = ...\n" .. S.OnStateCombat))
setfenv(combatFn, setmetatable({}, { __index = ALLOWED }))
combatFn(driver, "fccombat", 0)
Check("combat end: editing untouched", driver.attrs["fc-editing"], 1)
combatFn(driver, "fccombat", 1)
Check("combat: edit mode ended", driver.attrs["fc-editing"], 0)
Check("combat: slots cast again", actionButtons.L1.attrs.type, "action")
Check("combat: keys cast again", castButtons.WR8.attrs.type, "action")
Check("cast buttons follow the slots", castButtons.R1.attrs.action, SlotR(1))
Check("combat: normal side restored", SlotL(1), 101)
Check("combat: visuals notified", driver.calls.OnEditEnded ~= nil, true)

-- A vehicle also ends edit mode.
driver:RunAttribute("BeginEdit")
driver.attrs["fc-vehicle"] = 1
driver:RunAttribute("UpdateYield")
Check("vehicle: edit mode ended", driver.attrs["fc-editing"], 0)
driver.attrs["fc-vehicle"] = 0
driver:RunAttribute("UpdateYield")

-- Vehicles hand everything back to Forever.
Check("active: action buttons take the mouse", actionButtons.L1.mouseEnabled, true)
R2.press()
driver.attrs["fc-vehicle"] = 1
driver:RunAttribute("UpdateYield")
Check("vehicle: no bindings kept", next(driver.bindings), nil)
Check("vehicle: layer reset", Layer(), "BASE")
Check("vehicle: yield flagged", driver.calls.OnYieldChanged[1], true)
Check("vehicle: invisible buttons ignore the mouse", actionButtons.L1.mouseEnabled, false)
driver.attrs["fc-vehicle"] = 0
driver:RunAttribute("UpdateYield")
Check("vehicle end: rebound", driver.bindings.PADRTRIGGER, "CLICK GamepadXIVR2:LeftButton")
R2.release()
Wait(R2, 3)

-- Party cycling is a soft target and starts on the player, like FFXIV.
local function NewCycle(step, raidOnly)
	local button, fn = RunButton(S.CyclePreClick, { ["fc-step"] = step, ["fc-raidOnly"] = raidOnly and 1 or 0 })
	return function()
		fn(button, "LeftButton", true)
		return driver.attrs["fc-soft"]
	end
end

local function ClearSoft() driver:RunAttribute("SetSoft", "") end

unitsThatExist.party1 = true
unitsThatExist.party2 = true
local nextParty, prevParty = NewCycle(1), NewCycle(-1)
Check("party: starts on the player", nextParty(), "player")
Check("party: next 1", nextParty(), "party1")
Check("party: next 2", nextParty(), "party2")
Check("party: wraps to self", nextParty(), "player")
Check("party: previous wraps to last", prevParty(), "party2")

-- Pets follow their owner in the party list.
unitsThatExist.pet = true
unitsThatExist.partypet1 = true
ClearSoft()
Check("party pets: starts on the player", nextParty(), "player")
Check("party pets: own pet next", nextParty(), "pet")
Check("party pets: then party1", nextParty(), "party1")
Check("party pets: then party1's pet", nextParty(), "partypet1")
Check("party pets: then party2", nextParty(), "party2")
Check("party pets: previous back to the pet", prevParty(), "partypet1")
unitsThatExist.pet = nil
unitsThatExist.partypet1 = nil
-- Back to where the tests below expect it: party2 selected.
driver.attrs["fc-cycle-party"] = 4
driver:RunAttribute("SetSoft", "party2")

-- Soft target: slots aim at it, the hard target is untouched, A and B handle it.
Check("soft: casts aim at it", castButtons.R1.attrs.unit, "party2")
Check("soft: A confirms", driver.bindings.PAD1, "SOFT_CONFIRM")
Check("soft: B cancels", driver.bindings.PAD2, "SOFT_CANCEL")

local actionButton, preFn = RunButton(S.ActionPre)
local _, message = preFn(actionButton, "LeftButton", true)
Check("soft: a press asks for the post step", message, "soft")
local postFn = assert(loadstring("local self, message, button = ...\n" .. S.ActionPost))
setfenv(postFn, setmetatable({}, { __index = ALLOWED }))
postFn(actionButton, "soft", "LeftButton")
Check("soft: ends after the action", driver.attrs["fc-soft"], "")
Check("soft: slots aim at the real target again", castButtons.R1.attrs.unit, nil)
Check("soft: A back to confirm", driver.bindings.PAD1, "BASE_PAD1")
local _, noMessage = preFn(actionButton, "LeftButton", true)
Check("no soft: no post step", noMessage, nil)

-- A soft target that is gone falls back to the real target.
nextParty()
nextParty()
Check("gone soft: setup", driver.attrs["fc-soft"], "party1")
unitsThatExist.party1 = nil
local _, goneMessage = preFn(actionButton, "LeftButton", true)
Check("gone soft: no post step", goneMessage, nil)
Check("gone soft: cleared", driver.attrs["fc-soft"], "")
Check("gone soft: casts aim at the real target", castButtons.R1.attrs.unit, nil)
unitsThatExist.party1 = true

nextParty()
local confirm, confirmFn = RunButton(S.SoftConfirmPreClick)
confirmFn(confirm, "LeftButton", true)
Check("soft confirm: targets the unit", confirm.attrs.unit, "player")
Check("soft confirm: soft ended", driver.attrs["fc-soft"], "")
nextParty()
local cancel, cancelFn = RunButton(S.SoftCancelClick)
cancelFn(cancel, "LeftButton", true)
Check("soft cancel: ended", driver.attrs["fc-soft"], "")

driver.attrs["fc-cycle-party"] = 0
unitsThatExist.raid1 = true
unitsThatExist.raid2 = true
local nextRaid = NewCycle(1, true)
Check("raid: next 1", nextRaid(), "raid1")
Check("raid: next 2", nextRaid(), "raid2")
Check("raid: wraps past the end", nextRaid(), "raid1")
ClearSoft()
Check("party buttons stay on party in a raid", nextParty(), "player")
unitsThatExist.raid1 = nil
unitsThatExist.raid2 = nil
ClearSoft()
driver.attrs["fc-cycle-party"] = 0
Check("alliance buttons fall back to party outside a raid", NewCycle(1, true)(), "player")
ClearSoft()

-- Double tap L1 selects party members.
do
	local l1 = NewFrame("GamepadXIVL1")
	l1.attrs["fc-ready"] = 1
	l1.attrs["fc-ticks"] = 0
	l1.refs.driver = driver
	local attrFn = assert(loadstring("local self, name, value = ...\n" .. S.TriggerAttribute))
	setfenv(attrFn, setmetatable({}, { __index = ALLOWED }))
	l1.onAttribute = function(key, value) attrFn(l1, key, value) end
	local clickFn = assert(loadstring("local self, button, down = ...\n" .. S.L1Click))
	setfenv(clickFn, setmetatable({}, { __index = ALLOWED }))
	local function Press() clickFn(l1, "LeftButton", true) end
	local function Release() clickFn(l1, "LeftButton", false) end
	local function Tap()
		Press()
		Release()
	end
	local function L1Wait(ticks)
		for _ = 1, ticks do
			if l1.attrs["fc-ready"] ~= 1 then
				l1:SetAttribute("fc-ready", 1)
			end
		end
	end
	-- Off (the default): a double tap is two plain presses, nothing targeted.
	ClearSoft()
	driver.attrs["fc-cycle-party"] = 0
	driver.attrs["fc-l1Party"] = 0
	Tap(); Tap()
	Check("L1 party off: double tap selects nothing", driver.attrs["fc-soft"], "")
	Check("L1 party off: the button targets nothing", l1.attrs.type, nil)
	L1Wait(4)
	driver.attrs["fc-l1Party"] = 1
	Tap()
	Check("L1 single tap: nothing selected", driver.attrs["fc-soft"], "")
	Check("L1 single tap: the button targets nothing", l1.attrs.type, nil)
	Tap()
	Check("L1 double tap: starts on the player", driver.attrs["fc-soft"], "player")
	L1Wait(4)
	Tap()
	Check("L1 slow tap: selection unchanged", driver.attrs["fc-soft"], "player")
	L1Wait(4)
	Tap(); Tap()
	Check("L1 double tap again: next member", driver.attrs["fc-soft"], "party1")
	L1Wait(4)
	Tap(); L1Wait(3); Tap()
	Check("L1 slow second tap: unchanged", driver.attrs["fc-soft"], "party1")
	L1Wait(4)

	-- Held L1 is a layer.
	Check("no L1: left stick forward is tracked", driver.bindings.PADLSTICKUP, "CLICK GamepadXIVStickUp:LeftButton")
	Check("no L1: R3 is the view", driver.bindings.PADRSTICK, "CLICK GamepadXIVView:LeftButton")
	Press()
	Check("L1 held: layer", Layer(), "L1")
	Check("L1 held: left stick forward auto-runs", driver.bindings.PADLSTICKUP, "TOGGLEAUTORUN")
	Check("L1 held: D-pad and face buttons change", driver.bindings.PAD1, "L1_PAD1")
	Check("L1 held: R2 targets", driver.bindings.PADRTRIGGER, "TARGETNEARESTENEMY")
	Check("L1 held: R3 keeps its action", driver.bindings.PADRSTICK, "CLICK GamepadXIVView:LeftButton")
	Check("L1 held: visuals told", driver.calls.OnLayerChanged[1], "L1")
	Check("L1 held: on foot R1 sheathes", driver.bindings.PADRSHOULDER, "TOGGLESHEATH")
	unitsThatExist.mounted = true
	driver:RunAttribute("ApplyLayer")
	Check("L1 held: mounted R1 dismounts", driver.bindings.PADRSHOULDER, "DISMOUNT")
	unitsThatExist.flying = true
	driver:RunAttribute("ApplyLayer")
	Check("L1 held: flying R1 descends", driver.bindings.PADRSHOULDER, "SITORSTAND")
	unitsThatExist.flying = nil
	unitsThatExist.mounted = nil
	Release()
	Check("L1 release: base", Layer(), "BASE")
	Check("L1 release: stick tracked again", driver.bindings.PADLSTICKUP, "CLICK GamepadXIVStickUp:LeftButton")
	Check("L1 release: R2 selects", driver.bindings.PADRTRIGGER, "CLICK GamepadXIVR2:LeftButton")
	L1Wait(4)
	R2.press()
	Press()
	Check("L1 under R2: layer kept", Layer(), "R")
	Release()
	Check("L1 release under R2: layer kept", Layer(), "R")
	R2.release()
	Wait(R2, 3)
	L1Wait(4)
	ClearSoft()
	driver.attrs["fc-cycle-party"] = 0
end

-- A flyout opens the controller picker, even after the trigger is released.
do
	driver.attrs["fc-flyout"] = ""
	driver.attrs["flyKey-PAD1"] = 1
	driver.attrs["flyKey-PAD3"] = 2
	driver.attrs["fly-77-count"] = 2
	driver.attrs["fly-77-1"] = 1001
	driver.attrs["fly-77-2"] = 1002
	for n = 1, 2 do
		driver.refs["flyoutPick" .. n] = NewFrame("pick" .. n)
	end
	local cast, castFn = RunButton(S.ActionPre, { action = 208 })
	unitsThatExist.flyout208 = true
	R2.press()
	Check("flyout: press cancels the normal click", castFn(cast, "LeftButton", true), false)
	Check("flyout: picker open", driver.attrs["fc-flyout"], 77)
	Check("flyout: first choice on A", driver.bindings.PAD1, "CLICK GamepadXIVFlyoutPick1:LeftButton")
	Check("flyout: second choice on X", driver.bindings.PAD3, "CLICK GamepadXIVFlyoutPick2:LeftButton")
	Check("flyout: B cancels", driver.bindings.PAD2, "CLICK GamepadXIVFlyoutCancel:LeftButton")
	Check("flyout: unused key is free", driver.bindings.PAD4, nil)
	Check("flyout: spell loaded", driver.refs.flyoutPick1.attrs.spell, 1001)
	R2.release()
	Check("flyout: trigger release keeps the picker", driver.bindings.PAD1, "CLICK GamepadXIVFlyoutPick1:LeftButton")
	local pick, pickPre = RunButton(S.FlyoutPickPre)
	local _, closeMessage = pickPre(pick, "LeftButton", true)
	Check("flyout: a pick asks to close", closeMessage, "close")
	local pickPost = assert(loadstring("local self, message, button = ...\n" .. S.FlyoutPickPost))
	setfenv(pickPost, setmetatable({}, { __index = ALLOWED }))
	pickPost(pick, "close", "LeftButton")
	Check("flyout: closed after a pick", driver.attrs["fc-flyout"], "")
	Check("flyout: keys are back", driver.bindings.PAD1, "BASE_PAD1")
	Check("flyout: panel told", driver.calls.OnFlyoutChanged[1], "")
	driver:RunAttribute("OpenFlyout", 77)
	local cancelButton, cancelFlyout = RunButton(S.FlyoutCancelClick)
	cancelFlyout(cancelButton, "LeftButton", true)
	Check("flyout: B closed it", driver.attrs["fc-flyout"], "")
	driver:RunAttribute("OpenFlyout", 99)
	Check("flyout: unknown flyout stays closed", driver.attrs["fc-flyout"], "")

	-- The Wheel style: the right stick points at a choice and letting go uses it.
	driver.attrs["fc-flyStick"] = 0
	driver:RunAttribute("OpenFlyout", 77)
	Check("wheel: stick not taken in other styles", driver.bindings.PADRSTICKUP, nil)
	driver:RunAttribute("CloseFlyout")
	driver.attrs["fc-flyStick"] = 1
	driver:RunAttribute("OpenFlyout", 77)
	Check("wheel: stick up bound", driver.bindings.PADRSTICKUP, "CLICK GamepadXIVFlyStickUp:LeftButton")
	local function Stick(dir)
		return RunButton(S.FlyoutStickPre, { ["fc-dir"] = dir })
	end
	local up, upFn = Stick("Up")
	local right, rightFn = Stick("Right")
	Check("wheel: tilt doesn't cast", upFn(up, "LeftButton", true), false)
	Check("wheel: up points at the first", driver.attrs["fc-stickPick"], 1)
	-- Two choices: the second sits at the bottom, so right and down point at it.
	rightFn(right, "LeftButton", true)
	Check("wheel: up-right still the first", driver.attrs["fc-stickPick"], 1)
	local down, downFn = Stick("Down")
	Check("wheel: release with a direction still held waits", upFn(up, "LeftButton", false), false)
	downFn(down, "LeftButton", true)
	Check("wheel: down-right points at the second", driver.attrs["fc-stickPick"], 2)
	Check("wheel: another release still waits", rightFn(right, "LeftButton", false), false)
	local _, message = downFn(down, "LeftButton", false)
	Check("wheel: last release uses it", message, "close")
	Check("wheel: the second choice's spell", down.attrs.spell, 1002)
	Check("wheel: cast as a spell", down.attrs.type, "spell")
	driver:RunAttribute("CloseFlyout")
	Check("wheel: stick free again", driver.bindings.PADRSTICKUP, nil)
	-- A pet menu entry casts the pet action slot.
	driver.attrs["fly-petL-count"] = 1
	driver.attrs["fly-petL-1"] = 4
	driver.attrs["fly-petL-type-1"] = "pet"
	driver:RunAttribute("OpenFlyout", "petL")
	Check("pet menu: pet action", driver.refs.flyoutPick1.attrs.type, "pet")
	Check("pet menu: its slot", driver.refs.flyoutPick1.attrs.action, 4)
	driver:RunAttribute("CloseFlyout")
	driver.attrs["fc-flyStick"] = nil
	-- A druid's form menu: the form you're in shifts back instead.
	driver.attrs["fly-262-count"] = 2
	driver.attrs["fly-262-1"], driver.attrs["fly-262-form-1"] = 5487, 1
	driver.attrs["fly-262-2"], driver.attrs["fly-262-form-2"] = 768, 3
	unitsThatExist.form = 3
	driver:RunAttribute("OpenFlyout", 262)
	Check("druid: another form casts", driver.refs.flyoutPick1.attrs.spell, 5487)
	Check("druid: the form you're in cancels", driver.refs.flyoutPick2.attrs.type, "macro")
	Check("druid: with /cancelform", driver.refs.flyoutPick2.attrs.macrotext, "/cancelform")
	driver:RunAttribute("CloseFlyout")
	unitsThatExist.form = nil
	driver:RunAttribute("OpenFlyout", 262)
	Check("druid: in caster form it casts", driver.refs.flyoutPick2.attrs.type, "spell")
	driver:RunAttribute("CloseFlyout")
	unitsThatExist.flyout208 = nil
	Wait(R2, 3)
end

-- Trigger + R3 removes an ability: choose the slot, then confirm.
do
	R2.press()
	Check("clear: R2 + R3 starts it", driver.bindings.PADRSTICK, "CLICK GamepadXIVClearStart:LeftButton")
	local start, startFn = RunButton(S.ClearStartClick)
	startFn(start, "LeftButton", true)
	Check("clear: asks for the slot", driver.attrs["fc-clear"], 1)
	Check("clear: panel told", driver.calls.OnClearChanged[1], 1)
	Check("clear: slots do not cast", castButtons.R8.attrs.type, nil)
	Check("clear: the held bar's keys select", driver.bindings.PAD1, "CLICK GamepadXIVCastR8:LeftButton")
	local cast, castFn = RunButton(S.ActionPre, { action = 208 })
	unitsThatExist.flyout208 = true
	Check("clear: a flyout slot does not open", castFn(cast, "LeftButton", true), nil)
	unitsThatExist.flyout208 = nil
	R2.release()
	Check("clear: no trigger, B cancels", driver.bindings.PAD2, "CLICK GamepadXIVClearCancel:LeftButton")
	Check("clear: no trigger, others stay", driver.bindings.PAD1, "BASE_PAD1")
	driver:RunAttribute("SetClear", 2)
	Check("clear choice: A moves", driver.bindings.PAD1, "CLICK GamepadXIVSlotMove:LeftButton")
	Check("clear choice: X removes", driver.bindings.PAD3, "CLICK GamepadXIVClearConfirm:LeftButton")
	Check("clear choice: B cancels", driver.bindings.PAD2, "CLICK GamepadXIVClearCancel:LeftButton")
	Check("clear choice: Y replaces", driver.bindings.PAD4, "CLICK GamepadXIVSlotReplace:LeftButton")
	Check("clear choice: other keys free", driver.bindings.PADDUP, nil)
	-- Replace, or an empty slot: the list of what to put there takes the D-pad, A and B.
	for key, name in pairs({ PADDUP = "Up", PADDDOWN = "Down", PADDLEFT = "Left", PADDRIGHT = "Right", PAD1 = "Accept", PAD2 = "Back" }) do
		driver.attrs["assignKey-" .. key] = "GamepadXIVAssign" .. name
	end
	driver:RunAttribute("SetClear", 4)
	Check("assign list: up", driver.bindings.PADDUP, "CLICK GamepadXIVAssignUp:LeftButton")
	Check("assign list: A selects", driver.bindings.PAD1, "CLICK GamepadXIVAssignAccept:LeftButton")
	Check("assign list: B goes back", driver.bindings.PAD2, "CLICK GamepadXIVAssignBack:LeftButton")
	Check("assign list: X free", driver.bindings.PAD3, nil)
	Check("assign list: slots do not cast", castButtons.R8.attrs.type, nil)
	R2.press()
	Check("assign list: a trigger changes nothing", driver.bindings.PAD1, "CLICK GamepadXIVAssignAccept:LeftButton")
	R2.release()
	Wait(R2, 3)
	driver:RunAttribute("SetClear", 2)
	Wait(R2, 3)
	R2.press()
	Check("clear choice: a trigger changes nothing", driver.bindings.PAD1, "CLICK GamepadXIVSlotMove:LeftButton")
	R2.release()
	Wait(R2, 3)
	driver:RunAttribute("SetClear", 3)
	Check("move: slots still do not cast", castButtons.R8.attrs.type, nil)
	Check("move: B cancels", driver.bindings.PAD2, "CLICK GamepadXIVClearCancel:LeftButton")
	R2.press()
	Check("move: the held bar's keys select", driver.bindings.PAD1, "CLICK GamepadXIVCastR8:LeftButton")
	R2.release()
	Wait(R2, 3)
	local moveR1, moveR1Fn = RunButton(S.R1Click)
	moveR1Fn(moveR1, "LeftButton", true)
	Check("move: R1 + B still picks a set", driver.bindings.PAD2, "CLICK GamepadXIVSet7:LeftButton")
	moveR1Fn(moveR1, "LeftButton", false)
	local cancelClear, cancelClearFn = RunButton(S.ClearCancelClick)
	cancelClearFn(cancelClear, "LeftButton", true)
	Check("clear: cancelled", driver.attrs["fc-clear"], 0)
	Check("clear: slots cast again", castButtons.R8.attrs.type, "action")
	Check("clear: keys back", driver.bindings.PAD1, "BASE_PAD1")
	driver:RunAttribute("SetClear", 1)
	local combatClear = assert(loadstring("local self, stateid, newstate = ...\n" .. S.OnStateCombat))
	setfenv(combatClear, setmetatable({}, { __index = ALLOWED }))
	combatClear(driver, "fccombat", 1)
	Check("clear: combat ends it", driver.attrs["fc-clear"], 0)
	unitsThatExist.combat = true
	startFn(start, "LeftButton", true)
	Check("clear: cannot start in combat", driver.attrs["fc-clear"], 0)
	unitsThatExist.combat = nil
end

-- Sets 1-3 keep Forever's page on the same number.
do
	driver.attrs["fc-numPages"] = 3
	driver.attrs["fc-page"] = 1
	local function PickSet(set)
		local button, fn = RunButton(S.SetClick, { ["fc-setIndex"] = set })
		return fn(button, "LeftButton", true), button.attrs.type
	end
	local mouseButton, clickType = PickSet(2)
	Check("page: forward one", mouseButton, "LeftButton")
	Check("page: clicks Forever's button", clickType, "click")
	Check("page: tracked", driver.attrs["fc-page"], 2)
	mouseButton = PickSet(1)
	Check("page: back one", mouseButton, "RightButton")
	mouseButton = PickSet(3)
	Check("page: 1 to 3 goes back", mouseButton, "RightButton")
	mouseButton, clickType = PickSet(3)
	Check("page: same page, no click", clickType, nil)
	mouseButton, clickType = PickSet(6)
	Check("page: set above 3, no click", clickType, nil)
	Check("page: unchanged above 3", driver.attrs["fc-page"], 3)
	PickSet(1)
	driver.attrs["fc-page"] = nil
	driver:RunAttribute("ApplyLayer")
end

-- Flying and swimming: B descends.
Check("ground: B cancels", driver.bindings.PAD2, "BACK")
unitsThatExist.flying = true
driver:RunAttribute("UpdateTargetBindings")
driver:RunAttribute("ApplyLayer")
Check("flying: B descends", driver.bindings.PAD2, "SITORSTAND")
unitsThatExist.flying = nil
unitsThatExist.swimming = true
driver:RunAttribute("UpdateTargetBindings")
driver:RunAttribute("ApplyLayer")
Check("swimming: B dives", driver.bindings.PAD2, "SITORSTAND")
-- With "clear the target, then go down", a target is cleared first, as on land.
local hadTarget = unitsThatExist.target
driver.attrs["fc-airClear"] = 1
unitsThatExist.target = true
driver:RunAttribute("UpdateTargetBindings")
driver:RunAttribute("ApplyLayer")
Check("swimming, clear first: B cancels with a target", driver.bindings.PAD2, "BACK")
unitsThatExist.target = nil
driver:RunAttribute("UpdateTargetBindings")
driver:RunAttribute("ApplyLayer")
Check("swimming, clear first: B dives with no target", driver.bindings.PAD2, "SITORSTAND")
driver.attrs["fc-airClear"] = 0
unitsThatExist.target = hadTarget
unitsThatExist.swimming = nil
driver:RunAttribute("UpdateTargetBindings")
driver:RunAttribute("ApplyLayer")

-- WXHB: the D-pad and the face buttons both use the top row.
R2.press(); R2.release(); R2.press()
Check("wxhb: D-pad uses the top row", driver.bindings.PADDLEFT, "CLICK GamepadXIVCastWR1:LeftButton")
Check("wxhb: face buttons use the top row", driver.bindings.PAD1, "CLICK GamepadXIVCastWR8:LeftButton")
R2.release()
Wait(R2, 3)

-- Toggle mode.
driver.attrs["fc-triggerMode"] = "toggle"
R2.press(); R2.release()
Check("toggle: press latches", Layer(), "R")
Wait(R2, 3)
R2.press(); R2.release()
Check("toggle: second press unlatches", Layer(), "BASE")
Wait(R2, 3)
R2.press(); R2.release(); R2.press()
Check("toggle: double tap selects WXHB", Layer(), "WR")
R2.release()
Check("toggle: WXHB stays after release", Layer(), "WR")
Wait(R2, 3)
Check("toggle: WXHB stays over time", Layer(), "WR")
R2.press(); R2.release()
Check("toggle: next press leaves WXHB", Layer(), "BASE")
Wait(R2, 3)
L2.press(); L2.release(); L2.press(); L2.release()
Check("toggle: WXHB left stays", Layer(), "WL")
Wait(L2, 3)
R2.press(); R2.release()
Check("toggle: other trigger replaces WXHB", Layer(), "R")
Wait(R2, 3)
R2.press(); R2.release()
Check("toggle: and clears", Layer(), "BASE")
Wait(R2, 3)
R2.press()
Wait(R2, 3)
R2.release()
Check("toggle: long press still latches", Layer(), "R")
Wait(R2, 3)
L2.press(); L2.release()
Check("toggle: other trigger takes over", Layer(), "L")
Wait(L2, 3)
L2.press(); L2.release()
Check("toggle: back to base", Layer(), "BASE")
Wait(L2, 3)

-- Mixed mode.
driver.attrs["fc-triggerMode"] = "mixed"
R2.press()
Check("mixed: holding selects", Layer(), "R")
Wait(R2, 3)
R2.release()
Check("mixed: long hold release returns", Layer(), "BASE")
Wait(R2, 3)
R2.press(); R2.release()
Check("mixed: quick tap latches", Layer(), "R")
Wait(R2, 3)
R2.press()
Check("mixed: next press unlatches", Layer(), "BASE")
R2.release()
Check("mixed: its release does not latch again", Layer(), "BASE")
Wait(R2, 3)
R2.press(); R2.release(); R2.press()
Check("mixed: double tap holds WXHB", Layer(), "WR")
R2.release()
Check("mixed: WXHB release clears", Layer(), "BASE")
driver.attrs["fc-triggerMode"] = "hold"
Wait(R2, 3)

-- Return to the bottom bar after using the top bar (FFXIV's "Return to XHB after WXHB input").
do
	driver.attrs["fc-clear"] = driver.attrs["fc-clear"] or 0
	local topCast, topFn = RunButton(S.ActionPre, { action = 401, ["fc-topRow"] = 1 })
	local bottomCast, bottomFn = RunButton(S.ActionPre, { action = 201, ["fc-topRow"] = 0 })
	local function Use(cast, fn)
		fn(cast, "LeftButton", true)
		fn(cast, "LeftButton", false)
	end

	-- Off: the top bar stays.
	driver.attrs["fc-wReturn"] = 0
	R2.press(); R2.release(); R2.press()
	Check("wxhb return off: top bar", Layer(), "WR")
	Use(topCast, topFn)
	Check("wxhb return off: stays on the top bar", Layer(), "WR")
	R2.release()
	Wait(R2, 3)

	-- On, hold mode: back to the bottom bar while the trigger is held, then base on release.
	driver.attrs["fc-wReturn"] = 1
	R2.press(); R2.release(); R2.press()
	Check("wxhb return: top bar", Layer(), "WR")
	topFn(topCast, "LeftButton", true)
	Check("wxhb return: not on the press", Layer(), "WR")
	topFn(topCast, "LeftButton", false)
	Check("wxhb return: bottom bar after the release", Layer(), "R")
	Check("wxhb return: PAD1 on the bottom bar", driver.bindings.PAD1, "CLICK GamepadXIVCastR8:LeftButton")
	Use(topCast, topFn)
	Check("wxhb return: a second use changes nothing", Layer(), "R")
	R2.release()
	Check("wxhb return: trigger release goes to base", Layer(), "BASE")
	Wait(R2, 3)

	-- A bottom bar button never returns anything.
	R2.press(); R2.release(); R2.press()
	Use(bottomCast, bottomFn)
	Check("wxhb return: bottom row buttons do not return", Layer(), "WR")
	R2.release()
	Wait(R2, 3)

	-- Toggle mode: the top bar stays up after the double tap; using it keeps that side selected.
	driver.attrs["fc-triggerMode"] = "toggle"
	R2.press(); R2.release(); R2.press(); R2.release()
	Check("wxhb return toggle: top bar stays", Layer(), "WR")
	Use(topCast, topFn)
	Check("wxhb return toggle: bottom bar stays selected", Layer(), "R")
	Wait(R2, 3)
	R2.press(); R2.release()
	Check("wxhb return toggle: next press deselects", Layer(), "BASE")
	Wait(R2, 3)

	-- Mixed mode, held: like hold.
	driver.attrs["fc-triggerMode"] = "mixed"
	R2.press(); R2.release(); R2.press()
	Wait(R2, 3)
	Use(topCast, topFn)
	Check("wxhb return mixed: bottom bar while held", Layer(), "R")
	R2.release()
	Check("wxhb return mixed: long hold release goes to base", Layer(), "BASE")
	Wait(R2, 3)

	driver.attrs["fc-triggerMode"] = "hold"
	driver.attrs["fc-wReturn"] = 0
end

-- Cross on an enemy target: the chosen action only on a living enemy with nothing to interact
-- with; otherwise Forever's interact, bound directly so loot keeps auto loot.
driver.attrs["fc-crossEnemy"] = "CLICK GamepadXIVCrossAttack:LeftButton"
unitsThatExist.target = "enemy"
driver:RunAttribute("UpdateTargetBindings"); driver:RunAttribute("ApplyLayer")
Check("cross: living enemy keeps attacking", driver.bindings.PAD1, "CLICK GamepadXIVCrossAttack:LeftButton")
unitsThatExist["dead-target"] = true
driver:RunAttribute("UpdateTargetBindings"); driver:RunAttribute("ApplyLayer")
Check("cross: corpse interacts directly", driver.bindings.PAD1, "BASE_PAD1")
unitsThatExist["dead-target"] = nil
unitsThatExist.softinteract = true
driver:RunAttribute("UpdateTargetBindings"); driver:RunAttribute("ApplyLayer")
Check("cross: something to interact with wins", driver.bindings.PAD1, "BASE_PAD1")
unitsThatExist.softinteract = nil
driver.attrs["fc-spellTargeting"] = 1
driver:RunAttribute("UpdateTargetBindings"); driver:RunAttribute("ApplyLayer")
Check("cross: placing on the ground clicks the spot", driver.bindings.PAD1, "CAMERAORSELECTORMOVE")
driver.attrs["fc-spellTargeting"] = 2
driver:RunAttribute("UpdateTargetBindings"); driver:RunAttribute("ApplyLayer")
Check("cross: a ground spot with the option off clicks the spot", driver.bindings.PAD1, "CAMERAORSELECTORMOVE")
driver.attrs["fc-groundSelf"] = 1
driver:RunAttribute("UpdateTargetBindings"); driver:RunAttribute("ApplyLayer")
Check("cross: under the character targets the player", driver.bindings.PAD1, "CLICK GamepadXIVGroundSelf:LeftButton")
driver.attrs["fc-spellTargeting"] = 1
driver:RunAttribute("UpdateTargetBindings"); driver:RunAttribute("ApplyLayer")
Check("cross: an item or unit to pick still clicks", driver.bindings.PAD1, "CAMERAORSELECTORMOVE")
driver.attrs["fc-groundSelf"] = nil
driver.attrs["fc-spellTargeting"] = 0
driver:RunAttribute("UpdateTargetBindings"); driver:RunAttribute("ApplyLayer")
Check("cross: after placing, back to the enemy action", driver.bindings.PAD1, "CLICK GamepadXIVCrossAttack:LeftButton")
driver.attrs["fc-crossEnemy"] = nil
driver:RunAttribute("UpdateTargetBindings"); driver:RunAttribute("ApplyLayer")
Check("cross: default is Forever's", driver.bindings.PAD1, "BASE_PAD1")
unitsThatExist.target = nil
driver:RunAttribute("UpdateTargetBindings"); driver:RunAttribute("ApplyLayer")

-- A ground spell pressed in a fight: Cross places its spot, since the watcher can't rebind then.
do
	local groundTicker = NewFrame("GamepadXIVGroundTicker")
	driver.refs.groundTicker = groundTicker
	local channelFn = assert(loadstring("local self, stateid, newstate = ...\n" .. S.OnStateChannel))
	setfenv(channelFn, setmetatable({}, { __index = ALLOWED }))
	local fightFn = assert(loadstring("local self, stateid, newstate = ...\n" .. S.OnStateCombat))
	setfenv(fightFn, setmetatable({}, { __index = ALLOWED }))
	driver.attrs["fc-crossEnemy"] = "CLICK GamepadXIVCrossShoot:LeftButton"
	driver.attrs["fc-ground-spell-205"] = 1
	unitsThatExist.target = "enemy"
	unitsThatExist.combat = true
	driver:RunAttribute("UpdateTargetBindings"); driver:RunAttribute("ApplyLayer")
	Check("ground: Cross shoots before", driver.bindings.PAD1, "CLICK GamepadXIVCrossShoot:LeftButton")
	local rain, rainFn = RunButton(S.ActionPre, { action = 205 })
	local bolt, boltFn = RunButton(S.ActionPre, { action = 206 })
	rainFn(rain, "LeftButton", true)
	Check("ground: the press makes Cross place the spot", driver.bindings.PAD1, "CAMERAORSELECTORMOVE")
	Check("ground: the clock starts", groundTicker.attrs["fc-tick"], 0)
	channelFn(driver, "fcchannel", 1)
	Check("ground: channeling gives Cross back", driver.bindings.PAD1, "CLICK GamepadXIVCrossShoot:LeftButton")
	channelFn(driver, "fcchannel", 0)
	rainFn(rain, "LeftButton", true)
	boltFn(bolt, "LeftButton", true)
	Check("ground: another slot gives Cross back", driver.bindings.PAD1, "CLICK GamepadXIVCrossShoot:LeftButton")
	rainFn(rain, "LeftButton", true)
	for _ = 1, 25 do
		driver:RunAttribute("GroundTick")
	end
	Check("ground: still placing before the time is up", driver.bindings.PAD1, "CAMERAORSELECTORMOVE")
	Check("ground: the clock stops at the time", driver:RunAttribute("GroundTick"), false)
	Check("ground: the time gives Cross back", driver.bindings.PAD1, "CLICK GamepadXIVCrossShoot:LeftButton")
	unitsThatExist.combat = nil
	rainFn(rain, "LeftButton", true)
	Check("ground: out of a fight the watcher does it", driver.bindings.PAD1, "CLICK GamepadXIVCrossShoot:LeftButton")
	driver.attrs["fc-spellTargeting"] = 2
	fightFn(driver, "fccombat", 1)
	Check("ground: a spot picked as the fight starts gets the clock", driver.attrs["fc-groundTicks"], 0)
	fightFn(driver, "fccombat", 0)
	Check("ground: the fight's end leaves it to the watcher", driver.attrs["fc-groundTicks"], nil)
	driver.attrs["fc-spellTargeting"] = 0
	driver.attrs["fc-ground-spell-205"] = nil
	driver.attrs["fc-crossEnemy"] = nil
	unitsThatExist.target = nil
	driver:RunAttribute("UpdateTargetBindings"); driver:RunAttribute("ApplyLayer")
end

-- Hunters and warlocks keep Forever's pet chords free.
driver.attrs["fc-petChords"] = 1
R2.press()
Check("pet chords: R2 leaves R1 free", driver.bindings.PADRSHOULDER, "NONE")
Check("pet chords: R2 + L1 still targets", driver.bindings.PADLSHOULDER, "TARGETNEARESTENEMY")
R2.release()
Wait(R2, 3)
L2.press()
Check("pet chords: L2 leaves L1 free", driver.bindings.PADLSHOULDER, "NONE")
Check("pet chords: L2 + R1 still targets", driver.bindings.PADRSHOULDER, "TARGETNEARESTENEMY")
L2.release()
Wait(L2, 3)
-- A disabled pet menu gives its shoulder back to targeting; the other side stays free.
driver.attrs["fc-petOff-R"] = 1
R2.press()
Check("pet chord disabled: R2 + R1 targets", driver.bindings.PADRSHOULDER, "TARGETNEARESTENEMY")
R2.release()
Wait(R2, 3)
L2.press()
Check("pet chord disabled: other side still free", driver.bindings.PADLSHOULDER, "NONE")
L2.release()
Wait(L2, 3)
-- A Disabled pet menu closes as soon as Forever opens it; the other one stays.
do
	local petShown = assert(loadstring("local self, message, control = ...\nlocal side = message\n" .. S.PetPopupShown))
	setfenv(petShown, setmetatable({}, { __index = ALLOWED }))
	local popup = { shown = true }
	function popup:IsShown() return self.shown end
	function popup:Hide() self.shown = false end
	petShown(popup, "R", driver)
	Check("pet menu disabled: closed again", popup.shown, false)
	driver.attrs["fc-petOff-R"] = 0
	popup.shown = true
	petShown(popup, "R", driver)
	Check("pet menu not disabled: stays open", popup.shown, true)
end
driver.attrs["fc-petOff-R"] = nil
driver.attrs["fc-petChords"] = 0

-- Forever's class menus open the addon's picker instead. A Disabled stance, form or aura menu
-- doesn't open from a trigger chord, only from L1 + R3.
do
	local classClick = assert(loadstring('local side = "R"\nlocal self, button, down, control = ...\n' .. S.ClassMenuClick))
	setfenv(classClick, setmetatable({}, { __index = ALLOWED }))
	local layer = driver.attrs["fc-layer"]
	driver.attrs["fc-classFlyout-R"] = 269
	driver.attrs["fly-269-count"] = 2
	driver.attrs["fly-269-1"], driver.attrs["fly-269-2"] = 2457, 71
	driver.refs.flyoutPick1, driver.refs.flyoutPick2 = NewFrame("pick1"), NewFrame("pick2")
	local function Opened(down)
		driver.attrs["fc-flyout"] = ""
		local result = classClick({}, "LeftButton", down ~= false, driver)
		return result == false and driver.attrs["fc-flyout"] == 269
	end
	driver.attrs["fc-classMenuOff"] = 1
	driver.attrs["fc-layer"] = "R"
	Check("class menu disabled: R2 + R1 doesn't open it", Opened(), false)
	driver.attrs["fc-layer"] = "RL"
	Check("class menu disabled: both triggers, R1 doesn't open it", Opened(), false)
	-- Toggle mode: a second R2 press un-latches the bar while R2 is still down.
	local rDown = driver.attrs["fc-rDown"]
	driver.attrs["fc-layer"] = "BASE"
	driver.attrs["fc-rDown"] = 1
	Check("class menu disabled: trigger down with no top bar, doesn't open", Opened(), false)
	driver.attrs["fc-rDown"] = rDown
	driver.attrs["fc-layer"] = "L1"
	Check("class menu disabled: L1 + R3 opens the picker", Opened(), true)
	driver.attrs["fc-classMenuOff"] = 0
	driver.attrs["fc-layer"] = "WR"
	Check("class menu on: opens the picker", Opened(), true)
	Check("class menu: the chord's release does nothing", Opened(false), false)
	driver.attrs["fc-flyout"] = 269
	classClick({}, "LeftButton", true, driver)
	Check("class menu: a second press closes it", driver.attrs["fc-flyout"], "")
	driver.attrs["fc-petChords"] = 1
	driver.attrs["fc-petOff-R"] = 1
	Check("pet menu Disabled: doesn't open", Opened(), false)
	driver.attrs["fc-petOff-R"] = nil
	Check("pet classes: opens the picker", Opened(), true)
	driver.attrs["fc-petChords"] = nil

	-- Forever's chord opens its own menu directly: the picker opens when that menu shows.
	local popupOpen = assert(loadstring('local message = "R"\nlocal self, control = ...\nlocal side = message\n' .. S.ClassPopupOpen))
	setfenv(popupOpen, setmetatable({}, { __index = ALLOWED }))
	local popup = NewFrame("popup")
	popup.shown = true
	function popup:IsShown() return self.shown end
	function popup:Hide() self.shown = false end
	driver.attrs["fc-flyout"] = ""
	driver.attrs["fc-classMenuOff"] = 0
	popupOpen(popup, driver)
	Check("chord: picker opens with Forever's menu", driver.attrs["fc-flyout"], 269)
	driver.attrs["fc-flyout"] = ""
	driver.attrs["fc-classMenuOff"] = 1
	popupOpen(popup, driver)
	Check("chord: Disabled stance menu opens nothing", driver.attrs["fc-flyout"], "")
	driver.attrs["fc-classMenuOff"] = 0
	driver.attrs["fc-petChords"] = 1
	driver.attrs["fc-petOff-R"] = 1
	popupOpen(popup, driver)
	Check("chord: Disabled pet menu closes Forever's", popup.shown, false)
	Check("chord: Disabled pet menu opens nothing", driver.attrs["fc-flyout"], "")
	driver.attrs["fc-petOff-R"] = nil
	driver.attrs["fc-petChords"] = nil
	driver.attrs["fc-classMenuOff"] = nil
	driver.attrs["fc-classFlyout-R"] = nil
	driver.attrs["fc-flyout"] = ""
	driver:RunAttribute("ApplyLayer")
	driver.attrs["fc-layer"] = layer
end

-- D-pad party selection: Off, In a raid and Always.
local function DpadMode(mode, inRaid)
	driver.attrs["fc-dpadParty"] = mode
	driver.attrs["fc-inRaid"] = inRaid
	driver:RunAttribute("UpdateTargetBindings")
	driver:RunAttribute("ApplyLayer")
	return driver.bindings.PADDLEFT, driver.bindings.PADDRIGHT
end
local function CheckDpad(name, mode, inRaid, left, right)
	local gotLeft, gotRight = DpadMode(mode, inRaid)
	Check(name .. ": left", gotLeft, left)
	Check(name .. ": right", gotRight, right)
end
CheckDpad("dpad off, in a raid", "off", 1, "BASE_PADDLEFT", "BASE_PADDRIGHT")
CheckDpad("dpad raid option, no raid", "raid", 0, "BASE_PADDLEFT", "BASE_PADDRIGHT")
CheckDpad("dpad raid option, in a raid", "raid", 1, "FRAME_LEFT", "FRAME_RIGHT")
CheckDpad("dpad always, no raid", "always", 0, "FRAME_LEFT", "FRAME_RIGHT")
CheckDpad("dpad always, in a raid", "always", 1, "FRAME_LEFT", "FRAME_RIGHT")
Check("dpad always: up moves over the frames", driver.bindings.PADDUP, "FRAME_UP")
Check("dpad always: down moves over the frames", driver.bindings.PADDDOWN, "FRAME_DOWN")
CheckDpad("dpad back off", "off", 0, "BASE_PADDLEFT", "BASE_PADDRIGHT")
Check("dpad back off: up is the party again", driver.bindings.PADDUP, "BASE_PADDUP")

-- D-pad left/right: take turns between enemy and friend tab targeting.
do
	local function NewTargetCycle(step)
		local button, fn = RunButton(S.TargetCyclePreClick, { ["fc-step"] = step })
		return function()
			fn(button, "LeftButton", true)
			return button.attrs.macrotext
		end
	end
	local nextTarget, prevTarget = NewTargetCycle(1), NewTargetCycle(-1)
	driver.attrs["fc-targetCycle"] = nil
	Check("target cycle: starts on enemies", nextTarget(), "/targetenemy")
	Check("target cycle: then friendlies", nextTarget(), "/targetfriend")
	Check("target cycle: back to enemies", nextTarget(), "/targetenemy")
	Check("target cycle: reverse takes the next turn", prevTarget(), "/targetfriend 1")
	Check("target cycle: reverse enemies", prevTarget(), "/targetenemy 1")
	driver.attrs["fc-dpadTarget"] = "enemy"
	Check("target enemies only: next", nextTarget(), "/targetenemy")
	Check("target enemies only: stays on enemies", nextTarget(), "/targetenemy")
	Check("target enemies only: previous", prevTarget(), "/targetenemy 1")
	driver.attrs["fc-dpadTarget"] = "friend"
	Check("target friendly only: next", nextTarget(), "/targetfriend")
	Check("target friendly only: stays on friendlies", nextTarget(), "/targetfriend")
	Check("target friendly only: previous", prevTarget(), "/targetfriend 1")
	driver.attrs["fc-dpadTarget"] = "both"
	driver.attrs["fc-targetCycle"] = nil
	Check("target both: turns again", nextTarget(), "/targetenemy")
	Check("target both: friend turn", nextTarget(), "/targetfriend")
	-- A separate choice in combat.
	driver.attrs["fc-dpadTargetCombat"] = "enemy"
	Check("target combat choice: unused out of combat", nextTarget(), "/targetenemy")
	unitsThatExist.combat = true
	Check("target combat choice: enemies in combat", nextTarget(), "/targetenemy")
	Check("target combat choice: stays on enemies", nextTarget(), "/targetenemy")
	driver.attrs["fc-dpadTargetCombat"] = "same"
	Check("target combat same: keeps both", nextTarget(), "/targetfriend")
	unitsThatExist.combat = nil
	driver.attrs["fc-dpadTargetCombat"] = nil
end

-- D-pad party selection: moving over the frames, two columns of three and two.
do
	local function AddFrame(index, unit, x, y)
		local frame = NewFrame("uf" .. index)
		frame.attrs.unit = unit
		frame.rect = { x, y, 90, 40 }
		driver.refs["uf" .. index] = frame
		unitsThatExist[unit] = true
		return frame
	end
	AddFrame(1, "raid1", 0, 100)
	AddFrame(2, "raid2", 0, 50)
	AddFrame(3, "raid3", 0, 0)
	AddFrame(4, "raid4", 100, 100)
	AddFrame(5, "raid5", 100, 50)
	AddFrame(6, "raid6", 200, 100).hidden = true
	AddFrame(7, "raid7", 300, 100)
	unitsThatExist.raid7 = nil
	driver.attrs["fc-ufCount"] = 7
	driver.attrs["fc-ufCursor"] = nil
	ClearSoft()
	local function Move(dx, dy)
		driver:RunAttribute("MoveFrameCursor", dx, dy)
		return driver.attrs["fc-soft"]
	end
	local UP, DOWN, LEFT, RIGHT = { 0, 1 }, { 0, -1 }, { -1, 0 }, { 1, 0 }
	local function Press(direction) return Move(direction[1], direction[2]) end
	Check("frames: first press is the top left", Press(DOWN), "raid1")
	Check("frames: down", Press(DOWN), "raid2")
	Check("frames: down again", Press(DOWN), "raid3")
	Check("frames: down wraps in the column", Press(DOWN), "raid1")
	Check("frames: up wraps in the column", Press(UP), "raid3")
	Check("frames: right with an empty row goes to the nearest", Press(RIGHT), "raid5")
	Check("frames: up", Press(UP), "raid4")
	Check("frames: left", Press(LEFT), "raid1")
	Check("frames: left wraps in the row, skipping hidden and missing", Press(LEFT), "raid4")
	Check("frames: right wraps in the row", Press(RIGHT), "raid1")
	ClearSoft()
	Check("frames: no soft target reselects the last frame", Press(DOWN), "raid1")
	driver.refs.uf1.hidden = true
	Check("frames: cursor frame gone starts at the top left", Press(DOWN), "raid2")
	driver.refs.uf1.hidden = nil
	driver.attrs["fc-ufCount"] = 0
	driver.attrs["fc-ufCursor"] = nil
	ClearSoft()
	for index = 1, 7 do
		unitsThatExist["raid" .. index] = nil
		driver.refs["uf" .. index] = nil
	end
	driver.attrs["fc-cycle-party"] = 0
	Check("frames: none on screen falls back to the party", Press(DOWN), "player")
	ClearSoft()
end

-- D-pad up/down with party frames on screen: the list follows the frames, pets after the members.
do
	local function AddFrame(index, unit, y)
		local frame = NewFrame("uf" .. index)
		frame.attrs.unit = unit
		frame.rect = { 0, y, 90, 40 }
		driver.refs["uf" .. index] = frame
		unitsThatExist[unit] = true
	end
	-- Sorted by role: party3 is drawn second. Two members have pets, drawn below everyone.
	AddFrame(1, "player", 300)
	AddFrame(2, "party3", 250)
	AddFrame(3, "party1", 200)
	AddFrame(4, "party2", 150)
	AddFrame(5, "partypet1", 100)
	AddFrame(6, "partypet3", 50)
	driver.attrs["fc-ufCount"] = 6
	driver.attrs["fc-ufCursor"] = nil
	driver.attrs["fc-cycleFrame"] = nil
	ClearSoft()
	local function Step(step)
		driver:RunAttribute("CycleGroup", step, 0)
		return driver.attrs["fc-soft"]
	end
	Check("party frames: starts at the top", Step(1), "player")
	Check("party frames: second drawn", Step(1), "party3")
	Check("party frames: third drawn", Step(1), "party1")
	Check("party frames: fourth drawn", Step(1), "party2")
	Check("party frames: then the pets", Step(1), "partypet1")
	Check("party frames: second pet", Step(1), "partypet3")
	Check("party frames: wraps to the top", Step(1), "player")
	Check("party frames: up wraps to the bottom", Step(-1), "partypet3")
	Check("party frames: up", Step(-1), "partypet1")
	ClearSoft()
	Check("party frames: no soft target starts at the top again", Step(1), "player")
	-- Skip pets: the pet frames are left out.
	driver.attrs["fc-skipPets"] = 1
	Check("skip pets: moves on", Step(1), "party3")
	Step(1); Step(1)
	Check("skip pets: after the last player wraps to the top", Step(1), "player")
	driver.attrs["fc-skipPets"] = nil
	ClearSoft()
	Check("party frames: pets back, top again", Step(1), "player")
	-- Skip yourself: the player's frame is left out while others are in the party.
	driver.attrs["fc-skipSelf"] = 1
	ClearSoft()
	Check("skip self: starts below the player", Step(1), "party3")
	Check("skip self: moves on", Step(1), "party1")
	ClearSoft()
	Check("skip self: up from nothing starts at the top, below the player", Step(-1), "party3")
	Check("skip self: up past the top wraps to the bottom, not to the player", Step(-1), "partypet3")
	unitsThatExist.party1 = nil
	ClearSoft()
	Check("skip self: alone, the player is kept", Step(1), "player")
	unitsThatExist.party1 = true
	driver.attrs["fc-skipSelf"] = nil
	ClearSoft()
	for index = 1, 6 do
		unitsThatExist[driver.refs["uf" .. index].attrs.unit] = nil
		driver.refs["uf" .. index] = nil
	end
	driver.attrs["fc-ufCount"] = 0
	-- Without frames, the unit list: skip yourself starts on party1.
	unitsThatExist.party1, unitsThatExist.party2 = true, true
	driver.attrs["fc-skipSelf"] = 1
	driver.attrs["fc-cycle-party"] = nil
	ClearSoft()
	Check("skip self list: starts on party1", Step(1), "party1")
	Check("skip self list: moves on", Step(1), "party2")
	Check("skip self list: wraps past the player", Step(1), "party1")
	unitsThatExist.pet = true
	driver.attrs["fc-skipSelf"], driver.attrs["fc-skipPets"] = nil, 1
	driver.attrs["fc-cycle-party"] = nil
	ClearSoft()
	Check("skip pets list: player", Step(1), "player")
	Check("skip pets list: past the pet", Step(1), "party1")
	unitsThatExist.pet, driver.attrs["fc-skipPets"] = nil, nil
	driver.attrs["fc-skipSelf"] = nil
	unitsThatExist.party1, unitsThatExist.party2 = nil, nil
	driver.attrs["fc-cycle-party"] = nil
	ClearSoft()
	driver.attrs["fc-ufCursor"] = nil
	driver.attrs["fc-cycleFrame"] = nil
	ClearSoft()
end

-- Party targeting on Hard: party selection goes to the pressed button's real target.
do
	driver.attrs["fc-partyTargeting"] = "hard"
	ClearSoft()
	unitsThatExist.target = true -- the pressed button targets a friend; the game is not simulated
	local function AddFrame(index, unit, x, y)
		local frame = NewFrame("uf" .. index)
		frame.attrs.unit = unit
		frame.rect = { x, y, 90, 40 }
		driver.refs["uf" .. index] = frame
		unitsThatExist[unit] = true
	end
	AddFrame(1, "raid1", 0, 100)
	AddFrame(2, "raid2", 0, 50)
	driver.attrs["fc-ufCount"] = 2
	driver.attrs["fc-ufCursor"] = nil
	local move, moveFn = RunButton(S.FrameMovePreClick, { ["fc-dx"] = 0, ["fc-dy"] = -1 })
	local function Move()
		moveFn(move, "LeftButton", true)
		return move.attrs.unit
	end
	Check("party targeting hard: first press targets the top left", Move(), "raid1")
	Check("party targeting hard: no soft target", driver.attrs["fc-soft"], "")
	Check("party targeting hard: every press moves", Move(), "raid2")
	Check("party targeting hard: wraps", Move(), "raid1")
	Check("party targeting hard: pick is spent", driver.attrs["fc-realPick"], nil)
	-- D-pad up/down after the frames were rebuilt in another order: steps on from the last player.
	do
		local cycle, cycleFn = RunButton(S.CyclePreClick, { ["fc-step"] = 1, ["fc-raidOnly"] = 1 })
		unitsThatExist.raid1 = true -- in a raid
		driver.attrs["fc-cycleFrame"], driver.attrs["fc-cycleUnit"] = nil, nil
		cycleFn(cycle, "LeftButton", true)
		Check("cycle hard: first press, top frame", cycle.attrs.unit, "raid1")
		cycleFn(cycle, "LeftButton", true)
		Check("cycle hard: next", cycle.attrs.unit, "raid2")
		AddFrame(3, "raid3", 0, 0)
		driver.attrs["fc-ufCount"] = 3
		driver.attrs["fc-cycleFrame"] = nil -- the frame list was rebuilt
		cycleFn(cycle, "LeftButton", true)
		Check("cycle hard: rebuilt frames resume after the last player", cycle.attrs.unit, "raid3")
		driver.attrs["fc-cycleUnit"] = "raid1" -- targeted another way, out of combat
		cycleFn(cycle, "LeftButton", true)
		Check("cycle hard: steps on from the synced target", cycle.attrs.unit, "raid2")
		-- An enemy or no target in between: the first press goes back to raid2, then it moves on.
		unitsThatExist.target = "enemy"
		cycleFn(cycle, "LeftButton", true)
		Check("cycle hard: after an enemy, back to the last member", cycle.attrs.unit, "raid2")
		unitsThatExist.target = true
		cycleFn(cycle, "LeftButton", true)
		Check("cycle hard: then moves on", cycle.attrs.unit, "raid3")
		unitsThatExist.target = nil
		cycleFn(cycle, "LeftButton", true)
		Check("cycle hard: no target, back to the last member", cycle.attrs.unit, "raid3")
		-- raid3 is mind controlled while targeted: hostile, so the press moves on instead of
		-- going back to raid3 every time.
		unitsThatExist.target, unitsThatExist.raid3 = "enemy", "enemy"
		cycleFn(cycle, "LeftButton", true)
		Check("cycle hard: a mind controlled member is stepped past", cycle.attrs.unit, "raid1")
		unitsThatExist.raid3 = true
		unitsThatExist.target = true
		driver.attrs["fc-partyTargeting"] = "soft"
		Check("cycle soft: no return step", driver:RunAttribute("ReturnToGroupUnit"), false)
		driver.attrs["fc-partyTargeting"] = "hard"
		driver.refs.uf3, unitsThatExist.raid3 = nil, nil
		driver.attrs["fc-ufCount"] = 2
		driver.attrs["fc-cycleUnit"], driver.attrs["fc-cycleFrame"] = nil, nil
		driver.attrs["fc-ufCursor"] = 2
	end
	unitsThatExist.raid2 = nil
	Check("party targeting hard: one frame targets it again", Move(), "raid1")
	unitsThatExist.raid1 = nil
	driver.refs.uf1, driver.refs.uf2 = nil, nil
	driver.attrs["fc-ufCount"] = 0
	driver.attrs["fc-ufCursor"] = nil
	driver.attrs["fc-cycleFrame"] = nil -- cleared with the frame list, as in the addon

	driver.attrs["fc-cycle-party"] = nil
	unitsThatExist.party1 = true
	local cycle, cycleFn = RunButton(S.CyclePreClick, { ["fc-step"] = 1, ["fc-raidOnly"] = 0 })
	local function Cycle()
		cycleFn(cycle, "LeftButton", true)
		return cycle.attrs.unit
	end
	Check("party targeting hard: list starts on the player", Cycle(), "player")
	Check("party targeting hard: list moves on", Cycle(), "party1")
	Check("party targeting hard: list leaves the soft target alone", driver.attrs["fc-soft"], "")

	local l1 = NewFrame("GamepadXIVL1")
	l1.refs.driver = driver
	l1.attrs["fc-ready"] = 0
	local l1Fn = assert(loadstring("local self, button, down = ...\n" .. S.L1Click))
	setfenv(l1Fn, setmetatable({}, { __index = ALLOWED }))
	driver.attrs["fc-cycle-party"], driver.attrs["fc-cycleUnit"] = nil, nil
	driver.attrs["fc-l1Party"] = 1
	l1Fn(l1, "LeftButton", true)
	Check("party targeting hard: double tap L1 targets", l1.attrs.unit, "player")
	l1Fn(l1, "LeftButton", false)
	Check("party targeting hard: L1 release targets nothing", l1.attrs.unit, nil)
	unitsThatExist.party1, unitsThatExist.target = nil, nil
	driver.attrs["fc-partyTargeting"] = "soft"
	driver.attrs["fc-cycle-party"], driver.attrs["fc-cycleUnit"] = nil, nil

	local softMove, softFn = RunButton(S.CyclePreClick, { ["fc-step"] = 1, ["fc-raidOnly"] = 0 })
	softFn(softMove, "LeftButton", true)
	Check("party targeting soft: soft target set", driver.attrs["fc-soft"], "player")
	Check("party targeting soft: button targets nothing", softMove.attrs.unit, nil)
	ClearSoft()
end

-- Death popups: face buttons press the popup's buttons, without touching other buttons or layers.
do
	local base1, base2, base3 = driver.bindings.PAD1, driver.bindings.PAD2, driver.bindings.PAD3
	driver.attrs["popup-PAD1"] = "StaticPopup1Button1"
	driver.attrs["popup-PAD4"] = "StaticPopup1Button4"
	driver:RunAttribute("ApplyLayer")
	Check("death popup: A presses the first button", driver.bindings.PAD1, "CLICK StaticPopup1Button1:LeftButton")
	Check("death popup: Y presses the fourth button", driver.bindings.PAD4, "CLICK StaticPopup1Button4:LeftButton")
	Check("death popup: B without a button unchanged", driver.bindings.PAD2, base2)
	Check("death popup: X without a button unchanged", driver.bindings.PAD3, base3)
	L2.press()
	Check("death popup: L2 still casts", driver.bindings.PAD1 ~= "CLICK StaticPopup1Button1:LeftButton", true)
	L2.release()
	Wait(L2, 3)
	driver.attrs["popup-PAD1"] = nil
	driver.attrs["popup-PAD4"] = nil
	driver:RunAttribute("ApplyLayer")
	Check("death popup gone: A back", driver.bindings.PAD1, base1)
end

-- Moving forward, then L1: auto-run instead of the L1 layer.
do
	local stick, stickFn = RunButton(S.StickUpClick)
	stickFn(stick, "LeftButton", true)
	Check("stick forward: L1 starts auto-run", driver.bindings.PADLSHOULDER, "TOGGLEAUTORUN")
	stickFn(stick, "LeftButton", false)
	Check("stick back: L1 is its layer again", driver.bindings.PADLSHOULDER, "CLICK GamepadXIVL1:LeftButton")
	stickFn(stick, "LeftButton", true)
	L2.press()
	Check("stick forward + L2: L1 keeps the L2 chord", driver.bindings.PADLSHOULDER ~= "TOGGLEAUTORUN", true)
	Check("stick forward + L2: stick still tracked", driver.bindings.PADLSTICKUP, "CLICK GamepadXIVStickUp:LeftButton")
	stickFn(stick, "LeftButton", false)
	L2.release()
	Wait(L2, 3)
	Check("after L2: L1 is its layer", driver.bindings.PADLSHOULDER, "CLICK GamepadXIVL1:LeftButton")
end

-- L1 + R3 and R1 + L3 open Forever's class menus; Circle only closes an open one.
do
	local baseL3, baseR3 = driver.bindings.PADLSTICK, driver.bindings.PADRSTICK
	local leftClass, rightClass = NewFrame("LeftClassAction"), NewFrame("RightClassAction")
	local popup = NewFrame("GamepadPetActionFlyout")
	popup.hidden = true
	driver.refs.classMenuL, driver.refs.classMenuR, driver.refs.classPopup1 = leftClass, rightClass, popup
	driver.attrs["classMenu-L"], driver.attrs["classMenu-R"] = "LeftClassAction", "RightClassAction"
	driver.attrs["classPopup-count"] = 1
	driver.attrs["fc-l1r3"], driver.attrs["fc-l1r3-menu"] = "CLICK LeftClassAction:LeftButton", "L"
	driver.attrs["fc-r1l3"], driver.attrs["fc-r1l3-menu"] = "CLICK RightClassAction:LeftButton", "R"
	local function InLayer(layer)
		driver.attrs["fc-layer"] = layer
		driver:RunAttribute("ApplyLayer")
	end
	InLayer("L1")
	Check("class menu: L1 + R3 opens the left menu", driver.bindings.PADRSTICK, "CLICK LeftClassAction:LeftButton")
	Check("class menu: L1 + L3 keeps L3's action", driver.bindings.PADLSTICK, baseL3)
	InLayer("SET")
	Check("class menu: R1 + L3 opens the right menu", driver.bindings.PADLSTICK, "CLICK RightClassAction:LeftButton")
	InLayer("BASE")
	Check("class menu: L3 alone keeps its action", driver.bindings.PADLSTICK, baseL3)
	Check("class menu: R3 alone keeps its action", driver.bindings.PADRSTICK, baseR3)
	rightClass.hidden = true
	leftClass.hidden = true
	InLayer("SET")
	Check("class menu: no right menu, R1 + L3 keeps L3's action", driver.bindings.PADLSTICK, baseL3)
	InLayer("L1")
	Check("class menu: no left menu, L1 + R3 keeps R3's action", driver.bindings.PADRSTICK, baseR3)
	rightClass.hidden, leftClass.hidden = nil, nil
	driver.attrs["fc-l1r3"], driver.attrs["fc-l1r3-menu"] = "SCREENSHOT", nil
	InLayer("L1")
	Check("L1 + R3 set to another action", driver.bindings.PADRSTICK, "SCREENSHOT")
	driver.attrs["fc-r1l3"], driver.attrs["fc-r1l3-menu"] = "CLICK LeftClassAction:LeftButton", "L"
	InLayer("SET")
	Check("R1 + L3 set to the left menu", driver.bindings.PADLSTICK, "CLICK LeftClassAction:LeftButton")
	InLayer("BASE")
	local circle = driver.bindings.PAD2
	popup.hidden = nil
	InLayer("BASE")
	Check("class menu open: Circle only closes it", driver.bindings.PAD2, "NONE")
	popup.hidden = true
	InLayer("BASE")
	Check("class menu closed: Circle back", driver.bindings.PAD2, circle)
	driver.refs.classMenuL, driver.refs.classMenuR, driver.refs.classPopup1 = nil, nil, nil
	driver.attrs["classMenu-L"], driver.attrs["classMenu-R"], driver.attrs["classPopup-count"] = nil, nil, nil
	driver.attrs["fc-l1r3"], driver.attrs["fc-l1r3-menu"], driver.attrs["fc-r1l3"], driver.attrs["fc-r1l3-menu"] = nil, nil, nil, nil
	InLayer("BASE")
end

-- L1 + left stick forward does what is picked; the moving-forward shortcut is only for auto-run.
do
	driver.attrs["fc-layer"] = "L1"
	driver.attrs["fc-l1StickUp"] = "SCREENSHOT"
	driver:RunAttribute("ApplyLayer")
	Check("L1 + stick forward: picked action", driver.bindings.PADLSTICKUP, "SCREENSHOT")
	driver.attrs["fc-layer"] = "BASE"
	driver.attrs["fc-stickUp"] = 1
	driver:RunAttribute("ApplyLayer")
	Check("moving forward, other action: L1 is its layer", driver.bindings.PADLSHOULDER, "CLICK GamepadXIVL1:LeftButton")
	driver.attrs["fc-l1StickUp"] = "TOGGLEAUTORUN"
	driver:RunAttribute("ApplyLayer")
	Check("moving forward, auto-run: L1 starts auto-run", driver.bindings.PADLSHOULDER, "TOGGLEAUTORUN")
	driver.attrs["fc-stickUp"] = 0
	driver:RunAttribute("ApplyLayer")
end

-- L1 + R1 does what is picked; unset, it is the sheathe that dismounts or descends.
do
	driver.attrs["fc-layer"] = "L1"
	driver:RunAttribute("ApplyLayer")
	Check("L1 + R1 default: sheathe", driver.bindings.PADRSHOULDER, "TOGGLESHEATH")
	driver.attrs["fc-l1r1"] = "TOGGLEWORLDMAP"
	driver:RunAttribute("ApplyLayer")
	Check("L1 + R1 picked: world map", driver.bindings.PADRSHOULDER, "TOGGLEWORLDMAP")
	driver.attrs["fc-l1r1"] = nil
	driver.attrs["fc-layer"] = "BASE"
	driver:RunAttribute("ApplyLayer")
end

-- The addon's ring: R1 + R3 opens it, and while open it takes A, B, the D-pad, L1 and R1.
do
	local ringKeys = {
		PAD1 = "GamepadXIVRingpick", PAD2 = "GamepadXIVRingclose", PADDLEFT = "GamepadXIVRingprev",
		PADDRIGHT = "GamepadXIVRingnext", PADLSHOULDER = "GamepadXIVRingprev", PADRSHOULDER = "GamepadXIVRingnext",
		PADDUP = "GamepadXIVRingemotes", PADRSTICK = "GamepadXIVRingclose",
	}
	for key, name in pairs(ringKeys) do
		driver.attrs["ringKey-" .. key] = name
	end
	driver.attrs["ringBind-PADDDOWN"] = "SITORSTAND"
	driver.attrs["fc-ring"] = 0
	driver.attrs["fc-r1r3"] = "CLICK GamepadXIVRingToggle:LeftButton"
	driver.attrs["fc-layer"] = "SET"
	driver:RunAttribute("ApplyLayer")
	Check("ring: R1 + R3 opens it", driver.bindings.PADRSTICK, "CLICK GamepadXIVRingToggle:LeftButton")
	local toggle, toggleFn = RunButton(S.RingToggleClick)
	toggleFn(toggle, "LeftButton", true)
	Check("ring open: state", driver.attrs["fc-ring"], 1)
	Check("ring open: told", driver.calls.OnRing[1], "open")
	Check("ring open from R1: back to the base layer", driver.attrs["fc-layer"], "BASE")
	Check("ring open: A uses", driver.bindings.PAD1, "CLICK GamepadXIVRingpick:LeftButton")
	Check("ring open: B closes", driver.bindings.PAD2, "CLICK GamepadXIVRingclose:LeftButton")
	Check("ring open: D-pad right pages", driver.bindings.PADDRIGHT, "CLICK GamepadXIVRingnext:LeftButton")
	Check("ring open: L1 pages back", driver.bindings.PADLSHOULDER, "CLICK GamepadXIVRingprev:LeftButton")
	Check("ring open: R1 pages on", driver.bindings.PADRSHOULDER, "CLICK GamepadXIVRingnext:LeftButton")
	Check("ring open: D-pad up shows emotes", driver.bindings.PADDUP, "CLICK GamepadXIVRingemotes:LeftButton")
	Check("ring open: D-pad down sits", driver.bindings.PADDDOWN, "SITORSTAND")
	Check("ring open: R3 closes", driver.bindings.PADRSTICK, "CLICK GamepadXIVRingclose:LeftButton")
	-- The R1 release after opening must not leave the ring.
	local r1, r1Fn = RunButton(S.R1Click)
	r1Fn(r1, "LeftButton", false)
	Check("ring open: R1 release keeps the base layer", driver.attrs["fc-layer"], "BASE")
	Check("ring open: R1 release keeps the ring", driver.bindings.PADRSHOULDER, "CLICK GamepadXIVRingnext:LeftButton")

	local pick, pickFn = RunButton(S.RingPickPre)
	pick.attrs.type = "click"
	Check("ring pick: key up does nothing", pickFn(pick, "LeftButton", false), false)
	Check("ring pick: still open", driver.attrs["fc-ring"], 1)
	-- The Toy Box keeps the ring open out of combat, and not in combat.
	pick.attrs["fc-keep"] = 1
	local _, keepMessage = pickFn(pick, "LeftButton", true)
	Check("ring pick: toy box message", keepMessage, "pick")
	Check("ring pick: toy box keeps the ring open", driver.attrs["fc-ring"], 1)
	unitsThatExist.combat = true
	local newButton, message = pickFn(pick, "LeftButton", true)
	unitsThatExist.combat = nil
	Check("ring pick in combat: no secure click", pick.attrs.type, nil)
	Check("ring pick: message", message, "pick")
	Check("ring pick: same button", newButton, nil)
	Check("ring pick: closed", driver.attrs["fc-ring"], 0)
	Check("ring pick: A is back", driver.bindings.PAD1 ~= "CLICK GamepadXIVRingpick:LeftButton", true)
	Check("ring closed: R1 is the set layer again", driver.bindings.PADRSHOULDER, "CLICK GamepadXIVR1:LeftButton")
	Check("ring closed: D-pad down is back", driver.bindings.PADDDOWN ~= "SITORSTAND", true)
	Check("ring closed: R3 is back", driver.bindings.PADRSTICK ~= "CLICK GamepadXIVRingclose:LeftButton", true)

	-- Letting go of the right stick uses the entry, when that setting is on. Each direction has its
	-- own release button; what is held is kept on the driver.
	local releases = {}
	for _, dir in ipairs({ "Up", "Down", "Left", "Right" }) do
		local button, fn = RunButton(S.RingReleasePre, { ["fc-dir"] = dir })
		releases[dir] = function(down) return fn(button, "LeftButton", down) end
	end
	driver.attrs["fc-ringRelease"] = 0
	local toggle2, toggle2Fn = RunButton(S.RingToggleClick)
	toggle2Fn(toggle2, "LeftButton", true)
	Check("release off: stick directions still kept for combat", driver.bindings.PADRSTICKUP, "CLICK GamepadXIVRingreleaseUp:LeftButton")
	releases.Up(true)
	Check("release off: letting go does nothing", releases.Up(false), false)
	Check("release off: ring stays open", driver.attrs["fc-ring"], 1)

	-- In combat A reads the held directions and the page, and uses what the ring set up beforehand.
	driver.attrs["fc-ringStartPage"], driver.attrs["fc-ringPages"] = 2, 3
	toggle2Fn(toggle2, "LeftButton", false)
	toggle2Fn(toggle2, "LeftButton", true) -- closes
	toggle2Fn(toggle2, "LeftButton", true) -- opens again
	Check("combat: opens on the start page", driver.attrs["fc-ringPage"], 2)
	local nextButton, nextFn = RunButton(S.RingKeyClick, { ["fc-ringAction"] = "next" })
	local prevButton, prevFn = RunButton(S.RingKeyClick, { ["fc-ringAction"] = "prev" })
	local emoteButton, emoteFn = RunButton(S.RingKeyClick, { ["fc-ringAction"] = "emotes" })
	nextFn(nextButton, "LeftButton", true)
	Check("combat: next page", driver.attrs["fc-ringPage"], 3)
	nextFn(nextButton, "LeftButton", true)
	Check("combat: next page wraps", driver.attrs["fc-ringPage"], 1)
	prevFn(prevButton, "LeftButton", true)
	prevFn(prevButton, "LeftButton", true)
	Check("combat: previous page", driver.attrs["fc-ringPage"], 2)
	local combatPick, combatPickFn = RunButton(S.RingPickPre)
	combatPick.attrs["p2s2-type"] = "macro"
	combatPick.attrs["p2s2-macrotext"] = "/click CharacterMicroButton"
	combatPick.attrs["p2s3-type"] = "spell"
	combatPick.attrs["p2s3-spell"] = "Sprint"
	combatPick.attrs["fc-keep"] = 1
	unitsThatExist.combat = true
	releases.Up(true)
	releases.Right(true)
	local _, combatMessage = combatPickFn(combatPick, "LeftButton", true)
	Check("combat: up and right is segment 2", combatPick.attrs.type, "macro")
	Check("combat: its macro", combatPick.attrs.macrotext, "/click CharacterMicroButton")
	Check("combat: told", combatMessage, "pick")
	Check("combat: ring closed", driver.attrs["fc-ring"], 0)
	Check("combat: letting go after does nothing", releases.Right(false), false)
	releases.Up(false)
	toggle2Fn(toggle2, "LeftButton", true)
	releases.Up(true)
	combatPickFn(combatPick, "LeftButton", true)
	Check("combat: up is segment 3", combatPick.attrs.type, "spell")
	Check("combat: its spell", combatPick.attrs.spell, "Sprint")
	Check("combat: macro text cleared", combatPick.attrs.macrotext, nil)
	toggle2Fn(toggle2, "LeftButton", true)
	combatPickFn(combatPick, "LeftButton", true)
	Check("combat: directions reset on open, nothing used", combatPick.attrs.type, nil)
	toggle2Fn(toggle2, "LeftButton", true)
	emoteFn(emoteButton, "LeftButton", true)
	releases.Up(true)
	combatPickFn(combatPick, "LeftButton", true)
	Check("combat: the emotes use nothing secure", combatPick.attrs.type, nil)
	releases.Up(false)
	toggle2Fn(toggle2, "LeftButton", true)
	releases.Down(true)
	releases.Left(true)
	combatPickFn(combatPick, "LeftButton", true)
	Check("combat: an empty segment uses nothing", combatPick.attrs.type, nil)
	releases.Down(false)
	releases.Left(false)
	unitsThatExist.combat = nil
	combatPick.attrs["fc-keep"] = nil
	driver.attrs["fc-ringStartPage"], driver.attrs["fc-ringPages"] = nil, nil
	toggle2Fn(toggle2, "LeftButton", true)
	toggle2Fn(toggle2, "LeftButton", true)
	driver.attrs["fc-ringRelease"] = 1
	driver.attrs["fc-held-Up"] = 1 -- left from an earlier ring
	toggle2Fn(toggle2, "LeftButton", true)
	Check("release on: ring open", driver.attrs["fc-ring"], 1)
	Check("release on: directions reset on open", driver.attrs["fc-held-Up"], 0)
	Check("release on: stick up has its own button", driver.bindings.PADRSTICKUP, "CLICK GamepadXIVRingreleaseUp:LeftButton")
	Check("release on: stick left has its own button", driver.bindings.PADRSTICKLEFT, "CLICK GamepadXIVRingreleaseLeft:LeftButton")
	-- The Game Menu highlighted: A is the game's own key binding, but not in combat.
	driver.attrs["fc-ringPickBinding"] = "TOGGLEGAMEMENU"
	driver:RunAttribute("ApplyLayer")
	Check("game menu: A is its key binding", driver.bindings.PAD1, "TOGGLEGAMEMENU")
	unitsThatExist.combat = true
	driver:RunAttribute("ApplyLayer")
	Check("game menu in combat: A picks as usual", driver.bindings.PAD1, "CLICK GamepadXIVRingpick:LeftButton")
	unitsThatExist.combat = nil
	driver.attrs["fc-ringPickBinding"] = nil
	driver:RunAttribute("ApplyLayer")
	Check("game menu gone: A picks again", driver.bindings.PAD1, "CLICK GamepadXIVRingpick:LeftButton")
	Check("release: a lone release is ignored", releases.Up(false), false)
	Check("release: still open", driver.attrs["fc-ring"], 1)
	Check("release: up pressed", releases.Up(true), false)
	Check("release: up pressed twice (doubled event)", releases.Up(true), false)
	Check("release: right pressed (moving round)", releases.Right(true), false)
	Check("release: up let go, right still held", releases.Up(false), false)
	Check("release: still open while held", driver.attrs["fc-ring"], 1)
	local _, releaseMessage = releases.Right(false)
	Check("release: stick back in the middle uses the entry", releaseMessage, "pick")
	Check("release: ring closed", driver.attrs["fc-ring"], 0)
	Check("release: stick directions handed back", driver.bindings.PADRSTICKUP, nil)
	-- In combat letting go can't tell the segment: the ring stays open for A.
	toggle2Fn(toggle2, "LeftButton", true)
	unitsThatExist.combat = true
	releases.Up(true)
	releases.Right(true)
	releases.Up(false)
	Check("release in combat: letting go does nothing", releases.Right(false), false)
	Check("release in combat: ring stays open", driver.attrs["fc-ring"], 1)
	unitsThatExist.combat = nil
	toggle2Fn(toggle2, "LeftButton", true)
	driver.attrs["fc-ringRelease"] = 0
	local post = assert(loadstring("local self, message, button, down = ...\n" .. S.RingPickPost))
	setfenv(post, setmetatable({}, { __index = ALLOWED }))
	driver.calls.OnRing = nil
	post(pick, "pick", "LeftButton", true)
	Check("ring pick: told", driver.calls.OnRing[1], "pick")
	for key in pairs(ringKeys) do
		driver.attrs["ringKey-" .. key] = nil
	end
	driver.attrs["ringBind-PADDDOWN"] = nil
	driver.attrs["fc-ring"], driver.attrs["fc-r1r3"] = nil, nil
	driver:RunAttribute("ApplyLayer")
end

-- R1 tap: swaps the bottom and top rows between two pairs of sets.
do
	driver.attrs["SwapTapSets"] = S.SwapTapSets
	driver.attrs["fc-formset-0"] = 1
	driver.attrs["fc-side-WL"], driver.attrs["fc-side-WR"] = 3, 4
	driver.attrs["fc-tapA-bottom"], driver.attrs["fc-tapA-top"] = 1, 5
	driver.attrs["fc-tapB-bottom"], driver.attrs["fc-tapB-top"] = 2, 6
	driver.attrs["fc-tapTop"] = 1
	local tapR1, tapFn = RunButton(S.R1Click)
	-- R1 runs the trigger clock: the state driver writes fc-ready back to 1 on each tick.
	local attrFn = assert(loadstring("local self, name, value = ...\n" .. S.TriggerAttribute))
	setfenv(attrFn, setmetatable({}, { __index = ALLOWED }))
	tapR1.attrs["fc-ready"] = 1
	tapR1.onAttribute = function(key, value) attrFn(tapR1, key, value) end
	local function R1Tick(ticks)
		for _ = 1, ticks do
			if tapR1.attrs["fc-ready"] ~= 1 then
				tapR1:SetAttribute("fc-ready", 1)
			end
		end
	end
	local function Tap() tapFn(tapR1, "LeftButton", true); tapFn(tapR1, "LeftButton", false); R1Tick(3) end

	driver.attrs["fc-r1Tap"] = 0
	Tap()
	Check("tap off: set unchanged", driver.attrs["fc-formset-0"], 1)

	driver.attrs["fc-r1Tap"] = 1
	Tap()
	Check("tap: bottom row to pair B", driver.attrs["fc-formset-0"], 2)
	Check("tap: top row to set 6 left", driver.attrs["fc-side-WL"], 11)
	Check("tap: top row to set 6 right", driver.attrs["fc-side-WR"], 12)
	Check("tap: top row saved", driver.calls.OnTapSwap and driver.calls.OnTapSwap[2], 11)
	Check("tap: back to the base layer", Layer(), "BASE")
	Tap()
	Check("tap again: pair A", driver.attrs["fc-formset-0"], 1)
	Check("tap again: top row set 5", driver.attrs["fc-side-WL"], 9)
	Check("no L2 + R2 sets chosen: combos unchanged", driver.attrs["fc-side-LR"], 5)

	-- Each pair can bring its own L2 + R2 / R2 + L2 set.
	driver.attrs["fc-tapA-combo"], driver.attrs["fc-tapB-combo"] = 5, 7
	Tap()
	Check("tap: L2 + R2 to pair B's set 7 left", driver.attrs["fc-side-LR"], 13)
	Check("tap: R2 + L2 to pair B's set 7 right", driver.attrs["fc-side-RL"], 14)
	Check("tap: combos saved", driver.calls.OnTapCombo and driver.calls.OnTapCombo[1], 13)
	Tap()
	Check("tap again: L2 + R2 to pair A's set 5", driver.attrs["fc-side-LR"], 9)
	Check("tap again: R2 + L2 to pair A's set 5", driver.attrs["fc-side-RL"], 10)
	driver.attrs["fc-tapA-combo"], driver.attrs["fc-tapB-combo"] = 0, 0

	-- A slow release (R1 held to look at the sets) changes nothing.
	tapFn(tapR1, "LeftButton", true)
	R1Tick(1)
	tapFn(tapR1, "LeftButton", false)
	Check("release after 1 tick: still a tap", driver.attrs["fc-formset-0"], 2)
	R1Tick(3)
	tapFn(tapR1, "LeftButton", true)
	R1Tick(2)
	tapFn(tapR1, "LeftButton", false)
	Check("release after 2 ticks: no swap", driver.attrs["fc-formset-0"], 2)
	R1Tick(3)
	Tap()
	Check("quick tap after: pair A", driver.attrs["fc-formset-0"], 1)

	-- R1 + a set button is a set pick, not a tap.
	tapFn(tapR1, "LeftButton", true)
	local pickButton, pickFn = RunButton(S.SetClick, { ["fc-setIndex"] = 3 })
	pickFn(pickButton, "LeftButton", true)
	tapFn(tapR1, "LeftButton", false)
	Check("R1 + set: picked, no swap", driver.attrs["fc-formset-0"], 3)

	-- R1 + L2 goes through the chord button, which marks it.
	tapFn(tapR1, "LeftButton", true)
	Check("tap on: R1 + L2 is the chord button", driver.bindings.PADLTRIGGER, "CLICK GamepadXIVR1ChordL2:LeftButton")
	local chord, chordFn = RunButton(S.R1ChordPre)
	chordFn(chord, "LeftButton", true)
	tapFn(tapR1, "LeftButton", false)
	Check("R1 + L2: no swap", driver.attrs["fc-formset-0"], 3)

	-- R1 + R3 opens the ring with its own button, which marks the press.
	driver.attrs["fc-r1r3"] = "CLICK GamepadXIVRingToggle:LeftButton"
	tapFn(tapR1, "LeftButton", true)
	Check("tap on: R1 + R3 is the ring itself", driver.bindings.PADRSTICK, "CLICK GamepadXIVRingToggle:LeftButton")
	driver.attrs["fc-ring"] = 1
	driver:RunAttribute("ApplyLayer")
	driver.attrs["fc-ring"] = 0
	tapFn(tapR1, "LeftButton", false)
	Check("R1 + R3: no swap", driver.attrs["fc-formset-0"], 3)
	driver.attrs["fc-r1r3"] = nil

	-- R1 + R2 changes the layer: no tap.
	tapFn(tapR1, "LeftButton", true)
	R2.press()
	R2.release()
	Wait(R2, 3)
	tapFn(tapR1, "LeftButton", false)
	Check("R1 + R2: no swap", driver.attrs["fc-formset-0"], 3)

	-- Top row option off: only the bottom row changes.
	driver.attrs["fc-tapTop"] = 0
	driver.calls.OnTapSwap = nil
	Tap()
	Check("top off: bottom row to pair A", driver.attrs["fc-formset-0"], 1)
	Check("top off: top row kept", driver.attrs["fc-side-WL"], 9)
	Check("top off: nothing saved", driver.calls.OnTapSwap, nil)

	-- In a form (a druid's bear on set 7), a tap goes to pair B and the next one back to the form's
	-- own set, never to pair A's bottom row.
	driver.attrs["fc-tapTop"] = 1
	local formStateFn = assert(loadstring("local self, stateid, newstate = ...\n" .. S.OnStateForm))
	setfenv(formStateFn, setmetatable({}, { __index = ALLOWED }))
	driver.attrs["fc-formset-3"] = 7
	formStateFn(driver, "fcform", 3)
	Check("form tap: bear shows set 7", driver.attrs["fc-formset-3"], 7)
	Tap()
	Check("form tap: to pair B", driver.attrs["fc-formset-3"], 2)
	Check("form tap: own set kept aside", driver.attrs["fc-formhome-3"], 7)
	Check("form tap: top row to pair B", driver.attrs["fc-side-WL"], 11)
	Tap()
	Check("form tap again: back to the bear set", driver.attrs["fc-formset-3"], 7)
	Check("form tap again: nothing kept aside", driver.attrs["fc-formhome-3"], nil)
	Check("form tap again: top row pair A", driver.attrs["fc-side-WL"], 9)
	Tap()
	Tap()
	Check("form tap twice more: still the bear set", driver.attrs["fc-formset-3"], 7)
	Check("form tap: caster set untouched", driver.attrs["fc-formset-0"], 1)

	-- Leaving the form while on pair B gives it its own set back for next time.
	Tap()
	formStateFn(driver, "fcform", 0)
	Check("form left on pair B: bear set restored", driver.attrs["fc-formset-3"], 7)
	Check("form left on pair B: top row pair A", driver.attrs["fc-side-WL"], 9)
	formStateFn(driver, "fcform", 3)
	Check("form back: bear set", driver.attrs["fc-formset-3"], 7)

	-- A set picked by hand while on pair B becomes the form's own set.
	Tap()
	tapFn(tapR1, "LeftButton", true)
	local formPick, formPickFn = RunButton(S.SetClick, { ["fc-setIndex"] = 6 })
	formPickFn(formPick, "LeftButton", true)
	tapFn(tapR1, "LeftButton", false)
	R1Tick(3)
	Check("form pick: new own set", driver.attrs["fc-formset-3"], 6)
	Check("form pick: nothing kept aside", driver.attrs["fc-formhome-3"], nil)
	Tap()
	Tap()
	Check("form pick then taps: back to the picked set", driver.attrs["fc-formset-3"], 6)
	formStateFn(driver, "fcform", 0)

	driver.attrs["fc-r1Tap"] = 0
	driver.attrs["fc-formset-0"] = 1
	driver.attrs["fc-side-WL"], driver.attrs["fc-side-WR"] = 3, 4
	driver:RunAttribute("ApplyLayer")
	Check("tap off: R1 + L2 tab targets again", driver.bindings.PADLTRIGGER, "CLICK GamepadXIVL2:LeftButton")
end

-- The tutorial takes the face buttons (and the D-pad while its chapter list is open) in the base
-- layer only, and never in combat.
do
	driver.attrs["tutorial-PAD1"] = "GamepadXIVTutorialNext"
	driver.attrs["tutorial-PAD2"] = "GamepadXIVTutorialBack"
	driver.attrs["tutorial-PAD4"] = "GamepadXIVTutorialClose"
	driver.attrs["fc-tutorial"] = 1
	driver:RunAttribute("ApplyLayer")
	Check("tutorial: A is next", driver.bindings.PAD1, "CLICK GamepadXIVTutorialNext:LeftButton")
	Check("tutorial: B is back", driver.bindings.PAD2, "CLICK GamepadXIVTutorialBack:LeftButton")
	Check("tutorial: Y closes", driver.bindings.PAD4, "CLICK GamepadXIVTutorialClose:LeftButton")
	driver.attrs["tutorial-PAD3"] = "GamepadXIVTutorialChapters"
	driver:RunAttribute("ApplyLayer")
	Check("tutorial: X opens the chapters", driver.bindings.PAD3, "CLICK GamepadXIVTutorialChapters:LeftButton")
	local dpadUp = driver.bindings.PADDUP
	Check("tutorial, list closed: D-pad up keeps its action", dpadUp ~= "CLICK GamepadXIVTutorialUp:LeftButton", true)
	driver.attrs["tutorial-PADDUP"] = "GamepadXIVTutorialUp"
	driver.attrs["tutorial-PADDDOWN"] = "GamepadXIVTutorialDown"
	driver:RunAttribute("ApplyLayer")
	Check("tutorial, list open: D-pad up moves up", driver.bindings.PADDUP, "CLICK GamepadXIVTutorialUp:LeftButton")
	Check("tutorial, list open: D-pad down moves down", driver.bindings.PADDDOWN, "CLICK GamepadXIVTutorialDown:LeftButton")
	driver.attrs["tutorial-PADDUP"], driver.attrs["tutorial-PADDDOWN"] = nil, nil
	driver:RunAttribute("ApplyLayer")
	Check("tutorial, list closed again: D-pad up is back", driver.bindings.PADDUP, dpadUp)
	R2.press()
	Check("tutorial + R2 held: A casts", driver.bindings.PAD1, "CLICK GamepadXIVCastR8:LeftButton")
	R2.release()
	Wait(R2, 3)
	Check("tutorial after R2: A is next again", driver.bindings.PAD1, "CLICK GamepadXIVTutorialNext:LeftButton")
	unitsThatExist.combat = true
	driver:RunAttribute("ApplyLayer")
	Check("tutorial in combat: A interacts", driver.bindings.PAD1, "BASE_PAD1")
	unitsThatExist.combat = nil
	driver.attrs["fc-tutorial"] = 0
	driver:RunAttribute("ApplyLayer")
	Check("tutorial off: A interacts", driver.bindings.PAD1, "BASE_PAD1")
	Check("tutorial off: Y has its action", driver.bindings.PAD4, "BASE_PAD4")
end

-- Holding the D-pad on party selection, with Party targeting on Soft, keeps stepping on the hold clock.
do
	driver.attrs["fc-partyTargeting"] = "soft"
	driver.attrs["fc-layer"] = "BASE"
	driver.attrs["fc-tutorial"] = 0
	ClearSoft()
	for _, unit in ipairs({ "pet", "partypet1", "partypet2", "raid1", "raid2", "raid3", "target" }) do
		unitsThatExist[unit] = nil
	end
	unitsThatExist.player, unitsThatExist.party1, unitsThatExist.party2 = true, true, true
	driver.attrs["fc-skipSelf"], driver.attrs["fc-skipPets"] = nil, nil
	driver.attrs["fc-ufCount"], driver.attrs["fc-ufCursor"] = 0, nil
	driver.attrs["fc-cycle-party"], driver.attrs["fc-cycleUnit"], driver.attrs["fc-cycleFrame"] = nil, nil, nil
	local savedBase = driver.attrs["base-PADDDOWN"]
	driver.attrs["base-PADDDOWN"] = "CLICK GamepadXIVPartyNext:LeftButton"
	driver:RunAttribute("ApplyLayer")
	Check("hold: D-pad down on party selection", driver.bindings.PADDDOWN, "CLICK GamepadXIVPartyNext:LeftButton")
	local cycle, cycleFn = RunButton(S.CyclePreClick, { ["fc-step"] = 1, ["fc-raidOnly"] = 0 })
	cycle.name = "GamepadXIVPartyNext"
	local function Press() cycleFn(cycle, "LeftButton", true) end
	local function Release() cycleFn(cycle, "LeftButton", false) end
	local function Tick(n)
		for _ = 1, n or 1 do
			holdTicker.tick()
		end
		return driver.attrs["fc-soft"]
	end

	Press()
	Release()
	Check("hold: a tap selects once", Tick(3), "player")
	Check("hold: the release never targets", cycle.attrs.unit, nil)

	Press()
	Check("hold: the press steps", driver.attrs["fc-soft"], "party1")
	Check("hold: the first tick waits", Tick(), "party1")
	Check("hold: the second tick waits", Tick(), "party1")
	Check("hold: then a step per tick", Tick(), "party2")
	Check("hold: and on, wrapping", Tick(), "player")
	Check("hold: the bindings stay", driver.bindings.PADDDOWN, "CLICK GamepadXIVPartyNext:LeftButton")
	Release()
	Check("hold: the release stops it", Tick(3), "player")
	Check("hold: the clock rests", holdTicker.attrs["fc-tick"], 1)

	-- The release went elsewhere: a trigger was pressed mid-hold.
	Press()
	Tick(3)
	driver.attrs["fc-layer"] = "R"
	local before = driver.attrs["fc-soft"]
	Check("hold: another layer stops it", Tick(3), before)
	Check("hold: ended", driver.attrs["fc-holdKind"], nil)
	driver.attrs["fc-layer"] = "BASE"
	Release()

	-- The key now does something else (party selection turned to the frames, say).
	Press()
	Tick(1)
	driver.attrs["base-PADDDOWN"] = "FRAME_DOWN"
	before = driver.attrs["fc-soft"]
	Check("hold: the key rebound stops it", Tick(3), before)
	driver.attrs["base-PADDDOWN"] = "CLICK GamepadXIVPartyNext:LeftButton"
	Release()

	-- An ability or Circle spent the soft target.
	Press()
	Tick(1)
	ClearSoft()
	Check("hold: a spent soft target stops it", Tick(3), "")

	-- A release that never came at all.
	Press()
	Tick(59)
	before = driver.attrs["fc-soft"]
	Tick(1)
	Check("hold: steps up to the limit", driver.attrs["fc-soft"] ~= before, true)
	before = driver.attrs["fc-soft"]
	Check("hold: ends after the limit", Tick(5), before)
	Check("hold: limit ended it", driver.attrs["fc-holdKind"], nil)
	Release()

	-- Party targeting on Hard: each step is the real target, which only a press can change.
	ClearSoft()
	driver.attrs["fc-partyTargeting"] = "hard"
	driver.attrs["fc-cycle-party"], driver.attrs["fc-cycleUnit"] = nil, nil
	Press()
	Check("hold hard: the press targets", cycle.attrs.unit, "player")
	Check("hold hard: no hold", driver.attrs["fc-holdKind"], nil)
	Check("hold hard: the clock rests", holdTicker.attrs["fc-tick"], 1)
	Release()
	Check("hold hard: the release targets nothing", cycle.attrs.unit, nil)
	driver.attrs["fc-partyTargeting"] = "soft"

	-- The frames on screen: holding a direction keeps moving over them.
	local function AddFrame(index, unit, x, y)
		local frame = NewFrame("uf" .. index)
		frame.attrs.unit = unit
		frame.rect = { x, y, 90, 40 }
		driver.refs["uf" .. index] = frame
		unitsThatExist[unit] = true
	end
	AddFrame(1, "player", 0, 100)
	AddFrame(2, "party1", 0, 50)
	AddFrame(3, "party2", 0, 0)
	driver.attrs["fc-ufCount"], driver.attrs["fc-ufCursor"] = 3, nil
	driver.attrs["base-PADDDOWN"] = "CLICK GamepadXIVFrameDown:LeftButton"
	ClearSoft()
	local move, moveFn = RunButton(S.FrameMovePreClick, { ["fc-dx"] = 0, ["fc-dy"] = -1 })
	move.name = "GamepadXIVFrameDown"
	moveFn(move, "LeftButton", true)
	Check("hold frames: the press picks the top", driver.attrs["fc-soft"], "player")
	Check("hold frames: waits two ticks", Tick(2), "player")
	Check("hold frames: moves down", Tick(), "party1")
	Check("hold frames: and down", Tick(), "party2")
	moveFn(move, "LeftButton", false)
	Check("hold frames: the release stops it", Tick(3), "party2")
	-- A release from another button doesn't end this hold.
	moveFn(move, "LeftButton", true)
	Tick(2)
	cycleFn(cycle, "LeftButton", false)
	Check("hold frames: another button's release leaves it", Tick(), "party1")
	moveFn(move, "LeftButton", false)

	ClearSoft()
	driver.refs.uf1, driver.refs.uf2, driver.refs.uf3 = nil, nil, nil
	driver.attrs["fc-ufCount"], driver.attrs["fc-ufCursor"], driver.attrs["fc-cycleFrame"] = 0, nil, nil
	driver.attrs["base-PADDDOWN"] = savedBase
	driver:RunAttribute("ApplyLayer")
end

print(failures == 0 and "ALL PASSED" or (failures .. " FAILED"))
os.exit(failures == 0 and 0 or 1)
