-- HearthAndHustle / Modules / Finder.lua
-- Find NPCs (/hh find, hub page "Find NPCs"): the nearest trainer, innkeeper,
-- mailbox, flight master, anvil, forge and so on, who sells an item, and a search
-- by name or title.
--
-- Who offers a service is Data/NpcCatalog.lua: reference records, not a live scan.
-- With the quest database installed, its places and titles are used (measured
-- 2026-12-19 on 294 service NPCs the owner had met: where the two disagree by more
-- than a few yards it is the better one), and it answers who sells an item. Where
-- the recorder saw this player talk to an NPC, that place wins over both, an NPC
-- nobody lists is added, and the items seen in the shop count as sold there.
--
-- Read-only until a click or a typed command, which sets one ordinary waypoint
-- (source.type = "find"); the next one replaces it.
local _, FP = ...
local U, API = FP.Util, FP.API
local F = FP:NewModule("Finder")

-- Forever reshaped these maps. A Classic percentage on one ("~" in the catalog) is
-- turned into a world position with the Classic bounds, and the game places that on
-- today's map: continent, min north, min west, max north, max west (yards).
local CLASSIC = {
	[1412] = { 1, -3697.9165, -3089.5833, -272.9167, 2047.9166 },
	[1423] = { 0, 1218.75, -6056.25, 3799.9998, -2185.4165 },
	[1433] = { 0, -10022.916, -3741.6665, -8575, -1570.8332 },
	[1453] = { 0, -9175.205, 36.7006, -8278.8506, 1380.9714 },
}
local MOVED = 2   -- an NPC with this few places on a map stands still: where you met it wins

-- key, button text, what one of them is called, words accepted after /hh find
F.services = {
	{ "mailbox", "Mailbox", "mailbox", "mail", "post" },
	{ "innkeeper", "Innkeeper", "innkeeper", "inn" },
	{ "flight", "Flight master", "flight master", "flight", "fp", "flightpath", "flight path", "wind rider", "gryphon" },
	{ "repair", "Repair", "repair vendor", "repairs" },
	{ "vendor", "Merchant", "merchant", "vendor" },
	{ "banker", "Bank", "banker", "bank" },
	{ "auctioneer", "Auction house", "auctioneer", "auction", "ah" },
	{ "stablemaster", "Stable master", "stable master", "stable", "stables" },
	{ "spirithealer", "Spirit healer", "spirit healer", "graveyard" },
	{ "battlemaster", "Battlemaster", "battlemaster", "bg" },
	{ "meetingstone", "Meeting stone", "meeting stone" },
	{ "class", "Class trainer", "class trainer", "trainer" },
	{ "trainer_weapon", "Weapon master", "weapon master", "weapon", "weapons", "weapon trainer" },
	{ "trainer_riding", "Riding trainer", "riding trainer", "riding" },
	{ "trainer_pet_hunter", "Pet trainer", "pet trainer", "pet", class = "HUNTER" },
}
F.professions = {}
for _, name in ipairs({ "Alchemy", "Blacksmithing", "Cooking", "Enchanting", "Engineering", "First Aid",
	"Fishing", "Herbalism", "Leatherworking", "Mining", "Skinning", "Tailoring" }) do
	local word = name:lower()
	table.insert(F.professions, { "trainer_profession_" .. word:gsub(" ", ""), name, word .. " trainer", word })
end

