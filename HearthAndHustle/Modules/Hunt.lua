-- HearthAndHustle / Modules / Hunt.lua
-- Rare hunt (/hh hunt <creature>). The places the quest database lists for a
-- named creature become the stops of a round: markers on the world map and the
-- minimap, and the arrow walks them in the shortest order. A stop is ticked
-- when the player passes within CHECK_RADIUS; when all are ticked the round is
-- over and the next one starts ("not on this layer: change layer, go again").
--
-- The addon cannot see a creature that is not a unit. It alerts when the
-- hunted creature becomes one the client shows: a nameplate, the target, the
-- mouseover, or a minimap vignette. Nothing is targeted and nothing is cast.
--
-- Layer reading: a creature GUID carries a server field and a zone-copy field
-- (Creature-0-<server>-<map>-<copy>-<id>-<spawn>). In the owner's saved data
-- (2026-11-14) eleven creatures of one area all read 6829-…-54 and other areas
-- read other pairs, so the pair names the copy of the zone a creature lives
-- in. When two different creatures on the hunt's map carry a new pair the
-- player has changed layer, and the round starts over. That a layer change
-- changes the pair is how Classic-era addons read layers; on Forever it is
-- UNVERIFIED, so it needs two creatures to agree, switches itself off for the
-- hunt when the value will not hold still, and leaves receipts in
-- HearthAndHustleDB.hunt.
local ADDON, FP = ...
local U, API = FP.Util, FP.API
local H = FP:NewModule("Hunt")

local CHECK_RADIUS = 30      -- yards from a stop: the player has looked here
local MERGE = 50             -- recorded places closer than this are one stop
local MAX_STOPS = 16
local REALERT = 60           -- seconds between two alerts for the same sighting
local LAYER_VOTES = 2        -- creatures that must agree before a layer change counts
local LAYER_KEEP, LAYER_MAX = 6 * 3600, 12
local NOISE_CHANGES, NOISE_WINDOW = 4, 120   -- this many changes this fast = not a layer reading
local FAR = 1e6
local RANKS = { [1] = "elite", [2] = "rare elite", [3] = "boss", [4] = "rare" }
local HOW = { nameplate = "a nameplate near you", target = "your target", mouseover = "under your mouse", vignette = "marked on your minimap" }
H.CHECK_RADIUS, H.MERGE, H.MAX_STOPS = CHECK_RADIUS, MERGE, MAX_STOPS

local function p(...) FP:Print(...) end
local function settings() return FP.settings.hunt end
local function count(key, n)
	local c = FP.db.hunt.counts
	c[key] = (c[key] or 0) + (n or 1)
end

function H:Active()
	local h = FP.cdb.hunt
	if type(h) == "table" and type(h.stops) == "table" and #h.stops > 0 then return h end
	return nil
end

local function isHunt(wp) return wp and wp.source and wp.source.type == "hunt" end

function H:StopOf(wpID)
	local h = self:Active()
	if not h or not wpID then return nil end
	for i, stop in ipairs(h.stops) do if stop.wp == wpID then return stop, i end end
	return nil
end

-- A stop the player has passed in the current round.
function H:Passed(wp)
	local h = self:Active()
	local stop = h and isHunt(wp) and self:StopOf(wp.id)
	return stop ~= nil and stop.lap == h.lap
end

function H:Left()
	local h, n = self:Active(), 0
	if not h then return 0 end
	for _, stop in ipairs(h.stops) do if stop.lap ~= h.lap then n = n + 1 end end
	return n
end

-------------------------------------------------------------------------------
-- Stops and their order
-------------------------------------------------------------------------------
local function gap(a, b)
	if a.wx and b.wx and a.c == b.c then return U.Distance(a.wx, a.wy, b.wx, b.wy) end
	return FAR
end

local function tourLength(order, stops)
	local n, total = #order, 0
	if n < 2 then return 0 end
	for i = 1, n do total = total + gap(stops[order[i]], stops[order[i % n + 1]]) end
	return total
end

