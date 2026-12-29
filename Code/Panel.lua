local _, ns = ...

local TITLE = "Paper Doll"
local TAB_ICON = "Interface/ICONS/INV_Misc_Toy_01"
local MAX_SOURCES = 4
-- A row and the gap under it: what a turn of the mouse wheel scrolls.
local ROW_EXTENT = 42
-- How far the highlight reaches past a row of the side pane, above and under.
local ROW_ROOM = 3
-- The lines above and under the side pane's rows: as wide as the pane, and drawn over the rows.
local LINE_WIDTH, ABOVE_ROWS = 215, 20
-- Sets this far below the player's level are behind them.
local LEVELS_BEHIND = 12
-- A set worth less than this share of the class's best, piece for piece, is made for someone else.
local SET_FIT = 0.45

local PVP_RANK_FACTION = 2800
local HONOR = Constants.CurrencyConsts.HONOR_CURRENCY_ID

local SOURCE_ICONS = {
	drop = "Interface/ICONS/INV_Misc_Bone_HumanSkull_01",
	quest = "Interface/ICONS/INV_Misc_Note_01",
	vendor = "Interface/ICONS/INV_Misc_Coin_02",
	money = "Interface/ICONS/INV_Misc_Coin_01",
	auction = "Interface/ICONS/INV_Misc_Coin_17",
	rep = "Interface/ICONS/INV_SideTab_Reputation2_c60",
}
local CRAFT_ICONS = {
	Alchemy = "Interface/ICONS/Trade_Alchemy",
	Blacksmithing = "Interface/ICONS/Trade_BlackSmithing",
	Enchanting = "Interface/ICONS/Trade_Engraving",
	Engineering = "Interface/ICONS/Trade_Engineering",
	Leatherworking = "Interface/ICONS/Trade_LeatherWorking",
	Tailoring = "Interface/ICONS/Trade_Tailoring",
}

local ENCHANT_ICON = "Interface/ICONS/Trade_Engraving"
local SLOT_NAMES = {
	[1] = HEADSLOT, [2] = INVTYPE_NECK, [3] = SHOULDERSLOT, [5] = CHESTSLOT, [7] = LEGSSLOT, [8] = FEETSLOT, [9] = WRISTSLOT,
	[10] = HANDSSLOT, [15] = BACKSLOT, [16] = MAINHANDSLOT, [17] = SECONDARYHANDSLOT, [18] = RANGEDSLOT,
}

local function SourceIcon(source)
	local kind, title = source[1], source[2]
	if kind == "craft" then
		return CRAFT_ICONS[title] or CRAFT_ICONS.Blacksmithing
	elseif kind == "item" then
		return C_Item.GetItemIconByID(source[5])
	elseif kind == "honor" or kind == "currency" then
		local info = C_CurrencyInfo.GetCurrencyInfo(kind == "honor" and HONOR or source[5])
		return info and info.iconFileID
	elseif kind == "pvp" or kind == "rank" then
		return ns.Side() == 1 and "Interface/ICONS/INV_SideTab_Honor_Alliance_c60" or "Interface/ICONS/INV_SideTab_Honor_Horde_c60"
	end
	return SOURCE_ICONS[kind]
end

-- The ways the player's own side has to an item or enchant.
local function GetSources(entry)
	local sources = {}
	for _, source in ipairs(entry.enchant or ns.Sources[entry.itemID] or {}) do
		if source[4] == 0 or source[4] == ns.Side() then
			table.insert(sources, source)
		end
	end
	return sources
end

-- What an enchant goes on and what it does.
local function EnchantLine(entry)
	local slot, text = SLOT_NAMES[entry.slot] or "", entry.enchant.text
	return text ~= "" and slot .. ", " .. text or slot
end

local function ItemName(itemID, fallback)
	return C_Item.GetItemInfo(itemID) or fallback
end

local function RankTitle(rank)
	return GetText("PVP_RANK_" .. Enum.PvPRanks.Rank_1 + rank - 1 .. "_" .. (ns.Side() == 1 and 1 or 0), UnitSex("player"))
