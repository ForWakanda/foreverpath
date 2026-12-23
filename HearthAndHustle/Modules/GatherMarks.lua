-- HearthAndHustle / Modules / GatherMarks.lua
-- Draws the places GatherMate2 shows as small marks (world map) and hollow
-- rings (minimap) instead of its icons. GatherMate2 stays the engine: its data,
-- filters, recording, tooltips and right-click delete are untouched, and none of
-- its code or data is copied here.
--
-- How it fails: this module only adds one texture of its own to each GatherMate2
-- pin and hides the original. It checks the parts it needs first; a missing part
-- means it does nothing, and an error while drawing puts the original icons back
-- for the session and says so once. The only GatherMate2 settings it writes are
-- showWorldMap and showMinimap, on the player's click, the way GatherMate2's own
-- key bindings do.
--
-- An addon cannot read the game's yellow tracking marker, so nothing here can
-- say that a herb or vein is up. The ring only stops covering that marker.
local ADDON, FP = ...
local U, API = FP.Util, FP.API
local G = FP:NewModule("GatherMarks")

local MEDIA = "Interface\\AddOns\\HearthAndHustle\\Media\\gather-"
local WORLD_TEMPLATE = "GatherMate2WorldMapPinTemplate"
local WORLD_SIZE, RING_SIZE, MERGE_PIXELS = 7, 16, 6
local KEY_ROWS = 20 -- kinds named in the map button's tooltip

-- Yellow and gold are left out: on the minimap yellow is the game's own marker,
-- and on the world map they melt into the parchment. Chosen to stay apart both on
-- a normal screen and on one brightened by the game's Gamma setting (seen at 2.8).
local COLORS = {
	white = { 1, 1, 1 }, black = { 0, 0, 0 }, orange = { 1, .24, 0 }, pink = { 1, 0, 1 }, lime = { 0, 1, 0 },
	blue = { 0, .16, 1 }, green = { 0, .59, .16 }, maroon = { .35, 0, 0 }, indigo = { 0, 0, .35 },
	rose = { 1, .16, .59 }, cyan = { 0, .59, .82 },
}
-- Chosen from the zones each kind is recorded in (GatherMate2_Data v43): no two
-- herbs and no two ores of one zone share a color; a herb and an ore seldom do.
local KINDS = {
	["Herb Gathering"] = { shape = "diamond", order = 1, colors = {
		[401] = "white", [402] = "cyan", [403] = "green", [404] = "pink", [405] = "lime", [407] = "blue", [408] = "rose",
		[409] = "indigo", [410] = "black", [411] = "maroon", [412] = "orange", [413] = "pink", [414] = "cyan", [415] = "green",
		[416] = "white", [417] = "orange", [418] = "black", [420] = "green", [421] = "maroon", [422] = "black", [423] = "white",
		[424] = "cyan", [425] = "indigo", [426] = "white", [427] = "orange", [428] = "blue", [429] = "white", [431] = "pink",
		[4401] = "indigo" } },
	-- An outlined lump of ore, hollow so the map shows through; it needs a little
	-- more room than a filled mark to read as one. Ooze covered veins (207,
	-- 209-213) wear the color of their ore.
	["Mining"] = { shape = "ore", size = 10, order = 2, colors = {
		[201] = "orange", [202] = "black", [203] = "white", [204] = "blue", [209] = "blue", [205] = "pink", [210] = "pink",
		[206] = "lime", [207] = "lime", [208] = "blue", [211] = "blue", [214] = "black", [213] = "black", [215] = "cyan",
		[212] = "cyan", [4201] = "green", [217] = "maroon", [218] = "blue", [219] = "cyan", [220] = "rose" } },
	["Treasure"] = { shape = "cross", order = 3, default = "pink" },
	["Fishing"] = { shape = "cross", order = 4, default = "cyan" },
}
G.colors = COLORS
local OTHER = { shape = "cross", order = 5, default = "rose" }

local marked = setmetatable({}, { __mode = "k" }) -- every GatherMate2 pin that carries our texture
local mini = setmetatable({}, { __mode = "k" })   -- those last seen on the minimap

function G:Look(nodeType, nodeID)
	local kind = KINDS[nodeType] or OTHER
	return kind, (kind.colors and kind.colors[nodeID]) or kind.default or "white"
end

