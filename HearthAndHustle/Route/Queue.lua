-- HearthAndHustle / Route / Queue.lua
-- The player's own order for the quest log, one list per zone. Each queued
-- quest is two rows, "Do" and "Turn in", and each row sits on the list of the
-- zone where that step happens: a Durotar quest handed in at Orgrimmar has its
-- Turn in on the Orgrimmar list. On one list a turn-in never sits above its own
-- Do. While the queue is on, the arrow goes to the first row of the list for
-- the zone you are in that can be done now, and only for quests ticked in the
-- quest log; when that list has nothing left the arrow rests.
-- Rows are kept per character, as one ordered list whose rows carry their zone
-- (z, the zone's name as the game writes it, which is also the quest log's
-- heading). A row is finished by what the game reports (objectives complete,
-- quest gone from the log), never by arriving somewhere.
local ADDON, FP = ...
local U, API = FP.Util, FP.API
local Q = FP:NewModule("Queue")

function Q:Data()
	local d = FP.cdb.queue
	if type(d) ~= "table" then d = {}; FP.cdb.queue = d end
	if type(d.rows) ~= "table" then d.rows = {} end
	if type(d.skip) ~= "table" then d.skip = {} end
	return d
end

function Q:IsOn() return self:Data().on == true end

-------------------------------------------------------------------------------
-- Zones
-------------------------------------------------------------------------------
function Q:ZoneName(mapID)
	local zone = mapID and API.GetZoneMap(mapID)
	return zone and API.GetMapName(zone) or nil
end

function Q:CurrentZone()
	return self:ZoneName(API.GetBestMap())
end

local function logHeader(questID)
	for _, info in ipairs(API.GetQuestLog()) do
		if info.questID == questID then return info.header end
	end
end

-- Where a quest is handed in, ready or not: the client's directions once it is
-- ready (or at once for a quest without objectives, a delivery, whose only
-- step is the hand-in), otherwise the recorded or database turn-in contact
-- nearest to you.
function Q:TurnInMap(questID)
	if API.IsQuestComplete(questID) or #API.GetQuestObjectives(questID) == 0 then
		local m = FP.Planner:ResolveTurnIn(questID)
		if m then return m end
	end
	local q = FP.data.quests[questID]
	if q and q.epos and q.epos.m then return q.epos.m end
	local best, bestD
	for _, contact in ipairs(API.GetQuestEnders(questID)) do
		for _, p in ipairs(contact.points or {}) do
			if p.mapID then
				local d = FP.Pos:DistanceTo(p) or math.huge
				if not bestD or d < bestD then best, bestD = p.mapID, d end
			end
		end
	end
	return best
end

-- The zone of a row's step and whether it comes from a known place (true) or
-- only from the quest log's heading (false).
function Q:ZoneOf(questID, kind)
	local m
	if kind == "turnin" or API.IsQuestComplete(questID) then
		m = self:TurnInMap(questID)
	else
		local best
		for _, s in ipairs(FP.Planner.steps or {}) do
			if s.questID == questID and s.kind == "objective" and s.mapID and (not best or (s.score or 0) < (best.score or 0)) then best = s end
		end
		if not best then
			local mm = FP.Planner:ResolveObjective(questID, 1)
			m = mm
		else m = best.mapID end
	end
	local zone = self:ZoneName(m)
	if zone then return zone, true end
	return logHeader(questID) or self:CurrentZone() or "?", false
end

-------------------------------------------------------------------------------
-- Rows
-------------------------------------------------------------------------------
function Q:Index(questID, kind)
	for i, row in ipairs(self:Data().rows) do
		if row.q == questID and row.k == kind then return i end
	end
end

function Q:Has(questID) return self:Index(questID, "do") ~= nil end

-- A Do row is finished when the quest is ready to turn in (or gone);
-- a Turn in row when the quest has left the log.
function Q:RowDone(row)
	if not API.IsOnQuest(row.q) then return true end
	if row.k == "do" then return API.IsQuestComplete(row.q) end
	return false
end

-- Ticked in the quest log; a client that cannot say counts as ticked.
function Q:Active(row)
	return API.IsQuestWatched(row.q) ~= false
end

