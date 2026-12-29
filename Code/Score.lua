local _, ns = ...

-- Item types, weapon types and hands as the data numbers them (wowsims' own enums).
local TYPE_TRINKET, TYPE_WEAPON, TYPE_RANGED = 12, 13, 14
local WEAPON_DAGGER, WEAPON_OFFHAND, WEAPON_SHIELD = 2, 5, 7
local HAND_MAIN, HAND_OFF, HAND_TWO = 1, 3, 4

local SLOT_MAIN, SLOT_OFF, SLOT_RANGED = 16, 17, 18
local SLOTS = { { 1 }, { 2 }, { 3 }, { 15 }, { 5 }, { 9 }, { 10 }, { 6 }, { 7 }, { 8 }, { 11, 12 }, { 13, 14 }, nil, { SLOT_RANGED } }

-- What a weapon's own damage is worth in each slot: weights for DPS, average hit and speed.
local WEAPON_WEIGHTS = {
	[SLOT_MAIN] = { 100, 140, 143 },
	[SLOT_OFF] = { 101, 141, 144 },
	[SLOT_RANGED] = { 102, 142, 145 },
}

local MAX_ARMOR = { WARRIOR = 4, PALADIN = 4, HUNTER = 3, SHAMAN = 3, ROGUE = 2, DRUID = 2, PRIEST = 1, MAGE = 1, WARLOCK = 1 }

-- Weapon type = 1 for one-handers only, 2 for two-handers as well.
local WEAPONS = {
	WARRIOR = { [1] = 2, [2] = 1, [3] = 1, [4] = 2, [5] = 1, [6] = 2, [7] = 1, [8] = 2, [9] = 2 },
	PALADIN = { [1] = 2, [4] = 2, [5] = 1, [6] = 2, [7] = 1, [9] = 2 },
	HUNTER = { [1] = 2, [2] = 1, [3] = 1, [5] = 1, [6] = 2, [8] = 2, [9] = 2 },
	ROGUE = { [1] = 1, [2] = 1, [3] = 1, [4] = 1, [5] = 1, [9] = 1 },
	PRIEST = { [2] = 1, [4] = 1, [5] = 1, [8] = 2 },
	SHAMAN = { [1] = 2, [2] = 1, [3] = 1, [4] = 2, [5] = 1, [7] = 1, [8] = 2 },
	MAGE = { [2] = 1, [5] = 1, [8] = 2, [9] = 1 },
	WARLOCK = { [2] = 1, [5] = 1, [8] = 2, [9] = 1 },
	DRUID = { [2] = 1, [3] = 1, [4] = 2, [5] = 1, [6] = 2, [8] = 2 },
}
local RANGED = {
	WARRIOR = { true, true, true, true }, HUNTER = { true, true, true }, ROGUE = { true, true, true, true },
	PRIEST = { [5] = true }, MAGE = { [5] = true }, WARLOCK = { [5] = true },
	DRUID = { [6] = true }, PALADIN = { [7] = true }, SHAMAN = { [8] = true },
}

local function ParseStats(text)
	local stats = {}
	for id, value in text:gmatch("(%d+)=(%-?[%d.]+)") do
		stats[tonumber(id)] = tonumber(value)
	end
	return stats
end

local parsed = {}

local function GetItem(itemID)
	local item = parsed[itemID]
	if item == nil then
		local text = ns.Items[itemID]
		if text then
			local head, stats, weapon = strsplit("|", text)
			local kind, armor, weaponType, hand, ranged, effect, classes, suffixPoints = strsplit(":", head)
			local dps, speed = strsplit(":", weapon)
			item = {
				id = itemID,
				type = tonumber(kind),
				armor = tonumber(armor) or 0,
				weapon = tonumber(weaponType) or 0,
				hand = tonumber(hand) or 0,
				ranged = tonumber(ranged) or 0,
				effect = effect == "1",
				classes = tonumber(classes) or 0,
				suffixPoints = tonumber(suffixPoints) or 0,
				stats = ParseStats(stats),
				dps = tonumber(dps) or 0,
				speed = tonumber(speed) or 0,
			}
		end
		parsed[itemID] = item or false
	end
	return item or nil
end

-- The "of the Eagle" part of a link: its stats come on top of the item's own.
local function GetSuffix(link)
	local fields = { strsplit(":", (link:match("item:([%-%d:]+)") or "")) }
	local suffix = ns.Suffixes[math.abs(tonumber(fields[7]) or 0)]
	for i = 14, 13 + (tonumber(fields[13]) or 0) do
		suffix = suffix or ns.Suffixes[tonumber(fields[i]) or 0]
	end
	return suffix
end

local function FromLink(link)
	local itemID = tonumber(link) or tonumber(link:match("item:(%d+)"))
	local item = itemID and GetItem(itemID)
	if not item or item.suffixPoints == 0 then
		return item
	end

	local suffix = type(link) == "string" and GetSuffix(link)
	if not suffix then
		return item, true
	end
	local stats = CopyTable(item.stats)
	for id, share in pairs(ParseStats(suffix)) do
		stats[id] = (stats[id] or 0) + math.floor(share * item.suffixPoints / 10000 + 0.5)
	end
	return setmetatable({ stats = stats }, { __index = item })
end

local function CanUse(item)
	if item.classes > 0 and bit.band(item.classes, bit.lshift(1, ns.CLASS_ID)) == 0 then
		return false
	elseif item.type == TYPE_WEAPON then
		local allowed = WEAPONS[ns.CLASS][item.weapon]
		return allowed ~= nil and (item.hand ~= HAND_TWO or allowed == 2)
	elseif item.type == TYPE_RANGED then
		return RANGED[ns.CLASS][item.ranged] or false
	end
	return item.armor <= MAX_ARMOR[ns.CLASS]
end

local function Score(item, slot, spec)
	local weights, total = spec.weights, 0
	for id, value in pairs(item.stats) do
		total = total + value * (weights[id] or 0)
	end
	local own = WEAPON_WEIGHTS[slot]
	if own and item.speed > 0 then
		local speed = slot == SLOT_RANGED and 1 / item.speed or item.speed
		total = total + item.dps * (weights[own[1]] or 0) + item.dps * item.speed * (weights[own[2]] or 0) + speed * (weights[own[3]] or 0)
	end
	return total
end

function ns.ScoreItem(itemID, spec)
	local item = GetItem(itemID)
	return item and Score(item, item.type == TYPE_RANGED and SLOT_RANGED or SLOT_MAIN, spec) or 0
end

function ns.GetItemType(itemID)
	local item = GetItem(itemID)
	return item and item.type
end

local function Worn(slot)
	local link = GetInventoryItemLink("player", slot)
	return link and FromLink(link), link
end

local MARGIN = 0.02

-- One item against what it would replace. Lists settle what stats cannot: an effect has no score.
local function Compare(item, itemScore, worn, wornScore, spec)
	if not worn then
		return (itemScore > 0 or ns.GetRank(item.id, spec) > 0) and "up" or item.effect and "unclear" or "down"
	end

	local rank, wornRank = ns.GetRank(item.id, spec), ns.GetRank(worn.id, spec)
	if rank ~= wornRank and (rank == 2 or wornRank == 2) then
		return rank == 2 and "up" or "down"
	end

	local verdict = "same"
	if itemScore > wornScore + math.abs(wornScore) * MARGIN then
		verdict = "up"
	elseif itemScore < wornScore - math.abs(wornScore) * MARGIN then
		verdict = "down"
	end

	if item.effect or worn.effect then
		if rank ~= wornRank then
			return rank > wornRank and "up" or "down"
		elseif item.type == TYPE_TRINKET or not (verdict == "up" and not worn.effect or verdict == "down" and not item.effect) then
			return "unclear"
		end
	elseif itemScore == 0 and wornScore == 0 then
		return "down"
	end
	return verdict
end

local ORDER = { up = 4, same = 3, unclear = 2, down = 1 }

local function Better(a, b)
	return (not a or ORDER[b] > ORDER[a]) and b or a
end

local function JudgeWeapon(item, spec)
	local style = spec.style
	local main, mainLink = Worn(SLOT_MAIN)
	local off, offLink = Worn(SLOT_OFF)
	if (mainLink and not main) or (offLink and not off) then
		return nil
	end

	local held = item.weapon == WEAPON_OFFHAND or item.weapon == WEAPON_SHIELD
	if style == "dagger" and item.weapon ~= WEAPON_DAGGER
		or style == "shield" and (item.hand == HAND_TWO or item.hand == HAND_OFF and item.weapon ~= WEAPON_SHIELD)
		or style == "dual" and held then
		return "down"
	end

	local mainScore = main and Score(main, SLOT_MAIN, spec) or 0
	local offScore = off and Score(off, SLOT_OFF, spec) or 0

	if item.hand == HAND_TWO then
		-- A two-hander takes the place of both; the better listed of the two speaks for the pair.
		local pair = main
		if off and (not main or ns.GetRank(off.id, spec) > ns.GetRank(main.id, spec)) then
			pair = off
		end
		return Compare(item, Score(item, SLOT_MAIN, spec), pair, mainScore + offScore, spec)
	end

	if main and main.hand == HAND_TWO then
		-- Half of a pair against a two-hander: only the list can tell.
		if style == "2h" then
			return "down"
		end
		local rank, wornRank = ns.GetRank(item.id, spec), ns.GetRank(main.id, spec)
		return rank > wornRank and "up" or rank < wornRank and "down" or "unclear"
	end

	local verdict
	if item.hand ~= HAND_OFF and not held then
		verdict = Compare(item, Score(item, SLOT_MAIN, spec), main, mainScore, spec)
	end
	local dual = style == "dual" or style == "dagger" or ns.CLASS == "HUNTER"
	if held or (dual and item.hand ~= HAND_MAIN) then
		verdict = Better(verdict, Compare(item, Score(item, SLOT_OFF, spec), off, offScore, spec))
	end
	return verdict or "down"
end

-- "up", "same", "down" or "unclear"; "worn" for what the player has on; nil when there is nothing to say.
function ns.Judge(link, spec)
	local item, unknownSuffix = FromLink(link)
	if not item or not CanUse(item) then
		return nil
	elseif C_Item.IsEquippedItem(item.id) then
		return "worn"
	elseif unknownSuffix then
		return nil
	elseif item.type == TYPE_WEAPON then
		return JudgeWeapon(item, spec)
	end

	-- Rings and trinkets: against the one that would go first.
	local verdict
	for _, slot in ipairs(SLOTS[item.type] or {}) do
		local worn, wornLink = Worn(slot)
		if worn or not wornLink then
			verdict = Better(verdict, Compare(item, Score(item, slot, spec), worn, worn and Score(worn, slot, spec) or 0, spec))
		end
	end
	return verdict
end