-- GatherMate2_Data stores one decimal of a map percentage; GatherMate2 records
-- two. A finer position is therefore the player's own find (one in a hundred
-- happens to land on a round number and is drawn like a database place).
function G:IsOwn(coords)
	return math.floor(coords / 1000000) % 10 ~= 0 or math.floor(coords % 1000000 / 100) % 10 ~= 0
end

-------------------------------------------------------------------------------
-- Finding GatherMate2
-------------------------------------------------------------------------------
-- Returns the addon and its display module, or nil and what is missing.
function G:Find()
	local gm = _G.GatherMate2
	if type(gm) ~= "table" or type(gm.GetModule) ~= "function" then return nil, "GatherMate2 is not loaded" end
	local ok, display = pcall(gm.GetModule, gm, "Display", true)
	if not ok or type(display) ~= "table" then return nil, "its display module is missing" end
	for _, name in ipairs({ "addMiniPin", "UpdateMiniMap", "UpdateMaps", "ConfigChanged" }) do
		if type(display[name]) ~= "function" then return nil, "its " .. name .. " function is missing" end
	end
	if type(display.WorldMapDataProvider) ~= "table" or type(display.WorldMapDataProvider.RefreshAllData) ~= "function" then
		return nil, "its world map part is missing"
	end
	if type(gm.HBD) ~= "table" or type(gm.HBD.GetPlayerWorldPosition) ~= "function" then return nil, "its position library is missing" end
	if type(gm.db) ~= "table" or type(gm.db.profile) ~= "table" then return nil, "its settings are missing" end
	return gm, display
end

function G:Active()
	return self.hooked == true and not self.failed and FP.settings.gatherMarks.enabled == true
end

-- What the Display page says about it.
function G:Status()
	if self.failed then return "Switched off for this session after an error; GatherMate2 draws its own icons. " .. self.failed end
	if not self.gm then return "Not available: " .. tostring(self.reason or "GatherMate2 is not loaded") .. "." end
	return "GatherMate2's filters still decide what is shown."
end

-------------------------------------------------------------------------------
-- One mark
-------------------------------------------------------------------------------
local function dress(pin, small)
	assert(type(pin.nodeType) == "string" and type(pin.coords) == "number" and pin.texture, "a GatherMate2 pin has an unknown shape")
	local mark = pin.hhMark
	if not mark then
		mark = pin:CreateTexture(nil, "OVERLAY")
		mark:SetPoint("CENTER")
		if mark.SetTexelSnappingBias then mark:SetTexelSnappingBias(0) end
		if mark.SetSnapToPixelGrid then mark:SetSnapToPixelGrid(false) end
		pin.hhMark = mark
	end
	marked[pin] = true
	if mark.coords ~= pin.coords or mark.nodeID ~= pin.nodeID or mark.nodeType ~= pin.nodeType or mark.small ~= small then
		mark.coords, mark.nodeID, mark.nodeType, mark.small = pin.coords, pin.nodeID, pin.nodeType, small
		local kind, color = G:Look(pin.nodeType, pin.nodeID)
		local dark = color == "black" and kind.shape ~= "cross"
		mark:SetTexture(MEDIA .. (small and "ring" or kind.shape) .. (dark and "-dark" or ""))
		local c = dark and COLORS.white or COLORS[color] -- the dark art brings its own black and a pale border
		mark:SetVertexColor(c[1], c[2], c[3])
		mark.own = G:IsOwn(pin.coords)
		mark:SetAlpha(mark.own and 1 or .8)
		mark.merged = nil
	end
	local size = small and RING_SIZE / (Minimap:GetScale() or 1) or G:Look(pin.nodeType).size or WORLD_SIZE
	if mark.size ~= size then mark.size = size; mark:SetSize(size, size) end
	pin.texture:Hide()
	mark:SetShown(not mark.merged)
	return mark
end

local function undress(pin)
	if pin.hhMark then pin.hhMark:Hide() end
	if pin.texture then pin.texture:Show() end
end

