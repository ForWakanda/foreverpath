-- HearthAndHustle / Nav / Waypoints.lua
-- Waypoint list (per character), active waypoint selection, arrival handling.
local ADDON, FP = ...
local U, API = FP.Util, FP.API
local W = FP:NewModule("Waypoints")

function W:OnInit()
	self.list = FP.cdb.waypoints
	-- runtime-only fields must not leak into SavedVariables: strip stale ones
	for _, wp in ipairs(self.list) do
		wp._wx, wp._wy, wp._c, wp._m, wp._x, wp._y = nil, nil, nil, nil, nil, nil
	end
end

function W:OnEnable()
	FP:On("POSITION", function(pos) self:OnPosition(pos) end)
	if #self.list > 0 then FP.Pos:Acquire("waypoints") end
end

function W:Add(mapID, x, y, title, opts)
	if not U.ValidMapPoint(mapID, x, y) then return nil end
	opts = opts or {}
	local wp = {
		id = FP.cdb.nextId, mapID = mapID, x = x, y = y,
		title = title or ("Waypoint " .. FP.cdb.nextId),
		desc = opts.desc, source = opts.source, radius = opts.radius or FP.settings.arriveRadius,
		persistent = opts.persistent and true or false, t = U.Now(),
	}
	FP.cdb.nextId = FP.cdb.nextId + 1
	table.insert(self.list, wp)
	if opts.activate ~= false then FP.cdb.activeId = wp.id end
	FP.Pos:Acquire("waypoints")
	FP:Fire("WAYPOINTS_CHANGED")
	return wp
end

function W:Get(id)
	for i, wp in ipairs(self.list) do
		if wp.id == id then return wp, i end
	end
	return nil
end

function W:Remove(id, silent)
	local wp, i = self:Get(id)
	if not wp then return false end
	table.remove(self.list, i)
	if FP.cdb.activeId == id then FP.cdb.activeId = nil end
	if #self.list == 0 then FP.Pos:Release("waypoints") end
	if not silent then FP:Fire("WAYPOINTS_CHANGED") end
	return true
end

function W:RemoveBySource(kind, questID)
	local removed = 0
	for i = #self.list, 1, -1 do
		local s = self.list[i].source
		if s and s.type == kind and (questID == nil or s.questID == questID) then
			table.remove(self.list, i)
			removed = removed + 1
		end
	end
	if removed > 0 then
		local a = FP.cdb.activeId
		if a and not self:Get(a) then FP.cdb.activeId = nil end
		if #self.list == 0 then FP.Pos:Release("waypoints") end
		FP:Fire("WAYPOINTS_CHANGED")
	end
	return removed
end

function W:Clear()
	FP:Fire("NAV_CANCELLED")
	while #self.list > 0 do table.remove(self.list) end
	FP.cdb.activeId = nil
	FP.Pos:Release("waypoints")
	FP:Fire("WAYPOINTS_CHANGED")
end

function W:SetActive(id)
	if self:Get(id) then
		self:Get(id).suspended=nil
		FP.cdb.activeId = id
		FP:Fire("WAYPOINTS_CHANGED")
		return true
	end
	return false
end

function W:SuspendManual()
 for _,wp in ipairs(self.list) do
  if not wp.source or wp.source.type~="plan" then wp.suspended=true end
 end
 FP.cdb.activeId=nil
 FP:Fire("WAYPOINTS_CHANGED")
end

