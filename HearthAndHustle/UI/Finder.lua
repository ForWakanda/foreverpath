-- HearthAndHustle / UI / Finder.lua
-- Hub page "Find NPCs": one button per service, and a searchable list.
local _, FP = ...
local U, API = FP.Util, FP.API
local P = FP:NewModule("FinderPanel")
local F = FP.Finder

function P:Build(H, p)
	local set = FP.settings.finder
	local search, list
	local function choose(service)
		self.service = service
		search:SetText(""); search:ClearFocus()
		list.page, list.selected = 1, nil
		local wp = F:Nearest(service)
		if wp then list.selected = wp.source.key end
	end
	local function buttons(services)
		local defs = {}
		for _, s in ipairs(services) do
			if not s.class or s.class == API.GetCharInfo().class then
				defs[#defs + 1] = { "find_" .. s[1], s[2], function() choose(s[1]) end }
			end
			if #defs == 5 then H:Actions(p, defs, 5); defs = {} end
		end
		if #defs > 0 then H:Actions(p, defs, 5) end
	end
	H:Section(p, "Nearest: click to point the arrow")
	buttons(F.services)
	H:Section(p, "Nearest profession trainer")
	buttons(F.professions)
	H:Section(p, "Nearest place to craft, and tools")
	local places = {}
	for _, w in ipairs(F.workplaces) do if not w.typed then places[#places + 1] = w end end
	buttons(places)
	local tools = {}
	for _, t in ipairs(F.tools) do
		tools[#tools + 1] = { "find_item" .. t[1], t[2], function()
			local _, name = API.GetItemSellers(t[1])
			self.service = nil
			search:SetText(name or t[2]); search:ClearFocus()
			list.page, list.selected = 1, nil
			local wp = F:NearestSeller({ id = t[1], name = name or t[2] })
			if wp then list.selected = t[1] .. ":" .. wp.source.npc end
		end }
	end
	H:Actions(p, tools, 5)
	H:Section(p, "Search")
	search = H:Field(p, "findSearch", "Item, name or title", "")
	H.controls.findShowing = H:Text(p, "", function()
		local query = U.Trim(search:GetText())
		return (query ~= "" and ("Matching \"" .. query .. "\"") or self.service and ("Showing: " .. F:ServiceName(self.service)) or "Everyone near you") .. ", nearest first."
			.. (query ~= "" and not F:Index() and " Still reading the item list…" or "")
	end, 22)
	list = H:List(p, "findList", function()
		local query = U.Trim(search:GetText())
		if query == "" then return F:Rows({ service = self.service, faction = set.faction, zone = set.zone }) end
		F:Index()
		return F:Search({ text = query, faction = set.faction, zone = set.zone })
	end, function(row) return F:RowLabel(row) end, { count = 8 })
	search:SetScript("OnTextChanged", function()
		if U.Trim(search:GetText()) ~= "" then self.service = nil end
		list.page = 1
		H:Refresh()
	end)
	H:Actions(p, {
		{ "findGuide", "Guide to selected", function() F:Guide(H:Selected(list)) end, enabled = function() return H:Selected(list) ~= nil end },
		{ "findSellers", "All who sell it", function()
			local row = H:Selected(list)
			if row and row.item then search:SetText(row.item.name); list.page, list.selected = 1, nil; FP:Print("Everyone who sells " .. row.item.name .. ".") end
		end, enabled = function() local row = H:Selected(list); return row ~= nil and row.item ~= nil end },
		{ "findAll", "Show everyone near me", function()
			self.service = nil; search:SetText(""); list.page, list.selected = 1, nil
			FP:Print("Showing every service near you.")
		end },
	})
	H:Check(p, "findFaction", "Only my faction", function() return set.faction end, function(v) set.faction = v; list.page = 1 end)
	H:Check(p, "findZone", "Only this zone", function() return set.zone end, function(v) set.zone = v; list.page = 1 end)
	H:Text(p, "Places are reference records and straight-line distances, not a live scan. A trainer, merchant or flight master you have talked to with recording on is shown where you met them. Who sells an item comes from the quest database (QuestieDB) and from the shops you have opened; stock can differ, and holiday vendors are only there in season. Anvils, forges and fires come from QuestieDB too: whose town one is in is judged by the people around it, and not every fire listed was tried for cooking. Also: /hh find weapon master, /hh find ice cold milk, or shift-click an item into /hh find.")
	FP:On("FINDER_CHANGED", function() H:Refresh() end)
end