-------------------------------------------------------------------------------
-- Minimap
-------------------------------------------------------------------------------
local frameTime, playerX, playerY, viewRadius, halfWidth, halfHeight, yardsPerPixel
-- GatherMate2 slides places outside the view onto the rim. A pin that sits
-- closer to the center than its place really is was moved there.
local function onRim(pin)
	local now = GetTime()
	if now ~= frameTime then
		frameTime = now
		playerX, playerY = G.gm.HBD:GetPlayerWorldPosition()
		viewRadius, halfWidth, halfHeight = API.GetMinimapViewRadius(), (Minimap:GetWidth() or 0) / 2, (Minimap:GetHeight() or 0) / 2
		yardsPerPixel = viewRadius and halfWidth > 0 and halfHeight > 0 and viewRadius / halfWidth or nil
	end
	if not playerX or not playerY or not yardsPerPixel or not pin.x1 or not pin.y1 then return false end
	local dx, dy = playerX - pin.x1, playerY - pin.y1
	local _, _, _, x, y = pin:GetPoint()
	if not x or not y then return false end
	-- As shares of the view, so a minimap that is not square works too.
	x, y = x / halfWidth, y / halfHeight
	return math.sqrt(dx * dx + dy * dy) / viewRadius - math.sqrt(x * x + y * y) > .01
end

local function dressMini(pin)
	mini[pin] = true
	dress(pin, true)
	if onRim(pin) then pin:Hide() end
end

