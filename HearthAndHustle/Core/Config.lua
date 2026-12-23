-- HearthAndHustle / Core / Config.lua
-- SavedVariables are created inside ADDON_LOADED (never at file scope).
local ADDON, FP = ...
local U = FP.Util

FP.DB_VERSION = 3

local function deepDefaults(target, defaults)
	for k, v in pairs(defaults) do
		if type(v) == "table" then
			if type(target[k]) ~= "table" then target[k] = {} end
			deepDefaults(target[k], v)
		elseif target[k] == nil then
			target[k] = v
		end
	end
	return target
end
FP.deepDefaults = deepDefaults

FP.defaults = {
	settings = {
		debug = false,
		record = false,
		recordDataset = false,       -- with record on: also keep the research dataset no feature reads (creatures, loot, vendors, progress log)
		recordQuestText = false,     -- long quest descriptions are opt-in
		autoNext = true,             -- when a waypoint is done, arrow moves to the next planned step
		nearestFirst = true,
		arriveRadius = 15,
		minimapPin = true,
		worldMapPins = true,
		questWorldPins = true,
		questMinimapPins = true,
		questSelectedOnly = false,
		questEventHints = true,
		questContactPins = true,
		questMapLegend = true,
		questDensePins = false,
		questDots = false,           -- quest markers as small translucent dots in the quest's color, without icon, border or number
		questPaths = true,           -- world map: the route a quest target walks, or the outline of the area it roams
		arrow = { shown = true, locked = false, scale = 1.0, flip = false, x = 0, y = 180, point = "CENTER" },
		panel = { shown = true, locked = false, scale = 1.0, x = -20, y = -160, point = "TOPRIGHT", maxSteps = 10 },
		trackerPins = true,          -- a pin after each quest name in the game's quest tracker: a click points the arrow at that quest
		queueWindow = { shown = false, x = -400, y = -160, point = "TOPRIGHT", button = true, angle = 240 },   -- the quest queue window (/hh queue); w, h once resized; its minimap button and where on the edge
		gatherMarks = { enabled = false, button = true, angle = 215 },   -- GatherMate2's places as small marks and rings; its minimap button and where on the edge
		hub = { point = "CENTER", x = 0, y = 0 },
		probe = { enabled = false },                        -- beta diagnostic: records which values are secret and when
		pvp = { enabled = true, share = true, trackFlag = false, locked = false, scale = 1.0, x = 30, y = 120, point = "LEFT" },
		rare = { enabled = true, share = true, sound = true, locked = false, scale = 1.0, x = 0, y = -200, point = "TOP" },   -- dungeon rare watch (/hh rare)
		hunt = { sound = true, layers = true },   -- rare hunt in the open world (/hh hunt): alert sound; start a new round when the layer changes
		finder = { faction = true, zone = false },   -- nearest trainer, innkeeper, mailbox … (/hh find): list filters
		vendor = { enabled = true, tooltipPrice = true, rewardValues = true },   -- merchant strip, tooltip value, quest reward value (/hh vendor)
		bar = { shown = true, locked = false, scale = 1.0, x = 0, y = -4, point = "TOP", fps = true },   -- status line (/hh bar)
		reminders = { enabled = true, buffs = true, durability = 20, ammo = 200 },   -- out-of-combat reminders (/hh remind); ammo: the default, a character's own is cdb.ammoReminder
		trainer = { enabled = true },   -- trainer notes (/hh trainer)
		barGuard = { enabled = true, announce = true },   -- puts back action buttons the server dropped (/hh bars)
		enemyWatch = { enabled = true, alerts = true, sound = true, stealth = true, share = true, nameplateNotice = true },   -- enemy players nearby in the open world (/hh enemies)
		questSparkle = { enabled = true },   -- keeps the game's sparkle on quest items switched on (/hh sparkle)
		healer = { enabled = true, strip = true, water = 4 },   -- heal rank table and between-pull party check (/hh heal)
		maelstrom = { enabled = true, sound = true, tone = "chime", scale = 1.0, x = 0, y = 150, point = "CENTER" },   -- shaman: the mark and sound when Lightning Bolt is instant (/hh maelstrom)
		dungeonTips = { enabled = true, locked = false, scale = 1.0, x = 30, y = -420, point = "TOPLEFT" },   -- the card of what to use where inside a dungeon (/hh tips)
	},
	data = {
		quests = {}, npcs = {}, creatures = {}, objects = {}, items = {},
		vendors = {}, trainers = {}, taxi = { nodes = {}, edges = {} }, binds = {},
		progress = {}, deaths = {}, zones = {}, recipes = {}, chars = {}, xp = {}, lootObservations = {}, pvp = { players = {} }, bg = {},
	},
	meta = { created = 0, builds = {}, counters = {} },
	apicheck = {},
	errors = {},
	enemyWatch = { kos = {}, ignore = {}, players = {}, counts = {} },   -- Kill On Sight, ignore, everyone met with wins/losses
	travel = { fits = {} },   -- how well flight point positions could be worked out (read after a session)
	questSparkle = {},   -- whether the sparkle setting was switched on by this addon, and the last look
	healer = { seen = {}, tooltip = {} },   -- which party reads answered and where; tooltip amounts against bonus healing (read after a session)
	hunt = { counts = {}, uids = {} },   -- rare hunt receipts (read after a session): how the hunted creature was seen, whether creature GUIDs and names were readable in the open world, and which zone-copy values turned up (is the layer reading real on Forever?)
	maelstrom = { counts = {}, steps = {}, swift = {} },   -- instant Lightning Bolt alert receipts (read after a session): whether the cast time, the buff and the glow answered in combat, which cast times were seen, what raised the alert, and per spec group whether Nature's Swiftness was known (the alert rests there)
	dungeonTips = { encounters = {}, subzones = {}, counts = {} },   -- what the game calls a boss fight or a room inside a dungeon, and what moved the tips card (read after a session; the card's boss and room names are written from it)
}

FP.charDefaults = {
	gear = { weights = {}, wishlist = {} },
	prep = { enabled = true, mode = "auto", food = 20, water = 40, bandages = 10, reagents = 5, supplies = {} },
	waypoints = {},
	activeId = nil,
	nextId = 1,
	completed = {},
	levels = {},
	professions = {},
	bind = {},
	party = {},
	lastRoute = {},
	lootSeen = {},
	barGuard = { specs = {}, log = {} },   -- remembered action bars per spec group
	flights = {},   -- flight points this character has seen on a flight map (route help)
	healer = {},    -- specGroup: the spec this character heals in, marked by a click
	queue = { on = false, rows = {}, skip = {} },   -- the player's own quest order: rows { q = questID, k = "do"|"turnin" }; skip = taken out by the player
	dungeonTips = { runs = {}, wings = {} },   -- per dungeon: the stop the tips card is at and the bosses seen killed; preview = the dungeon shown outside one
}

-- Renamed from "ForeverPath" in v0.17.0. A SavedVariables file copied to the new
-- name still defines the old globals, so adopt them once. An unrelated addon now
-- uses that name and the same variable names: only a table with OUR schema counts.
local function legacyAccount(db)
	return type(db) == "table" and type(db.settings) == "table" and type(db.settings.arrow) == "table"
		and type(db.data) == "table" and type(db.data.quests) == "table" and type(db.meta) == "table"
end
local function legacyCharacter(db)
	return type(db) == "table" and type(db.waypoints) == "table" and type(db.completed) == "table" and U.Finite(db.nextId)
end
local function deepCopy(value, seen)
	if type(value) ~= "table" then return value end
	seen = seen or {}
	if seen[value] then return seen[value] end
	local copy = {}
	seen[value] = copy
	for k, v in pairs(value) do copy[deepCopy(k, seen)] = deepCopy(v, seen) end
	return copy
end
local function adoptLegacy()
	local account, character = rawget(_G, "ForeverPathDB"), rawget(_G, "ForeverPathCharDB")
	local oldLoaded = FP.API and FP.API.IsAddOnLoaded and FP.API.IsAddOnLoaded("ForeverPath")
	local adopted
	-- While the old addon is still running it keeps writing its tables: take a copy.
	if HearthAndHustleDB == nil and legacyAccount(account) then
		HearthAndHustleDB = oldLoaded and deepCopy(account) or account; adopted = true
	end
	-- Character data belongs with the account data it was recorded beside.
	if HearthAndHustleCharDB == nil and legacyCharacter(character) and legacyAccount(account) then
		HearthAndHustleCharDB = oldLoaded and deepCopy(character) or character; adopted = true
	end
	if adopted then FP.migratedFrom = oldLoaded and "ForeverPath (still installed)" or "ForeverPath" end
end

-- Save diet (schema 3, v0.28.0). Until now "record" kept a research dataset
-- next to the few records a feature reads back; one played character reached
-- 6.6 MB, parsed at every login and /reload. This drops, once, everything no
-- feature reads. What stays: quest givers, turn-ins and objective areas (route
-- fallback), the NPCs they name, trainers, flight points, the last hours of XP
-- samples, the old PvP roster and battleground notes. Returns what it removed.
local SLIM_XP_SAMPLES = 180
local function count(t) local n = 0; for _ in pairs(type(t) == "table" and t or {}) do n = n + 1 end; return n end
function FP.SlimSave(db)
	local data, removed = db.data, {}
	local function note(key, n) if n and n > 0 then removed[key] = (removed[key] or 0) + n end end
	-- what a merchant was seen selling moves to the merchant: Find NPCs reads it
	for id, v in pairs(type(data.vendors) == "table" and data.vendors or {}) do
		local n = data.npcs[id]
		if type(n) == "table" and type(v) == "table" and type(v.items) == "table" and next(v.items) then
			n.sells = {}
			for item in pairs(v.items) do n.sells[item] = true end
		end
	end
	for _, key in ipairs({ "creatures", "objects", "items", "vendors", "zones", "binds", "recipes", "progress", "deaths", "lootObservations" }) do
		note(key, count(data[key]))
		data[key] = {}
	end
	-- quests: keep what the route and the dungeon pages read; drop logs and loot tallies
	local named = {}
	for _, q in pairs(data.quests) do
		if type(q) == "table" then
			for _, field in ipairs({ "legacyItemsV1", "items", "log" }) do
				if q[field] ~= nil then q[field] = nil; note("questFields", 1) end
			end
			for _, o in pairs(type(q.obj) == "table" and q.obj or {}) do
				if type(o) == "table" then
					for _, field in ipairs({ "legacyMobCandidatesV1", "legacySourceCandidatesV1", "mobs", "src" }) do
						if o[field] ~= nil then o[field] = nil; note("questFields", 1) end
					end
				end
			end
			for id in pairs(type(q.givers) == "table" and q.givers or {}) do named[id] = true end
			for id in pairs(type(q.enders) == "table" and q.enders or {}) do named[id] = true end
		end
	end
	-- NPCs: the ones spoken to (they carry a flag) or named by a quest; the rest were only looked at
	for id, n in pairs(data.npcs) do
		if type(n) ~= "table" or not (named[id] or (type(n.flags) == "table" and next(n.flags) ~= nil)) then
			data.npcs[id] = nil; note("npcs", 1)
		else
			n.gossip = nil
		end
	end
	-- XP: the status line reads the last hour
	for _, list in pairs(data.xp) do
		if type(list) == "table" then
			local extra = #list - SLIM_XP_SAMPLES
			if extra > 0 then
				local kept = {}
				for i = extra + 1, #list do kept[#kept + 1] = list[i] end
				for i = #list, 1, -1 do list[i] = nil end
				for i, sample in ipairs(kept) do list[i] = sample end
				note("xpSamples", extra)
			end
		end
	end
	-- diagnostics: one API report per build is kept (the newest few); the ten-report history and the beta probe samples go
	note("apicheckHistory", count(db.apicheckHistory)); db.apicheckHistory = nil
	if type(db.apicheck) == "table" then
		local before = count(db.apicheck)
		U.TrimRecords(db.apicheck, FP.APICHECK_KEPT)
		note("apicheck", before - count(db.apicheck))
	end
	if type(db.probe) == "table" then
		note("probeSamples", count(db.probe.samples))
		db.probe.samples, db.probe.lastSig = {}, nil
	end
	return removed
end
FP.APICHECK_KEPT = 3

local function onAddonLoaded(event, name)
	if name ~= ADDON then return end
	adoptLegacy()
	HearthAndHustleDB = HearthAndHustleDB or {}
	HearthAndHustleCharDB = HearthAndHustleCharDB or {}
	FP.db = deepDefaults(HearthAndHustleDB, FP.defaults)
	FP.cdb = deepDefaults(HearthAndHustleCharDB, FP.charDefaults)
	FP.settings = FP.db.settings
	-- Retired custom Hunter sounds must not return from an older saved profile.
	FP.settings.hunterAudio = nil
	FP.data = FP.db.data
	if FP.db.meta.created == 0 then FP.db.meta.created = U.Now() end
	if FP.clientBuild then
		FP.db.meta.builds[tostring(FP.clientBuild)] = U.Now()
	end
	local schema = FP.db.version or 0
	if schema < 2 then
		if FP.cdb.party.from == "paste" then FP.cdb.party.mode = "paste" end
		-- Preserve v0.1 observations, but never mix known-biased totals/guesses
		-- into the corrected dataset. No history is deleted.
		for _, entities in ipairs({ FP.data.creatures, FP.data.objects }) do
			for _, entity in pairs(entities) do
				if next(entity.loot or {}) then entity.legacyLootV1, entity.loot = entity.loot, {} end
				if entity.looted then entity.legacyLootedV1, entity.looted = entity.looted, 0 end
				if entity.count then entity.legacyCountV1, entity.count = entity.count, 0 end
				for _, p in ipairs(entity.pos or {}) do p.observer, p.source = true, "legacy-observer" end
			end
		end
		for _, q in pairs(FP.data.quests) do
			if q.items then q.legacyItemsV1, q.items = q.items, nil end
			for _, o in pairs(q.obj or {}) do
				if o.mobs then o.legacyMobCandidatesV1, o.mobs = o.mobs, nil end
				if o.src then o.legacySourceCandidatesV1, o.src = o.src, nil end
			end
		end
	end
	if schema < 3 then
		local removed = FP.SlimSave(FP.db)
		if next(removed) then
			-- The beta probe was part of the same diagnostic load; it stays one command away.
			local probeWasOn = FP.settings.probe.enabled == true
			FP.settings.probe.enabled = false
			FP.db.meta.diet = { t = U.Now(), version = FP.version, from = schema, removed = removed, probeWasOn = probeWasOn }
			FP.dietReport = removed
		end
	end
	FP.db.version = FP.DB_VERSION
	-- The loot dedup cache only serves the dataset recorder.
	if not FP.settings.recordDataset then FP.cdb.lootSeen = {} end
	FP.dbReady = true
	FP:InitModules()
	FP:Fire("DB_READY")
end
FP:RegisterEvent("ADDON_LOADED", onAddonLoaded)

for _,event in ipairs({"ADDON_ACTION_BLOCKED","ADDON_ACTION_FORBIDDEN"}) do
 local kind=event
 FP:RegisterEvent(kind,function(_,addon,action)
  addon,action=FP.safe(addon),FP.safe(action)
  if addon==ADDON then
   FP:ReportError(kind,tostring(action or "unknown action"))
   -- Keep bounded context for recurrence; an event stack may not include the
   -- original callback that caused the client to block an action.
   FP.blockedSamples=FP.blockedSamples or {}
   local key=kind..":"..tostring(action)
   if FP.db and not FP.blockedSamples[key] then
    FP.blockedSamples[key]=true
    local trace
    if type(debugstack)=="function" then
     local ok,value=pcall(debugstack,2,12,0)
     if ok and type(value)=="string" then trace=value:sub(1,4096) end
    end
    FP.db.blockedActions=FP.db.blockedActions or {}
    local list=FP.db.blockedActions
    list[#list+1]={event=kind,action=tostring(action),version=FP.version,
     combat=FP.API.InCombat(),mapShown=WorldMapFrame and WorldMapFrame:IsShown() or false,trace=trace}
    while #list>10 do table.remove(list,1) end
   end
  end
 end)
end

FP:RegisterEvent("PLAYER_LOGIN", function()
	if not FP.dbReady then return end
	FP:EnableModules()
	FP:Fire("ENABLED")
	FP:Print("v" .. FP.version .. " loaded on build " .. tostring(FP.clientBuild) .. ". " .. FP.GREY .. "Open Hearth & Hustle from the addon compartment or /hh.|r")
	if FP.migratedFrom == "ForeverPath" then
		FP:Print("Formerly ForeverPath: your settings and recorded data were carried over. Commands are now /hh and /hustle.")
	elseif FP.migratedFrom then
		FP:Print(FP.RED .. "The old ForeverPath folder is still installed.|r Your data was copied. Log out, delete Interface\\AddOns\\ForeverPath, then log back in.")
	end
	if FP.dietReport then
		FP:Print("Save file slimmed: the recorder now keeps only what Hearth & Hustle reads back (quest givers and turn-ins, trainers, flight points). "
			.. "The research dataset and the beta probe are off; nothing you see on screen changes. " .. FP.GREY .. "/hh record dataset on and /hh probe on bring them back.|r")
		FP.dietReport = nil
	end
end)
