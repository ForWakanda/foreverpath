-- Optional offline check against an installed GatherMate2 (written for 1.52.8):
--   lua5.1 tests/gathermate2-integration.lua "<AddOns>/GatherMate2" ["<AddOns>/GatherMate2_Data"]
-- Loads its real Constants, core and Display files over small library stand-ins,
-- so a renamed function or pin field shows up here. Reads only; none of its code
-- or data belongs in this repo.
local root, dataRoot = assert(arg[1], "GatherMate2 path"), arg[2]
local repo = arg[0]:match("^(.*)/tests/[^/]+$") or "."
package.path = repo .. "/tests/?.lua;" .. package.path
local M = require("wowmock")
wipe = wipe or function(t) for k in pairs(t) do t[k] = nil end return t end
table.wipe, tinsert, floor, min, format = wipe, table.insert, math.floor, math.min, string.format
WOW_PROJECT_ID, WOW_PROJECT_CAMELOT = 99, 99
Minimap.IsVisible = function() return true end
Minimap.GetZoom = function() return 0 end
Minimap.GetFrameStrata = function() return "LOW" end
Minimap.GetObjectType = function() return "Minimap" end
C_CVar = C_CVar or {}; C_CVar.GetCVar = function() return "0" end; C_CVar.GetCVarBool = function() return false end
C_Minimap = C_Minimap or {}; C_Minimap.GetViewRadius = function() return 233 end; C_Minimap.GetNumTrackingTypes = function() return 0 end
C_ResearchInfo = { GetDigSitesForMap = function() return {} end }
C_Spell = C_Spell or {}; C_Spell.GetSpellName = C_Spell.GetSpellName or function() return nil end
GetLocale = GetLocale or function() return "enUS" end
GetProfessions = function() end; GetProfessionInfo = function() end
CreateFrame("Frame"); local proto = getmetatable(Minimap).__index
local frameMethods = { "SetTexCoord", "SetTexelSnappingBias", "SetSnapToPixelGrid", "SetParent" }
local create, texture = CreateFrame, M.NewFrame
M.NewFrame = function(...) local f = texture(...); for _, m in ipairs(frameMethods) do f[m] = function() end end; f.CreateTexture = function() return M.NewFrame("Texture") end; return f end
CreateFrame = M.NewFrame

-- libraries
local SIZE = 4000
local px, py = .5, .5
local HBD = { RegisterCallback = function() end, GetPlayerZone = function() return 2548 end, GetZoneSize = function() return SIZE, SIZE end,
	GetPlayerWorldPosition = function() return -px * SIZE, -py * SIZE, 1 end,
	GetZoneCoordinatesFromWorldInstance = function(_, x, y) return -x / SIZE, -y / SIZE end,
	GetWorldCoordinatesFromZone = function(_, x, y) return -x * SIZE, -y * SIZE end }
local L = setmetatable({}, { __index = function(_, k) return k end })
local messages = {}
local function events(o)
	o.RegisterEvent = function() end; o.UnregisterEvent = o.RegisterEvent
	o.RegisterMessage = function(self, name, fn) messages[name] = messages[name] or {}; table.insert(messages[name], { self, fn or name }) end
	o.SendMessage = function(_, name) for _, h in ipairs(messages[name] or {}) do h[1][h[2]](h[1], name) end end
	return o
end
local function wild(t) -- AceDB's "*" defaults
	local star = t["*"]
	for k, v in pairs(t) do if type(v) == "table" and k ~= "*" then wild(v) end end
	if star ~= nil then
		t["*"] = nil
		setmetatable(t, { __index = function(self, k) if type(star) ~= "table" then return star end local c = {}; for a, b in pairs(star) do c[a] = b end; wild(c); rawset(self, k, c); return c end })
	end
	return t
end
local modules, gm = {}, nil
local libs = {
	["AceAddon-3.0"] = { NewAddon = function() gm = events({}); gm.Print = function() end
			function gm:NewModule(name) modules[name] = events({}); return modules[name] end
			function gm:GetModule(name, quiet) return modules[name] or (not quiet and error("no module " .. name)) or nil end
			return gm end, GetAddon = function() return gm end },
	["AceLocale-3.0"] = { GetLocale = function(_, name) if name == "GatherMate2NodesVanilla" then return nil end return L end },
	["AceDB-3.0"] = { New = function(_, _, defaults) return { profile = wild(defaults.profile), global = { data_version = 99 }, RegisterCallback = function() end } end },
	["HereBeDragons-2.0"] = HBD, ["HereBeDragons-Migrate"] = {},
}
LibStub = setmetatable({}, { __call = function(_, name) return assert(libs[name], name) end })