end

-- What a source asks for, a second line, and whether the player has it.
local function SourceText(source)
	local kind, id, count = source[1], source[5], source[6]
	if kind == "rank" then
		local info = C_MajorFactions.GetMajorFactionProgressionInfo(PVP_RANK_FACTION)
		return PVP_RANK_NUMBER:format(id), RankTitle(id), info ~= nil and (info.renownLevel or 0) >= id
	elseif kind == "honor" then
		local info = C_CurrencyInfo.GetCurrencyInfo(HONOR)
		return BreakUpLargeNumbers(id) .. " " .. (info and info.name or "Honor"), "", info ~= nil and info.quantity >= id
	elseif kind == "currency" then
		local info = C_CurrencyInfo.GetCurrencyInfo(id)
		return count .. " " .. (info and info.name or source[2]), "", info ~= nil and info.quantity >= count
	elseif kind == "money" then
		-- To the silver: a good name with the vendor's faction changes the rest.
		return GetMoneyString(math.floor(id / 100 + 0.5) * 100), "", GetMoney() >= id
	elseif kind == "rep" then
		local faction = C_Reputation.GetFactionDataByID(id)
		return source[2], source[3], faction ~= nil and faction.reaction >= (count or 0)
	elseif kind == "item" then
		local name = ItemName(id, source[2])
		return count and count .. " " .. name or name, source[3], (C_Item.GetItemCount(id, true) or 0) >= (count or 1)
	end
	local place = source[3]
	if kind == "quest" then
		-- The dungeon sets come in four parts, each after the one before.
		if count then
			place = place .. "\n" .. (count > 0 and ("Part %d of 4"):format(count) or "End of a quest chain")
		end
		return "Quest: " .. source[2], place, true
	end
	return source[2], place, true
end

local function SourceLine(entry)
	local sources = GetSources(entry)
	local source = sources[1]
	if not source then
		return ""
	elseif source[1] == "item" then
		return "Rare piece and " .. PVP_RANK_NUMBER:format(sources[2][5]) .. " seal"
	end
	if source[1] == "quest" then
		return "Quest: " .. source[3]
	end
	return source[3] ~= "" and source[2] .. ", " .. source[3] or source[2]
end

-- The client's own name for the item once it has it, in the player's language.
local function SetEntryName(fontString, entry)
	if entry.enchant then
		fontString:SetText(entry.enchant.name)
		fontString:SetTextColor(GREEN_FONT_COLOR:GetRGB())
		return
	end
	local itemID = entry.itemID
	local known = ns.Sources[itemID] or {}
	local name, _, quality = C_Item.GetItemInfo(itemID)
	fontString:SetText(name or known.name or "")
	local r, g, b = C_Item.GetItemQualityColor(quality or known.quality or 1)
	fontString:SetTextColor(r, g, b)
end

-- The item to show or link: the thing itself, or the kit or arcanum an enchant comes as.
local function EntryItem(entry)
	return entry.itemID or entry.enchant.item
end

local function EntryIcon(entry)
	local itemID = EntryItem(entry)
	return itemID and C_Item.GetItemIconByID(itemID) or ENCHANT_ICON
end

local function OnEntryClick(entry)
	local itemID = EntryItem(entry)
	if itemID and IsModifiedClick() then
		local _, link = C_Item.GetItemInfo(itemID)
		return link and HandleModifiedItemClick(link)
	end
end

local function ShowEntryTooltip(owner, entry)
	local itemID = EntryItem(entry)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	if itemID then
		GameTooltip:SetItemByID(itemID)
	else
		GameTooltip:SetSpellByID(entry.enchant.spell)
	end
	GameTooltip:Show()
end