-- Where a recipe is made. objects: the names the quest database has for one; it does
-- not say which fires can be cooked on, so only the names of cooking fires are taken.
-- inside: also the ones in dungeons, shown at the entrance. typed: no button.
F.workplaces = {
	{ "anvil", "Anvil", "anvil", "anvils", objects = { "Anvil", "Stone Anvil", "Blacksmith's Anvil", "The Great Anvil", "The Burning Anvil", "Grimand's Anvil" } },
	{ "forge", "Forge", "forge", "forges", "smelter", "smelting", objects = { "Forge", "Heated Forge", "The Great Forge", "Thunder Bluff Forge", "Dredan's Forge" } },
	{ "cookingfire", "Cooking fire", "cooking fire", "fire", "campfire", "stove", objects = { "Campfire", "Dwarven Campfire", "Crackling Campfire",
		"Flickering Campfire", "Cooking Fire", "Stove", "Potbelly Stove", "Cozy Fire", "Warm Fire", "Roaring Fire", "Bonfire", "Table Cooker" } },
	{ "moonwell", "Moonwell", "moonwell", "moonwells", objects = { "Moonwell" } },
	{ "alchemylab", "Alchemy lab", "alchemy lab", "lab", inside = true, objects = { "Alchemy Lab" } },
	{ "blackforge", "Black Forge", "black forge", inside = true, typed = true, objects = { "The Black Forge" } },
	{ "blackanvil", "Black Anvil", "black anvil", inside = true, typed = true, objects = { "The Black Anvil" } },
}
-- Tools a vendor sells: item id, button text.
F.tools = { { 2901, "Mining pick" }, { 5956, "Blacksmith hammer" }, { 7005, "Skinning knife" }, { 6256, "Fishing pole" }, { 4471, "Flint and tinder" } }

local function each(fn)
	for _, list in ipairs({ F.services, F.professions, F.workplaces }) do
		for _, s in ipairs(list) do fn(s) end
	end
end

-- "class" is the trainer of the player's own class.
local function keyOf(service)
	if service ~= "class" then return service end
	local class = API.GetCharInfo().class
	return class and "trainer_class_" .. class:lower() or nil
end

function F:ServiceName(service)
	local name
	each(function(s) if s[1] == service then name = s[3] end end)
	return name or service
end

-- What the player typed after /hh find, as a service; nil when it is a name.
function F:ServiceFor(text)
	text = U.Trim(text):lower()
	local found
	each(function(s)
		if s[1] == text or s[2]:lower() == text then found = s[1] end
		for i = 3, #s do if s[i] == text then found = s[1] end end
	end)
	return found
end

