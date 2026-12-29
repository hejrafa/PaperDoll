local _, ns = ...

ns.CLASS, ns.CLASS_ID = select(2, UnitClass("player"))

function ns.Side()
	return UnitFactionGroup("player") == "Alliance" and 1 or 2
end

-- Lists name one side's item; the player sees their own.
local toOther = {}
for alliance, horde in pairs(ns.Twins) do
	toOther[1] = toOther[1] or {}
	toOther[2] = toOther[2] or {}
	toOther[1][horde] = alliance
	toOther[2][alliance] = horde
end

function ns.OwnSideItem(itemID)
	local map = toOther[ns.Side()]
	return map and map[itemID] or itemID
end

-- The specs of the player's class, in talent tree order.
ns.ClassSpecs = {}
for _, spec in ipairs(ns.Specs) do
	if spec.class == ns.CLASS then
		table.insert(ns.ClassSpecs, spec)
		-- The same spec against players: a list and weights of its own. All battlegrounds are forests, all players humanoids.
		spec.versus = { name = spec.name, style = spec.style, raid = spec.pvp, preraid = {}, weights = spec.pvpWeights, always = { "in forests", "humanoids" } }
	end
end

-- The tree with the most points in the active spec, counted as Blizzard's talent window does;
-- nil without any, or before the client knows.
local function TalentTree()
	local configID = C_SpecializationInfo.GetCombatConfigIDForSpecGroup(C_SpecializationInfo.GetActiveSpecGroup())
	local config = configID and C_Traits.GetConfigInfo(configID)
	local treeID = config and config.treeIDs[1]
	if not treeID then
		return
	end

	local groups, groupIDs = C_Traits.GetGroupDisplayInfoByTreeID(treeID), {}
	table.sort(groups, function(a, b) return a.orderIndex < b.orderIndex end)
	for tree, group in ipairs(groups) do
		groupIDs[tree] = group.groupID
	end
	local spent = {}
	for _, info in ipairs(C_Traits.GetGroupCurrencyInfo(configID, groupIDs)) do
		spent[info.traitNodeGroupID] = info.currencyInfos[1] and info.currencyInfos[1].spent
	end

	local best, most = nil, 0
	for tree, groupID in ipairs(groupIDs) do
		if (spent[groupID] or 0) > most then
			best, most = tree, spent[groupID]
		end
	end
	return best
end

-- The spec being played, and another one being looked at.
local own, viewed

-- Two specs can share a tree, a druid's bear and cat: then the one last picked.
-- That one also stands in while the talents can't be read.
local function OwnSpec()
	local last
	if not own then
		local tree = TalentTree()
		local chosen = PaperDollGearCharDB and PaperDollGearCharDB.spec
		for _, spec in ipairs(ns.ClassSpecs) do
			if spec.tree == tree and (not own or spec.name == chosen) then
				own = spec
			end
			if spec.name == chosen then
				last = spec
			end
		end
	end
	return own or last or ns.ClassSpecs[1]
end

function ns.GetSpec()
	return viewed or OwnSpec()
end

-- Another spec is only looked at, until the tab closes.
function ns.SetSpec(spec)
	if spec.tree == OwnSpec().tree then
		PaperDollGearCharDB = PaperDollGearCharDB or {}
		PaperDollGearCharDB.spec = spec.name
		own, viewed = spec, nil
	else
		viewed = spec
	end
	ns.Refresh()
end

function ns.ResetSpec()
	viewed = nil
end

-- The player's own picks, for each spec: item = "pve" or "pvp", whichever list it was picked from.
local function MySet(spec, create)
	local name = (spec or ns.GetSpec()).name
	if create then
		PaperDollGearCharDB = PaperDollGearCharDB or {}
		PaperDollGearCharDB.sets = PaperDollGearCharDB.sets or {}
		PaperDollGearCharDB.sets[name] = PaperDollGearCharDB.sets[name] or {}
	end
	return PaperDollGearCharDB and PaperDollGearCharDB.sets and PaperDollGearCharDB.sets[name] or {}
end

function ns.InMySet(itemID, spec)
	return MySet(spec)[itemID] ~= nil
end

function ns.ToggleMySet(itemID, spec)
	local set = MySet(spec, true)
	-- Only the lists against players have no such list of their own.
	set[itemID] = not set[itemID] and (spec and not spec.versus and "pvp" or "pve") or nil
	ns.Refresh()
end

-- In slot order.
function ns.GetMySet(spec)
	local set, items = MySet(spec), {}
	for itemID in pairs(set) do
		if ns.Sources[itemID] and ns.GetItemType(itemID) then
			table.insert(items, itemID)
		end
	end
	table.sort(items, function(a, b)
		local kindA, kindB = ns.GetItemType(a), ns.GetItemType(b)
		if kindA ~= kindB then
			return kindA < kindB
		end
		return a < b
	end)
	return items, set
end

-- 2 for the raid list, 1 for pre-raid, 0 for neither.
function ns.GetRank(itemID, spec)
	if not spec.ranks then
		spec.ranks = {}
		for _, id in ipairs(spec.preraid) do
			spec.ranks[ns.OwnSideItem(id)] = 1
		end
		for _, id in ipairs(spec.raid) do
			spec.ranks[ns.OwnSideItem(id)] = 2
		end
	end
	return spec.ranks[itemID] or 0
end

-- Worn, in the bags or in the bank.
function ns.IsOwned(itemID)
	if (C_Item.GetItemCount(itemID, true) or 0) > 0 then
		return true
	end
	-- A rare PvP piece is used up when it becomes the epic one.
	local upgrade = ns.PvPUpgrades[itemID]
	return upgrade ~= nil and ns.IsOwned(upgrade)
end

-- Whether what's worn in the slot carries the enchant; nil when nothing is worn there.
function ns.HasEnchant(slot, enchant)
	local link = GetInventoryItemLink("player", slot)
	if link then
		return tonumber(link:match("item:%d+:(%d+)")) == enchant.effect
	end
end

function ns.Refresh()
	if ns.Panel and ns.Panel:IsShown() then
		ns.Panel:Update()
	end
end

local TALENT_EVENTS = {
	PLAYER_ENTERING_WORLD = true,
	PLAYER_TALENT_UPDATE = true,
	ACTIVE_TALENT_GROUP_CHANGED = true,
	ACTIVE_COMBAT_CONFIG_CHANGED = true,
	TRAIT_CONFIG_UPDATED = true,
}

local events = CreateFrame("Frame")
for event in pairs(TALENT_EVENTS) do
	events:RegisterEvent(event)
end
events:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
events:RegisterEvent("BAG_UPDATE_DELAYED")
events:RegisterEvent("CURRENCY_DISPLAY_UPDATE")
events:RegisterEvent("PLAYER_MONEY")
events:RegisterEvent("UPDATE_FACTION")
events:SetScript("OnEvent", function(_, event)
	if TALENT_EVENTS[event] then
		own, viewed = nil, nil
	end
	ns.Refresh()
end)
