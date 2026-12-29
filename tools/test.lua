-- Runs the addon against a stand-in for the client:  lua tools/test.lua   (from the PaperDoll folder)
local CLASS_IDS = { WARRIOR = 1, PALADIN = 2, HUNTER = 3, ROGUE = 4, PRIEST = 5, SHAMAN = 7, MAGE = 8, WARLOCK = 9, DRUID = 11 }
local failures, checks = 0, 0
local function check(what, got, want)
	checks = checks + 1
	if got ~= want then failures = failures + 1; print(("FAIL %s: got %s, want %s"):format(what, tostring(got), tostring(want))) end
end

-- Any frame: methods do nothing unless set, children spring up on demand.
local function Frame()
	local shown, f = false, { scripts = {}, calls = {} }
	function f:Show() shown = true end
	function f:Hide() shown = false end
	function f:SetShown(on) shown = on and true or false end
	function f:IsShown() return shown end
	function f:SetScript(k, fn) self.scripts[k] = fn end
	function f:SetTexture(t) self.texture = t end
	function f:SetText(t) self.text = t end
	function f:SetFormattedText(t, ...) self.text = t:format(...) end
	function f:SetTextColor(r, g, b, a) assert(type(r) == "number" and (a == nil or type(a) == "number")) end
	function f:GetHeight() return 38 end
	function f:GetStringHeight() return 24 end
	function f:Layout() end
	function f:GetFrameLevel() return 5 end
	function f:SetAlpha(a) self.alpha = a end
	function f:IsMouseOver() return self.over end
	function f:MarkDirty() end
	function f:SetDataProvider(d) self.data = d end
	function f:ForEachFrame() end
	function f:SetCustomOnMouseUpHandler(fn) self.click = fn end
	function f:SetChecked(on) self.checked = on end
	function f:SetTitle(t) self.title = t end
	function f:SetupMenu(fn) self.menu = fn; fn(self, { CreateRadio = function(_, name, sel, set, data) sel(data) end }) end
	return setmetatable(f, { __index = function(t, k)
		if type(k) == "string" and k:match("^[A-Z]") and not k:match("^[SGRCIFP][a-z]+[A-Z]%w*$") or k == "Icon" or k == "SpecDropdown" or k == "ScrollBox" or k == "ScrollBar" or k == "Sources" or k == "IconSlot" or k == "StateIcon" or k == "Source" or k == "RightPaneHost" or k == "StoneBg" or k == "ItemButton" then
			local child = Frame(); rawset(t, k, child); return child
		end
		return function() end
	end })
end

