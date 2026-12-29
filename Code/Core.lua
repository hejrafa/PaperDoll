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
	end
end

-- The tree with the most points; the client's own answer when none has any.
local function TalentTree()
	local best, most = nil, 0
	for tree = 1, 3 do
		local ok, _, _, _, _, _, _, points = pcall(C_SpecializationInfo.GetSpecializationInfo, tree)
		if ok and type(points) == "number" and points > most then
			best, most = tree, points
		end
	end
	return best or C_SpecializationInfo.GetSpecialization()
end

local function TalentSpec()
	local tree = TalentTree()
	for _, spec in ipairs(ns.ClassSpecs) do
		if spec.tree == tree then
			return spec
		end
	end
	return ns.ClassSpecs[1]
end

local current

function ns.GetSpec()
	if not current then
		local chosen = PaperDollGearCharDB and PaperDollGearCharDB.spec
		for _, spec in ipairs(ns.ClassSpecs) do
			if spec.name == chosen then
				current = spec
			end
		end
		current = current or TalentSpec()
	end
	return current
end

-- Picking the spec the talents point at goes back to following the talents.
function ns.SetSpec(spec)
	PaperDollGearCharDB = PaperDollGearCharDB or {}
	PaperDollGearCharDB.spec = spec ~= TalentSpec() and spec.name or nil
	current = nil
	ns.Refresh()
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

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_TALENT_UPDATE")
events:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
events:RegisterEvent("BAG_UPDATE_DELAYED")
events:RegisterEvent("CURRENCY_DISPLAY_UPDATE")
events:RegisterEvent("PLAYER_MONEY")
events:RegisterEvent("UPDATE_FACTION")
events:SetScript("OnEvent", function(_, event)
	-- Talents are not known yet while the addon loads.
	if event == "PLAYER_TALENT_UPDATE" or event == "PLAYER_ENTERING_WORLD" then
		current = nil
	end
	ns.Refresh()
end)