-- One piece per slot: the best one the player has, else the best there is.
local function SetPieces(set, spec)
	local bySlot, order = {}, {}
	for _, itemID in ipairs(set.items) do
		local kind = ns.GetItemType(itemID)
		local slot = kind and kind <= 10 and kind or itemID
		local score = ns.ScoreItem(itemID, spec) + (ns.IsOwned(itemID) and 100000 or 0)
		if not bySlot[slot] then
			table.insert(order, slot)
		end
		if not bySlot[slot] or score > bySlot[slot].score then
			bySlot[slot] = { itemID = itemID, score = score }
		end
	end

	local pieces = {}
	for _, slot in ipairs(order) do
		table.insert(pieces, bySlot[slot].itemID)
	end
	return pieces
end

-- Two weapons are only for who can wield both.
local function CanWield(set, spec)
	if spec.style ~= "dual" then
		return false
	end
	for _, itemID in ipairs(set.items) do
		if not ns.Judge(itemID, spec) then
			return false
		end
	end
	return true
end

local function SetWorth(set, spec)
	local total, pieces = 0, SetPieces(set, spec)
	for _, itemID in ipairs(pieces) do
		total = total + ns.ScoreItem(itemID, spec)
	end
	return total / #pieces / set.ilvl
end

-- PvP sets, heavy on stamina, are held against their own kind, and so are weapons.
local function SetKind(set)
	return set.weapons and "weapons" or set.pvp or 0
end

function ns.GetSets(spec)
	local sets, best = {}, {}
	for _, set in ipairs(ns.Sets) do
		if set.classes[ns.CLASS] and (set.side == 0 or set.side == ns.Side()) and set.level >= UnitLevel("player") - LEVELS_BEHIND and (not set.weapons or CanWield(set, spec)) then
			local worth = SetWorth(set, spec)
			local kind = SetKind(set)
			best[kind] = math.max(best[kind] or 0, worth)
			table.insert(sets, { set = set, worth = worth })
		end
	end

	local fitting = {}
	for _, entry in ipairs(sets) do
		if entry.worth >= best[SetKind(entry.set)] * SET_FIT then
			table.insert(fitting, { key = entry.set.id, name = entry.set.name, items = SetPieces(entry.set, spec), versus = entry.set.pvp and spec.versus })
		end
	end
	return fitting
end

local function OwnSide(items)
	local own = {}
	for _, itemID in ipairs(items) do
		table.insert(own, ns.OwnSideItem(itemID))
	end
	return own
end

PaperDollGearSectionMixin = {}

function PaperDollGearSectionMixin:Init(data)
	self.Name:SetText(data.name)
end

PaperDollGearSetMixin = {}

function PaperDollGearSetMixin:Init(data)
	self.data = data
	self.Name:SetText(data.name)
	if data.owned == data.total then
		self.Count:SetText(CreateAtlasMarkup("common-icon-checkmark", 14, 14))
	else
		self.Count:SetFormattedText("%d/%d", data.owned, data.total)
	end
	self.StateIcon:SetAtlas(data.expanded and "common-button-list-minus" or "common-button-list-plus", TextureKitConstants.UseAtlasSize)
end

function PaperDollGearSetMixin:OnClick()
	PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	ns.Panel.expanded[self.data.key] = not self.data.expanded
	ns.Panel:Update()
end

local HOVER_ALPHA = 0.1

local HIGHLIGHT_SIDE, HIGHLIGHT_MIDDLE = "charactercreate-customize-dropdown-linemouseover-side", "charactercreate-customize-dropdown-linemouseover-middle"
local CORNER = 6