local function Load(class, side, points, level)
	local gear, bags, ns = {}, {}, {}
	local env = setmetatable({}, { __index = _G }); env._G = env
	local created = {}
	env.UnitClass = function() return class, class, CLASS_IDS[class] end
	env.UnitFactionGroup = function() return side end
	env.UnitLevel = function() return level or 60 end
	env.CreateFrame = function(kind, name, parent) local f = Frame(); if kind == "PlayerModel" then f.npcID = false; f.SetCreature = function(_, id) f.asked = id end; f.ClearModel = function() f.asked = nil end; f.GetDisplayInfo = function() return rawget(f, "display") or 0 end end; f.GetParent = function() return parent end; table.insert(created, f); if name then env[name] = f end return f end
	env.C_SpecializationInfo = { GetSpecializationInfo = function(i) return i, "n", "d", 1, "r", 1, points[i] end, GetSpecialization = function() return 1 end }
	env.GetInventoryItemLink = function(_, slot) return gear[slot] and "|Hitem:" .. gear[slot] .. "|h[x]|h" end
	env.C_Item = {
		GetItemCount = function(id) for _, l in pairs(gear) do if tonumber(tostring(l):match("^%d+")) == id then return 1 end end return bags[id] or 0 end,
		IsEquippedItem = function(id) for _, l in pairs(gear) do if tonumber(tostring(l):match("^%d+")) == id then return true end end return false end,
		GetItemInfo = function() end, GetItemIconByID = function() return 1 end, GetItemInfoInstant = function() return 1, "", "", "INVTYPE_HEAD" end,
		GetItemQualityColor = function() return 1, 1, 1, "ffffffff" end,
	}
	env.INVTYPE_HEAD, env.INVTYPE_NECK = "Head", "NECK"
	env.GetInventoryItemTexture = function(_, slot) return gear[slot] and "worn" .. slot end
	for _, n in ipairs({ "HEAD", "NECK", "SHOULDER", "CHEST", "LEGS", "FEET", "WRIST", "HANDS", "BACK", "MAINHAND", "SECONDARYHAND", "RANGED" }) do env[n .. "SLOT"] = n end
	env.bit = { band = function(a, b) return a & b end, lshift = function(a, b) return a << b end }
	env.strsplit = function(sep, text) local out = {}; for part in (text .. sep):gmatch("(.-)%" .. sep) do table.insert(out, part) end return table.unpack(out) end
	env.CopyTable = function(t) local c = {}; for k, v in pairs(t) do c[k] = v end return c end
	local color = { WrapTextInColorCode = function(_, t) return t end, GetRGB = function() return 0, 1, 0 end }
	for _, n in ipairs({ "GREEN", "YELLOW", "GRAY", "NORMAL", "HIGHLIGHT" }) do env[n .. "_FONT_COLOR"] = color end
	env.CreateAtlasMarkup = function() return "*" end
	env.Enum = { TooltipDataType = { Item = 0 } }
	env.TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) env.tooltipCall = fn end }
	env.EventUtil = { ContinueAfterAllEvents = function(fn, event) assert(event == "PLAYER_ENTERING_WORLD"); fn() end }
	env.GameTooltip = { lines = {}, AddDoubleLine = function(t, a, b) table.insert(t.lines, a .. " | " .. b) end }
	env.TooltipUtil = { GetDisplayedItem = function() return "x", env.shownLink end }
	env.hooksecurefunc = function(t, k, fn) local old = t[k]; t[k] = function(...) old(...); fn(...) end end
	env.CreateScrollBoxListLinearView = function() return Frame() end
	env.CreateDataProvider = function(t) return t end
	env.ScrollUtil = { InitScrollBoxListWithScrollBar = function() end }
	env.ScrollBoxConstants, env.TextureKitConstants, env.SOUNDKIT = {}, {}, {}
	env.PlaySound, env.SetPortraitTexture, env.IsModifiedClick = function() end, function() end, function() return false end
	env.Mixin = function(t, m) for k, v in pairs(m) do t[k] = v end return t end
	env.RED_FONT_COLOR = { WrapTextInColorCode = function(_, t) return "<red>" .. t end }
	env.Constants = { CurrencyConsts = { HONOR_CURRENCY_ID = 1792 } }
	env.C_CurrencyInfo = { GetCurrencyInfo = function() return { name = "Honor", quantity = 3000, iconFileID = 5 } end }
	env.C_MajorFactions = { GetMajorFactionProgressionInfo = function() return { renownLevel = 12 } end }
	env.GetMoney = function() return 100000 end; env.GetMoneyString = function(c) return c .. "c" end
	env.C_Reputation = { GetFactionDataByID = function(id) assert(id == 510 or id == 509 or id > 0); return { reaction = 6 } end }
	env.Enum.PvPRanks = { Rank_1 = 5 }; env.PVP_RANK_NUMBER = "Rank %d"
	env.GetText = function(key) return key end; env.UnitSex = function() return 2 end; env.BreakUpLargeNumbers = tostring
	env.SetPortraitTextureFromCreatureDisplayID = function(t, id) t.texture = "face" .. id end
	env.C_Timer = { After = function(_, fn) fn() end }
	env.CHARACTERFRAME_SUBFRAMES = { "PaperDollFrame", "SkillsFrame" }
	env.PaperDollFrame, env.SkillsFrame, env.CharacterFrame = Frame(), Frame(), Frame()
	local cf = env.CharacterFrame
	cf.ModeTabs = Frame(); cf.ModeTabs.Tabs = { Frame(), Frame() }; cf.ModeTabs.Tabs[1]:Show()
	cf.IsRightPaneCollapsed = function() return cf.collapsed end
	cf.ShowSubFrame = function(_, name) for _, n in ipairs(env.CHARACTERFRAME_SUBFRAMES) do env[n]:SetShown(n == name) end end
	cf.UpdateTabLayout, cf.RefreshDisplay, cf.RefreshRightPane, cf.UpdateTitle, cf.UpdatePortrait = function() end, function() cf.ModeTabs.Tabs[1].checked = true end, function() end, function() end, function() end
	for _, file in ipairs({ "Data/Specs", "Data/Sets", "Data/Sources", "Data/Items", "Data/Enchants", "Code/Core", "Code/Score", "Code/Tooltip", "Code/Panel" }) do
		assert(loadfile(file .. ".lua", "t", env))("PaperDoll", ns)
	end
	local panel = Frame()
	for k, v in pairs(env.PaperDollGearFrameMixin) do panel[k] = v end
	for k, v in pairs(env.PaperDollGearDetailMixin) do panel.Detail[k] = v end
	panel.selected = false
	panel.Detail:OnLoad(); panel:OnLoad()
	return ns, gear, bags, env, panel