-------------------------------------------------------------------------------
-- The catalog, read on first use
-------------------------------------------------------------------------------
function F:Catalog()
	if self.entries then return self.entries end
	local entries = {}
	for line in (FP.NpcCatalog or ""):gmatch("[^\n]+") do
		local id, name, title, fac, services, places = line:match("^(%-?%d+)\t([^\t]+)\t([^\t]*)\t([AH]*)\t([^\t]+)\t(.+)$")
		if id then
			local e = { id = tonumber(id), name = name, title = title ~= "" and title or nil, fac = fac, services = {}, points = {} }
			for s in services:gmatch("[^,]+") do e.services[s] = true end
			for old, m, x, y in places:gmatch("(~?)(%d+):(%d+),(%d+)") do
				e.points[#e.points + 1] = { mapID = tonumber(m), x = tonumber(x) / 10000, y = tonumber(y) / 10000, classic = old == "~" or nil }
			end
			if not e.title then e.title = API.GetCreatureTitle(e.id) end
			entries[e.id] = e
		end
	end
	self.entries, self.others = entries, {}
	return entries
end

-- The services of an NPC only the recorder knows. A trainer counts for a profession
-- when every skill it lists is that one; another trainer's kind is not recorded.
local function recordedServices(id, n)
	local out, flags = {}, n.flags or {}
	if flags.vendor then out.vendor = true end
	if flags.taxi then out.flight = true end
	if flags.inn then out.innkeeper = true end
	local t = flags.trainer and FP.db.data.trainers[id]
	if t then
		local skill, mixed
		for _, s in pairs(t.services or {}) do
			if s.skill then mixed = mixed or (skill and skill ~= s.skill); skill = s.skill end
		end
		out.trainer = true
		for _, p in ipairs(F.professions) do
			if t.tradeskill and skill == p[2] and not mixed then out[p[1]] = true end
		end
	end
	return next(out) and out or nil
end

local function spokenTo(n)
	local f = n and n.flags
	return f and (f.vendor or f.trainer or f.taxi or f.inn) and true or false
end

-- The places of an entry: the quest database's, else the catalog's, corrected by
-- where this player met the NPC. An NPC with few places on a map stands still, so
-- the meeting replaces them; one that walks keeps its other places.
function F:Points(e)
	local points = e.ref
	if not points then
		points = e.points or {}
		if e.id > 0 and not e.recorded and API.QuestDatabaseStatus() then
			local listed = API.GetCreaturePlaces(e.id)
			if listed and #listed.points > 0 then points = listed.points end
			e.ref = points
		end
	end
	local n = FP.db.data.npcs[e.id]
	if not spokenTo(n) then return points end
	local seen, count, merged = {}, {}, {}
	for _, p in ipairs(n.pos or {}) do
		if U.ValidMapPoint(p.m, p.x, p.y) then seen[p.m] = { mapID = p.m, x = p.x, y = p.y, met = true } end
	end
	for _, p in ipairs(points) do count[p.mapID] = (count[p.mapID] or 0) + 1 end
	for _, p in ipairs(points) do
		if not (seen[p.mapID] and count[p.mapID] <= MOVED) then merged[#merged + 1] = p end
	end
	for _, p in pairs(seen) do merged[#merged + 1] = p end
	return merged
end

-- One NPC by id: from the catalog, from the recorder, or a seller only the quest
-- database knows.
function F:Entry(id)
	local e = self:Catalog()[id] or self.others[id]
	if e then return e end
	local n = FP.db.data.npcs[id]
	local title, fac = API.GetCreatureTitle(id)
	local services = n and n.n and recordedServices(id, n)
	if services then
		-- met by this account, whose characters may be of both factions
		e = { id = id, name = n.n, title = title, fac = fac or "AH", services = services }
		return e     -- not kept: the recorder may learn more about it
	end
	local listed = fac and API.GetCreaturePlaces(id)
	if not listed then return nil end
	e = { id = id, name = listed.name, title = title, fac = fac, services = { vendor = true }, ref = listed.points }
	self.others[id] = e
	return e
end

-- Everyone who offers a service.
function F:Entries()
	local list, known = {}, self:Catalog()
	for _, e in pairs(known) do list[#list + 1] = e end
	for id, n in pairs(FP.db.data.npcs) do
		if not known[id] and spokenTo(n) then list[#list + 1] = self:Entry(id) end
	end
	return list
end

-- A place on today's map, or nil while the game cannot convert a Classic one:
-- a place hundreds of yards off would be worse than none.
function F:Place(p)
	if not p.classic then return p end
	if p.today then return p.today end
	local b = CLASSIC[p.mapID]
	if not b then return nil end
	local id, x, y = API.GetMapPosFromWorld(b[1], b[4] - p.y * (b[4] - b[2]), b[5] - p.x * (b[5] - b[3]), p.mapID)
	if id ~= p.mapID or not U.ValidMapPoint(id, x, y) then return nil end
	p.today = { mapID = id, x = x, y = y }
	return p.today
end

-------------------------------------------------------------------------------
-- Looking
-------------------------------------------------------------------------------
-- "Ice-cold milk" and "Xen'to" as plain words.
local function plain(text)
	return U.Trim((tostring(text or ""):lower():gsub("'", ""):gsub("[^%w\128-\255]+", " ")))
end
-- The words of a search; "apples" also finds an apple.
local function wordsOf(text)
	local words = {}
	for w in plain(text):gmatch("%S+") do words[#words + 1] = #w > 3 and w:gsub("s$", "") or w end
	return words
end
-- How well a name answers a search: 1 each word of the search is a word of it, 2 the
-- same for a recipe, pattern or plan (the thing itself comes first), 3 each word starts
-- one, 4 the same for a recipe; nil otherwise. Never a piece from inside a word: "ore"
-- is not Claymore and "forge" not Thriceforged.
local function rankOf(text, words)
	if #words == 0 then return nil end
	local flat = plain(text)
	for _, w in ipairs(words) do if not flat:find(w, 1, true) then return nil end end
	local have, whole = wordsOf(flat), true
	for _, w in ipairs(words) do
		local equal, starts = false, false
		for _, h in ipairs(have) do
			if h == w then equal = true; break end
			if h:sub(1, #w) == w then starts = true end
		end
		if not equal then
			if not starts then return nil end
			whole = false
		end
	end
	local kind = tostring(text):match("^(%a+): ")      -- "Recipe: …", unless asked for
	local teaches = kind and kind:lower() ~= words[1]
	return (whole and 1 or 3) + (teaches and 1 or 0)
end

local function byDistance(a, b)
	if (a.d ~= nil) ~= (b.d ~= nil) then return a.d ~= nil end
	if (a.rank or 0) ~= (b.rank or 0) then return (a.rank or 0) < (b.rank or 0) end
	if a.d and a.d ~= b.d then return a.d < b.d end
	local x, y = a.item and a.item.name or a.entry.name, b.item and b.item.name or b.entry.name
	if x ~= y then return x < y end
	return tostring(a.key) < tostring(b.key)
end

-- The nearest place of an NPC that passes the filters: a row, or nil.
local function rowFor(self, e, opts, here, mine)
	if opts.faction and mine and e.fac ~= "" and not e.fac:find(mine, 1, true) then return nil end
	local best, bestD
	for _, raw in ipairs(self:Points(e)) do
		local p = (not opts.zone or raw.mapID == here.mapID) and self:Place(raw)
		if p then
			local d = FP.Pos:DistanceTo(p)
			if not best or (d and (not bestD or d < bestD)) then best, bestD = p, d end
		end
	end
	return best and { key = e.id, entry = e, point = best, d = bestD, service = opts.service } or nil
end
local function myFaction() return ({ Horde = "H", Alliance = "A" })[API.GetCharInfo().faction or ""] end

-------------------------------------------------------------------------------
-- Workplaces: anvil, forge, cooking fire …
-------------------------------------------------------------------------------
local TOWN, CELL, SAME = 150, 150, 100   -- yards

-- The database does not say whose an anvil is. The people with a service around it do:
-- only Alliance ones means an Alliance town. Nobody around means no town.
local function townsfolk(self)
	local cells = {}
	for _, e in pairs(self:Catalog()) do
		local points = e.id > 0 and e.fac ~= "" and self:Points(e) or {}
		if #points <= 4 then      -- not the ones who walk about
			for _, raw in ipairs(points) do
				local p = self:Place(raw)
				local c, x, y
				if p then c, x, y = FP.Pos:WorldOf(p) end
				if x then
					local key = c .. ":" .. math.floor(x / CELL) .. ":" .. math.floor(y / CELL)
					cells[key] = cells[key] or {}
					table.insert(cells[key], { x = x, y = y, fac = e.fac })
				end
			end
		end
	end
	return function(point)
		local c, x, y = FP.Pos:WorldOf(point)
		if not x then return "AH", nil end
		local n = { A = 0, H = 0, AH = 0 }
		for i = -1, 1 do
			for j = -1, 1 do
				for _, who in ipairs(cells[c .. ":" .. (math.floor(x / CELL) + i) .. ":" .. (math.floor(y / CELL) + j)] or {}) do
					if U.Distance(x, y, who.x, who.y) <= TOWN then n[who.fac] = (n[who.fac] or 0) + 1 end
				end
			end
		end
		local fac = n.A > 0 and n.H == 0 and n.A >= n.AH and "A" or n.H > 0 and n.A == 0 and n.H >= n.AH and "H" or "AH"
		return fac, n.A + n.H + n.AH > 0
	end
end

-- Every workplace, read once per session and not in a fight. nil while it cannot be.
function F:Workplaces()
	if self.places then return self.places end
	if API.InCombat() then return nil end
	local wanted, inside = {}, {}
	for _, w in ipairs(self.workplaces) do
		inside[w[1]] = w.inside
		for _, name in ipairs(w.objects) do wanted[name] = w[1] end
	end
	local found = API.FindObjectPlaces(wanted)
	if not found then return nil end
	local owner, places = townsfolk(self), {}
	for i, p in ipairs(found) do
		if not p.inside or inside[p.key] then
			local fac, town = "AH", nil
			if not p.inside then fac, town = owner(p) end
			places[#places + 1] = { service = p.key, point = p, key = "place:" .. i, wild = town == false,
				entry = { name = p.name, title = p.inside and "inside " .. p.inside or nil, fac = fac, services = {} } }
		end
	end
	self.places = places
	return places
end

local function isWorkplace(key)
	for _, w in ipairs(F.workplaces) do if w[1] == key then return true end end
	return false
end

-- Like F:Rows. Several within a few steps of each other (five anvils in one smithy
-- district) are one row: the nearest.
local function workplaceRows(self, key, opts)
	local here, mine, all, rows = FP.Pos:Refresh(true), myFaction(), {}, {}
	for _, w in ipairs(self:Workplaces() or {}) do
		if w.service == key and (not opts.zone or w.point.mapID == here.mapID)
			and not (opts.faction and mine and not w.entry.fac:find(mine, 1, true)) then
			all[#all + 1] = { key = w.key, entry = w.entry, point = w.point, d = FP.Pos:DistanceTo(w.point), wild = w.wild }
		end
	end
	table.sort(all, byDistance)
	for _, row in ipairs(all) do
		local c, x, y = FP.Pos:WorldOf(row.point)
		local beside = false
		for _, kept in ipairs(rows) do
			local kc, kx, ky = FP.Pos:WorldOf(kept.point)
			if x and kx and c == kc and kept.entry.title == row.entry.title and U.Distance(x, y, kx, ky) <= SAME then beside = true; break end
		end
		if not beside then rows[#rows + 1] = row end
	end
	return rows
end

-- opts: service, text, faction (only those who serve mine), zone (only this map).
-- One row per NPC at its nearest place, nearest first; then the ones whose distance
-- is unknown (another continent, or no position here), by name.
function F:Rows(opts)
	opts = opts or {}
	local key = opts.service and keyOf(opts.service)
	if opts.service and not key then return {} end
	if key and isWorkplace(key) then return workplaceRows(self, key, opts) end
	local words = U.Trim(opts.text) ~= "" and wordsOf(opts.text)
	local here, mine, rows = FP.Pos:Refresh(true), myFaction(), {}
	for _, e in ipairs(self:Entries()) do
		local rank = words and rankOf(e.name .. " " .. (e.title or ""), words)
		if (not key or e.services[key]) and (not words or rank) then
			local row = rowFor(self, e, opts, here, mine)
			if row then row.rank = rank or nil; rows[#rows + 1] = row end
		end
	end
	table.sort(rows, byDistance)
	return rows
end

-------------------------------------------------------------------------------
-- Items: who sells it
-------------------------------------------------------------------------------
-- The names of everything a vendor is listed for, read in steps while the page is
-- open, or at once for a typed command (once per session). True when complete.
function F:Index(all)
	local s = self.sold
	if s and s.done then return true end
	if all then
		-- about half a second of reading: never in a fight
		if API.InCombat() and API.QuestDatabaseStatus() then return false end
		repeat s = API.ScanSoldItems(s, 5000) until s.done
		self.sold = s
		return true
	end
	if not API.QuestDatabaseStatus() then self.sold = API.ScanSoldItems(s); return true end
	if self.indexing then return false end
	self.indexing = true
	FP.After(API.InCombat() and 2 or .05, function()
		self.indexing = nil
		if not API.InCombat() then self.sold = API.ScanSoldItems(self.sold, 800) end
		if self.sold and self.sold.done then FP:Fire("FINDER_CHANGED")
		elseif FP.Hub.frame and FP.Hub.frame:IsShown() and FP.Hub.selected == "npcs" then self:Index() end
	end)
	return false
end

-- item id -> the merchants this player saw it on sale at
local function seenOnSale()
	local out = {}
	for id, n in pairs(FP.db.data.npcs) do
		for item in pairs(type(n.sells) == "table" and n.sells or {}) do
			out[item] = out[item] or {}
			out[item][id] = true
		end
	end
	return out
end

-- Items on sale whose name has the words. Only the one whose name is the text, when
-- there is one ("flash powder"), or the item of a link pasted into the search.
function F:Items(text)
	local id = API.ItemIDFromLink(text)
	if id then
		local _, name = API.GetItemSellers(id)
		return { { id = id, name = name or API.GetItemName(id) or text:match("%[(.-)%]") or ("item " .. id) } }, true
	end
	local words, found, have = wordsOf(text), {}, {}
	if #plain(text) < 3 then return found end
	local exact = {}
	local whole = table.concat(words, " ")
	local function add(item)
		if have[item.id] or not item.name then return end
		have[item.id] = true
		local rank = rankOf(item.name, words)
		if not rank then return end
		item.rank = rank
		found[#found + 1] = item
		if table.concat(wordsOf(item.name), " ") == whole then exact[#exact + 1] = item end
	end
	for _, item in ipairs(self.sold and self.sold.rows or {}) do add(item) end
	for item in pairs(seenOnSale()) do
		if not have[item] then
			local _, name = API.GetItemSellers(item)
			add({ id = item, name = name or API.GetItemName(item) })
		end
	end
	if #exact > 0 then return exact, true end
	return found, false
end

-- Who sells an item, like F:Rows. row.seen: this player saw it on sale there.
function F:Sellers(item, opts, memo)
	opts = opts or {}
	local ids, seen = {}, seenOnSale()[item.id] or {}
	for _, id in ipairs((API.GetItemSellers(item.id))) do ids[id] = true end
	for id in pairs(seen) do ids[id] = true end
	local here, mine, rows = FP.Pos:Refresh(true), myFaction(), {}
	memo = memo or {}
	for id in pairs(ids) do
		if memo[id] == nil then
			local e = self:Entry(id)
			memo[id] = e and rowFor(self, e, opts, here, mine) or false
		end
		local row = memo[id]
		if row then rows[#rows + 1] = { key = row.key, entry = row.entry, point = row.point, d = row.d, item = item, rank = item.rank, seen = seen[id] } end
	end
	table.sort(rows, byDistance)
	return rows
end

-- The search box: the sellers of the one item meant, else each matching item at its
-- nearest seller, together with the people whose name or title matches.
local MAX_ITEMS = 60
function F:Search(opts)
	local rows = self:Rows(opts)
	local service = self:ServiceFor(opts.text)
	if service and isWorkplace(service) then
		for _, row in ipairs(workplaceRows(self, service, opts)) do rows[#rows + 1] = row end
	end
	local items, exact = self:Items(opts.text)
	if exact or #items == 1 then
		for _, item in ipairs(items) do
			for _, row in ipairs(self:Sellers(item, opts)) do row.key = item.id .. ":" .. row.key; rows[#rows + 1] = row end
		end
	else
		local memo = {}
		table.sort(items, function(a, b) if a.rank ~= b.rank then return a.rank < b.rank end if #a.name ~= #b.name then return #a.name < #b.name end return a.id < b.id end)
		for i = 1, math.min(#items, MAX_ITEMS) do
			local row = self:Sellers(items[i], opts, memo)[1]
			if row then row.key = items[i].id .. ":"; rows[#rows + 1] = row end
		end
	end
	table.sort(rows, byDistance)
	return rows
end

function F:RowTitle(row)
	local e = row.entry
	local what = e.title
	if not what then
		-- the service asked for, else the first one it has
		if row.service then what = self:ServiceName(row.service)
		else each(function(s) if not what and e.services[s[1]] then what = s[3] end end) end
	end
	if not what or what:lower() == e.name:lower() then return e.name end
	return e.name .. " (" .. what .. ")"
end

function F:RowLabel(row)
	return (row.item and row.item.name .. ": " or "") .. self:RowTitle(row) .. " — " .. API.GetMapName(row.point.mapID) .. ", "
		.. (row.d and U.FormatDistance(row.d) or FP.Pos.cache.valid and "another continent" or "distance unknown here")
		.. (row.seen and ", seen on sale" or "") .. (row.wild and ", no town there" or "")
end

function F:Guide(row)
	if not row then return nil end
	FP.Waypoints:RemoveBySource("find")
	local wp = FP.Waypoints:Add(row.point.mapID, row.point.x, row.point.y, (row.item and row.item.name .. ": " or "") .. self:RowTitle(row), { source = { type = "find", npc = row.entry.id, key = row.key, item = row.item and row.item.id } })
	if wp then FP:Print("Heading to " .. self:RowLabel(row)) end
	return wp
end

-- The arrow to the first row and the next few in chat. what: "banker", "vendor for …"
local function go(self, rows, what, needsDatabase)
	if #rows == 0 and needsDatabase and not API.QuestDatabaseStatus() then FP:Print("Finding " .. what .. " needs the QuestieDB addon."); return nil end
	if #rows == 0 then FP:Print("No " .. what .. " known for your character."); return nil end
	if not rows[1].d then
		FP:Print(FP.Pos.cache.valid and ("No " .. what .. " known on this continent. The list on the Find NPCs page has the others.")
			or "Your position cannot be read here. Try again outside.")
		return nil
	end
	local wp = self:Guide(rows[1])
	for i = 2, 4 do
		if rows[i] and rows[i].d then FP:Print("  then " .. self:RowLabel(rows[i])) end
	end
	return wp
end

-- The button and the typed service.
function F:Nearest(service)
	local place = isWorkplace(service)
	if place and not self.places and API.InCombat() then FP:Print("The places are read out of combat. Try again after the fight."); return nil end
	return go(self, self:Rows({ service = service, faction = true }), self:ServiceName(service), place)
end

-- The item typed or linked.
function F:NearestSeller(item)
	return go(self, self:Sellers(item, { faction = true }), "vendor for " .. item.name, true)
end

function F:Command(rest)
	rest = U.Trim(rest)
	if rest == "" then FP.Hub:Open("npcs"); return end
	local service = self:ServiceFor(rest)
	if service then self:Nearest(service); return end
	local complete = self:Index(true)
	local people = self:Rows({ text = rest, faction = true })
	local items, exact = self:Items(rest)
	-- A whole item name is meant as the item, unless somebody is called exactly that.
	local named = people[1] and plain(people[1].entry.name) == plain(rest)
	if exact and not named then
		for _, item in ipairs(items) do if self:NearestSeller(item) then return end end
		return
	end
	-- The arrow moves only for whole words: "anvil" is not Elaria Anvilwind (owner's
	-- report, 2026-12-19). A name is a destination anywhere, a title on this continent.
	local words, sure, best = wordsOf(rest), {}, {}
	for _, item in ipairs(items) do
		if best[1] and item.rank < best[1].rank then best = {} end
		if not best[1] or item.rank == best[1].rank then best[#best + 1] = item end
	end
	for _, row in ipairs(people) do
		local e = row.entry
		if rankOf(e.name, words) == 1 or (row.d and row.rank == 1) then sure[#sure + 1] = row end
	end
	if #sure > 0 then
		self:Guide(sure[1])
		for i = 2, math.min(4, #sure) do FP:Print("  also " .. self:RowLabel(sure[i])) end
		if #sure > 4 then FP:Print("  and " .. (#sure - 4) .. " more: /hh find opens the list.") end
		if #best > 0 and best[1].rank <= 2 then FP:Print("  " .. U.Plural(#best, "item") .. " on sale with that name too: search on the Find NPCs page.") end
		return
	end
	if #best == 1 and best[1].rank == 1 then self:NearestSeller(best[1]); return end
	-- several items, or only names with a word that starts like it: the player says which, the arrow stays
	local rows = (#items > 0 or #people > 0) and self:Search({ text = rest, faction = true }) or {}
	-- only the best kind of match: no "Applejack" while there are apples
	local top, kept = math.huge, {}
	for _, row in ipairs(rows) do top = math.min(top, row.rank or 0) end
	for _, row in ipairs(rows) do if (row.rank or 0) == top then kept[#kept + 1] = row end end
	rows = kept
	if #rows > 0 then
		FP:Print("Nothing is called exactly \"" .. rest .. "\", so the arrow stays. " .. U.Plural(#rows, "name") .. " with that in it. Type the full one you want:")
		for i = 1, math.min(6, #rows) do FP:Print("  " .. self:RowLabel(rows[i])) end
		if #rows > 6 then FP:Print("  and " .. (#rows - 6) .. " more on the Find NPCs page.") end
		return
	end
	if not complete then FP:Print("The item list is read out of combat. Try again after the fight."); return end
	FP:Print("Nobody called \"" .. rest .. "\" and no vendor item of that name in the list. "
		.. (self.sold.unavailable and "Finding who sells an item needs the QuestieDB addon." or "Monsters: /hh hunt. Quests: /hh goto."))
end