local listed = {}
for line in io.lines(root .. "/GatherMate2.toc") do
	local file = line:gsub("\r", ""):match("^(%u%w+%.lua)$")
	if file and file ~= "Config.lua" and file ~= "Collector.lua" then listed[#listed + 1] = file end
end
assert(#listed >= 3, "GatherMate2.toc lists other files than expected")
for _, file in ipairs(listed) do assert(loadfile(root .. "/" .. file))("GatherMate2", {}) end
gm:OnInitialize()
modules.Config = { UpdateConfig = function() gm:SendMessage("GatherMate2ConfigChanged") end } -- what the real one does; its option tables need AceConfig
local profile = gm.db.profile
for k in pairs({ ["Herb Gathering"] = 1, Mining = 1, Treasure = 1 }) do profile.show[k] = "always" end
if dataRoot then
	dofile(dataRoot .. "/forever/HerbalismData.lua"); dofile(dataRoot .. "/forever/MiningData.lua")
	for zone, t in pairs(GatherMateData2HerbDB) do for c, id in pairs(t) do gm:InjectNode2(zone, c, "Herb Gathering", id) end end
	for zone, t in pairs(GatherMateData2MineDB) do for c, id in pairs(t) do gm:InjectNode2(zone, c, "Mining", id) end end
else
	gm:InjectNode2(2548, 5000500000, "Herb Gathering", 411); gm:InjectNode2(2548, 5100500000, "Mining", 203); gm:InjectNode2(2548, 5900500000, "Mining", 203)
end
gm:InjectNode2(2548, 5012501200, "Mining", 203) -- an own find: two decimals

local acquire = WorldMapFrame.AcquirePin
WorldMapFrame.AcquirePin = function(self, template, ...)
	if template ~= "GatherMate2WorldMapPinTemplate" then return acquire(self, template, ...) end
	local pin = CreateFrame("Frame", nil, self); pin.texture = pin:CreateTexture(); pin._pinTemplate = template
	for k, v in pairs(GatherMate2WorldMapPinMixin) do pin[k] = v end
	pin:OnLoad(); pin:OnAcquired(...); table.insert(self._pins, pin); return pin
end

M.mapID = 2548
local FP = {}
for line in io.lines(repo .. "/HearthAndHustle/HearthAndHustle.toc") do
	line = line:gsub("\r", "")
	if line:match("%.lua$") then assert(loadfile(repo .. "/HearthAndHustle/" .. line:gsub("\\", "/")))("HearthAndHustle", FP) end
end
M.FireEvent("ADDON_LOADED", "HearthAndHustle"); FP.settings.gatherMarks.enabled = true
M.FireEvent("PLAYER_LOGIN"); modules.Display:OnEnable(); M.RunTimers(12)
local G, D = FP.GatherMarks, modules.Display
assert(G.hooked and G:Active(), G:Status())

local function count(iter) local n = 0; for p in iter do assert(p.hhMark and p.hhMark:IsShown() and not p.texture:IsShown(), "a GatherMate2 icon is still drawn"); n = n + 1 end return n end
local function world() return WorldMapFrame:EnumeratePinsByTemplate("GatherMate2WorldMapPinTemplate") end
local started = os.clock(); D:UpdateWorldMap(); local worldTime = os.clock() - started
local expected = 0
for _, kind in ipairs(gm.db_types) do for _ in gm:GetNodesForZone(2548, kind) do expected = expected + 1 end end
assert(count(world()) == expected and expected >= 4)
started = os.clock(); M.RunTimers(1); D:UpdateMiniMap(true); local miniTime = os.clock() - started
local rings, icons, onMap = 0, 0, 0
for _, f in ipairs(M.frames) do
	if f._name and f._name:find("^GatherMatePin") and f.coords and not f.worldmap then
		onMap = onMap + 1
		local x, y = HBD.GetPlayerWorldPosition()
		local share = math.sqrt((x - f.x1) ^ 2 + (y - f.y1) ^ 2) / 233 -- GatherMate2's view ends at .9; right on that line either is fine
		assert(f:IsShown() == (share <= .9) or math.abs(share - .9) < .011, "a place in view is hidden, or one on the rim is shown: " .. share)
		if f:IsShown() and f.hhMark:IsShown() then rings = rings + 1 end
		if f:IsShown() and f.texture:IsShown() then icons = icons + 1 end
	end
end
assert(rings > 0 and icons == 0)
profile.showWorldMap = true; G:Toggle("showWorldMap"); assert(profile.showWorldMap == false and count(world()) == 0 and not G.key.on)
G:Toggle("showWorldMap"); assert(count(world()) == expected and G.key.on)
FP.settings.gatherMarks.enabled = false; G:Apply()
for p in world() do assert(p.texture:IsShown() and not (p.hhMark and p.hhMark:IsShown())) end
assert(not G.failed and #FP.db.errors == 0, tostring(G.failed or (FP.db.errors[1] and FP.db.errors[1].err)))
print(string.format("PASS GatherMate2 integration: %d world marks (%.3fs), %d rings of %d minimap pins (%.3fs), toggles, off", expected, worldTime, rings, onMap, miniTime))
