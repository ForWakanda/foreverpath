-- HearthAndHustle / UI / Commands.lua
local ADDON, FP = ...
local U, API = FP.Util, FP.API
local C = FP:NewModule("Commands")

local function p(...) FP:Print(...) end

local function help()
	p("commands:")
	p("  /hh               open Hearth & Hustle's control window (also: addon compartment)")
	p("  /hh panel         toggle the compact next-steps panel")
	p("  /hh next          arrow to the planner's best next step")
	p("  /hh guide         show/reset arrow and panel, resume automatic guidance")
	p("  /hh settings      map pins and arrow display controls")
	p("  /hh pickups       list available nearby pickups and guide to the closest")
	p("  /hh trip          your quest log as stops, zone by zone, with the sea crossings")
	p("  /hh queue         your own quest order (Do and Turn in rows); on, off, list")
	p("  /hh tracker on|off  the pin after each quest name in the game's tracker")
	p("  /hh heal [ranks|strip on|off|spec|on|off]   healer: between-pull party check, heal rank table")
	p("  /hh dungeon [name]   dungeon quests: what to pick up now and where, what is in your log, what comes later")
	p("  /hh dungeon plan [name]   itinerary for a dungeon: pickups in order, entrance, inside, drops for your role")
	p("  /hh dungeon next   which dungeon holds the most upgrades for your role and your second spec")
	p("  /hh tips [show [dungeon]|hide|auto|next|prev|go <stop>|wing [name]|list|newrun|on|off]   inside an end-game dungeon: what to do at each stop, what to watch for, totems for a shaman")
	p("  /hh auto on|off   auto-advance the arrow (now " .. (FP.settings.autoNext and "on" or "off") .. ")")
	p("  /way 45.68, 23.3 [title]   waypoint on your current map; comma or space (also: /hh way or /way <mapID> x y)")
	p("  /hh way here [title] | way list | way next | way clear | way rm <id>")
	p("  /hh goto <quest id or part of the title>")
	p("  /hh arrow lock|unlock|flip|scale <n>|reset|hide|show")
	p("  /hh panel reset|scale <n>|lock|unlock")
	p("  /hh prep [show|hide|auto|on|off|food n|water n|bandages n|reagents n]   class supplies")
	p("  /hh prep supply <itemID> <target>   track carried supplies; target 0 removes")
	p("  /hh skip [minutes|clear]   defer a crowded quest (default 10 minutes; this session)")
	p("  /hh duo           compare quest logs and turn-in readiness with your partner")
	p("  /hh prof plan <recipeID> <crafts> | plan clear   batch materials checklist")
	p("  /hh prof          professions + best skill-up crafts (open the profession window first)")
	p("  /hh record on|off | /hh status | /hh apicheck | /hh selftest | /hh export")
	p("  /hh record dataset on|off   also keep the research dataset (creatures, loot, vendors, progress log); large save file")
	p("  /hh pvp [status|track|spells|lock|reset|scale n|on|off]   PvP HUD: your CC/lockout timers with DR estimates, battleground objectives, enemies seen")
	p("  /hh find [service, item or name]   arrow to the nearest trainer, innkeeper, mailbox, anvil, forge … or vendor of an item, e.g. /hh find weapon master, /hh find flash powder")
	p("  /hh hunt <creature name> | hunt [next|again|pause|resume|stop|sound on|off|layers on|off]   rare hunt: its recorded spawn places on the map and minimap, the arrow walks them as a round, an alert when it shows up")
	p("  /hh rare [status|scan|notup|runs|list|add|rm|instance|show|hide|auto|on|off]   dungeon rare watch (Scarlet Monastery: Azshir, Ironspine, Fallen Champion)")
	p("  /hh vendor [on|off|tooltip on|off|rewards on|off|junk]   merchant strip (sell grays / repair on click), tooltip + quest reward vendor value")
	p("  /hh bar [show|hide|lock|unlock|reset|scale n|fps on|off]   status line: xp/h, time to level, gold, bags, durability, hearth, ammo")
	p("  /hh remind [on|off|buffs on|off|durability n|ammo n|ammo default]   out-of-combat reminders (ammo: this character only)")
	p("  /hh trainer [level|on|off]   what a recorded class trainer teaches at a level")
	p("  /hh bars [on|off|notice on|off]   action bar guard: puts back buttons that vanish at login, spec change or level-up")
	p("  /hh enemies [on|off|alerts|sound|stealth|share|nameplates|list|stats|clear]   enemy watch: enemy players near you in the open world")
	p("  /hh kos [name][: reason] | /hh ignore [name]   Kill On Sight and enemy ignore lists (no name = your target; 'list' shows them)")
	p("  /hh sparkle [on|off]   quest item sparkles: keeps the game's own sparkle on quest items switched on")
	p("  /hh maelstrom [on|off|sound on|off|chime|proc|horn|test|move|lock|scale n|reset]   shaman: a mark and a sound when Lightning Bolt is instant")
	p("  /hh probe [on|off|now|dump]   beta diagnostic: which values are secret, and when")
	p("  /hh partyexport | partyimport <string> | partysync")
	p("  /hh debug | /hh reset data|char confirm")