end

-- A Horde combat rogue in pre-raid gear.
local ns, gear, bags, env, panel = Load("ROGUE", "Horde", { 15, 31, 5 })
local spec = ns.GetSpec()
check("spec from talents", spec.name, "Combat")
gear[1], gear[3], gear[16], gear[17], gear[11], gear[12] = 226829, 226826, 22384, 871, 19325, 272408
gear[13], gear[14] = 11815, 22321
check("raid list beats pre-raid", ns.Judge(278488, spec), "up")
check("worn", ns.Judge(226829, spec), "worn")
check("cloth caster hat is no upgrade", ns.Judge(284065, spec), "down")
check("priest set hat says nothing", ns.Judge(226947, spec), nil)
check("plate says nothing", ns.Judge(226989, spec), nil)
check("weaker old shoulders", ns.Judge(16708, spec), "down")
check("raid weapon", ns.Judge(17068, spec), "up")
check("two-handers are not for rogues", ns.Judge(647, spec), nil)
check("other class's set", ns.Judge(280937, spec), nil)
check("empty slot", ns.Judge(280872, spec), "up")
check("unknown item", ns.Judge(1, spec), nil)
check("raid ring over pre-raid ring", ns.Judge(278945, spec), "up")

-- Suffixes: the same green with and without agility.
local function first(pred) for id in pairs(ns.Items) do if pred(id, ns.Items[id]) then return id end end end
local green = first(function(_, t) return t:match("^10:2:::::0?:%d+|[^|]*|$") and (tonumber(t:match("^10:2:::::0?:(%d+)")) or 0) > 15 end)
if green then
	gear[8] = nil
	local agi = first(function() return false end)
	for id, s in pairs(ns.Suffixes) do if s:match("^1=%d+$") then agi = id end end
	check("no suffix, no verdict", ns.Judge("item:" .. green .. "::::::::::::", spec), nil)
	if agi then check("suffix counts", ns.Judge("item:" .. green .. "::::::" .. agi .. "::60:::::", spec), "up") end
end

-- Tooltip
env.shownLink = "|Hitem:278488::::|h"
env.tooltipCall(env.GameTooltip, { id = 278488 })
print("tooltip:"); for _, l in ipairs(env.GameTooltip.lines) do print("   " .. l) end

-- The tab
env.PaperDollFrame:Show()
env.PaperDollGearCharacterTab.click(nil, "LeftButton", true)
panel:Update()
check("panel open", panel:IsShown(), true); check("character pane away", env.PaperDollFrame:IsShown(), false)
check("own tab lit", env.PaperDollGearCharacterTab.checked, true); check("title", env.CharacterFrame.title, "Paper Doll")
env.CharacterFrame:RefreshDisplay(); check("Blizzard's tab stays dark", env.CharacterFrame.ModeTabs.Tabs[1].checked, false)
print("list:"); for _, r in ipairs(panel.ScrollBox.data) do if r.kind ~= "item" then print("   ", r.kind, r.name, r.owned and r.owned .. "/" .. r.total or "") end end
env.CharacterFrame:ShowSubFrame("SkillsFrame"); env.CharacterFrame:RefreshDisplay()
check("panel gives way", panel:IsShown(), false); check("own tab dark", env.PaperDollGearCharacterTab.checked, false)