-- The highlight of Blizzard's ReputationEntryTemplate, for a row of any height: theirs stretches with the row,
-- here the round corners keep their shape and only what is between them grows.
local function CreateHighlight(row, room)
	local info = C_Texture.GetAtlasInfo(HIGHLIGHT_SIDE)
	local share = math.min(info.width / info.height, 0.5)
	row.Highlight = {}
	local function Part(atlas, left, right, top, bottom)
		local part = row:CreateTexture(nil, "BACKGROUND", nil, -8)
		part:SetAtlas(atlas)
		part:SetTexCoord(left, right, top, bottom)
		part:SetAlpha(0)
		table.insert(row.Highlight, part)
		return part
	end
	local function Side(point, left, right)
		local top, bottom = Part(HIGHLIGHT_SIDE, left, right, 0, share), Part(HIGHLIGHT_SIDE, left, right, 1 - share, 1)
		top:SetSize(CORNER, CORNER)
		top:SetPoint("TOP" .. point, 0, room)
		bottom:SetSize(CORNER, CORNER)
		bottom:SetPoint("BOTTOM" .. point, 0, -room)
		local between = Part(HIGHLIGHT_SIDE, left, right, share, 1 - share)
		between:SetPoint("TOPLEFT", top, "BOTTOMLEFT")
		between:SetPoint("BOTTOMRIGHT", bottom, "TOPRIGHT")
		return top, bottom
	end
	local topLeft = Side("LEFT", 0, 1)
	local _, bottomRight = Side("RIGHT", 1, 0)
	local middle = Part(HIGHLIGHT_MIDDLE, 0, 1, 0, 1)
	middle:SetPoint("TOPLEFT", topLeft, "TOPRIGHT")
	middle:SetPoint("BOTTOMRIGHT", bottomRight, "BOTTOMLEFT")
end

local function SetHighlight(row, alpha)
	for _, region in ipairs(row.Highlight) do
		region:SetAlpha(alpha)
	end
end

PaperDollGearItemMixin = {}

function PaperDollGearItemMixin:OnLoad()
	CreateHighlight(self, 0)
end

function PaperDollGearItemMixin:RefreshHighlight()
	local isSelected = ns.Panel.selected.key == self.data.key
	local alpha = isSelected and 0.2 or self:IsMouseOver() and HOVER_ALPHA or 0
	SetHighlight(self, alpha)
end

function PaperDollGearItemMixin:Init(data)
	self.data = data
	-- An enchant's row shows the piece it goes on.
	self.Icon:SetTexture(data.enchant and GetInventoryItemTexture("player", data.slot) or EntryIcon(data))
	SetEntryName(self.Name, data)
	self.Source:SetText(data.enchant and EnchantLine(data) or SourceLine(data))
	self.Check:SetShown(data.owned)
	self:RefreshHighlight()
end

function PaperDollGearItemMixin:OnClick()
	if OnEntryClick(self.data) then
		return
	end
	PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	ns.Panel:Select(self.data)
end

function PaperDollGearItemMixin:OnEnter()
	self:RefreshHighlight()
	ShowEntryTooltip(self, self.data)
end

function PaperDollGearItemMixin:OnLeave()
	self:RefreshHighlight()
	GameTooltip:Hide()
end

PaperDollGearDetailButtonMixin = {}

function PaperDollGearDetailButtonMixin:OnClick()
	OnEntryClick(ns.Panel.selected)
end

function PaperDollGearDetailButtonMixin:OnEnter()
	ShowEntryTooltip(self, ns.Panel.selected)
end

-- A creature's portrait in place of a source's icon. The client draws one from a display id,
-- which an unseen model finds out; until then, or if it can't, the icon stays.
local FaceMixin = {}
local displays = {}

function FaceMixin:ShowPortrait()
	local display = displays[self.npcID]
	if display then
		local icon = self:GetParent().Icon
		SetPortraitTextureFromCreatureDisplayID(icon, display)
		-- Portraits are round: the middle fills the square.
		icon:SetTexCoord(0.15, 0.85, 0.15, 0.85)
	end
	return display ~= nil
end

function FaceMixin:OnModelLoaded()
	local display = self:GetDisplayInfo()
	if self.npcID and display and display > 0 then
		displays[self.npcID] = display
		self:ShowPortrait()
	end
end

function FaceMixin:SetSource(texture, npcID)
	local changed = npcID ~= self.npcID
	self.npcID = npcID
	if npcID and self:ShowPortrait() then
		return
	end
	local icon = self:GetParent().Icon
	icon:SetTexture(texture)
	icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	if changed then
		self:ClearModel()
		if npcID then
			self:SetCreature(npcID)
		end
	end