end

local function findQuest(arg)
	local id = tonumber(arg)
	for _, info in ipairs(API.GetQuestLog()) do
		if (id and info.questID == id) or (not id and tostring(info.title):lower():find(arg:lower(), 1, true)) then
			return info
		end
	end
	return nil
end

-- Up to three leading numbers, separated by spaces, a comma or both, and the
-- text after them. A comma inside the title stays: "45.4 70.4 5,000 boars".
local function leadingNumbers(text)
	local numbers = {}
	while #numbers < 3 do
		local token, after = text:match((#numbers == 0 and "^%s*" or "^%s*,?%s*") .. "([^%s,]+)()")
		local n = tonumber(token or "")
		if not n or (#numbers == 2 and text:find("^,%d", after)) then break end
		numbers[#numbers + 1], text = n, text:sub(after)
	end
	return numbers, table.concat(U.Split((text:gsub("^%s*,", "")), " "), " ")
end

local function cmdWay(rest)
	local args = U.Split(rest, " ")
	local sub = args[1] and args[1]:lower() or ""
	if sub == "" or sub == "list" then
		-- the arrow's order, as at the top of the queue window; * marks where it points
		if #FP.Waypoints.list == 0 and not FP.Planner:Busy() then p("no waypoints"); return end
		p("Arrow order (the queue window shows it too; drag there to reorder):")
		local QU = FP.QueueUI
		for _, e in ipairs(FP.Waypoints:Order()) do
			local mark = e.active and (FP.GOLD .. "* |r") or "  "
			local what
			if e.quests then what = FP.GOLD .. QU:OrderLabel(e) .. "|r — " .. QU:OrderDetail(e)
			elseif e.hunt then what = QU:OrderLabel(e)
			else what = FP.Waypoints:Describe(e.wps[1]) end
			local note = e.paused and " (paused)" or e.behind and " (after the quests)" or ""
			p(mark .. e.index .. ". " .. what .. FP.GREY .. note .. "|r")
		end
	elseif sub == "clear" then
		FP.Waypoints:Clear(); p("waypoints cleared")
	elseif sub == "next" then
		local wp = FP.Waypoints:Next(); if wp then p("active: " .. tostring(wp.title)) end
	elseif sub == "rm" or sub == "remove" then
		if FP.Waypoints:Remove(tonumber(args[2] or "")) then p("removed") else p("no such id") end
	elseif sub == "here" then
		local pos = FP.Pos:Refresh(true)
		if not pos.mapID or not pos.x then p("no position available here"); return end
		local title = table.concat(args, " ", 2)
		FP.Waypoints:Add(pos.mapID, pos.x, pos.y, title ~= "" and title or ("Here " .. U.FormatExactCoords(pos.x, pos.y)), { persistent = true, radius = 5 })
		p("waypoint added at " .. U.FormatExactCoords(pos.x, pos.y))
	else
		-- Numeric triples mean mapID + percentage coordinates (including low map IDs).
		local numbers, title = leadingNumbers(rest)
		local a, b, c = numbers[1], numbers[2], numbers[3]
		local mapID, x, y
		if c then mapID, x, y = a, b / 100, c / 100
		elseif b then mapID, x, y = API.GetBestMap(), a / 100, b / 100
		else p("usage: /hh way <x%>, <y%> [title] or /hh way <mapID> <x%>, <y%> [title] (the comma is optional)"); return end
		if not U.ValidMapPoint(mapID, x, y) then p("use a positive integer map ID and coordinates from 0 to 100 percent"); return end
		local wp = FP.Waypoints:Add(mapID, x, y, title ~= "" and title or (API.GetMapName(mapID) .. " " .. U.FormatExactCoords(x, y)))
		p("waypoint #" .. wp.id .. ": " .. wp.title)
	end
end

local function cmdArrow(rest)
	local args = U.Split(rest, " ")
	local sub = args[1] and args[1]:lower() or ""
	local s = FP.settings.arrow
	if sub == "lock" then s.locked = true
	elseif sub == "unlock" then s.locked = false
	elseif sub == "flip" then s.flip = not s.flip; p("arrow rotation flipped: " .. tostring(s.flip) .. " (use if the arrow points the wrong way)")
	elseif sub == "scale" then s.scale = math.max(0.4, math.min(3, tonumber(args[2] or "") or 1)); FP.Arrow:ApplySettings()
	elseif sub == "reset" then FP.Arrow:ResetPosition()
	elseif sub == "hide" then s.shown = false; FP.Arrow:Refresh()
	elseif sub == "show" then s.shown = true; FP.Arrow:Refresh()
	else p("arrow: lock | unlock | flip | scale <n> | reset | hide | show"); return end
	FP.Panel:RefreshSettings()
	p("arrow " .. sub)
end

local function cmdPanel(rest)
	local args = U.Split(rest, " ")
	local sub = args[1] and args[1]:lower() or ""
	local s = FP.settings.panel
	if sub == "reset" then FP.Panel:ResetPosition()
	elseif sub == "scale" then s.scale = math.max(0.5, math.min(2, tonumber(args[2] or "") or 1)); FP.Panel:ApplySettings()
	elseif sub == "lock" then s.locked = true
	elseif sub == "unlock" then s.locked = false
	else FP.Panel:Toggle(); return end
	p("panel " .. sub)
end

local function cmdStatus()
	p("v" .. FP.version .. " · client " .. tostring(FP.clientVersion) .. " build " .. tostring(FP.clientBuild) .. " · toc " .. tostring(FP.clientToc))
	p("recording: " .. (FP.settings.record and FP.GREEN .. "on|r" or FP.RED .. "off|r") .. ((FP.settings.record and FP.settings.recordDataset) and " + research dataset" or "") .. " · auto-next: " .. tostring(FP.settings.autoNext) .. " · debug: " .. tostring(FP.settings.debug))
	p("dataset: " .. FP.Recorder:Summary())
	local counters = FP.db.meta.counters
	local parts = {}
	for k, v in pairs(counters) do parts[#parts + 1] = k .. "=" .. v end
	table.sort(parts)
	p("counters: " .. table.concat(parts, " "))
	p("professions: " .. FP.Prof:Summary())
	p("party: " .. FP.Party:Summary())
	local wp = FP.Waypoints:GetActive()
	p("waypoint: " .. (wp and FP.Waypoints:Describe(wp) or "none") .. " · ticker " .. tostring(FP.Pos:IsTicking()))
	local errs = FP.db.errors or {}
	p("errors stored: " .. #errs .. (#errs > 0 and (" · last: " .. tostring(errs[#errs].where) .. ": " .. U.Truncate(errs[#errs].err, 120)) or ""))
	local pos = FP.Pos:Refresh(true)
	p("position: " .. (pos.mapID and (API.GetMapName(pos.mapID) .. " " .. (pos.x and U.FormatCoords(pos.x, pos.y) or "?")) or "unknown") .. " · facing " .. (pos.facing and string.format("%.2f", pos.facing) or "nil"))
end

local function cmdApiCheck()
	local rows = API.Check()
	local missing = {}
	local ok = 0
	for _, r in ipairs(rows) do
		if r.ok then ok = ok + 1 else missing[#missing + 1] = r.name .. (r.note and (" (" .. r.note .. ")") or "") end
	end
	p(string.format("API check: %d ok, %d missing/failed", ok, #missing))
	for _, m in ipairs(missing) do p("  " .. FP.RED .. "missing|r " .. m) end
	for _, r in ipairs(rows) do
		if r.name:find("^probe:") then p("  " .. (r.ok and FP.GREEN .. "ok|r " or FP.RED .. "no|r ") .. r.name .. (r.note and (": " .. r.note) or "")) end
	end
	API.StoreCheck(rows, true)
end

local function cmdProf(rest)
	FP.Prof:Snapshot()
	if rest and rest ~= "" then FP.Prof:Command(rest); return end
	p("professions: " .. FP.Prof:Summary())
	for _, line in ipairs(FP.Prof:Guidance(12)) do p(line) end
end

local function cmdGoto(arg)
	if not arg or arg == "" then p("usage: /hh goto <quest id | part of title>"); return end
	local info = findQuest(arg)
	if not info then p("no quest in your log matches '" .. arg .. "'"); return end
	FP.Planner:Build()
	for _, s in ipairs(FP.Planner.steps) do
		if s.questID == info.questID and s.mapID and s.x then
			FP.Planner:Go(s)
			p(FP.GOLD .. "Go:|r " .. s.title .. (s.dist and (" " .. U.FormatDistance(s.dist)) or ""))
			return
		end
	end
	p("no known location for '" .. tostring(info.title) .. "' yet (" .. (info.isComplete and "turn-in NPC unknown" or "objective area unknown") .. "). Talk to the giver again or make progress and I'll learn it.")
end

local exportFrame
local function showExport(text)
	if not exportFrame then
		exportFrame = CreateFrame("Frame", "HearthAndHustleExport", UIParent, "BackdropTemplate")
		exportFrame:SetSize(420, 90)
		exportFrame:SetPoint("CENTER")
		exportFrame:SetFrameStrata("DIALOG");exportFrame:SetToplevel(true)
		if UISpecialFrames then table.insert(UISpecialFrames,"HearthAndHustleExport") end
		if exportFrame.SetBackdrop then
			exportFrame:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
			exportFrame:SetBackdropColor(0.05, 0.05, 0.08, 0.95)
		end
		local eb = CreateFrame("EditBox", nil, exportFrame, "InputBoxTemplate")
		eb:SetSize(380, 30)
		eb:SetPoint("TOP", 0, -20)
		eb:SetAutoFocus(true)
		eb:SetScript("OnEscapePressed", function() exportFrame:Hide() end)
		eb:SetScript("OnEnterPressed", function() exportFrame:Hide() end)
		exportFrame.eb = eb
		local hint = exportFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		hint:SetPoint("BOTTOM", 0, 12)
		hint:SetText("Ctrl-C to copy, then paste to your friend: /hh partyimport <string>. Esc closes.")
	end
	exportFrame.eb:SetText(text)
	exportFrame.eb:HighlightText()
	exportFrame:Show()
end

function C:Handle(msg)
	msg = U.Trim(msg or "")
	local cmd, rest = msg:match("^(%S+)%s*(.*)$")
	cmd = cmd and cmd:lower() or ""
	if cmd == "" or cmd == "home" then FP.Hub:Toggle()
	elseif cmd == "panel" and rest == "" then FP.Panel:Toggle()
	elseif cmd == "help" or cmd == "?" then help()
	elseif (cmd == "dungeon" or cmd == "dungeons") and rest:lower() == "next" then
		for _, line in ipairs(FP.DungeonPlan:NextLines(5)) do p(line) end
	elseif (cmd == "dungeon" or cmd == "dungeons") and (rest:lower() == "plan" or rest:lower():match("^plan%s")) then
		local key, problem = FP.DungeonPlan:Find(rest:sub(5))
		if not key then p(problem) else for _, line in ipairs(FP.DungeonPlan:Lines(key)) do p(line) end end
	elseif cmd == "dungeon" or cmd == "dungeons" then FP.DungeonPanel:Open(rest)
	elseif cmd == "settings" then FP.Panel:OpenSettings()
	elseif cmd == "guide" then
		FP.settings.autoNext, FP.settings.arrow.shown = true, true
		FP.Planner.paused, FP.Planner.pinned = nil, nil
		FP.Arrow:ResetPosition(); FP.Panel:ResetPosition(); FP.Panel:Toggle(true)
		FP.Planner:Auto("guide"); FP.Arrow:Refresh()
		FP.Panel:RefreshSettings()
		p("Guidance shown. Select a quest in the game's tracker, or use /hh goto <quest title>.")
	elseif cmd == "pickups" then
		FP.Pos:Refresh(true); FP.Planner:Build()
		local first
		for _, step in ipairs(FP.Planner.steps) do
			if step.kind == "pickup" and not step.deferred then
				first = first or step
				p(step.title .. (step.dist and (" — " .. U.FormatDistance(step.dist)) or ""))
			end
		end
		if first then FP.Planner:Go(first)
		else p("No pickups reported yet. Map listings may be incomplete; talk to a quest giver to confirm offers.") end
	elseif cmd == "next" then
		FP.Planner:Build()
		local s = FP.Planner:NextStep()
		if s then FP.Planner:Go(s); p(FP.GOLD .. "Next:|r " .. s.title .. (s.dist and (" " .. U.FormatDistance(s.dist)) or "")) else p("nothing to plan: no quests with a known location") end
	elseif cmd == "trip" then for _, line in ipairs(FP.Travel:Lines()) do p(line) end
	elseif cmd == "tracker" then
		local v = rest:lower()
		if v == "on" or v == "off" then FP.settings.trackerPins = v == "on"; FP.TrackerPins:Apply() end
		p(FP.TrackerPins:Status() .. (v == "" and " /hh tracker on|off switches them." or ""))
	elseif cmd == "queue" then
		local v = rest:lower()
		if v == "" then FP.QueueUI:Toggle()
		elseif v == "on" or v == "off" then
			FP.Queue:SetOn(v == "on")
			p("quest queue " .. v .. (v == "on" and ": the arrow follows your order. /hh queue opens it." or ": the arrow picks the nearest step."))
		elseif v == "list" then
			p(FP.Queue:Summary())
			for _, zone in ipairs(FP.Queue:Zones()) do
				p(zone .. ":")
				for _, item in ipairs(FP.Queue:View(zone)) do
					p((item.done and "  done " or ("  " .. item.index .. ". ")) .. (item.row.k == "do" and "Do " or "Turn in ") .. item.title
						.. (item.waiting == "unticked" and " (not ticked)" or item.waiting == "later" and " (later)" or ""))
				end
			end
		else p("Use /hh queue, /hh queue on, /hh queue off or /hh queue list.") end
	elseif cmd == "heal" or cmd == "healer" or cmd == "healing" then FP.Healer:Command(rest)
	elseif cmd == "tips" or cmd == "tip" or cmd == "totems" then FP.DungeonTips:Command(rest)
	elseif cmd == "auto" then
		local v = rest:lower()
		if v == "on" then FP.settings.autoNext = true elseif v == "off" then FP.settings.autoNext = false else FP.settings.autoNext = not FP.settings.autoNext end
		p("auto-next " .. (FP.settings.autoNext and "on" or "off"))
		if FP.settings.autoNext then FP.Planner.paused, FP.Planner.pinned = nil, nil; FP.Planner:Auto("cmd") end
	elseif cmd == "skip" then
		if rest == "clear" then
			FP.Planner.deferred = {}; FP.Planner:Build(); FP.Planner:Auto("undefer"); p("Deferred quests restored.")
		else
			local minutes = rest == "" and 10 or tonumber(rest)
			if not U.Finite(minutes) or minutes < 1 or minutes > 60 or minutes ~= math.floor(minutes) then p("Use /hh skip <whole minutes 1-60> or /hh skip clear.")
			elseif FP.Planner:Skip(minutes) then p("Quest deferred for " .. minutes .. " minutes. /hh skip clear restores it.")
			else p("No active quest route to defer; manual waypoints are preserved.") end
		end
	elseif cmd == "way" or cmd == "wp" then cmdWay(rest)
	elseif cmd == "goto" then cmdGoto(rest)
	elseif cmd == "arrow" then cmdArrow(rest)
	elseif cmd == "panel" then cmdPanel(rest)
	elseif cmd == "prof" then cmdProf(rest)
	elseif cmd == "prep" then FP.ClassPrep:Command(rest)
	elseif cmd == "duo" then for _, line in ipairs(FP.Party:Checklist()) do p(line) end
	elseif cmd == "status" then cmdStatus()
	elseif cmd == "apicheck" then cmdApiCheck()
	elseif cmd == "selftest" then FP.SelfTest:Run()
	elseif cmd == "record" then
		local v = rest:lower()
		local full = v:match("^dataset%s*(%a*)$")
		local known = true
		if full == "on" then FP.settings.recordDataset = true; FP.settings.record = true
		elseif full == "off" then FP.settings.recordDataset = false
		elseif full then known = full == ""
		elseif v == "on" then FP.settings.record = true elseif v == "off" then FP.settings.record = false
		elseif v == "" then FP.settings.record = not FP.settings.record
		else known = false end
		if not known then p("Usage: /hh record on|off · /hh record dataset on|off")
		else
			if full ~= "" then
				FP.recordEpoch = (FP.recordEpoch or 0) + 1
				FP:Fire("RECORDING_CHANGED")
			end
			p("recording " .. (FP.settings.record and "on" or "off") .. " · research dataset "
				.. ((FP.settings.record and FP.settings.recordDataset) and "on (the save file grows by megabytes)" or "off"))
		end
	elseif cmd == "audio" then p("Custom Hunter sounds have been removed.")
	elseif cmd == "pvp" then FP.PvP:Command(rest)
	elseif cmd == "rare" then FP.RareWatch:Command(rest)
	elseif cmd == "find" then
		if FP.Finder then FP.Finder:Command(rest) else p("Find NPCs arrives with this update: fully exit and restart the game once.") end
	elseif cmd == "hunt" then
		if FP.Hunt then FP.Hunt:Command(rest) else p("The rare hunt arrives with this update: fully exit and restart the game once.") end
	elseif cmd == "vendor" then FP.Vendor:Command(rest)
	elseif cmd == "bar" then FP.InfoBar:Command(rest)
	elseif cmd == "remind" or cmd == "reminders" then FP.InfoBar:RemindCommand(rest)
	elseif cmd == "trainer" then FP.Trainer:Command(rest)
	elseif cmd == "bars" or cmd == "barguard" then
		if FP.BarGuard then FP.BarGuard:Command(rest) else p("Action bar guard arrives with this update: fully exit and restart the game once.") end
	elseif cmd == "enemies" or cmd == "enemy" or cmd == "kos" or cmd == "ignore" then
		local W = FP.EnemyWatch
		if not W then p("Enemy watch arrives with this update: fully exit and restart the game once.")
		elseif cmd == "kos" then W:KosCommand(rest)
		elseif cmd == "ignore" then W:IgnoreCommand(rest)
		else W:Command(rest) end
	elseif cmd == "maelstrom" or cmd == "mw" or cmd == "bolt" then
		if FP.Maelstrom then FP.Maelstrom:Command(rest) else p("The instant Lightning Bolt alert arrives with this update: fully exit and restart the game once.") end
	elseif cmd == "sparkle" or cmd == "sparkles" then
		if FP.QuestSparkle then FP.QuestSparkle:Command(rest) else p("Quest item sparkles arrive with this update: fully exit and restart the game once.") end
	elseif cmd == "probe" then
		local sub = rest:lower()
		if sub == "on" then FP.settings.probe.enabled = true; p("probe on")
		elseif sub == "off" then FP.settings.probe.enabled = false; p("probe off")
		elseif sub == "now" then FP.Probe:Sample("manual"); for _, l in ipairs(FP.Probe:Status()) do p(l) end
		elseif sub == "dump" then
			for i = math.max(1, #FP.db.probe.samples - 9), #FP.db.probe.samples do
				local s = FP.db.probe.samples[i]
				p(string.format("#%d %s: %s", i, tostring(s.trig), s.sig))
			end
		else for _, l in ipairs(FP.Probe:Status()) do p(l) end end
	elseif cmd == "debug" then FP.settings.debug = not FP.settings.debug; p("debug " .. tostring(FP.settings.debug))
	elseif cmd == "export" then
		p("dataset: " .. FP.Recorder:Summary())
		p("saved on logout/reload to WTF\\Account\\<acct>\\SavedVariables\\HearthAndHustle.lua — /reload now to flush it to disk.")
	elseif cmd == "partyexport" then showExport(FP.Party:ExportString())
	elseif cmd == "partyimport" then
		local ok, name, n = FP.Party:Import(rest, "paste")
		if ok then p("imported " .. tostring(name) .. ": " .. n .. " quests; the planner now favours shared quests"); FP.Planner:Build() else p("that doesn't look like a Hearth & Hustle export string") end
	elseif cmd == "partysync" then
		local sent, why = FP.Party:Send()
		p(sent and "sent your quest state to the party" or ("party sync failed: " .. tostring(why)))
	elseif cmd == "reset" then
		local what, confirm = rest:match("^(%S+)%s*(%S*)$")
		if confirm ~= "confirm" then p("this wipes data. /hh reset data confirm   or   /hh reset char confirm"); return end
		if what == "data" then
			HearthAndHustleDB = nil
			p("dataset wiped; /reload to finish")
		elseif what == "char" then
			HearthAndHustleCharDB = nil
			p("character settings wiped; /reload to finish")
		end
	else
		p("unknown command '" .. cmd .. "'. /hh help")
	end
	FP.Hub:Refresh()
end

SLASH_HEARTHANDHUSTLE1 = "/hh"
SLASH_HEARTHANDHUSTLE2 = "/hustle"
SlashCmdList["HEARTHANDHUSTLE"] = function(msg)
	local ok, err = pcall(C.Handle, C, msg)
	if not ok then FP:ReportError("command", err) end
end

local wayTaken=false
for key,value in pairs(_G) do
 if type(key)=="string" and key:match("^SLASH_") and type(value)=="string" and value:lower()=="/way" then wayTaken=true;break end
end
if not wayTaken then SLASH_HEARTHANDHUSTLEWAY1="/way" end
SlashCmdList["HEARTHANDHUSTLEWAY"] = function(msg)
	SlashCmdList["HEARTHANDHUSTLE"]("way " .. (msg or ""))
end

function HearthAndHustle_OnAddonCompartmentClick()
	FP.Hub:Toggle()
end
