local _, ns = ...

local function Icon(atlas)
	return CreateAtlasMarkup(atlas, 14, 14) .. " "
end

ns.Verdicts = {
	up = { text = "Upgrade", icon = "bags-greenarrow", color = GREEN_FONT_COLOR },
	same = { text = "About the same", color = YELLOW_FONT_COLOR },
	down = { text = "Not an upgrade", icon = "common-icon-redx", color = GRAY_FONT_COLOR },
	depends = { text = "Depends on the fight", color = YELLOW_FONT_COLOR },
	unclear = { text = "Special effect, can't compare", color = GRAY_FONT_COLOR },
}

ns.RankNames = { "Pre-Raid Best in Slot", "PvE Best in Slot", "PvP Best in Slot" }

function ns.VerdictText(verdict, purpose)
	local info = ns.Verdicts[verdict]
	return info and (info.icon and Icon(info.icon) or "") .. info.color:WrapTextInColorCode(info.text .. (purpose or ""))
end

function ns.RankText(text, place)
	return Icon("auctionhouse-icon-favorite") .. NORMAL_FONT_COLOR:WrapTextInColorCode(place and text .. " " .. place or text)
end

-- What the lists say, then whether it's an upgrade; PvE and PvP share a line where they agree.
local function GetLines(itemID, link, spec)
	local lines = {}
	if ns.InMySet(itemID) then
		table.insert(lines, ns.RankText("In My Set"))
	end
	local rank, place = ns.GetRank(itemID, spec), ns.GetPlace(itemID, spec)
	local versus = ns.GetRank(itemID, spec.versus) > 0
	if rank == 2 and versus and not place then
		table.insert(lines, ns.RankText("PvE and PvP Best in Slot"))
	else
		if rank > 0 then
			table.insert(lines, ns.RankText(ns.RankNames[rank], place))
		end
		if versus then
			table.insert(lines, ns.RankText(ns.RankNames[3]))
		end
	end

	local pve, pvp = ns.Judge(link, spec), ns.Judge(link, spec.versus)
	if pve == pvp then
		table.insert(lines, ns.VerdictText(pve))
	else
		table.insert(lines, ns.VerdictText(pve, " for PvE"))
		table.insert(lines, ns.VerdictText(pvp, " for PvP"))
	end
	return lines
end

local function Readable(value)
	return value ~= nil and not (issecretvalue and issecretvalue(value))
end

local function OnItemTooltip(tooltip, data)
	if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then
		return
	end
	if not data or not Readable(data.id) then
		return
	end

	local spec = ns.GetSpec()
	if not spec then
		return
	end

	-- The link knows the suffix, the id does not. Go by the id when the two disagree (a recipe's product).
	local _, link = TooltipUtil.GetDisplayedItem(tooltip)
	if not Readable(link) or tonumber(link:match("item:(%d+)")) ~= data.id then
		link = data.id
	end

	for i, line in ipairs(GetLines(data.id, link, spec)) do
		tooltip:AddDoubleLine(line, i == 1 and GRAY_FONT_COLOR:WrapTextInColorCode(spec.name) or " ")
	end
end

-- Lines appear in the order addons sign up. Doing so last, once every addon has started, puts these at the bottom.
EventUtil.ContinueAfterAllEvents(function()
	C_Timer.After(0, function()
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, OnItemTooltip)
	end)
end, "PLAYER_ENTERING_WORLD")