-- The rows of one zone's list, in order, with their places in the whole list.
function Q:ZoneRows(zone)
	local out = {}
	for i, row in ipairs(self:Data().rows) do
		if row.z == zone then out[#out + 1] = { row = row, at = i } end
	end
	return out
end

-- Keep the shape an old save could have broken: one Do and one Turn in per
-- quest, each with a zone, and on one list an unfinished Do above its Turn in
-- (a finished Do's place no longer matters, and the window hides it). With
-- keepOrder (at load, before the quest log is known) nothing is reordered.
function Q:Repair(keepOrder)
	local d, seen, out = self:Data(), {}, {}
	for _, row in ipairs(d.rows) do
		if type(row) == "table" and U.Finite(row.q) and (row.k == "do" or row.k == "turnin") then
			local key = row.q .. row.k
			if not seen[key] then
				seen[key] = true
				out[#out + 1] = { q = row.q, k = row.k, z = type(row.z) == "string" and row.z or "?", guess = row.guess }
			end
		end
	end
	local final = {}
	for _, row in ipairs(out) do
		if seen[row.q .. "do"] and seen[row.q .. "turnin"] then final[#final + 1] = row end
	end
	local i = 1
	while not keepOrder and i <= #final do
		local row, moved = final[i], false
		if row.k == "turnin" then
			for j = i + 1, #final do
				if final[j].q == row.q and final[j].k == "do" then
					if final[j].z == row.z and not self:RowDone(final[j]) then table.remove(final, i); table.insert(final, j, row); moved = true end
					break
				end
			end
		end
		if not moved then i = i + 1 end
	end
	d.rows = final
end

function Q:Add(questID, silent)
	if not U.Finite(questID) or self:Has(questID) then return false end
	local d = self:Data()
	d.skip[questID] = nil
	for _, kind in ipairs({ "do", "turnin" }) do
		local zone, known = self:ZoneOf(questID, kind)
		d.rows[#d.rows + 1] = { q = questID, k = kind, z = zone, guess = not known or nil }
	end
	if not silent then self:Changed() end
	return true
end

function Q:Remove(questID)
	local d = self:Data()
	local removed = false
	for i = #d.rows, 1, -1 do
		if d.rows[i].q == questID then table.remove(d.rows, i); removed = true end
	end
	-- Taken out by the player: do not put it back when the log is scanned.
	if removed and API.IsOnQuest(questID) then d.skip[questID] = true end
	if removed then self:Changed() end
	return removed
end

function Q:Clear()
	local d = self:Data()
	for _, row in ipairs(d.rows) do if API.IsOnQuest(row.q) then d.skip[row.q] = true end end
	d.rows = {}
	self:Changed()
end

-- Put a row on another zone's list, at its end. The player's choice: the
-- zone is not guessed again.
function Q:SetZone(at, zone)
	local d = self:Data()
	local row = d.rows[at]
	if not row or type(zone) ~= "string" or zone == "" then return false end
	table.remove(d.rows, at)
	row.z, row.guess = zone, nil
	d.rows[#d.rows + 1] = row
	-- on its new list a turn-in may not sit above its own Do
	self:Repair()
	self:Changed()
	return true
end

-- Move the row at position `from` of a zone's list so that it ends at `to`;
-- a row that would pass its partner on the same list stops beside it. The
-- other lists keep their places. Returns the position the row ended at.
-- Plan a move of a selection on one zone's list, without making it. keys: a
-- set of row keys (quest id .. "do" or "turnin"). where: "first", "last",
-- "before" or "after" the row whose key is anchor (a selected or missing
-- anchor means last). Selected rows keep their list order. shown(row),
-- optional: only the rows it accepts move, into the places they held, so rows
-- the window keeps out of sight (finished, not ticked) stay where they are.
-- On one list a Do stays above its Turn in: a Turn in moved above its Do takes
-- the Do along just above it, and a Do moved below its Turn in takes the Turn
-- in along just below it. Returns the new order, the places it fills, and the
-- rows that came along; nil when nothing is selected.
function Q:PlanMove(zone, keys, where, anchor, shown)
	local slots, seq = {}, {}
	for _, item in ipairs(self:ZoneRows(zone)) do
		if not shown or shown(item.row) then slots[#slots + 1] = item.at; seq[#seq + 1] = item.row end
	end
	local function picked(row) return keys[row.q .. row.k] == true end
	local sel, rest = {}, {}
	for _, row in ipairs(seq) do table.insert(picked(row) and sel or rest, row) end
	if #sel == 0 then return nil end
	local at = #rest + 1
	if where == "first" then at = 1
	elseif (where == "before" or where == "after") and anchor then
		for i, row in ipairs(rest) do
			if row.q .. row.k == anchor then at = where == "before" and i or i + 1 end
		end
	end
	local out = {}
	for i = 1, at - 1 do out[#out + 1] = rest[i] end
	for _, row in ipairs(sel) do out[#out + 1] = row end
	for i = at, #rest do out[#out + 1] = rest[i] end
	-- a Do above its own Turn in
	local carried = {}
	local i = 1
	while i <= #out do
		local row, fixed = out[i], false
		if row.k == "turnin" then
			for j = i + 1, #out do
				local other = out[j]
				if other.q == row.q and other.k == "do" then
					if picked(row) and not picked(other) then
						table.remove(out, j); table.insert(out, i, other); carried[#carried + 1] = other
					else
						table.remove(out, i); table.insert(out, j, row)
						if not picked(row) then carried[#carried + 1] = row end
					end
					fixed = true
					break
				end
			end
		end
		if not fixed then i = i + 1 end
	end
	return out, slots, carried
end

-- Make the move PlanMove plans. Returns whether the order changed, and the
-- rows that came along.
function Q:MoveSet(zone, keys, where, anchor, shown)
	local out, slots, carried = self:PlanMove(zone, keys, where, anchor, shown)
	if not out then return false, {} end
	local all, changed = self:Data().rows, false
	for k, at in ipairs(slots) do
		if all[at] ~= out[k] then all[at] = out[k]; changed = true end
	end
	if changed then self:Changed() end
	return changed, changed and carried or {}
end

-- One row to a place on its zone's list: from and to are positions on it.
-- Returns where the row ended up.
function Q:Move(zone, from, to)
	local list = self:ZoneRows(zone)
	if not list[from] or not U.Finite(to) then return nil end
	to = math.max(1, math.min(#list, math.floor(to)))
	local row = list[from].row
	local anchor
	if to > from then anchor = list[to].row; self:MoveSet(zone, { [row.q .. row.k] = true }, "after", anchor.q .. anchor.k)
	elseif to < from then anchor = list[to].row; self:MoveSet(zone, { [row.q .. row.k] = true }, "before", anchor.q .. anchor.k) end
	for i, item in ipairs(self:ZoneRows(zone)) do if item.row == row then return i end end
end

-- Fill an empty queue from the log in the automatic order.
function Q:Fill()
	FP.Planner:Build()
	local added = 0
	for _, s in ipairs(FP.Planner.steps or {}) do
		if (s.kind == "objective" or s.kind == "turnin") and s.questID and API.IsOnQuest(s.questID) and not self:Data().skip[s.questID] then
			if self:Add(s.questID, true) then added = added + 1 end
		end
	end
	for _, info in ipairs(API.GetQuestLog()) do
		if not self:Data().skip[info.questID] and self:Add(info.questID, true) then added = added + 1 end
	end
	return added
end

function Q:SetOn(on)
	local d = self:Data()
	d.on = on and true or false
	if d.on then
		if #d.rows == 0 then d.skip = {}; self:Fill() end
		-- Turning the queue on asks to be guided by it.
		FP.settings.autoNext = true
		FP.Planner.paused = nil
	end
	FP.Planner.choice, FP.Planner.waiting, FP.Planner.pinned = nil, nil, nil
	self:Changed()
	FP.Planner:Auto("queue")
end

-- Match the rows to the log: a quest that left it is dropped, one that arrived
-- is added (while the queue is on), and a row whose zone was only the log's
-- heading takes its step's zone once a place is known. An empty log is read
-- as "not loaded yet" and changes nothing.
function Q:Sync(log)
	log = log or API.GetQuestLog()
	if #log == 0 then return end
	local d, inLog, changed = self:Data(), {}, false
	for _, info in ipairs(log) do inLog[info.questID] = true end
	for i = #d.rows, 1, -1 do
		local q = d.rows[i].q
		if not inLog[q] and not API.IsOnQuest(q) then table.remove(d.rows, i); changed = true end
	end
	for q in pairs(d.skip) do
		if not inLog[q] and not API.IsOnQuest(q) then d.skip[q] = nil end
	end
	for _, row in ipairs(d.rows) do
		if row.guess then
			local zone, known = self:ZoneOf(row.q, row.k)
			if known then row.z, row.guess, changed = zone, nil, true end
		end
	end
	if d.on then
		for _, info in ipairs(log) do
			if not d.skip[info.questID] and self:Add(info.questID, true) then changed = true end
		end
	end
	if changed then self:Repair(); self:Changed() end
end

function Q:Gone(questID)
	if not U.Finite(questID) then return end
	local d = self:Data()
	d.skip[questID] = nil
	local changed = false
	for i = #d.rows, 1, -1 do
		if d.rows[i].q == questID then table.remove(d.rows, i); changed = true end
	end
	if changed then self:Changed() end
end

-- Why a row is passed over by the arrow, or nil when it can be done now.
function Q:Waiting(row, deferred)
	if self:RowDone(row) then return "done" end
	if not self:Active(row) then return "unticked" end
	if deferred and deferred[row.q] then return "deferred" end
	if row.k == "turnin" and not API.IsQuestComplete(row.q) then return "later" end
end

-- The row the arrow serves: on the list for the zone you are in, the first
-- that can be done now. Nil when the queue is off or that list has nothing.
function Q:Target(deferred)
	if not self:IsOn() then return nil end
	local zone = self:CurrentZone()
	if not zone then return nil end
	for i, item in ipairs(self:ZoneRows(zone)) do
		if not self:Waiting(item.row, deferred) then return item.row, i, zone end
	end
end

-- The zones that have a list, the one you are in first, then by name.
function Q:Zones()
	local here, seen, out = self:CurrentZone(), {}, {}
	if here then seen[here] = true; out[1] = here end
	local others = {}
	for _, row in ipairs(self:Data().rows) do
		if not seen[row.z] then seen[row.z] = true; others[#others + 1] = row.z end
	end
	table.sort(others)
	for _, z in ipairs(others) do out[#out + 1] = z end
	return out
end

-- How many rows of a zone's list can be done now.
function Q:Open(zone)
	local n = 0
	for _, item in ipairs(self:ZoneRows(zone)) do
		if not self:Waiting(item.row, FP.Planner.deferred) then n = n + 1 end
	end
	return n
end

-- What a list shows: every row of one zone with its state.
function Q:View(zone)
	zone = zone or self:CurrentZone()
	local out = {}
	local target = self:Target(FP.Planner.deferred)
	local levels = {}
	for _, info in ipairs(API.GetQuestLog()) do levels[info.questID] = info.level end
	local byQuest = {}
	for _, s in ipairs(FP.Planner.steps or {}) do
		if s.questID and (s.kind == "objective" or s.kind == "turnin") then
			byQuest[s.questID] = byQuest[s.questID] or {}
			table.insert(byQuest[s.questID], s)
		end
	end
	for i, entry in ipairs(self:ZoneRows(zone)) do
		local row = entry.row
		local title = API.GetQuestTitle(row.q) or ("Quest " .. row.q)
		local complete = API.IsQuestComplete(row.q)
		local item = { index = i, at = entry.at, zone = zone, row = row, key = row.q .. row.k, title = title, level = U.Finite(levels[row.q]) and levels[row.q] or nil,
			waiting = self:Waiting(row, FP.Planner.deferred), target = target == row, complete = complete }
		item.done = item.waiting == "done"
		-- where the quest's other row is, when it is on another list
		for _, other in ipairs(self:Data().rows) do
			if other.q == row.q and other.k ~= row.k and other.z ~= zone then item.otherZone = other.z end
		end
		local want = row.k == "turnin" and "turnin" or "objective"
		for _, s in ipairs(byQuest[row.q] or {}) do
			if s.kind == want and (not item.step or (s.score or 0) < (item.step.score or 0)) then item.step = s end
		end
		if row.k == "do" and not complete then
			local done, total = 0, 0
			for _, o in ipairs(API.GetQuestObjectives(row.q)) do
				total = total + 1
				if o.finished then done = done + 1 end
			end
			item.progress = total > 0 and (done .. "/" .. total) or nil
		end
		out[#out + 1] = item
	end
	return out
end

-- A quest's name with its level in front, as the game's tracker shows it:
-- "[8] Poison Water".
function Q:Label(item)
	return (item.level and ("[" .. item.level .. "] ") or "") .. item.title
end

-- The rate tag QuestDropRates (another addon, when installed) shows for an
-- item objective, in its own words and colours, in its short form as on the
-- tracker: "[F:43%]", "[B:100%]", "[F:57%|Y:38%(3/8)]". Asked through its public table while the game runs; nothing
-- of it is copied here. Nil when it is not installed or cannot say.
function Q:DropTag(itemName, questID)
	local qdr = rawget(_G, "QuestDropRates")
	if type(qdr) ~= "table" or type(qdr.BuildObjectiveTag) ~= "function" or type(itemName) ~= "string" or itemName == "" then return nil end
	local ok, tag = pcall(qdr.BuildObjectiveTag, qdr, itemName, questID, true, 2)
	if ok and type(tag) == "string" and tag ~= "" then return tag end
end

-- A quest's objectives as the tracker lists them: "4/6 Prairie Wolf Paw",
-- finished or not, with the drop rate tag for an item still to collect.
function Q:Objectives(questID)
	local out = {}
	for _, o in ipairs(API.GetQuestObjectives(questID)) do
		local text = type(o.text) == "string" and o.text or ""
		local name = text:match("^(.-):%s*%d+%s*/%s*%d+%s*$") or text:match("^%d+%s*/%s*%d+%s+(.+)$") or text
		local line = name
		if U.Finite(o.numRequired) and o.numRequired > 0 and U.Finite(o.numFulfilled) then
			line = o.numFulfilled .. "/" .. o.numRequired .. " " .. name
		end
		local entry = { text = line, done = o.finished == true }
		if o.type == "item" and not entry.done then entry.tag = self:DropTag(name, questID) end
		out[#out + 1] = entry
	end
	return out
end

-- Quests in the log that are not in the queue, for the Add list.
function Q:Unqueued()
	local out = {}
	for _, info in ipairs(API.GetQuestLog()) do
		if not self:Has(info.questID) then
			out[#out + 1] = { key = info.questID, questID = info.questID, title = tostring(info.title), complete = info.isComplete }
		end
	end
	return out
end

function Q:Summary(zone)
	local d = self:Data()
	local here = self:CurrentZone()
	zone = zone or here
	if not d.on then
		return "The queue is off: the arrow picks the nearest step on its own. Turn it on to set your own order."
	end
	if zone ~= here then
		return "The " .. tostring(zone) .. " list: " .. self:Open(zone) .. " to do. The arrow uses it when you are in " .. tostring(zone) .. "."
	end
	local row, i = self:Target(FP.Planner.deferred)
	if row then
		return "Now: " .. i .. ". " .. (row.k == "do" and "Do " or "Turn in ") .. (API.GetQuestTitle(row.q) or ("Quest " .. row.q))
	end
	local rest = {}
	for _, z in ipairs(self:Zones()) do
		local n = z ~= zone and self:Open(z) or 0
		if n > 0 then rest[#rest + 1] = z .. " " .. n end
	end
	return "Nothing to do on the " .. tostring(zone) .. " list: the arrow rests."
		.. (#rest > 0 and (" Other lists: " .. table.concat(rest, ", ") .. ".") or "")
end

function Q:Changed()
	FP:Fire("QUEUE_CHANGED")
end

function Q:OnInit()
	self:Data()
	self:Repair(true)
end

function Q:OnEnable()
	FP:On("QUESTLOG_SCANNED", function(log) Q:Sync(log) end)
	FP:On("QUEST_TURNED_IN", function(questID) Q:Gone(questID) end)
	FP:On("QUEST_REMOVED", function(questID) FP.After(.5, function() if not API.IsOnQuest(questID) then Q:Gone(questID) end end) end)
	-- A reorder moves the arrow at once; the planner drops an arrival hold
	-- for a quest the queue no longer leads with.
	FP:On("QUEUE_CHANGED", function() FP.Throttle("queue-route", .2, function() FP.Planner:Auto("queue") end) end)
	-- Another zone, another list; a quest ticked or unticked in the log.
	FP:RegisterEvent("ZONE_CHANGED_NEW_AREA", function() FP.After(1, function() Q:Changed() end) end)
	FP:RegisterEvent("QUEST_WATCH_LIST_CHANGED", function() FP.Throttle("queue-watch", .3, function() Q:Changed() end) end)
end