end

local function CreateFace(row)
	local face = Mixin(CreateFrame("PlayerModel", nil, row), FaceMixin)
	face:SetAllPoints(row.Icon)
	face:SetAlpha(0)
	face:SetScript("OnModelLoaded", face.OnModelLoaded)
	return face
end

-- A row for an item: its tooltip, and its own page on a click where there is one.
local function SetUpItemRow(row)
	CreateHighlight(row, ROW_ROOM)
	row:SetMouseMotionEnabled(true)
	row:SetMouseClickEnabled(true)
	row:SetScript("OnEnter", function()
		if row.entry then
			SetHighlight(row, ns.Sources[row.entry.itemID] and HOVER_ALPHA or 0)
			ShowEntryTooltip(row, row.entry)
		end
	end)
	row:SetScript("OnLeave", function()
		SetHighlight(row, 0)
		GameTooltip:Hide()
	end)
	row:SetScript("OnMouseUp", function()
		if row.entry and not OnEntryClick(row.entry) and ns.Sources[row.entry.itemID] then
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			SetHighlight(row, 0)
			ns.Panel:Select(row.entry)
		end
	end)
end

-- An item that has no row in the list on the left.
local function LooseEntry(itemID, spec)
	return { kind = "item", key = "option" .. itemID, itemID = itemID, spec = spec, owned = ns.IsOwned(itemID), loose = true }
end

PaperDollGearDetailMixin = {}

function PaperDollGearDetailMixin:OnLoad()
	self.rows = {}
	for i = 1, MAX_SOURCES do
		local row = CreateFrame("Frame", nil, self.ScrollBox.Sources, "CharacterFrameSidePaneIconRowTemplate")
		row.layoutIndex = i
		row.Face = CreateFace(row)
		SetUpItemRow(row)
		self.rows[i] = row
	end

	self.OptionsHeader = CreateFrame("Frame", nil, self.ScrollBox.Sources, "CharacterFrameSidePaneCategoryTemplate")
	self.OptionsHeader.layoutIndex = MAX_SOURCES + 1
	self.OptionsHeader.Label:SetText("Other Options")
	self.options = {}
	for i = 1, ns.MAX_OPTIONS do
		local row = CreateFrame("Frame", nil, self.ScrollBox.Sources, "CharacterFrameSidePaneIconRowTemplate")
		row.layoutIndex = MAX_SOURCES + 1 + i
		SetUpItemRow(row)
		self.options[i] = row
	end

	for _, line in ipairs({ self.Divider, self.BottomLine }) do
		line.Texture:SetWidth(LINE_WIDTH)
		line:SetFrameLevel(self:GetFrameLevel() + ABOVE_ROWS)
	end

	local view = CreateScrollBoxLinearView(8, 8)
	view:SetPanExtent(ROW_EXTENT)
	ScrollUtil.InitScrollBoxWithScrollBar(self.ScrollBox, self.ScrollBar, view)
	self.ScrollBar:SetHideIfUnscrollable(true)
end

