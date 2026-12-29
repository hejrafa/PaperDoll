local _, ns = ...

local function Icon(atlas)
	return CreateAtlasMarkup(atlas, 14, 14) .. " "
end

ns.Verdicts = {
	up = { text = "Upgrade", icon = "bags-greenarrow", color = GREEN_FONT_COLOR },
	same = { text = "About the same", color = YELLOW_FONT_COLOR },
	down = { text = "Not an upgrade", icon = "common-icon-redx", color = GRAY_FONT_COLOR },
	unclear = { text = "Special effect, can't compare", color = GRAY_FONT_COLOR },
}

ns.RankNames = { "Pre-Raid Best in Slot", "Best in Slot" }

function ns.VerdictText(verdict)
	local info = ns.Verdicts[verdict]
	return info and (info.icon and Icon(info.icon) or "") .. info.color:WrapTextInColorCode(info.text)
end

function ns.RankText(rank)
	return ns.RankNames[rank] and Icon("auctionhouse-icon-favorite") .. NORMAL_FONT_COLOR:WrapTextInColorCode(ns.RankNames[rank])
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

	local verdict = ns.VerdictText(ns.Judge(link, spec))
	local rank = ns.RankText(ns.GetRank(data.id, spec))
	if not verdict and not rank then
		return
	end

	local specName = GRAY_FONT_COLOR:WrapTextInColorCode(spec.name)
	if rank then
		tooltip:AddDoubleLine(rank, specName)
	end
	if verdict then
		tooltip:AddDoubleLine(verdict, rank and " " or specName)
	end
end

-- Lines appear in the order addons sign up. Doing so last, once every addon has started, puts these at the bottom.
EventUtil.ContinueAfterAllEvents(function()
	C_Timer.After(0, function()
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, OnItemTooltip)
	end)
end, "PLAYER_ENTERING_WORLD")