-- Enchants: the right one on a piece counts, another or none does not.
do
	local keep = gear[1]
	gear[1] = keep .. ":1508:0:0"; gear[16] = "22384:803"; gear[8] = nil
	panel.expanded.enchants = true; panel:Show(); panel:Update()
	local found = {}
	for _, r in ipairs(panel.ScrollBox.data) do
		if r.key == "enchants" then check("enchants done", r.owned, 1); check("enchants in all", r.total, 10) end
		if r.enchant then
			found[r.slot] = r
			local row = Frame(); for k, v in pairs(env.PaperDollGearItemMixin) do row[k] = v end
			row.Highlight = { Frame(), Frame(), Frame() }
			row:Init(r); print("   ", row.Name.text, "|", row.Source.text, "|", r.owned)
			panel:Select(r)
			row:RefreshHighlight(); check("selected row", row.Highlight[3].alpha, 0.2)
			panel.selected = { key = "other" }; row.over = true; row:RefreshHighlight(); check("hovered row", row.Highlight[3].alpha, 0.1)
			row.over = false; row:RefreshHighlight(); check("plain row", row.Highlight[3].alpha, 0)
		end
	end
	check("head done", found[1].owned, true); check("other weapon enchant", found[16].owned, false); check("bare feet", found[8].owned, false)
	local top = panel.Detail.rows[1]
	panel:Select({ kind = "item", key = 11815, itemID = 11815 })
	check("boss asked for", top.Face.asked, 9019); check("skull until then", top.Icon.texture:match("Skull"), "Skull")
	top.Face.scripts.OnModelLoaded(top.Face); check("skull stays without a display", top.Icon.texture:match("Skull"), "Skull")
	top.Face.display = 77; top.Face.scripts.OnModelLoaded(top.Face); check("face replaces skull", top.Icon.texture, "face77")
	panel:Update(); check("face stays", top.Icon.texture, "face77")
	panel:Select(found[16])
	check("no face for a craft", rawget(top.Face, "asked"), nil); check("its icon is back", top.Icon.texture:match("Engraving"), "Engraving")
	panel:Select({ kind = "item", key = 11815, itemID = 11815 }); check("known face at once", top.Icon.texture, "face77")
	panel:Select(found[1]); panel:Update(); check("selection stays", panel.selected.key, "enchant1")
	check("detail", panel.Detail.Slot.text, "HEAD, +8 Agility")
	gear[1] = keep; panel:Hide()
end