function W:Next()
	if #self.list == 0 then return nil end
	local _, i = self:Get(FP.cdb.activeId or -1)
	i = ((i or 0) % #self.list) + 1
	self.list[i].suspended=nil
	FP.cdb.activeId = self.list[i].id
	FP:Fire("WAYPOINTS_CHANGED")
	return self.list[i]
end

-- Behind the quests: a saved place the player put after the quests (the queue,
-- or the automatic route) waits while quest guidance has a step to show or is
-- working in a quest area, and comes next when it has none.
local function waits(wp)
	return wp.behind and FP.Planner and FP.Planner.Busy and FP.Planner:Busy() or false
end

-- Active waypoint: the explicitly chosen one, else (nearestFirst) the nearest
-- reachable one, else the first; places in front of the quests before places
-- behind them.
function W:GetActive()
	if #self.list == 0 then return nil end
	local wp = self:Get(FP.cdb.activeId or -1)
	if wp and not wp.suspended and not waits(wp) then return wp end
	local function pick(behind)
		local function ok(w) return not w.suspended and (w.behind and true or false) == behind and not waits(w) end
		if FP.settings.nearestFirst then
			local best, bestD
			for _, w in ipairs(self.list) do
				local d = ok(w) and FP.Pos:DistanceTo(w)
				if d and (not bestD or d < bestD) then best, bestD = w, d end
			end
			if best then return best end
		end
		for _, w in ipairs(self.list) do if ok(w) then return w end end
	end
	return pick(false) or pick(true)
end

-------------------------------------------------------------------------------
-- The arrow's order, as the player sees and changes it: the quests (the
-- planner's waypoint, the queue's or the automatic route's) are one entry,
-- each saved place another, a rare hunt's stops one more. Places in front of
-- the quests come first (a new place goes there: the arrow goes to it now);
-- places behind them wait until the quests have nothing to show; paused ones
-- (Resume guidance) wait until they are chosen again.
-------------------------------------------------------------------------------
local function isPlan(wp) return wp.source and wp.source.type == "plan" end

function W:Order()
	local active = self:GetActive()
	local quests = { quests = true, key = "quests", wps = {} }
	local front, back, paused, hunt = {}, {}, {}, nil
	for at, wp in ipairs(self.list) do
		if isPlan(wp) then quests.wps[#quests.wps + 1] = wp
		else
			local entry
			if wp.source and wp.source.type == "hunt" then
				if not hunt then hunt = { hunt = true, key = "hunt", wps = {} }; entry = hunt end
				hunt.wps[#hunt.wps + 1] = wp
			else
				entry = { key = "wp" .. wp.id, wps = { wp } }
			end
			if entry then
				entry.at = at
				entry.behind, entry.paused = wp.behind and true or false, wp.suspended and true or false
				local into = entry.paused and paused or entry.behind and back or front
				into[#into + 1] = entry
			end
		end
	end
	local out = {}
	local function add(list) for _, e in ipairs(list) do out[#out + 1] = e end end
	-- the place the arrow holds, in front, is shown first
	table.sort(front, function(a, b)
		local x, y = a.wps[1] == active and 0 or 1, b.wps[1] == active and 0 or 1
		if x ~= y then return x < y end
		return (a.at or 0) < (b.at or 0)
	end)
	add(front); out[#out + 1] = quests; add(back); add(paused)
	for i, e in ipairs(out) do
		e.index = i
		for _, wp in ipairs(e.wps) do if wp == active then e.active = true end end
	end
	if not active and FP.Planner and FP.Planner:Busy() then quests.active = true end
	return out
end

-- Puts the entries in the given order: what is above the quests is in front,
-- what is below is behind. Only the moved entry is unpaused. The first entry
-- takes the arrow.
function W:ApplyOrder(entries, moved)
	local list, behind = {}, false
	for _, e in ipairs(entries) do
		if e.quests then behind = true
		else
			for _, wp in ipairs(e.wps) do
				wp.behind = behind or nil
				if e == moved then wp.suspended = nil end
				list[#list + 1] = wp
			end
		end
	end
	for _, wp in ipairs(self.list) do if isPlan(wp) then list[#list + 1] = wp end end
	for i = #self.list, 1, -1 do self.list[i] = nil end
	for i, wp in ipairs(list) do self.list[i] = wp end
	local first = entries[1]
	FP.cdb.activeId = nil
	if first and not first.quests and (first == moved or not first.paused) then FP.cdb.activeId = first.wps[1].id end
	FP:Fire("WAYPOINTS_CHANGED")
	if FP.Planner then FP.Planner:Auto("order") end
end

-- The quests first: every saved place waits behind them. Returns the titles
-- of the places that were in front.
function W:PutQuestsFirst(quiet)
	local moved = {}
	for _, wp in ipairs(self.list) do
		if not isPlan(wp) and not wp.suspended and not wp.behind then
			wp.behind = true
			if not (wp.source and wp.source.type == "hunt") or #moved == 0 then moved[#moved + 1] = tostring(wp.title) end
		end
	end
	if not quiet then FP:Fire("WAYPOINTS_CHANGED") end
	return moved
end

-- A place, now: in front of everything, unpaused, holding the arrow.
function W:GoNow(id)
	local wp, i = self:Get(id)
	if not wp then return false end
	local group = { wp }
	if wp.source and wp.source.type == "hunt" then
		group = {}
		for _, w in ipairs(self.list) do if w.source and w.source.type == "hunt" then group[#group + 1] = w end end
	end
	for _, w in ipairs(group) do w.behind, w.suspended = nil, nil end
	table.remove(self.list, i); table.insert(self.list, 1, wp)
	FP.cdb.activeId = wp.id
	FP:Fire("WAYPOINTS_CHANGED")
	return true
end

function W:OnPosition(pos)
	local wp = self:GetActive()
	if not wp then return end
	local d = FP.Pos:DistanceTo(wp)
	if d and d <= (wp.radius or FP.settings.arriveRadius) then
		local now = API.Time()
		if not wp._arrivedAt then
			wp._arrivedAt = now
			self:Arrived(wp)
		end
	else
		wp._arrivedAt = nil
	end
end

function W:Arrived(wp)
	-- A hunt reports its own stops (Modules/Hunt.lua): no second line here.
	if not (wp.source and wp.source.type == "hunt") then FP:Print(FP.GREEN .. "Arrived:|r " .. tostring(wp.title)) end
	if wp.persistent then return end
	self:Remove(wp.id, true)
	FP:Fire("WAYPOINT_ARRIVED", wp)
	FP:Fire("WAYPOINTS_CHANGED")
end

function W:Describe(wp)
	local d = FP.Pos:DistanceTo(wp)
	return string.format("#%d %s  [%s %s]  %s", wp.id, tostring(wp.title), API.GetMapName(wp.mapID), U.FormatExactCoords(wp.x, wp.y), d and U.FormatDistance(d) or "")
end