-- What else there is for the slot.
function PaperDollGearDetailMixin:ShowOptions(entry)
	local found, purpose = {}, {}
	if entry.itemID then
		found, purpose = ns.GetOptions(entry.itemID, entry.spec)
	end
	self.OptionsHeader:SetShown(#found > 0)
	for i, row in ipairs(self.options) do
		local itemID = found[i]
		row:SetShown(itemID ~= nil)
		if itemID then
			row.entry = LooseEntry(itemID, entry.spec)
			row.Icon:SetTexture(EntryIcon(row.entry))
			SetEntryName(row.Label, row.entry)
			local use = purpose[itemID] and "\n" .. NORMAL_FONT_COLOR:WrapTextInColorCode("Best " .. purpose[itemID]) or ""
			row.Label:SetText(row.Label:GetText() .. use .. "\n" .. HIGHLIGHT_FONT_COLOR:WrapTextInColorCode(SourceLine(row.entry)))
			row:SetHeight(math.max(row.IconSlot:GetHeight(), row.Label:GetStringHeight()))
		end
	end
end

function PaperDollGearDetailMixin:RefreshStar()
	local entry = self.entry
	self.Star:SetShown(entry.itemID ~= nil)
	if entry.itemID then
		local atlas = ns.InMySet(entry.itemID, entry.spec) and "auctionhouse-icon-favorite" or "auctionhouse-icon-favorite-off"
		self.Star:SetNormalAtlas(atlas)
		self.Star:SetHighlightAtlas(atlas)
	end
end

PaperDollGearStarMixin = {}

function PaperDollGearStarMixin:OnClick()
	local entry = ns.Panel.selected
	PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	-- It stays in view, also when its row in My Set goes.
	entry.loose = true
	ns.ToggleMySet(entry.itemID, entry.spec)
	self:OnEnter()
end

function PaperDollGearStarMixin:OnEnter()
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:SetText(ns.InMySet(ns.Panel.selected.itemID, ns.Panel.selected.spec) and "Remove from My Set" or "Add to My Set")
	GameTooltip:Show()
end

local function EntryStatus(entry)
	local done
	if entry.enchant then
		done = entry.owned and "Enchanted"
	elseif entry.owned then
		done = C_Item.IsEquippedItem(entry.itemID) and "Equipped" or "Collected"
	else
		return ns.VerdictText(ns.Judge(entry.itemID, entry.spec))
	end
	return done and CreateAtlasMarkup("common-icon-checkmark", 14, 14) .. " " .. GREEN_FONT_COLOR:WrapTextInColorCode(done)
end

function PaperDollGearDetailMixin:SetEntry(entry)
	local isNew = not self.entry or self.entry.key ~= entry.key
	self.entry = entry
	self:RefreshStar()
	local place = entry.itemID and ns.GetPlace(entry.itemID, entry.spec)
	SetEntryName(self.Name, entry)
	self.ItemButton.Icon:SetTexture(EntryIcon(entry))
	if entry.enchant then
		self.Slot:SetText(EnchantLine(entry))
	else
		local equipLoc = select(4, C_Item.GetItemInfoInstant(entry.itemID))
		local slot = equipLoc and _G[equipLoc] or ""
		local rank = place and ns.RankText(ns.RankNames[ns.GetRank(entry.itemID, entry.spec)], place)
		self.Slot:SetText(rank and slot .. "\n" .. rank or slot)
	end
	self.Status:SetText(EntryStatus(entry) or " ")

	local sources = GetSources(entry)
	for i, row in ipairs(self.rows) do
		local source = sources[i]
		row:SetShown(source ~= nil)
		row.entry = source and source[1] == "item" and LooseEntry(source[5], entry.spec or ns.GetSpec()) or false
		if source then
			row.Face:SetSource(SourceIcon(source), (source[1] == "drop" or source[1] == "vendor" or source[1] == "quest") and source[5] or nil)
			-- As at a vendor's: what the player is short of is red.
			local title, place, met = SourceText(source)
			title = (met or entry.owned) and title or RED_FONT_COLOR:WrapTextInColorCode(title)
			row.Label:SetText(place ~= "" and title .. "\n" .. HIGHLIGHT_FONT_COLOR:WrapTextInColorCode(place) or title)
			row:SetHeight(math.max(row.IconSlot:GetHeight(), row.Label:GetStringHeight()))
		end
	end
	self:ShowOptions(entry)
	self.ScrollBox.Sources:Layout()
	self.ScrollBox:FullUpdate(ScrollBoxConstants.UpdateImmediately)
	-- It stays where it is while the same item is only refreshed.
	if isNew then
		self.ScrollBox:ScrollToBegin(ScrollBoxConstants.NoScrollInterpolation)
	end
end

PaperDollGearFrameMixin = {}

function PaperDollGearFrameMixin:OnHide()
	ns.ResetSpec()
end

function PaperDollGearFrameMixin:OnLoad()
	ns.Panel = self
	self.expanded = { my = true, raid = true }

	local templates = { section = "PaperDollGearSectionTemplate", set = "PaperDollGearSetTemplate", item = "PaperDollGearItemTemplate" }
	local function Initializer(frame, data)
		frame:Init(data)
	end
	local view = CreateScrollBoxListLinearView(4, 10, 6, 6, 3)
	view:SetElementFactory(function(factory, data)
		factory(templates[data.kind], Initializer)
	end)
	ScrollUtil.InitScrollBoxListWithScrollBar(self.ScrollBox, self.ScrollBar, view)

	self.SpecDropdown:SetWidth(150)
	self.SpecDropdown:SetupMenu(function(_, root)
		for _, spec in ipairs(ns.ClassSpecs) do
			root:CreateRadio(spec.name, function(choice) return ns.GetSpec() == choice end, ns.SetSpec, spec)
		end
	end)

	self:RegisterEvent("GET_ITEM_INFO_RECEIVED")
	self:SetScript("OnEvent", function(_, _, _, success)
		if success then
			self:QueueUpdate()
		end
	end)
	self:SetupTab()
end

-- Item names arrive one by one the first time: draw once for the lot.
function PaperDollGearFrameMixin:QueueUpdate()
	if self:IsShown() and not self.queued then
		self.queued = true
		C_Timer.After(0.2, function()
			self.queued = false
			ns.Refresh()
		end)
	end
end

function PaperDollGearFrameMixin:Update()
	local spec = ns.GetSpec()
	if not spec then
		return
	end
	if self.shownSpec ~= spec then
		self.shownSpec = spec
		self.selected = false
		self.SpecDropdown:GenerateMenu()
	end

	local rows, first, firstMissing = {}, nil, nil
	local listed = {}
	local function AddEntries(key, name, entries)
		local set = { kind = "set", key = key, name = name, expanded = self.expanded[key] or false, owned = 0, total = #entries }
		table.insert(rows, set)
		for _, entry in ipairs(entries) do
			entry.kind = "item"
			set.owned = set.owned + (entry.owned and 1 or 0)
			listed[entry.key] = entry
			first = first or entry
			firstMissing = firstMissing or (not entry.owned and entry or nil)
			if set.expanded then
				table.insert(rows, entry)
			end
		end
	end

	local function AddSet(key, name, items, versus)
		local entries = {}
		for _, itemID in ipairs(items) do
			table.insert(entries, { key = versus and "pvp" .. itemID or itemID, itemID = itemID, spec = versus or spec, owned = ns.IsOwned(itemID) })
		end
		AddEntries(key, name, entries)
	end

	local enchants = {}
	for _, pair in ipairs(spec.enchants) do
		local slot, enchant = pair[1], ns.Enchants[pair[2]]
		table.insert(enchants, { key = "enchant" .. slot, enchant = enchant, slot = slot, owned = ns.HasEnchant(slot, enchant) or false })
	end

	local function AddMySet(key, name, from)
		local mine, chosenFor = ns.GetMySet(from)
		if #mine > 0 then
			local entries = {}
			for _, itemID in ipairs(mine) do
				table.insert(entries, { key = key .. itemID, itemID = itemID, spec = chosenFor[itemID] == "pvp" and from.versus or from, owned = ns.IsOwned(itemID) })
			end
			AddEntries(key, name, entries)
		end
	end
	AddMySet("my", "My Set", spec)
	-- The picks for the other specs stay in sight.
	for _, other in ipairs(ns.ClassSpecs) do
		if other ~= spec then
			AddMySet("my" .. other.name, ("My Set (%s)"):format(other.name), other)
		end
	end
	AddSet("raid", ns.RankNames[2], OwnSide(spec.raid))
	AddSet("pvp", ns.RankNames[3], OwnSide(spec.pvp), spec.versus)
	AddSet("preraid", ns.RankNames[1], OwnSide(spec.preraid))
	AddEntries("enchants", "Best Enchants", enchants)
	table.insert(rows, { kind = "section", name = "Sets" })
	for _, set in ipairs(ns.GetSets(spec)) do
		AddSet(set.key, set.name, set.items, set.versus)
	end

	local selected = self.selected
	if selected and not listed[selected.key] and selected.loose then
		selected.owned = ns.IsOwned(selected.itemID)
	else
		selected = selected and listed[selected.key] or firstMissing or first
	end
	self.selected = selected
	self.ScrollBox:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)
	self.Detail:SetEntry(self.selected)
end

function PaperDollGearFrameMixin:Select(entry)
	self.selected = entry
	self.ScrollBox:ForEachFrame(function(frame, data)
		if data.kind == "item" then
			frame:RefreshHighlight()
		end
	end)
	self.Detail:SetEntry(entry)
end

-- The tab stands outside Blizzard's own lists (CHARACTERFRAME_SUBFRAMES, ModeTabs.Tabs), which would taint the
-- character frame. It follows them through hooks instead.
function PaperDollGearFrameMixin:SetupTab()
	local tab = CreateFrame("Frame", "PaperDollGearCharacterTab", CharacterFrame.ModeTabs, "LargeSideTabButtonTemplate")
	tab.tooltipText = TITLE
	tab.Icon:SetTexture(TAB_ICON)
	tab:SetFillToInterior(true)
	tab:SetChecked(false)
	tab:SetCustomOnMouseUpHandler(function(_, button, upInside)
		if button == "LeftButton" and upInside then
			self:Open()
		end
	end)
	self.Tab = tab

	hooksecurefunc(CharacterFrame, "UpdateTabLayout", function() self:PlaceTab() end)
	hooksecurefunc(CharacterFrame, "ShowSubFrame", function() self:Hide() end)
	hooksecurefunc(CharacterFrame, "RefreshDisplay", function() self:Decorate() end)
	hooksecurefunc(CharacterFrame, "RefreshRightPane", function() self:Decorate() end)
	hooksecurefunc(CharacterFrame, "UpdateTitle", function() self:DecorateTitle() end)
	hooksecurefunc(CharacterFrame, "UpdatePortrait", function() self:DecoratePortrait() end)
	self:PlaceTab()
end

function PaperDollGearFrameMixin:PlaceTab()
	local last
	for _, tab in ipairs(CharacterFrame.ModeTabs.Tabs) do
		last = tab:IsShown() and tab or last
	end
	self.Tab:ClearAllPoints()
	self.Tab:SetPoint("TOPLEFT", last or CharacterFrame.ModeTabs, last and "BOTTOMLEFT" or "TOPLEFT", 0, last and -2 or 0)
end

function PaperDollGearFrameMixin:Open()
	if self:IsShown() then
		return
	end
	self:Show()
	for _, name in ipairs(CHARACTERFRAME_SUBFRAMES) do
		local frame = _G[name]
		if frame and frame:IsShown() then
			frame:Hide()
		end
	end
	self:Decorate()
	self:DecorateTitle()
	self:DecoratePortrait()
end

function PaperDollGearFrameMixin:Decorate()
	local open = self:IsShown()
	self.Tab:SetChecked(open)
	if open then
		for _, tab in ipairs(CharacterFrame.ModeTabs.Tabs) do
			tab:SetChecked(false)
		end
		CharacterFrame.RightPaneHost.StoneBg:Hide()
		self.Detail:SetShown(not CharacterFrame:IsRightPaneCollapsed())
	end
end

function PaperDollGearFrameMixin:DecorateTitle()
	if self:IsShown() then
		CharacterFrame:SetTitleColor(NORMAL_FONT_COLOR)
		CharacterFrame:SetTitle(TITLE)
	end
end

function PaperDollGearFrameMixin:DecoratePortrait()
	if self:IsShown() then
		SetPortraitTexture(CharacterFrame:GetPortrait(), "player")
	end
end