-- PvP gear: the rare set above the epic one, and what each piece takes.
do
	local sub, _, subBags, _, subPanel = Load("ROGUE", "Horde", { 5, 15, 31 })
	local at, own = {}, {}
	for i, set in ipairs(sub.GetSets(sub.GetSpec())) do at[set.name] = i; own[set.name] = set.items end
	check("rare set right below the epic", at["Champion's Vestments"], at["Warlord's Vestments"] + 1)
	check("eight pieces", #own["Champion's Vestments"], 8); check("eight epic pieces", #own["Warlord's Vestments"], 8)
	local function Rows(itemID)
		subPanel:Select({ kind = "item", key = itemID, itemID = itemID, owned = sub.IsOwned(itemID) })
		local out = {}; for _, row in ipairs(subPanel.Detail.rows) do if row:IsShown() then table.insert(out, (row.Label.text:gsub("\n", "/"))) end end
		return table.concat(out, "; ")
	end
	check("rare helm", Rows(272474), "Lady Palanseer/Orgrimmar; <red>9000 Honor; <red>15 Alterac Valley Mark of Honor")
	check("vendor's face", subPanel.Detail.rows[1].Face.npcID, 12792)
	check("epic helm", Rows(272526), "<red>Premier Shadowhide Headguard; <red>Rank 13/PVP_RANK_17_0; <red>Premier Emboldened Head Seal/Lady Palanseer, Orgrimmar; 2650 Honor")
	check("no face for an item", rawget(subPanel.Detail.rows[1].Face, "npcID"), nil)
	check("rare bracers", Rows(272465), "Lady Palanseer/Orgrimmar; <red>4500 Honor; <red>10 Warsong Gulch Mark of Honor")
	check("epic belt", Rows(272522), "<red>Premier Shadowhide Girdle; Rank 8/PVP_RANK_12_0; <red>Premier Emboldened Belt Seal/Lady Palanseer, Orgrimmar; 1500 Honor")
	check("honored girdle", Rows(20190), "The Defilers/Honored; Rutherford Twing/Arathi Highlands; 71800c")
	check("exalted shoulders", Rows(20194), "<red>The Defilers/Exalted; Rutherford Twing/Arathi Highlands; <red>160600c")
	subBags[20560] = 15
	check("enough marks", Rows(272474):match("[^;]*$"), " 15 Alterac Valley Mark of Honor")
	subBags[272526] = 1
	check("upgraded piece counts", sub.IsOwned(272474), true)
	check("nothing red once owned", Rows(272474):find("red"), nil)
end

-- Picking a spec, then going back to the talents' one.
ns.SetSpec(ns.ClassSpecs[1]); check("picked", ns.GetSpec().name, "Assassination"); check("saved", env.PaperDollGearCharDB.spec, "Assassination")
check("no swords for mutilate", ns.Judge(278218, ns.GetSpec()), "down")
ns.SetSpec(ns.ClassSpecs[2]); check("back to talents", env.PaperDollGearCharDB.spec, nil)

-- Every spec on both sides: the panel draws, every listed item can be worn and has a source.
for class in pairs(CLASS_IDS) do
	for _, side in ipairs({ "Alliance", "Horde" }) do
		local ns, gear, _, env, panel = Load(class, side, { 0, 0, 0 })
		for _, spec in ipairs(ns.ClassSpecs) do
			ns.SetSpec(spec); panel:Show(); panel:Update()
			local sets = ns.GetSets(spec)
			local slots = {}
			for _, pair in ipairs(spec.enchants) do
				checks = checks + 1
				local e = ns.Enchants[pair[2]]
				if not e or slots[pair[1]] or #e == 0 or not (e.item or e.spell) then failures = failures + 1; print("FAIL enchant", class, spec.name, pair[1]) end
				slots[pair[1]] = true
			end
			if #spec.enchants < 8 then failures = failures + 1; print("FAIL few enchants", class, spec.name) end
			local names = {}
			for _, s in ipairs(sets) do table.insert(names, s.name) end
			if side == "Horde" then print(("%-8s %-14s %d sets: %s"):format(class, spec.name, #sets, table.concat(names, ", "))) end
			for _, list in ipairs({ "raid", "preraid" }) do
				for _, id in ipairs(spec[list]) do
					id = ns.OwnSideItem(id)
					local label = ("%s %s %s %s %s"):format(side, class, spec.name, list, ns.Sources[id] and ns.Sources[id].name or id)
					local verdict = ns.Judge(id, spec)
					checks = checks + 1
					-- Random-suffix items have no verdict until the suffix is known.
					local rolled = (ns.Items[id] or ""):match("^[^|]*:([1-9]%d*)|")
					if verdict ~= "up" and not (verdict == nil and rolled) then failures = failures + 1; print("FAIL " .. label .. ": " .. tostring(verdict)) end
					local reachable = false
					for _, s in ipairs(ns.Sources[id] or {}) do reachable = reachable or s[4] == 0 or s[4] == ns.Side() end
					checks = checks + 1
					if not reachable then failures = failures + 1; print("FAIL " .. label .. ": no source for this side") end
				end
			end
		end
	end
end
print(("%d checks, %d failed"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