-- Two rings of one kind that would nearly cover each other become one; the
-- player's own find is the one that stays.
local function mergeMini()
	if not yardsPerPixel then return end
	local near = (MERGE_PIXELS * yardsPerPixel) ^ 2
	local byKind = {}
	for pin in pairs(mini) do
		if not pin.coords or pin.worldmap then mini[pin] = nil
		elseif pin:IsShown() and pin.hhMark and pin.x1 and pin.y1 then
			local list = byKind[pin.nodeID] or {}
			byKind[pin.nodeID] = list
			list[#list + 1] = pin
		end
	end
	for _, list in pairs(byKind) do
		table.sort(list, function(a, b)
			if a.hhMark.own ~= b.hhMark.own then return a.hhMark.own end
			return a.coords < b.coords
		end)
		local kept = {}
		for _, pin in ipairs(list) do
			local merged
			for _, other in ipairs(kept) do
				if (pin.x1 - other.x1) ^ 2 + (pin.y1 - other.y1) ^ 2 < near then merged = true; break end
			end
			pin.hhMark.merged = merged
			pin.hhMark:SetShown(not merged)
			if not merged then kept[#kept + 1] = pin end
		end
	end
end

-------------------------------------------------------------------------------
-- World map
-------------------------------------------------------------------------------
local function dressWorld(provider)
	local map = provider:GetMap()
	if not map then return end
	local rows, byKind = {}, {}
	if G:Active() then
		for pin in map:EnumeratePinsByTemplate(WORLD_TEMPLATE) do
			dress(pin, false)
			local id = pin.nodeType .. ":" .. tostring(pin.nodeID)
			local row = byKind[id]
			if not row then
				row = { nodeType = pin.nodeType, nodeID = pin.nodeID, title = tostring(pin.title or "?"), count = 0 }
				byKind[id] = row
				rows[#rows + 1] = row
			end
			row.count = row.count + 1
		end
	end
	table.sort(rows, function(a, b)
		local x, y = G:Look(a.nodeType).order, G:Look(b.nodeType).order
		if x ~= y then return x < y end
		if a.count ~= b.count then return a.count > b.count end
		return a.title < b.title
	end)
	G.rows = rows
	G:UpdateKey(map)
end

-- Hearth & Hustle's list button sits beside this one; it moves when this does.
local function listButton(map)
	if FP.Pins and FP.Pins.listButton then FP.pcall("worldmap-listbutton", FP.Pins.UpdateListButton, FP.Pins, map or WorldMapFrame) end
end

-- One small round button on the map, dressed like the game's own map pin button
-- and placed beside it: click shows or hides the marks, the tooltip is the key.
local function mapButtonPlace(b, map)
	local pinButton = map.WorldMapTrackingPinButton
	local canvas = map.GetCanvasContainer and map:GetCanvasContainer() or map.ScrollContainer or map
	b:ClearAllPoints()
	if pinButton and pinButton.IsShown and pinButton:IsShown() then
		local px = pinButton.GetCenter and pinButton:GetCenter()
		local cx = canvas.GetCenter and canvas:GetCenter()
		if px and cx and px > cx then b:SetPoint("TOP", pinButton, "BOTTOM", 0, 0) -- a button on the right: below it
		else b:SetPoint("LEFT", pinButton, "RIGHT", 0, 0) end
	else
		b:SetPoint("TOPRIGHT", canvas, "TOPRIGHT", -4, -34)
	end
end

local function keyIcon(nodeType, nodeID)
	local kind, color = G:Look(nodeType, nodeID)
	local dark = color == "black" and kind.shape ~= "cross"
	local c = dark and COLORS.white or COLORS[color]
	return string.format("|T%s%s%s:12:12:0:0:32:32:0:32:0:32:%d:%d:%d|t", MEDIA, kind.shape, dark and "-dark" or "",
		math.floor(c[1] * 255 + .5), math.floor(c[2] * 255 + .5), math.floor(c[3] * 255 + .5))
end

function G:KeyLines()
	local lines, rows = {}, self.rows or {}
	for i = 1, math.min(#rows, KEY_ROWS) do
		local row = rows[i]
		lines[i] = keyIcon(row.nodeType, row.nodeID) .. " " .. U.Truncate(row.title, 28) .. "  " .. FP.GREY .. row.count .. "|r"
	end
	if #rows > KEY_ROWS then lines[#lines + 1] = FP.GREY .. "and " .. (#rows - KEY_ROWS) .. " more kinds|r" end
	return lines
end

function G:UpdateKey(map)
	map = map or WorldMapFrame
	local b = self.key
	if not self:Active() then if b then b:Hide() end; listButton(map); return end
	if not b then
		b = CreateFrame("Button", "HearthAndHustleGatherMapButton", map)
		self.key = b
		b:SetSize(32, 32)
		b:SetFrameStrata("HIGH")
		b.back = b:CreateTexture(nil, "BACKGROUND"); b.back:SetSize(25, 25); b.back:SetPoint("TOPLEFT", 3, -4)
		b.back:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
		b.icon = b:CreateTexture(nil, "ARTWORK"); b.icon:SetSize(15, 15); b.icon:SetPoint("CENTER", 0, -1)
		b.border = b:CreateTexture(nil, "OVERLAY"); b.border:SetSize(54, 54); b.border:SetPoint("TOPLEFT")
		b.border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
		b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")
		b:RegisterForClicks("LeftButtonUp")
		b:SetScript("OnClick", function() G:Toggle("showWorldMap") end)
		b:SetScript("OnEnter", function(f)
			GameTooltip:SetOwner(f, "ANCHOR_RIGHT")
			local on = G.gm.db.profile.showWorldMap == true
			GameTooltip:AddLine("Gathering (GatherMate2)", 1, .82, 0)
			GameTooltip:AddLine(on and "Click: hide on the world map." or "Click: show on the world map.", 1, 1, 1)
			if on then
				local lines = G:KeyLines()
				if #lines == 0 then GameTooltip:AddLine("Nothing on this map. GatherMate2's filters decide what appears.", .7, .7, .7, true) end
				for _, line in ipairs(lines) do GameTooltip:AddLine(line, 1, 1, 1) end
			else
				GameTooltip:AddLine("GatherMate2 keeps recording while they are hidden.", .7, .7, .7, true)
			end
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function(f) if GameTooltip:IsOwned(f) then GameTooltip:Hide() end end)
	end
	mapButtonPlace(b, map)
	local on = self.gm.db.profile.showWorldMap == true
	b.icon:SetTexture(MEDIA .. "diamond")
	local c = on and COLORS.lime or { .5, .5, .5 }
	b.icon:SetVertexColor(c[1], c[2], c[3])
	b.on = on
	b:Show()
	listButton(map)
	if GameTooltip:IsOwned(b) and b:GetScript("OnEnter") then b:GetScript("OnEnter")(b) end
end

-------------------------------------------------------------------------------
-- Show and hide
-------------------------------------------------------------------------------
-- The same two steps as GatherMate2's own key bindings.
function G:Toggle(setting)
	if (setting ~= "showWorldMap" and setting ~= "showMinimap") or not self.gm then return end
	local ok, err = pcall(function()
		local profile = self.gm.db.profile
		profile[setting] = not profile[setting]
		local config = self.gm:GetModule("Config", true)
		if config and config.UpdateConfig then config:UpdateConfig() else self.display:ConfigChanged() end
	end)
	if not ok then self:Fail(err) end
	self:RefreshControls()
end

function G:RefreshControls()
	if not self.gm then return end
	self:UpdateButton()
	if self.key then self:UpdateKey() end
end

local function placeButton(b)
	local angle = math.rad(FP.settings.gatherMarks.angle or 215)
	local r = (Minimap:GetWidth() or 140) / 2 + 6
	b:ClearAllPoints()
	b:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * r, math.sin(angle) * r)
end

function G:UpdateButton()
	local b = self.button
	if not self:Active() or FP.settings.gatherMarks.button == false then if b then b:Hide() end; return end
	if not b then
		b = CreateFrame("Button", "HearthAndHustleGatherButton", Minimap)
		self.button = b
		b:SetSize(20, 20)
		b:SetFrameStrata("MEDIUM")
		b:SetFrameLevel((Minimap:GetFrameLevel() or 1) + 8)
		b.back = b:CreateTexture(nil, "BACKGROUND"); b.back:SetAllPoints()
		b.back:SetTexture("Interface\\AddOns\\HearthAndHustle\\Media\\dot"); b.back:SetVertexColor(.06, .07, .09)
		b.icon = b:CreateTexture(nil, "ARTWORK"); b.icon:SetSize(11, 11); b.icon:SetPoint("CENTER")
		b.icon:SetTexture(MEDIA .. "diamond")
		b:RegisterForClicks("LeftButtonUp")
		b:RegisterForDrag("LeftButton")
		b:SetScript("OnClick", function() G:Toggle("showMinimap") end)
		b:SetScript("OnDragStart", function(f)
			f:SetScript("OnUpdate", function()
				local x, y = GetCursorPosition()
				local cx, cy = Minimap:GetCenter()
				local scale = Minimap:GetEffectiveScale()
				if not x or not cx or not scale or scale == 0 then return end
				FP.settings.gatherMarks.angle = math.floor(math.deg(math.atan2(y / scale - cy, x / scale - cx)) + .5)
				placeButton(f)
			end)
		end)
		b:SetScript("OnDragStop", function(f) f:SetScript("OnUpdate", nil) end)
		b:SetScript("OnEnter", function(f)
			GameTooltip:SetOwner(f, "ANCHOR_LEFT")
			GameTooltip:AddLine("Hearth & Hustle: gathering rings", 1, .82, 0)
			GameTooltip:AddLine(G.gm.db.profile.showMinimap and "Click: hide them on the minimap." or "Click: show them on the minimap.", 1, 1, 1)
			GameTooltip:AddLine("Drag: move this button. The world map has its own.", .7, .7, .7, true)
			GameTooltip:AddLine("A ring is a known place. The game's yellow marker inside it means something is there now.", .6, .8, 1, true)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function(f) if GameTooltip:IsOwned(f) then GameTooltip:Hide() end end)
	end
	placeButton(b)
	local on = self.gm.db.profile.showMinimap == true
	local c = on and COLORS.lime or { .45, .45, .45 }
	b.icon:SetVertexColor(c[1], c[2], c[3])
	b:SetAlpha(on and 1 or .75)
	b:Show()
end

-------------------------------------------------------------------------------
-- On, off, and failure
-------------------------------------------------------------------------------
function G:Restore()
	for pin in pairs(marked) do pcall(undress, pin) end
	if self.key then self.key:Hide() end
	if self.button then self.button:Hide() end
	listButton()
end

function G:Fail(err)
	if self.failed then return end
	self.failed = tostring(err)
	self:Restore()
	FP:ReportError("gathermarks", err)
	FP:Print("GatherMate2 is drawn with its own icons again for this session.")
	-- Not from inside GatherMate2's own loop: let it finish, then redraw.
	FP.After(0, function() self.display:UpdateMaps() end)
end

-- Called after the setting changed, and once after login.
function G:Apply()
	if not self.hooked or self.failed then return end
	if not self:Active() then self:Restore() end
	if not self.display.updateFrame then return end -- GatherMate2 has not started drawing yet
	local ok, err = pcall(self.display.UpdateMaps, self.display)
	if not ok then self:Fail(err); return end
	self:RefreshControls()
end

local function guarded(fn)
	return function(...)
		if not G:Active() then return end
		local ok, err = pcall(fn, ...)
		if not ok then G:Fail(err) end
	end
end

function G:OnEnable()
	if self.hooked or type(hooksecurefunc) ~= "function" then return end
	local gm, display = self:Find()
	if not gm then self.reason = display; return end
	self.gm, self.display = gm, display
	hooksecurefunc(display, "addMiniPin", guarded(function(_, pin) dressMini(pin) end))
	hooksecurefunc(display, "UpdateMiniMap", guarded(function() mergeMini() end))
	hooksecurefunc(display, "ConfigChanged", guarded(function() G:RefreshControls() end))
	hooksecurefunc(display.WorldMapDataProvider, "RefreshAllData", guarded(dressWorld))
	self.hooked = true
	FP.After(1, function() self:Apply() end)
end
