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
	function f:SetEnabled(on) self.enabled = on end
	function f:SetNormalAtlas(a) self.atlas = a end
	function f:GetText() return self.text end
	function f:SetFormattedText(t, ...) self.text = t:format(...) end
	function f:SetTextColor(r, g, b, a) assert(type(r) == "number" and (a == nil or type(a) == "number")) end
	function f:GetHeight() return 38 end
	function f:GetStringHeight() return 24 end
	function f:Layout() end
	function f:GetFrameLevel() return 5 end
	function f:SetAlpha(a) self.alpha = a end
	function f:CreateTexture() return Frame() end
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
	local created = {}; env.created = created
	env.UnitClass = function() return class, class, CLASS_IDS[class] end
	env.UnitFactionGroup = function() return side end
	env.UnitLevel = function() return level or 60 end
	env.C_Texture = { GetAtlasInfo = function() return { width = 6, height = 24 } end }
	env.CreateFrame = function(kind, name, parent, template) local f = Frame(); if kind == "PlayerModel" then f.npcID = false; f.SetCreature = function(_, id) f.asked = id end; f.ClearModel = function() f.asked = nil end; f.GetDisplayInfo = function() return rawget(f, "display") or 0 end end; f.GetParent = function() return parent end; table.insert(created, f); if name then env[name] = f end return f end
	env.C_SpecializationInfo = { GetActiveSpecGroup = function() return 2 end, GetCombatConfigIDForSpecGroup = function(group) return group == 2 and env.config or nil end }
	env.config = 70
	-- The client hands the trees over in no particular order.
	env.C_Traits = {
		GetConfigInfo = function(id) return id == 70 and { treeIDs = { 9 } } or nil end,
		GetGroupDisplayInfoByTreeID = function() return { { groupID = 33, orderIndex = 2 }, { groupID = 31, orderIndex = 0 }, { groupID = 32, orderIndex = 1 } } end,
		GetGroupCurrencyInfo = function(_, ids) local out = {}; for i, id in ipairs(ids) do out[#ids - i + 1] = { traitNodeGroupID = id, currencyInfos = { { spent = points[id - 30] } } } end return out end,
	}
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
	env.GameTooltip = { lines = {}, SetOwner = function() end, SetItemByID = function() end, Show = function() end, Hide = function() end, AddDoubleLine = function(t, a, b) table.insert(t.lines, a .. " | " .. b) end }
	env.TooltipUtil = { GetDisplayedItem = function() return "x", env.shownLink end }
	env.hooksecurefunc = function(t, k, fn) local old = t[k]; t[k] = function(...) old(...); fn(...) end end
	env.CreateScrollBoxListLinearView = function() return Frame() end
	env.CreateDataProvider = function(t) return t end
	env.CreateScrollBoxLinearView = function() return Frame() end
	env.ScrollUtil = { InitScrollBoxListWithScrollBar = function() end, InitScrollBoxWithScrollBar = function() end }
	env.ScrollBoxConstants, env.TextureKitConstants, env.SOUNDKIT = { UpdateImmediately = true }, {}, {}
	env.PlaySound, env.SetPortraitTexture, env.IsModifiedClick = function() end, function() end, function() return false end
	env.Mixin = function(t, m) for k, v in pairs(m) do t[k] = v end return t end
	env.RED_FONT_COLOR = { WrapTextInColorCode = function(_, t) return "<red>" .. t end }
	env.Constants = { CurrencyConsts = { HONOR_CURRENCY_ID = 1792 } }
	env.C_CurrencyInfo = { GetCurrencyInfo = function(id) return id == 3469 and { name = "Tarnished Undermine Real", quantity = 80, iconFileID = 6 } or { name = "Honor", quantity = 3000, iconFileID = 5 } end }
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
	panel.selected = false; panel.Detail.entry = false; panel.Detail.Star.OnEnter = function() end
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
local green = first(function(_, t) return t:match("^10:2:::::0?:%d+:|[^|]*|$") and (tonumber(t:match("^10:2:::::0?:(%d+)")) or 0) > 15 end)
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
			row:OnLoad(); check("parts of the highlight", #row.Highlight, 7)
			row:Init(r); print("   ", row.Name.text, "|", row.Source.text, "|", r.owned)
			panel:Select(r)
			row:RefreshHighlight(); check("selected row", row.Highlight[3].alpha, 0.2)
			panel.selected = { key = "other" }; row.over = true; row:RefreshHighlight(); check("hovered row", row.Highlight[3].alpha, 0.1)
			row.over = false; row:RefreshHighlight(); check("plain row", row.Highlight[3].alpha, 0)
		end
	end
	check("head done", found[1].owned, true); check("other weapon enchant", found[16].owned, false); check("bare feet", found[8].owned, false)
	local top = panel.Detail.rows[1]
	panel:Select({ kind = "item", key = 11815, itemID = 11815, spec = spec })
	check("boss asked for", top.Face.asked, 9019); check("skull until then", top.Icon.texture:match("Skull"), "Skull")
	top.Face.scripts.OnModelLoaded(top.Face); check("skull stays without a display", top.Icon.texture:match("Skull"), "Skull")
	top.Face.display = 77; top.Face.scripts.OnModelLoaded(top.Face); check("face replaces skull", top.Icon.texture, "face77")
	panel:Update(); check("face stays", top.Icon.texture, "face77")
	panel:Select(found[16])
	check("no face for a craft", rawget(top.Face, "asked"), nil); check("its icon is back", top.Icon.texture:match("Engraving"), "Engraving")
	panel:Select({ kind = "item", key = 11815, itemID = 11815, spec = spec }); check("known face at once", top.Icon.texture, "face77")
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
		subPanel:Select({ kind = "item", key = itemID, itemID = itemID, spec = sub.GetSpec(), owned = sub.IsOwned(itemID) })
		local out = {}; for _, row in ipairs(subPanel.Detail.rows) do if row:IsShown() then table.insert(out, (row.Label.text:gsub("\n", "/"))) end end
		return table.concat(out, "; ")
	end
	check("rare helm", Rows(272474), "Lady Palanseer/Orgrimmar; <red>9000 Honor; <red>15 Alterac Valley Mark of Honor")
	check("vendor's face", subPanel.Detail.rows[1].Face.npcID, 12792)
	check("epic helm", Rows(272526), "<red>Premier Shadowhide Headguard/Lady Palanseer, Orgrimmar; <red>Rank 13/PVP_RANK_17_0; <red>Premier Emboldened Head Seal/Lady Palanseer, Orgrimmar; 2650 Honor")
	check("no face for an item", rawget(subPanel.Detail.rows[1].Face, "npcID"), nil)
	check("rare bracers", Rows(272465), "Lady Palanseer/Orgrimmar; <red>4500 Honor; <red>10 Warsong Gulch Mark of Honor")
	check("epic belt", Rows(272522), "<red>Premier Shadowhide Girdle/Lady Palanseer, Orgrimmar; Rank 8/PVP_RANK_12_0; <red>Premier Emboldened Belt Seal/Lady Palanseer, Orgrimmar; 1500 Honor")
	check("honored girdle", Rows(20190), "The Defilers/Honored; Rutherford Twing/Arathi Highlands; 71800c")
	check("exalted shoulders", Rows(20194), "<red>The Defilers/Exalted; Rutherford Twing/Arathi Highlands; <red>160600c")
	check("exalted ring", Rows(19325), "<red>Frostwolf Clan/Exalted; Grunnda Wolfheart/Alterac Valley; Jekyll Flandring/Alterac Mountains; <red>755600c")
	check("signet", Rows(272408), "Pix Xizzix/Stranglethorn Vale; 75 Tarnished Undermine Real"); check("currency icon", subPanel.Detail.rows[2].Icon.texture, 6)
	check("belt out of reach", Rows(272395), "Pix Xizzix/Stranglethorn Vale; <red>100 Tarnished Undermine Real")
	check("dungeon cap", Rows(226829), "Quest: Saving the Best for Last/Mokvar, Orgrimmar/Part 4 of 4; <red>Shadowcraft Cap/Darkmaster Gandling, Scholomance")
	check("quest giver's face", subPanel.Detail.rows[1].Face.npcID, 230317)
	check("dungeon bracers", Rows(226830):match("^[^;]+; <red>Shadowcraft Bracers"), "Quest: An Earnest Proposition/Mokvar, Orgrimmar/Part 1 of 4; <red>Shadowcraft Bracers"); check("their fee", Rows(226830):match("[^ ]+$"), "<red>200000c")
	check("insignia", Rows(274444), "Brave Stonehide/Orgrimmar; Rank 2/PVP_RANK_6_0; <red>5250 Honor; 15000c")
	-- A piece to hand in opens its own page; a seal only has a tooltip.
	subPanel:Update(); Rows(226829); local need = subPanel.Detail.rows[2]; subPanel.Detail.rows[1].scripts.OnMouseUp(); check("a quest opens nothing", subPanel.selected.itemID, 226829)
	need.scripts.OnEnter(); check("row lights up", need.Highlight[3].alpha, 0.1); need.scripts.OnLeave(); check("and out", need.Highlight[3].alpha, 0)
	need.scripts.OnMouseUp(); check("old cap opens", subPanel.selected.itemID, 16707); check("old cap's boss", subPanel.Detail.rows[1].Label.text, "Darkmaster Gandling\nScholomance")
	subPanel:Update(); check("old cap stays open", subPanel.selected.itemID, 16707)
	Rows(272526); subPanel.Detail.rows[3].scripts.OnMouseUp(); check("a seal has no page", subPanel.selected.itemID, 272526)
	subPanel.Detail.rows[1].scripts.OnMouseUp(); check("rare helm opens", subPanel.selected.itemID, 272474)
	Rows(276786); subPanel.Detail.rows[2].scripts.OnMouseUp(); check("glaive opens", subPanel.selected.itemID, 269027); check("its cache", subPanel.Detail.rows[1].Label.text, "Cache of the Warden\nThe Barrow Deeps")
	check("glaive chain", Rows(276786), "Quest: The Darkened Glaive/Maerion Thaelemaches, Mount Hyjal/End of a quest chain; <red>Sonya's Darkened Glaive/Cache of the Warden, The Barrow Deeps; Umbrinoth/The Barrow Deeps")
	check("made or bought", Rows(273929), "Leatherworking; Auction House"); check("made for oneself", Rows(250554), "Blacksmithing/Your own profession")
	check("deck", Rows(19289), "Quest: Darkmoon Elementals Deck/Darkmoon Faire; <red>Elementals Deck/Ace to Eight of Elementals, or Auction House")
	check("exalted gloves", Rows(272099):match("Creeg.*"), "Creeg Bothunk/The Barrens; <red>103000c")
	check("friendly rune", Rows(21565), "Warsong Outriders/Friendly; Kelm Hargunth/The Barrens; 40000c")
	subBags[20560] = 15
	check("enough marks", Rows(272474):match("[^;]*$"), " 15 Alterac Valley Mark of Honor")
	subBags[272526] = 1
	check("upgraded piece counts", sub.IsOwned(272474), true)
	check("nothing red once owned", Rows(272474):find("red"), nil)
end

-- The spec is always the one being played; another is only looked at while the tab is open.
do
	local points = { 15, 31, 5 }
	local ns, _, _, env, panel = Load("ROGUE", "Horde", points)
	local events; for _, f in ipairs(env.created) do if f.scripts.OnEvent then events = f end end
	ns.SetSpec(ns.ClassSpecs[1]); check("looked at", ns.GetSpec().name, "Assassination"); check("not saved", env.PaperDollGearCharDB, nil)
	check("no swords for mutilate", ns.Judge(278218, ns.GetSpec()), "down")
	panel:OnHide(); check("closed: back to own", ns.GetSpec().name, "Combat")
	points[2], points[3] = 5, 31; ns.SetSpec(ns.ClassSpecs[1])
	events.scripts.OnEvent(events, "TRAIT_CONFIG_UPDATED"); check("respec", ns.GetSpec().name, "Subtlety")
	-- Nothing known yet at login must not stick.
	env.config = nil; events.scripts.OnEvent(events, "PLAYER_ENTERING_WORLD"); check("too early", ns.GetSpec().name, "Assassination")
	env.config = 70; check("known later", ns.GetSpec().name, "Subtlety")
	-- An old pick never wins over the talents.
	env.PaperDollGearCharDB = { spec = "Combat" }; events.scripts.OnEvent(events, "PLAYER_TALENT_UPDATE"); check("old pick", ns.GetSpec().name, "Subtlety")
end
do
	local ns, _, _, env = Load("DRUID", "Horde", { 0, 31, 0 })
	local names = {}; for _, s in ipairs(ns.ClassSpecs) do names[s.name] = s end
	check("feral", ns.GetSpec().tree, 2)
	for _, form in ipairs({ "Feral (Bear)", "Feral (Cat)" }) do ns.SetSpec(names[form]); ns.ResetSpec(); check(form .. " remembered", ns.GetSpec().name, form); check("saved", env.PaperDollGearCharDB.spec, form) end
end

-- An item that is only the best in some places says so, and names what to wear elsewhere.
for side, id in pairs({ Horde = 19120, Alliance = 270275 }) do
	local ns, _, _, env, panel = Load("ROGUE", side, { 0, 0, 31 })
	local spec, detail = ns.GetSpec(), panel.Detail
	check("place", ns.GetPlace(id, spec), "in forests"); check("no place", ns.GetPlace(278488, spec), nil)
	env.shownLink = "|Hitem:" .. id .. "::::|h"; env.tooltipCall(env.GameTooltip, { id = id })
	check("place in tooltip", env.GameTooltip.lines[1], "* PvE Best in Slot in forests | Subtlety"); check("and against players", env.GameTooltip.lines[2], "* Upgrade |  "); check("two lines", #env.GameTooltip.lines, 2)
	check("no place in PvP", ns.GetPlace(id, spec.versus), nil); check("forest counts in PvP", ns.ScoreItem(id, spec.versus) > ns.ScoreItem(280065, spec.versus), true)
	detail:SetEntry({ itemID = id, spec = spec })
	check("place in detail", detail.Slot.text, "Head\n* PvE Best in Slot in forests"); check("header", detail.OptionsHeader:IsShown(), true)
	check("options", table.concat(ns.GetOptions(id, spec), ",", 1, 4), "11815,278487,13209,18465")
	check("option row", detail.options[1].Label.text:match("^[^\n]+"), "Hand of Justice"); check("option use", detail.options[4].Label.text:match("\n([^\n]+)\n."), "Best against humanoids"); check("plain option", detail.options[1].Label.text:find("Best"), nil)
	for _, row in ipairs(detail.options) do if row:IsShown() and row.entry.itemID == 19289 then check("maelstrom vouched for", row.Label.text:match("\n([^\n]+)\n"), "Best for Combat") end end
	local shown = 0; for _, row in ipairs(detail.options) do shown = shown + (row:IsShown() and 1 or 0) end
	check("all options at once", shown, #ns.GetOptions(id, spec)); check("more than a few", shown > 5, true)
	local tops = 0; detail.ScrollBox.ScrollToBegin = function() tops = tops + 1 end
	detail:SetEntry({ itemID = id, spec = spec }); check("a refresh stays put", tops, 0)
	detail:SetEntry({ itemID = 278488, key = 278488, spec = spec }); check("a new item starts at the top", tops, 1); check("options for any item", detail.OptionsHeader:IsShown(), true)
	detail:SetEntry({ enchant = ns.Enchants[1249059], slot = 2 }); check("enchant has none", detail.OptionsHeader:IsShown(), false)
	ns.SetSpec(ns.ClassSpecs[2]); check("not listed for combat", ns.GetPlace(id, ns.GetSpec()), nil)
end

-- PvE and PvP: one line where they agree, two where they don't.
do
	local ns, gear, _, env, panel = Load("ROGUE", "Horde", { 0, 0, 31 })
	local function Lines(id)
		env.GameTooltip.lines = {}; env.shownLink = "|Hitem:" .. id .. "::::|h"; env.tooltipCall(env.GameTooltip, { id = id })
		return table.concat(env.GameTooltip.lines, " / ")
	end
	check("both lists", Lines(278488), "* PvE and PvP Best in Slot | Subtlety / * Upgrade |  ")
	check("insignia", Lines(274444):match("^[^|]+"), "* PvP Best in Slot ")
	gear[10] = 280875
	check("they differ", Lines(ns.OwnSideItem(ns.GetSpec().pvp[7])), "* PvP Best in Slot | Subtlety / * Not an upgrade for PvE |   / * Upgrade for PvP |  ")
	check("worn", Lines(280875), "* PvE Best in Slot | Subtlety")
	panel.expanded = { pvp = true }; panel:Show(); panel:Update()
	local names, listed = {}, 0
	for _, row in ipairs(panel.ScrollBox.data) do if row.kind == "set" then table.insert(names, row.name) elseif row.kind == "item" then listed = listed + 1; check("judged for PvP", row.spec, ns.GetSpec().versus) end end
	check("sections", table.concat(names, ", ", 1, 3), "PvE Best in Slot, PvP Best in Slot, Pre-Raid Best in Slot"); check("pvp rows", listed, #ns.GetSpec().pvp)
end

-- A bonus against humanoids always counts against players, and only sometimes elsewhere.
do
	local ns, gear = Load("ROGUE", "Horde", { 0, 0, 31 })
	local spec, SEAL, RUNE, INSIGNIA, HEART = ns.GetSpec(), 18465, 19120, 274444, 22321
	local function Both(id) return tostring(ns.Judge(id, spec)) .. " " .. tostring(ns.Judge(id, spec.versus)) end
	check("seal is the PvP pick", ns.GetRank(SEAL, spec.versus), 2); check("rune is not", ns.GetRank(RUNE, spec.versus), 0)
	gear[13], gear[14] = INSIGNIA, SEAL; check("rune over insignia and seal", Both(RUNE), "up down")
	gear[13], gear[14] = INSIGNIA, RUNE; check("seal over insignia and rune", Both(SEAL), "depends up")
	gear[13], gear[14] = HEART, SEAL; check("rune over seal in PvE", ns.Judge(RUNE, spec), "depends")
end

-- My Set: starred items on top, for each spec, kept between sessions.
do
	local ns, gear, bags, env, panel = Load("ROGUE", "Horde", { 0, 0, 31 })
	for k, v in pairs(env.PaperDollGearStarMixin) do if k == "OnClick" then panel.Detail.Star.OnClick = v end end
	local star, HOJ, CAP = panel.Detail.Star, 11815, 226829
	local function Names() local out = {}; for _, row in ipairs(panel.ScrollBox.data) do if row.kind == "set" then table.insert(out, row.name) end end return out end
	local function Mine() local out = {}; for _, row in ipairs(panel.ScrollBox.data) do if row.kind == "item" and tostring(row.key):match("^my") then table.insert(out, row.itemID) end end return table.concat(out, ",") end
	panel:Show(); panel:Update()
	check("no empty set", Names()[1], "PvE Best in Slot")
	panel:Select({ kind = "item", key = HOJ, itemID = HOJ, spec = ns.GetSpec() }); check("star is off", star.atlas, "auctionhouse-icon-favorite-off")
	star:OnClick(); check("set on top", Names()[1], "My Set"); check("star is on", star.atlas, "auctionhouse-icon-favorite"); check("still selected", panel.selected.itemID, HOJ)
	-- An option can be looked at and starred too, for PvP as well.
	panel:Select({ kind = "item", key = "x", itemID = RUNE or 19120, spec = ns.GetSpec() })
	local option = panel.Detail.options[1]; option.scripts.OnMouseUp(); check("option opens", panel.selected.itemID, option.entry.itemID == panel.selected.itemID and panel.selected.itemID or 11815)
	panel:Update(); check("option stays open", panel.selected.itemID, 11815)
	panel:Select({ kind = "item", key = "pvp274444", itemID = 274444, spec = ns.GetSpec().versus }); star:OnClick()
	panel:Select({ kind = "item", key = CAP, itemID = CAP, spec = ns.GetSpec() }); star:OnClick()
	check("slot order", Mine(), CAP .. "," .. HOJ .. ",274444")
	for _, row in ipairs(panel.ScrollBox.data) do if row.key == "my274444" then check("kept as PvP", row.spec, ns.GetSpec().versus) end end
	env.GameTooltip.lines = {}; env.shownLink = "|Hitem:11815::::|h"; env.tooltipCall(env.GameTooltip, { id = HOJ }); check("tooltip", env.GameTooltip.lines[1], "* In My Set | Subtlety")
	local saved = env.PaperDollGearCharDB.sets.Subtlety; check("saved", saved[HOJ], "pve")
	ns.SetSpec(ns.ClassSpecs[2]); check("other spec's set in sight", Names()[1], "My Set (Subtlety)")
	check("current spec's own is empty", #ns.GetMySet(), 0)
	-- Its star works on the set it belongs to.
	for _, row in ipairs(panel.ScrollBox.data) do if row.kind == "set" and row.name == "My Set (Subtlety)" then row.expanded = true; panel.expanded[row.key] = true end end
	panel:Update(); local theirs; for _, row in ipairs(panel.ScrollBox.data) do if row.key == "mySubtlety" .. HOJ then theirs = row end end
	check("other set opens", theirs and theirs.spec.name, "Subtlety"); panel:Select(theirs); check("its star is on", star.atlas, "auctionhouse-icon-favorite")
	star:OnClick(); check("removed there", saved[HOJ], nil); saved[HOJ] = "pve"; check("not added here", env.PaperDollGearCharDB.sets.Combat, nil)
	-- The talents can't be read: the spec last picked, with its set.
	ns.ResetSpec(); env.PaperDollGearCharDB.spec, env.config = "Subtlety", nil
	for _, frame in ipairs(env.created) do if frame.scripts.OnEvent then frame.scripts.OnEvent(frame, "PLAYER_TALENT_UPDATE") end end
	check("unread talents", ns.GetSpec().name, "Subtlety"); panel:Update(); check("set without talents", Names()[1], "My Set")
	env.config = 70; env.PaperDollGearCharDB.spec = nil; ns.ResetSpec(); panel:Update(); check("and back", Names()[1], "My Set")
	panel:Select({ kind = "item", key = "my" .. CAP, itemID = CAP, spec = ns.GetSpec() }); star:OnClick()
	check("removed", Mine(), HOJ .. ",274444"); check("stays in view", panel.selected.itemID, CAP)
	panel:Select({ kind = "item", key = "enchant1", enchant = ns.Enchants[1249059], slot = 2 }); check("no star for enchants", star:IsShown(), false)
end

-- Set bonuses: what a piece completes counts for it, what it breaks counts against it.
do
	local ns, gear = Load("ROGUE", "Horde", { 0, 0, 31 })
	local spec, CHARGE, GUARDIAN, TOOTH = ns.GetSpec(), 12940, 12939, 280021
	gear[16], gear[17] = TOOTH, TOOTH; check("guardian without its twin", ns.Judge(GUARDIAN, spec), "down")
	gear[16], gear[17] = CHARGE, TOOTH
	check("guardian completes the pair", ns.Judge(GUARDIAN, spec), "up"); check("for PvP too", ns.Judge(GUARDIAN, spec.versus), "up")
	gear[16], gear[17] = CHARGE, GUARDIAN; check("tooth breaks the pair", ns.Judge(TOOTH, spec), "down")
	local bonuses = ns.SetBonuses[41]; ns.SetBonuses[41] = nil
	gear[16], gear[17] = CHARGE, TOOTH; check("only for the bonus", ns.Judge(GUARDIAN, spec), "down")
	ns.SetBonuses[41] = bonuses
	-- The order of the options counts them as well.
	local function Place(of, id) for i, x in ipairs((ns.GetOptions(of, spec))) do if x == id then return i end end return 999 end
	local CLAW = 18202
	gear[16], gear[17] = CHARGE, TOOTH; local with = Place(CLAW, GUARDIAN)
	gear[16] = TOOTH; local without = Place(CLAW, GUARDIAN)
	if os.getenv("SHOW") then print("guardian", with, without) end
	check("guardian is higher with its twin", with < without, true)
	gear[17] = GUARDIAN; with = Place(TOOTH, CHARGE); gear[17] = TOOTH; without = Place(TOOTH, CHARGE)
	if os.getenv("SHOW") then print("charge", with, without) end
	check("so is the charge", with < without, true)
end

-- Runners-up, and a set of two weapons for who can wield both.
do
	local ns = Load("ROGUE", "Horde", { 0, 0, 31 })
	local function Has(list, id) for _, x in ipairs(list) do if x == id then return true end end return false end
	local function HasSet(spec) for _, set in ipairs(ns.GetSets(spec)) do if set.name == "Dal'Rend's Arms" then return true end end return false end
	check("main hand sword", Has(ns.GetOptions(22384, ns.GetSpec()), 12940), true); check("off hand sword", Has(ns.GetOptions(18202, ns.GetSpec()), 12939), true)
	for _, spec in ipairs(ns.ClassSpecs) do check("Dal'Rend's for " .. spec.name, HasSet(spec), spec.style == "dual") end
	check("not both in one hand", Has(ns.GetOptions(18202, ns.GetSpec()), 12940), false)
end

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
			-- Options: for the class, for this side, never a best in slot item.
			for _, mode in ipairs({ spec, spec.versus }) do
				for _, id in ipairs(mode.raid) do
					local options = ns.GetOptions(ns.OwnSideItem(id), mode)
					for _, option in ipairs(options) do
						checks = checks + 1
						local side1 = ns.Sources[option].side
						if side1 and side1 ~= ns.Side() or ns.GetRank(option, mode) == 2 or ns.OwnSideItem(option) ~= option then failures = failures + 1; print("FAIL option", side, spec.name, ns.Sources[option].name) end
					end
				end
			end
			for _, list in ipairs({ "raid", "preraid", "pvp" }) do
				local judge = list == "pvp" and spec.versus or spec
				for _, id in ipairs(spec[list]) do
					id = ns.OwnSideItem(id)
					local label = ("%s %s %s %s %s"):format(side, class, spec.name, list, ns.Sources[id] and ns.Sources[id].name or id)
					local verdict = ns.Judge(id, judge)
					checks = checks + 1
					-- Random-suffix items have no verdict until the suffix is known.
					local rolled = (ns.Items[id] or ""):match("^[^|]*:([1-9]%d*):%d*|")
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