-- Shortest closed round. Up to eight stops every order is tried; beyond that
-- nearest neighbour, then uncrossing (2-opt) until nothing improves.
local function bestOrder(stops)
	local n = #stops
	local order = {}
	for i = 1, n do order[i] = i end
	if n <= 3 then return order end
	if n <= 8 then
		local best, bestLen = nil, math.huge
		local current, used = { 1 }, { true }
		local function walk(len)
			if len >= bestLen then return end
			if #current == n then
				local total = len + gap(stops[current[n]], stops[1])
				if total < bestLen then bestLen = total; best = { unpack(current) } end
				return
			end
			for i = 2, n do
				if not used[i] then
					used[i] = true; current[#current + 1] = i
					walk(len + gap(stops[current[#current - 1]], stops[i]))
					current[#current] = nil; used[i] = nil
				end
			end
		end
		walk(0)
		return best or order
	end
	local left, at = {}, 1
	for i = 2, n do left[i] = true end
	order = { 1 }
	while #order < n do
		local pick, pickD
		for i in pairs(left) do
			local d = gap(stops[at], stops[i])
			if not pickD or d < pickD or (d == pickD and i < pick) then pick, pickD = i, d end
		end
		left[pick] = nil; order[#order + 1] = pick; at = pick
	end
	local improved, guard = true, 0
	while improved and guard < 50 do
		improved, guard = false, guard + 1
		for i = 1, n - 1 do
			for j = i + 1, n do
				local a, b = stops[order[i]], stops[order[i % n + 1]]
				local c, d = stops[order[j]], stops[order[j % n + 1]]
				if a ~= c and b ~= d and gap(a, c) + gap(b, d) + 1e-6 < gap(a, b) + gap(c, d) then
					local lo, hi = i + 1, j
					while lo < hi do order[lo], order[hi] = order[hi], order[lo]; lo, hi = lo + 1, hi - 1 end
					improved = true
				end
			end
		end
	end
	return order
end

-- Recorded places -> stops (places within MERGE yards share one), in round
-- order starting at the stop nearest the player. Returns stops, round length.
function H:BuildStops(points)
	local clusters, seen = {}, {}
	for _, pt in ipairs(points) do
		local key = pt.mapID .. ":" .. U.Coord(pt.x) .. ":" .. U.Coord(pt.y)
		if not seen[key] then
			seen[key] = true
			local c, wx, wy = API.GetWorldPos(pt.mapID, pt.x, pt.y)
			local home
			if wx then
				for _, cl in ipairs(clusters) do
					if cl.wx and cl.c == c and cl.mapID == pt.mapID and U.Distance(cl.wx, cl.wy, wx, wy) <= MERGE then home = cl; break end
				end
			end
			if home then
				home.n = home.n + 1
				home.sx, home.sy, home.swx, home.swy = home.sx + pt.x, home.sy + pt.y, home.swx + wx, home.swy + wy
				home.x, home.y, home.wx, home.wy = home.sx / home.n, home.sy / home.n, home.swx / home.n, home.swy / home.n
			else
				clusters[#clusters + 1] = { mapID = pt.mapID, c = c, n = 1, x = pt.x, y = pt.y, wx = wx, wy = wy,
					sx = pt.x, sy = pt.y, swx = wx or 0, swy = wy or 0 }
			end
		end
	end
	if #clusters == 0 or #clusters > MAX_STOPS then return clusters, nil end
	local order = bestOrder(clusters)
	-- start the round at the stop nearest the player
	local pos, first, firstD = FP.Pos:Refresh(true), 1, nil
	if pos.valid then
		for i, index in ipairs(order) do
			local cl = clusters[index]
			if cl.wx and cl.c == pos.continent then
				local d = U.Distance(pos.wx, pos.wy, cl.wx, cl.wy)
				if not firstD or d < firstD then first, firstD = i, d end
			end
		end
	end
	local stops = {}
	for step = 0, #order - 1 do
		local cl = clusters[order[(first - 1 + step) % #order + 1]]
		stops[#stops + 1] = { mapID = cl.mapID, x = U.Coord(cl.x), y = U.Coord(cl.y), n = cl.n }
	end
	local length = tourLength(order, clusters)
	return stops, (length > 0 and length < FAR) and math.floor(length + 0.5) or nil
end

-------------------------------------------------------------------------------
-- Markers (the stops are waypoints: the arrow, the world map and the minimap
-- pin already know how to show those)
-------------------------------------------------------------------------------
function H:Title(i)
	local h = self:Active()
	if #h.stops == 1 then return h.name end
	return h.name .. ": place " .. i .. " of " .. #h.stops
end

function H:Describe(i)
	local h = self:Active()
	local stop = h.stops[i]
	local bits = { stop.n > 1 and (stop.n .. " recorded spawn places here") or "A recorded spawn place" }
	bits[#bits + 1] = stop.lap == h.lap and "passed this round" or "not passed this round"
	return table.concat(bits, ", ") .. ". Known places, not a live sighting."
end

function H:Retitle()
	local h = self:Active()
	if not h then return end
	for i, stop in ipairs(h.stops) do
		local wp = FP.Waypoints:Get(stop.wp)
		if wp then
			wp.title, wp.desc = self:Title(i), self:Describe(i)
			wp.source.stop = i
		end
	end
end

-- (Re)creates the stop markers from the saved hunt. `held` = index of the stop
-- the arrow should point at afterwards, if any.
function H:Place(held)
	local h = self:Active()
	if not h then return end
	self.busy = true
	FP.Waypoints:RemoveBySource("hunt")
	local kept, heldStop = {}, nil
	for i, stop in ipairs(h.stops) do
		local wp = FP.Waypoints:Add(stop.mapID, stop.x, stop.y, h.name, { source = { type = "hunt", stop = i },
			persistent = true, radius = CHECK_RADIUS, activate = false })
		if wp then
			stop.wp = wp.id
			if h.paused then wp.suspended = true end
			kept[#kept + 1] = stop
			if held == i then heldStop = stop end
		end
	end
	h.stops = kept
	self.busy = nil
	self.inside = {}
	if #h.stops == 0 then FP.cdb.hunt = nil; return end
	self:Retitle()
	if heldStop and not h.paused then FP.Waypoints:SetActive(heldStop.wp)
	else FP:Fire("WAYPOINTS_CHANGED") end
end

-- Points the arrow at the next stop of the round that is still open, counting
-- on from stop `from`. Leaves the arrow alone while a quest step or a manual
-- waypoint holds it.
function H:Aim(from)
	local h = self:Active()
	if not h or h.paused then return nil end
	local active = FP.Waypoints:GetActive()
	if active and not isHunt(active) then return nil end
	local n = #h.stops
	for step = 1, n do
		local stop = h.stops[((from or 0) - 1 + step) % n + 1]
		if stop.lap ~= h.lap then
			FP.Waypoints:SetActive(stop.wp)
			return stop
		end
	end
	return nil
end

function H:Nearest(open)
	local h = self:Active()
	local best, bestD
	for i, stop in ipairs(h.stops) do
		if not open or stop.lap ~= h.lap then
			local wp = FP.Waypoints:Get(stop.wp)
			local d = wp and FP.Pos:DistanceTo(wp)
			if d and (not bestD or d < bestD) then best, bestD = i, d end
		end
	end
	return best, bestD
end

-------------------------------------------------------------------------------
-- The round
-------------------------------------------------------------------------------
function H:RoundDone(at)
	local h = self:Active()
	h.rounds = (h.rounds or 0) + 1
	local now = U.Now()
	local layer = h.layer and h.layers[h.layer]
	if layer then layer.full, layer.rounds = now, (layer.rounds or 0) + 1 end
	local seen = h.seenLap == h.lap
	h.lap = h.lap + 1
	count("rounds")
	local places = #h.stops == 1 and "the place" or ("all " .. #h.stops .. " places")
	local nextStep = self:LayerReading() and "Change layer: I start the next round when I see the new one."
		or "Change layer and go round again."
	p(FP.GOLD .. "Round " .. h.rounds .. " done:|r " .. places .. " passed" .. (seen and ". " or (", no " .. h.name .. " seen. ")) .. nextStep)
	self:Retitle()
	self:Aim(at)
	FP:Fire("WAYPOINTS_CHANGED")
end

function H:Check(i)
	local h = self:Active()
	local stop = h.stops[i]
	local fresh = stop.lap ~= h.lap
	stop.lap, stop.t = h.lap, U.Now()
	if not fresh then return end
	count("checked")
	local left = self:Left()
	if left == 0 then self:RoundDone(i); return end
	p("Hunt: place " .. i .. " of " .. #h.stops .. " passed, " .. left .. " to go this round.")
	self:Retitle()
	FP:Fire("WAYPOINTS_CHANGED")   -- the position tick moves the arrow on
end

function H:OnPosition(pos)
	local h = self:Active()
	if not h or h.paused or not pos.valid then return end
	local now = API.Time()
	if self.lastTick and now - self.lastTick < 0.25 then return end
	self.lastTick = now
	for i, stop in ipairs(h.stops) do
		local wp = FP.Waypoints:Get(stop.wp)
		local d = wp and FP.Pos:DistanceTo(wp)
		if d and d <= CHECK_RADIUS then
			if not self.inside[stop.wp] then
				self.inside[stop.wp] = true
				self:Check(i)
				if not self:Active() then return end
			end
		elseif d and d > CHECK_RADIUS + 10 then
			self.inside[stop.wp] = nil
		end
	end
	-- The arrow moves on from a stop that is passed, and from one the player is
	-- standing at (a round just ended here, or the nearest marker took over when
	-- a quest step ended): that one is ticked on the way round.
	local active = FP.Waypoints:GetActive()
	if isHunt(active) and self:Left() > 0 then
		local stop, at = self:StopOf(active.id)
		if stop and (stop.lap == h.lap or (self.inside[stop.wp] and #h.stops > 1)) then self:Aim(at) end
	end
end

-------------------------------------------------------------------------------
-- Layer reading
-------------------------------------------------------------------------------
function H:LayerReading()
	local h = self:Active()
	return h ~= nil and settings().layers and not h.layerNoise and h.layer ~= nil
end

local function pruneLayers(h, now)
	local list = {}
	for uid, rec in pairs(h.layers) do
		if uid ~= h.layer and now - (rec.last or 0) > LAYER_KEEP then h.layers[uid] = nil
		else list[#list + 1] = { uid = uid, last = rec.last or 0 } end
	end
	table.sort(list, function(a, b) return a.last > b.last end)
	for i = LAYER_MAX + 1, #list do h.layers[list[i].uid] = nil end
end

-- A new round begins while the player stands at a stop: that place is being
-- looked at, so it counts for the new round. Returns the stop's index.
function H:TickStanding()
	local h, standing = self:Active(), nil
	for i, stop in ipairs(h.stops) do
		if self.inside[stop.wp] then stop.lap, stop.t = h.lap, U.Now(); standing = i end
	end
	return standing
end

function H:NewLayer(uid)
	local h = self:Active()
	local old, now = h.layer, U.Now()
	local rec = h.layers[uid] or { first = now }
	local finished = rec.full
	rec.last = now
	h.layers[uid] = rec
	h.layer = uid
	pruneLayers(h, now)
	if not old then return end   -- first reading: nothing to compare it with
	count("layerChange")
	-- A value that will not hold still is not a layer.
	local clock = API.Time()
	self.changes = self.changes or {}
	table.insert(self.changes, clock)
	while self.changes[1] and clock - self.changes[1] > NOISE_WINDOW do table.remove(self.changes, 1) end
	if #self.changes >= NOISE_CHANGES then
		h.layerNoise = true
		FP.db.hunt.noise = { at = now, changes = #self.changes, version = FP.version }
		p(FP.GREY .. "Hunt: the layer reading keeps flipping here, so I stopped using it for this hunt. After a layer change type /hh hunt again.|r")
		return
	end
	h.lap = h.lap + 1
	local standing = self:TickStanding()
	if finished and now - finished < LAYER_KEEP then
		p(FP.GOLD .. "Layer changed:|r back on layer " .. uid .. ", where you finished a round " .. U.FormatTime(now - finished) .. " ago.")
	else
		p(FP.GOLD .. "Layer changed|r (now " .. uid .. "): new round, " .. (#h.stops == 1 and "the place is" or ("all " .. #h.stops .. " places are")) .. " open again.")
	end
	if self:Left() == 0 then self:RoundDone(standing); return end
	self:Retitle()
	local nearest = self:Nearest(true)
	if nearest then self:Aim(nearest - 1) end
	FP:Fire("WAYPOINTS_CHANGED")
end

-- uid = "<server>-<copy>" from a world creature's GUID, spawn = its spawn field.
function H:ObserveLayer(uid, spawn)
	local h = self:Active()
	if not h or not settings().layers or h.layerNoise then return end
	local uids = FP.db.hunt.uids
	if uids[uid] or U.Count(uids) < 40 then uids[uid] = (uids[uid] or 0) + 1 end
	if uid == h.layer then
		self.votes = nil
		h.layers[uid] = h.layers[uid] or { first = U.Now() }
		h.layers[uid].last = U.Now()
		return
	end
	if not h.layer then self:NewLayer(uid); return end
	local v = self.votes
	if not v or v.uid ~= uid then v = { uid = uid, n = 0, seen = {} }; self.votes = v end
	if not v.seen[spawn] then v.seen[spawn] = true; v.n = v.n + 1 end
	if v.n >= LAYER_VOTES then self.votes = nil; self:NewLayer(uid) end
end

-------------------------------------------------------------------------------
-- Sightings: only units the client already shows
-------------------------------------------------------------------------------
function H:Found(info, how)
	local h = self:Active()
	h.found = { t = U.Now(), how = how, dead = info.dead and true or nil, layer = h.layer }
	h.seenLap = h.lap
	count(info.dead and "foundDead" or "found")
	local now = API.Time()
	local state = info.dead and "dead" or "alive"
	if self.alerted and now - self.alerted < REALERT and self.alertedState == state then return false end
	self.alerted, self.alertedState = now, state
	local text
	if info.dead then
		text = h.name .. " is here, but dead: someone got to this layer first. Change layer."
	else
		text = "FOUND: " .. h.name .. (info.level and (" (level " .. tostring(info.level) .. ")") or "") .. ", " .. (HOW[how] or "near you") .. "!"
	end
	p(FP.GOLD .. text .. "|r")
	API.ScreenNotice(text)
	if not info.dead and settings().sound then API.PlayAlert() end
	return true
end

function H:Matches(info)
	local h = self:Active()
	if info.id then for _, id in ipairs(h.ids) do if id == info.id then return true end end end
	return type(info.name) == "string" and info.name:lower() == h.name:lower()
end

function H:OnHuntMap()
	local h = self:Active()
	local mapID = FP.Pos:Refresh().mapID
	if not mapID then return false end
	for _, stop in ipairs(h.stops) do if stop.mapID == mapID then return true end end
	return false
end

function H:OnUnit(unit, how)
	local h = self:Active()
	if not h or API.InInstance() then return nil end
	local info = API.UnitRare(unit)
	if not info or info.isPlayer then return nil end
	count("units")
	if info.nameSecret then count("secretName") end
	if type(info.guid) == "string" then
		count("guid")
		if info.kind == "Creature" and not info.controlled and self:OnHuntMap() then
			local server, copy, spawn = info.guid:match("^Creature%-%d+%-(%d+)%-%d+%-(%d+)%-%d+%-(%x+)$")
			if server then self:ObserveLayer(server .. "-" .. copy, spawn) end
		end
	end
	if not self:Active() then return nil end
	if self:Matches(info) then
		count("seen:" .. how)
		return self:Found(info, how)
	end
	return false
end

function H:OnVignettes()
	local h = self:Active()
	if not h or API.InInstance() then return end
	local list = API.GetVignettes()
	if not list then return end
	if #list > 0 then count("vignettes", #list) end
	for _, v in ipairs(list) do
		if type(v.name) == "string" and v.name:lower() == h.name:lower() then
			count("seen:vignette")
			self:Found({ name = v.name, dead = v.dead }, "vignette")
			return
		end
	end
end

-------------------------------------------------------------------------------
-- Start, stop, pause
-------------------------------------------------------------------------------
function H:End(why, quiet)
	local h = type(FP.cdb.hunt) == "table" and FP.cdb.hunt or nil   -- not Active(): its last marker may just have gone
	self.busy = true
	FP.Waypoints:RemoveBySource("hunt")
	self.busy = nil
	FP.cdb.hunt = nil
	self.inside, self.votes, self.changes, self.alerted = {}, nil, nil, nil
	if h and type(h.name) == "string" and not quiet then
		p("Hunt for " .. h.name .. " ended" .. (why and (" (" .. why .. ")") or "") .. ". " .. U.Plural(h.rounds or 0, "round") .. " finished.")
	end
	FP:Fire("WAYPOINTS_CHANGED")
	return h ~= nil
end

local function levelText(lo, hi)
	if not lo then return nil end
	if hi and hi ~= lo then return "level " .. lo .. "-" .. hi end
	return "level " .. lo
end

local function mapNames(stops)
	local names, seen = {}, {}
	for _, stop in ipairs(stops) do
		if not seen[stop.mapID] then
			seen[stop.mapID] = true
			if #names < 3 then names[#names + 1] = API.GetMapName(stop.mapID) end
		end
	end
	return table.concat(names, ", ")
end

function H:Start(text)
	local found, why = API.FindCreatures(text)
	if not found then p(why or "The quest database is not available."); return false end
	local picks = found.exact
	if #picks == 0 then
		local byName, order = {}, {}
		for _, m in ipairs(found.partial) do
			if not byName[m.name] then byName[m.name] = {}; order[#order + 1] = m.name end
			table.insert(byName[m.name], m)
		end
		if #order == 0 then p("No creature named '" .. text .. "' in the quest database."); return false end
		if #order > 1 then
			table.sort(order)
			local shown = {}
			for i = 1, math.min(8, #order) do shown[i] = order[i] end
			p("Several creatures match '" .. text .. "': " .. table.concat(shown, ", ") .. (#order > 8 and ", ..." or "") .. ". Type more of the name.")
			return false
		end
		picks = byName[order[1]]
	end
	local points, ids, inside, name, lo, hi, rank, route = {}, {}, 0
	for _, m in ipairs(picks) do
		local c = API.GetCreaturePlaces(m.id)
		if c then
			name = name or c.name
			ids[#ids + 1] = c.id
			inside = inside + c.inside
			route = route or c.route
			rank = rank or c.rank
			if c.minLevel and (not lo or c.minLevel < lo) then lo = c.minLevel end
			if c.maxLevel and (not hi or c.maxLevel > hi) then hi = c.maxLevel end
			for _, pt in ipairs(c.points) do points[#points + 1] = pt end
		end
	end
	name = name or picks[1].name
	if #points == 0 then
		p(name .. (inside > 0 and " is listed only inside a dungeon: there is no place to walk to. For dungeon rares see /hh rare."
			or " has no recorded place in the quest database."))
		return false
	end
	local stops, length = self:BuildStops(points)
	if #stops > MAX_STOPS then
		p(name .. " has " .. #points .. " recorded places in " .. #stops .. " different spots: too many for a round. A hunt is for a creature with a few spawn places.")
		return false
	end
	if #stops == 0 then p(name .. ": none of its recorded places is on a map I can lead you across."); return false end
	self:End(nil, true)
	FP.cdb.hunt = { name = name, ids = ids, minLevel = lo, maxLevel = hi, rank = rank, places = #points, length = length,
		started = U.Now(), lap = 1, rounds = 0, stops = stops, layers = {} }
	self:Place(1)
	local h = self:Active()
	if not h then p(name .. ": could not place its markers."); return false end
	count("start")
	FP.db.hunt.last = { name = name, ids = ids, places = #points, stops = #h.stops, length = length, at = U.Now(), version = FP.version }
	local kind = {}
	if RANKS[rank] then kind[#kind + 1] = RANKS[rank] end
	if levelText(lo, hi) then kind[#kind + 1] = levelText(lo, hi) end
	p(FP.GOLD .. "Hunting " .. name .. "|r" .. (#kind > 0 and (" (" .. table.concat(kind, ", ") .. ")") or "") .. ": "
		.. U.Plural(#points, "recorded spawn place") .. " in " .. mapNames(h.stops)
		.. (#h.stops ~= #points and (", " .. U.Plural(#h.stops, "stop") .. " (places within " .. MERGE .. " yd share one)") or "")
		.. (length and (#h.stops > 1) and (". One round is about " .. U.FormatDistance(length)) or "") .. ".")
	p("The arrow walks the round; a place is ticked when you pass within " .. CHECK_RADIUS .. " yd. I alert when " .. name .. " shows as a nameplate, your target or under your mouse. Known places, not live spawns.")
	if route then p(FP.GREY .. "The database also lists a route it walks; the stops are its spawn places only.|r") end
	p(FP.GREY .. "Tip: a macro with  /targetexact " .. name .. "  pressed as you ride reaches farther than a nameplate. /hh hunt stop ends the hunt.|r")
	return true
end

function H:SetPaused(paused, quiet)
	local h = self:Active()
	if not h then return end
	h.paused = paused and true or nil
	self.busy = true
	for _, stop in ipairs(h.stops) do
		local wp = FP.Waypoints:Get(stop.wp)
		if wp then wp.suspended = paused and true or nil end
	end
	self.busy = nil
	if paused then
		if not quiet then p("Hunt for " .. h.name .. " paused: its places stay on the map. /hh hunt resume picks it up again.") end
		FP:Fire("WAYPOINTS_CHANGED")
	else
		local nearest = self:Nearest(true) or 1
		local stop = h.stops[nearest]
		FP.Waypoints:SetActive(stop.wp)
		if not quiet then p("Hunt for " .. h.name .. " resumed.") end
	end
end

-- Markers can be removed or suspended from outside (map right-click, /way
-- clear, "Resume guide"): keep the hunt in step with what is left.
function H:Reconcile()
	local h = self:Active()
	if not h or self.busy then return end
	local removed = false
	for i = #h.stops, 1, -1 do
		if not FP.Waypoints:Get(h.stops[i].wp) then
			self.inside[h.stops[i].wp] = nil
			table.remove(h.stops, i); removed = true
		end
	end
	if #h.stops == 0 then self:End("its markers were cleared"); return end
	if removed then self:Retitle() end
	local suspended, live = 0, 0
	for _, stop in ipairs(h.stops) do
		if FP.Waypoints:Get(stop.wp).suspended then suspended = suspended + 1 else live = live + 1 end
	end
	if not h.paused and suspended > 0 then
		self:SetPaused(true)
	elseif h.paused and live > 0 then
		-- a stop was chosen by hand (map click): the hunt is on again
		local chosen = FP.cdb.activeId
		self:SetPaused(false, true)
		if self:StopOf(chosen) then FP.Waypoints:SetActive(chosen) end
		p("Hunt for " .. h.name .. " resumed.")
	end
end

-- What the minimap should mark besides the active waypoint.
function H:MinimapStops()
	local h = self:Active()
	local out = {}
	if not h or h.paused then return out end
	local active = FP.Waypoints:GetActive()
	for i, stop in ipairs(h.stops) do
		local wp = FP.Waypoints:Get(stop.wp)
		if wp and not (active and active.id == wp.id) then out[#out + 1] = { wp = wp, passed = stop.lap == h.lap, index = i } end
	end
	return out
end

-- Third line under the arrow while it leads to a stop.
function H:ArrowLine(wp)
	local h = self:Active()
	if not h or not isHunt(wp) then return nil end
	local bits = { (#h.stops - self:Left()) .. " of " .. #h.stops .. " passed" }
	if (h.rounds or 0) > 0 then bits[#bits + 1] = "round " .. (h.rounds + 1) end
	if self:LayerReading() then bits[#bits + 1] = "layer " .. h.layer end
	return table.concat(bits, " · ")
end

function H:StatusLines()
	local h = self:Active()
	if not h then
		return { "No hunt running. /hh hunt <creature name> starts one, e.g. /hh hunt Broken Tooth: its recorded spawn places go on the map and the arrow walks them as a round." }
	end
	local now = U.Now()
	local active = FP.Waypoints:GetActive()
	local kind = {}
	if RANKS[h.rank] then kind[#kind + 1] = RANKS[h.rank] end
	if levelText(h.minLevel, h.maxLevel) then kind[#kind + 1] = levelText(h.minLevel, h.maxLevel) end
	local lines = { FP.GOLD .. "Hunting " .. h.name .. "|r" .. (#kind > 0 and (" (" .. table.concat(kind, ", ") .. ")") or "") .. ": "
		.. U.Plural(h.places or #h.stops, "recorded place") .. ", " .. U.Plural(#h.stops, "stop")
		.. (h.length and #h.stops > 1 and (", one round about " .. U.FormatDistance(h.length)) or "") .. (h.paused and FP.GREY .. " · paused|r" or "") }
	for i, stop in ipairs(h.stops) do
		local wp = FP.Waypoints:Get(stop.wp)
		local d = wp and FP.Pos:DistanceTo(wp)
		local state = stop.lap == h.lap and (FP.GREEN .. "passed " .. U.FormatTime(now - (stop.t or now)) .. " ago|r")
			or (stop.t and ("open · last passed " .. U.FormatTime(now - stop.t) .. " ago") or "open")
		lines[#lines + 1] = string.format("  %d. %s %s%s  %s%s%s", i, API.GetMapName(stop.mapID), U.FormatCoords(stop.x, stop.y),
			stop.n > 1 and (" (" .. stop.n .. " places)") or "", state, d and (FP.GREY .. "  " .. U.FormatDistance(d) .. "|r") or "",
			(active and wp and active.id == wp.id) and FP.GOLD .. "  <- arrow|r" or "")
	end
	local layers = U.Count(h.layers)
	local layerText
	if not settings().layers then layerText = "layer reading off"
	elseif h.layerNoise then layerText = "layer reading unsteady here, not used"
	elseif h.layer then layerText = "layer " .. h.layer .. " (" .. U.Plural(layers, "layer") .. " seen)"
	else layerText = "layer not read yet (needs a creature nameplate, target or mouseover)" end
	lines[#lines + 1] = "  Rounds finished: " .. (h.rounds or 0) .. " · " .. layerText
	if h.found then
		lines[#lines + 1] = "  Last seen: " .. U.FormatTime(now - h.found.t) .. " ago, " .. (HOW[h.found.how] or "near you") .. (h.found.dead and ", dead" or "")
	end
	lines[#lines + 1] = FP.GREY .. "  /hh hunt next · again (new round by hand) · pause · resume · stop · sound on|off · layers on|off|r"
	return lines
end

function H:Command(rest)
	rest = U.Trim(rest or "")
	local lower = rest:lower()
	local h = self:Active()
	local word, value = lower:match("^(%S+)%s*(%S*)$")
	if rest == "" or lower == "status" then
		for _, line in ipairs(self:StatusLines()) do p(line) end
	elseif lower == "stop" or lower == "end" or lower == "off" or lower == "clear" then
		if not self:End() then p("No hunt running.") end
	elseif (word == "sound" or word == "layers") and (value == "on" or value == "off" or value == "") then
		local s = settings()
		if value ~= "" then s[word] = value == "on" end
		if word == "layers" and value == "on" and h then h.layerNoise = nil; self.changes = nil end
		p(word == "sound" and ("Hunt alert sound " .. (s.sound and "on" or "off") .. ".")
			or ("Hunt layer reading " .. (s.layers and "on" or "off") .. "."))
	elseif not h and (lower == "next" or lower == "skip" or lower == "again" or lower == "reset" or lower == "pause" or lower == "resume") then
		p("No hunt running. /hh hunt <creature name> starts one.")
	elseif lower == "next" or lower == "skip" then
		if h.paused then self:SetPaused(false, true) end
		local active = FP.Waypoints:GetActive()
		local _, at = self:StopOf(active and active.id)
		local n = #h.stops
		local stop = h.stops[(at or 0) % n + 1]
		FP.Waypoints:SetActive(stop.wp)
		p("Hunt: on to " .. self:Title((at or 0) % n + 1) .. ".")
	elseif lower == "again" or lower == "reset" then
		if h.paused then self:SetPaused(false, true) end
		h.lap = h.lap + 1
		local standing = #h.stops > 1 and self:TickStanding() or nil
		self:Retitle()
		local nearest = self:Nearest(true)
		self:Aim((nearest or 1) - 1)
		FP:Fire("WAYPOINTS_CHANGED")
		p("Hunt: new round" .. (standing and (", this place counts as looked at, " .. self:Left() .. " to go.")
			or (", " .. (#h.stops == 1 and "the place is" or ("all " .. #h.stops .. " places are")) .. " open again.")))
	elseif lower == "pause" then
		if h.paused then p("The hunt is already paused.") else self:SetPaused(true) end
	elseif lower == "resume" or lower == "go" then
		if h.paused then self:SetPaused(false) else
			local nearest = self:Nearest(true) or 1
			FP.Waypoints:SetActive(h.stops[nearest].wp)
			p("Hunt for " .. h.name .. ": the arrow is back on the round.")
		end
	else
		self:Start(rest)
	end
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
-- A saved hunt is trusted only as far as it is well-formed.
local function sane(h)
	if type(h) ~= "table" or type(h.name) ~= "string" or h.name == "" or type(h.ids) ~= "table" or type(h.stops) ~= "table" or #h.stops == 0 then return false end
	if not U.Finite(h.lap) then return false end
	for _, id in ipairs(h.ids) do if not U.Finite(id) then return false end end
	for _, stop in ipairs(h.stops) do
		if type(stop) ~= "table" or not U.ValidMapPoint(stop.mapID, stop.x, stop.y) then return false end
		if not U.Finite(stop.n) then stop.n = 1 end
		if stop.lap ~= nil and not U.Finite(stop.lap) then stop.lap = nil end
		if stop.t ~= nil and not U.Finite(stop.t) then stop.t = nil end
	end
	if type(h.layers) ~= "table" then h.layers = {} end
	for uid, rec in pairs(h.layers) do if type(uid) ~= "string" or type(rec) ~= "table" then h.layers[uid] = nil end end
	if h.layer ~= nil and type(h.layer) ~= "string" then h.layer = nil end
	if h.found ~= nil and (type(h.found) ~= "table" or not U.Finite(h.found.t)) then h.found = nil end
	if not U.Finite(h.rounds) then h.rounds = 0 end
	return true
end

function H:OnInit()
	self.inside = {}
	if FP.cdb.hunt ~= nil and not sane(FP.cdb.hunt) then FP.cdb.hunt = nil end   -- its markers go in OnEnable
end

function H:OnEnable()
	local h = self:Active()
	if h then
		-- the arrow goes back to the stop it was on
		local _, held = self:StopOf(FP.cdb.activeId)
		self:Place(held)
	else
		FP.Waypoints:RemoveBySource("hunt")   -- markers without a hunt lead nowhere
	end
	FP:On("POSITION", function(pos) self:OnPosition(pos) end)
	FP:On("WAYPOINTS_CHANGED", function() self:Reconcile() end)
	FP:RegisterEvent("PLAYER_TARGET_CHANGED", function() self:OnUnit("target", "target") end)
	FP:RegisterEvent("UPDATE_MOUSEOVER_UNIT", function() self:OnUnit("mouseover", "mouseover") end)
	FP:RegisterEvent("NAME_PLATE_UNIT_ADDED", function(_, unit) if type(unit) == "string" then self:OnUnit(unit, "nameplate") end end)
	local function vignettes() if self:Active() then FP.Throttle("hunt-vignette", 1, function() self:OnVignettes() end) end end
	FP:RegisterEvent("VIGNETTE_MINIMAP_UPDATED", vignettes)
	FP:RegisterEvent("VIGNETTES_UPDATED", vignettes)
end
