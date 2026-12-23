-- HearthAndHustle / Nav / MapPins.lua
-- World map pins (Blizzard data-provider API) and a minimap pin for the
-- active waypoint and database-backed quest source locations.
local ADDON, FP = ...
local U, API = FP.Util, FP.API
local Pins = FP:NewModule("Pins")

-- Quest pins borrow an existing Blizzard level: above terrain, fog, quest blobs
-- and map highlights, below every native icon. Never add or move a level in
-- Blizzard's manager: InsertFrameLevelAbove rewrites startLevel on each native
-- level above the insertion point from addon code. Native pins read that value
-- while they are acquired, and their restricted calls are then blocked in combat
-- (ADDON_ACTION_BLOCKED Button:SetPassThroughButtons(), builds 0.18.1-0.18.2).
local QUEST_PIN_LEVELS = { "PIN_FRAME_LEVEL_DIG_SITE", "PIN_FRAME_LEVEL_DUNGEON_ENTRANCE", "PIN_FRAME_LEVEL_AREA_POI" }
local questPinLevel = QUEST_PIN_LEVELS[1]
local PIN_TEMPLATE = "HearthAndHustleMapPinTemplate"
local PIN_ATLAS = "Waypoint-MapPin-Untracked"
local PIN_ATLAS_ACTIVE = "Waypoint-MapPin-Tracked"

local function atlasExists(name)
	return API.AtlasExists(name)
end

-------------------------------------------------------------------------------
-- World map pin mixin + data provider (globals: referenced by MapPins.xml)
-------------------------------------------------------------------------------
-- Plain table at load time (the XML template names it); Blizzard's MapCanvasPinMixin
-- methods are merged in by Pins:HookWorldMap once the map system exists.
HearthAndHustleMapPinMixin = {}

-- AcquirePin asks every pin to configure passthrough. Our interactive pins
-- own both buttons; passive planner pins disable mouse input in OnAcquired.
-- Neither needs the restricted native setter, even outside combat. Override
-- only our mixins; leave Blizzard's shared pin behavior untouched.
local function checkPassthrough() end
HearthAndHustleMapPinMixin.CheckMouseButtonPassthrough=checkPassthrough

function HearthAndHustleMapPinMixin:ShouldMouseButtonBePassthrough(button)
	return self.passive == true -- only manual pins own activation/removal
end

function HearthAndHustleMapPinMixin:OnLoad()
	-- Above terrain overlays, below native quest markers and their hit targets.
	if self.UseFrameLevelType then self:UseFrameLevelType(questPinLevel) end
	if self.SetScalingLimits then self:SetScalingLimits(1, 1.0, 1.2) end
end

function HearthAndHustleMapPinMixin:OnAcquired(wp, isActive)
	self.wp = wp
	-- Planner pins are refreshed/recreated automatically. They are guidance,
	-- not removable manual waypoints: let native quest hover/clicks through.
	-- Reset on every acquisition because Blizzard pools these frames.
	self.passive = wp.source ~= nil and wp.source.type == "plan"
	self:EnableMouse(not self.passive)
	if isActive and atlasExists(PIN_ATLAS_ACTIVE) then
		self.Icon:SetAtlas(PIN_ATLAS_ACTIVE, false)
	elseif atlasExists(PIN_ATLAS) then
		self.Icon:SetAtlas(PIN_ATLAS, false)
	else
		self.Icon:SetTexture("Interface\\AddOns\\HearthAndHustle\\Media\\pin")
	end
	self.Icon:SetSize(isActive and 30 or 22, isActive and 30 or 22)
	-- A hunt stop already passed this round is dimmed. Pins are pooled: set both ways.
	self.passed = FP.Hunt ~= nil and FP.Hunt:Passed(wp)
	self.Icon:SetAlpha(self.passed and 0.45 or 1)
	if self.Icon.SetDesaturated then self.Icon:SetDesaturated(self.passed) end
	self:SetPosition(wp.x, wp.y)
end

function HearthAndHustleMapPinMixin:OnMouseEnter()
	if self.passive or not self.wp then return end
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:AddLine("Hearth & Hustle: " .. tostring(self.wp.title), 1, 0.82, 0)
	if self.wp.desc then GameTooltip:AddLine(tostring(self.wp.desc), 1, 1, 1, true) end
	local d = FP.Pos:DistanceTo(self.wp)
	GameTooltip:AddLine(U.FormatExactCoords(self.wp.x, self.wp.y) .. (d and ("  " .. U.FormatDistance(d)) or ""), 0.7, 0.7, 0.7)
	GameTooltip:AddLine("Click: set as active.  Right-click: remove.", 0.5, 0.8, 1)
	GameTooltip:Show()
end

function HearthAndHustleMapPinMixin:OnMouseLeave()
	if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
end

-- MapCanvasMixin routes OnMouseUp(button, upInside) -> OnClick(button) for us.
function HearthAndHustleMapPinMixin:OnClick(button)
	if self.passive or not self.wp then return end
	if button == "RightButton" then
		FP.Waypoints:Remove(self.wp.id)
	else
		FP.Waypoints:GoNow(self.wp.id)   -- in front of everything, the quests too
	end
end

-- Small source markers sit below Blizzard quest markers, with their own pool.
HearthAndHustleObjectivePinMixin = {CheckMouseButtonPassthrough=checkPassthrough}
function HearthAndHustleObjectivePinMixin:OnLoad()
	if self.UseFrameLevelType then self:UseFrameLevelType(questPinLevel) end
	if self.SetScalingLimits then self:SetScalingLimits(1, 1, 1.3) end
end
-- A colored border and quest number identify the quest; the inner icon
-- identifies the action. Shared locations use a white + badge, never one
-- arbitrary quest's color. All art is shipped by the client.
local objectiveIcons={Area="INV_Misc_Map_01",Npc="INV_Sword_04",Item="INV_Misc_Bag_10",Object="INV_Misc_Gear_01",
	Event="INV_Misc_Spyglass_03",Credit="INV_Gauntlets_04",Hint="INV_Misc_Book_09"}
-- The other marker style (questDots): one see-through disc in the quest's color.
local DOT_TEXTURE="Interface\\AddOns\\HearthAndHustle\\Media\\dot"
local DOT_ALPHA=.85
-- Quests often share most of their places, so white for "shared" would leave a map
-- without colors. A shared dot takes the color of one of its quests, picked by its
-- place: neighbors differ, and the same dot keeps its color. The quest in focus wins.
local function dotQuest(pin,first,ids,n)
	if n<2 or first.questID==pin.attention then return first.questID end
	local list={};for id in pairs(ids) do list[#list+1]=id end;table.sort(list)
	return list[(math.floor((pin.x or 0)*997)+math.floor((pin.y or 0)*991))%n+1]
end
function Pins:StyleObjectivePin(frame,pin,mini)
	local Q=FP.QuestObjectives
	local first=pin.entries[1] and pin.entries[1].group
	for _,entry in ipairs(pin.entries) do if entry.group.questID==pin.attention then first=entry.group;break end end
	if not first then return end
	local ids,n={},0
	for _,entry in ipairs(pin.entries) do if not ids[entry.group.questID] then ids[entry.group.questID]=true;n=n+1 end end
	local r,g,b,slot=Q:Style(first.questID)
	local dots=FP.settings.questDots==true
	if dots then r,g,b=Q:Style(dotQuest(pin,first,ids,n)) elseif n>1 then r,g,b=1,1,1 end
	local size=mini and 11 or (pin.attention and 22 or 18)
	local drawn=size
	-- A dot is drawn far smaller than the area that answers the mouse: 3 px cannot be hovered.
	if dots then size=mini and 8 or (pin.attention and 13 or 10); drawn=mini and 5 or (pin.attention and 4 or 3) end
	frame:SetSize(size,size)
	frame.Icon=frame.Icon or frame:CreateTexture(nil,"BACKGROUND")
	frame.Icon:SetDrawLayer("BACKGROUND",0)
	frame.Icon:SetTexture(dots and DOT_TEXTURE or "Interface\\Buttons\\WHITE8X8")
	frame.Icon:SetVertexColor(r,g,b);frame.Icon:SetSize(drawn,drawn)
	frame.Icon:SetAlpha(dots and DOT_ALPHA or 1) -- frames are pooled: set both ways
	if not frame.actionIcon then
		frame.actionIcon=frame:CreateTexture(nil,"ARTWORK")
		frame.actionIcon:SetPoint("CENTER")
		frame.actionGlyph=frame:CreateFontString(nil,"OVERLAY",mini and "GameFontNormalSmall" or "GameFontNormal")
		frame.actionGlyph:SetPoint("CENTER");frame.actionGlyph:SetTextColor(1,1,1)
		frame.questBadge=frame:CreateFontString(nil,"OVERLAY","GameFontNormalSmall")
		frame.questBadge:SetPoint("BOTTOMRIGHT",frame,"BOTTOMRIGHT",3,-4)
		frame.questBadge:SetTextColor(1,1,1);frame.questBadge:SetShadowColor(0,0,0,1);frame.questBadge:SetShadowOffset(1,-1)
	end
	local inset=mini and 2 or 4
	frame.actionIcon:SetDrawLayer("ARTWORK",1)
	frame.actionIcon:SetSize(size-inset,size-inset)
	local icon=objectiveIcons[first.kind]
	if icon and frame.actionIcon:SetTexture("Interface\\Icons\\"..icon) then
		frame.actionIcon:SetVertexColor(1,1,1);frame.actionGlyph:SetText("")
	else
		frame.actionIcon:SetTexture("Interface\\Buttons\\WHITE8X8")
		frame.actionIcon:SetVertexColor(.05,.05,.05)
		local glyphs={Npc="X",Item="L",Object="O",Event="E",Credit="C",Hint="?",Pickup="!",Turnin="?"}
		frame.actionGlyph:SetText(glyphs[first.kind] or "?")
	end
	frame.Icon:Show();frame.actionIcon:SetShown(not dots);frame.actionGlyph:SetShown(not dots)
	frame.questBadge:SetText(n>1 and "+" or tostring(slot))
	frame.questBadge:SetShown(not mini and not dots)
	frame.questID,frame.sharedQuests=first.questID,n
	if not mini then
		if not frame.sourceLabel then
			frame.sourceLabel=frame:CreateFontString(nil,"OVERLAY","GameFontNormalSmall")
			frame.sourceLabel:SetPoint("TOP",frame,"BOTTOM",0,-5)
			frame.sourceLabel:SetShadowColor(0,0,0,1);frame.sourceLabel:SetShadowOffset(1,-1)
		end
		frame.sourceLabel:SetText(pin.label or "");frame.sourceLabel:SetShown(pin.label~=nil)
	end
end
function HearthAndHustleObjectivePinMixin:OnAcquired(point)
	self.point = point; self:EnableMouse(true)
	Pins:StyleObjectivePin(self,point,false)
	self:SetPosition(point.x, point.y)
end
function HearthAndHustleObjectivePinMixin:ShouldMouseButtonBePassthrough(button) return button ~= "LeftButton" and button ~= "RightButton" end
function HearthAndHustleObjectivePinMixin:OnMouseEnter() if self.point then FP.QuestObjectives:Tooltip(self.point,self) end end
function HearthAndHustleObjectivePinMixin:OnMouseLeave() if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end
function HearthAndHustleObjectivePinMixin:OnClick(button)
	if not self.point or not self.point.entries[1] then return end
	if button=="RightButton" then FP.QuestObjectives:Focus(self.point.entries[1].group.questID)
	elseif button == "LeftButton" then FP.QuestObjectives:Guide(self.point) end
end

HearthAndHustleMapDataProviderMixin = {}

-------------------------------------------------------------------------------
-- Routes and roaming areas of quest targets
-------------------------------------------------------------------------------
-- Plain lines on the map canvas, under the markers. They are not pins: no
-- mouse, no restricted call, and the pin level manager is only read. Offsets
-- follow Blizzard's own pin placement (canvas size times the map fraction).
local ROUTE_LINES, ROUTE_STRIDE = 600, 150
local function lineThickness(canvas, pixels)
	local scale = canvas.GetScale and canvas:GetScale() or 1
	if not U.Finite(scale) or scale <= 0 then scale = 1 end
	return math.max(1, math.min(60, pixels / scale))
end
function Pins:DrawRoutes(map, mapID)
	local report = { routes = 0, areas = 0, lines = 0 }
	local layer = self.routeLayer
	local canvas = map.GetCanvas and map:GetCanvas()
	local shapes = {}
	if canvas and FP.settings.questWorldPins and FP.settings.worldMapPins and FP.settings.questPaths ~= false then
		shapes = FP.QuestObjectives:Routes(mapID)
	end
	if self.routeUnsupported then report.unsupported = true; return report end
	if #shapes > 0 and not layer then
		layer = CreateFrame("Frame", nil, canvas)
		if not layer.CreateLine then self.routeUnsupported, report.unsupported = true, true; layer:Hide(); return report end
		layer:SetAllPoints(canvas)
		layer:EnableMouse(false)
		local levels = map:GetPinFrameLevelsManager()
		layer:SetFrameLevel(math.max(1, levels:GetFrameLevelStart(questPinLevel) - 1))
		layer.lines = {}
		self.routeLayer = layer
	end
	if not layer then return report end
	local width, height = canvas:GetWidth(), canvas:GetHeight()
	local used = 0
	if U.Finite(width) and U.Finite(height) and width > 0 and height > 0 then
		for _, shape in ipairs(shapes) do
			local r, g, b = FP.QuestObjectives:Style(shape.questID)
			local route = shape.kind == "route"
			local points = shape.points
			local stride = math.max(1, math.ceil((#points - 1) / ROUTE_STRIDE))
			local from, drawn = points[1], false
			local i = 1
			while i < #points and used < ROUTE_LINES do
				i = math.min(#points, i + stride)
				local to = points[i]
				used = used + 1
				local line = layer.lines[used]
				if not line then
					line = layer:CreateLine(nil, "ARTWORK")
					layer.lines[used] = line
				end
				line.pixels = route and 3 or 2
				line:SetColorTexture(r, g, b, route and .95 or .8)
				line:SetThickness(lineThickness(canvas, line.pixels))
				line:SetStartPoint("TOPLEFT", canvas, from.x * width, -from.y * height)
				line:SetEndPoint("TOPLEFT", canvas, to.x * width, -to.y * height)
				line:Show()
				from, drawn = to, true
			end
			if drawn then
				if route then report.routes = report.routes + 1 else report.areas = report.areas + 1 end
				report.names = report.names or {}
				if #report.names < 8 then report.names[#report.names + 1] = shape.name .. (route and " (route)" or " (area, " .. tostring(shape.count) .. " places)") end
			end
		end
	end
	for i = used + 1, #layer.lines do layer.lines[i]:Hide() end
	layer.used = used
	report.lines = used
	layer:SetShown(used > 0)
	return report
end

-- Zooming scales the canvas; keep the lines the same width on screen.
function Pins:ScaleRoutes(map)
	local layer = self.routeLayer
	local canvas = layer and map.GetCanvas and map:GetCanvas()
	if not canvas then return end
	for i = 1, layer.used or 0 do
		local line = layer.lines[i]
		line:SetThickness(lineThickness(canvas, line.pixels or 2))
	end
end

function HearthAndHustleMapDataProviderMixin:OnCanvasScaleChanged()
	FP.pcall("worldmap-routes", Pins.ScaleRoutes, Pins, self:GetMap())
end

function HearthAndHustleMapDataProviderMixin:RemoveAllData()
	self:GetMap():RemoveAllPinsByTemplate(PIN_TEMPLATE)
	self:GetMap():RemoveAllPinsByTemplate("HearthAndHustleObjectivePinTemplate")
end

function HearthAndHustleMapDataProviderMixin:RefreshAllData(fromOnShow)
	-- Native map callbacks do not pass through our event error sink.
	FP.pcall("worldmap-refresh", self.RefreshPins, self, fromOnShow)
end

function HearthAndHustleMapDataProviderMixin:RefreshPins(fromOnShow)
	self:RemoveAllData()
	local mapID = self:GetMap():GetMapID()
	FP.pcall("worldmap-legend", Pins.UpdateLegend, Pins, self:GetMap(), mapID)
	FP.pcall("worldmap-listbutton", Pins.UpdateListButton, Pins, self:GetMap())
	local report={at=API.Now(),mapID=mapID,questPins=0,quests={}}
	local ok,drawn=pcall(Pins.DrawRoutes,Pins,self:GetMap(),mapID)
	if ok then report.paths=drawn else report.paths={failed=tostring(drawn)};FP:ReportError("worldmap-routes",drawn) end
	if FP.settings.questWorldPins and FP.settings.worldMapPins then
		for _,point in ipairs(FP.QuestObjectives:WorldPins(mapID)) do
			self:GetMap():AcquirePin("HearthAndHustleObjectivePinTemplate",point)
			report.questPins=report.questPins+1
			local seen={}
			for _,entry in ipairs(point.entries) do if not seen[entry.group.questID] then
				seen[entry.group.questID]=true;report.quests[entry.group.questID]=(report.quests[entry.group.questID] or 0)+1
			end end
		end
	end
	if FP.db.questLocations then FP.db.questLocations.world=report end
	if not FP.settings.worldMapPins then return end
	local active = FP.Waypoints:GetActive()
	for _, wp in ipairs(FP.Waypoints.list) do
		if wp.mapID == mapID then
			self:GetMap():AcquirePin(PIN_TEMPLATE, wp, active and active.id == wp.id)
		end
	end
end

-------------------------------------------------------------------------------
-- Minimap pin
-------------------------------------------------------------------------------
function Pins:OnInit()
	local m = CreateFrame("Frame", "HearthAndHustleMinimapPin", Minimap)
	self.mini = m
	m:SetSize(16, 16)
	m:SetFrameStrata("MEDIUM")
	m:SetFrameLevel((Minimap:GetFrameLevel() or 1) + 5)
	local tex = m:CreateTexture(nil, "OVERLAY")
	m.tex = tex
	tex:SetAllPoints()
	if atlasExists(PIN_ATLAS) then tex:SetAtlas(PIN_ATLAS, false) else tex:SetTexture("Interface\\AddOns\\HearthAndHustle\\Media\\pin") end
	m:EnableMouse(true)
	m:SetScript("OnEnter", function(frame)
		local wp = FP.Waypoints:GetActive()
		if not wp then return end
		GameTooltip:SetOwner(frame, "ANCHOR_LEFT")
		GameTooltip:AddLine("Hearth & Hustle: " .. tostring(wp.title), 1, 0.82, 0)
		local d = FP.Pos:DistanceTo(wp)
		if d then GameTooltip:AddLine(U.FormatDistance(d), 0.7, 0.7, 0.7) end
		GameTooltip:Show()
	end)
	m:SetScript("OnLeave", function() GameTooltip:Hide() end)
	m:Hide()
end

function Pins:OnEnable()
 FP:RegisterEvent("PLAYER_REGEN_ENABLED",function() self:OnWaypointsChanged() end)
	FP:On("POSITION", function(pos) self:UpdateMinimap(pos); self:UpdateStopMarkers(pos); self:UpdateObjectiveMinimap(pos) end)
	FP:On("QUEST_LOCATIONS_CHANGED", function()
		self.miniProjection = nil
		if FP.settings.questMinimapPins and FP.settings.minimapPin and #FP.QuestObjectives:VisibleGroups() > 0 then
			FP.Pos:Acquire("quest-objective-minimap")
		else FP.Pos:Release("quest-objective-minimap") end
		self:OnWaypointsChanged()
		self.lastObjectiveMini = nil
		self:UpdateObjectiveMinimap(FP.Pos:Refresh(true))
	end)
	FP:On("WAYPOINTS_CHANGED", function() self:OnWaypointsChanged() end)
	self:HookWorldMap()
end

function Pins:HookWorldMap()
	if self.provider then return end
	if not (WorldMapFrame and WorldMapFrame.AddDataProvider and MapCanvasDataProviderMixin and MapCanvasPinMixin) then
		FP:Debug("WorldMapFrame not ready; retrying")
		FP.After(2, function() self:HookWorldMap() end)
		return
	end
	for k, v in pairs(MapCanvasPinMixin) do
		if HearthAndHustleMapPinMixin[k] == nil then HearthAndHustleMapPinMixin[k] = v end
		if HearthAndHustleObjectivePinMixin[k] == nil then HearthAndHustleObjectivePinMixin[k] = v end
	end
	for k, v in pairs(MapCanvasDataProviderMixin) do
		if HearthAndHustleMapDataProviderMixin[k] == nil then HearthAndHustleMapDataProviderMixin[k] = v end
	end
	-- DEFAULT sits BELOW the explored-terrain and fog overlays in Forever.
	-- Read-only choice of the first registered level above the map highlights;
	-- an unregistered name reads as DEFAULT. Done before any pin is acquired.
	local levels = WorldMapFrame:GetPinFrameLevelsManager()
	local floor = levels:GetFrameLevelStart("PIN_FRAME_LEVEL_MAP_HIGHLIGHT")
	for _, name in ipairs(QUEST_PIN_LEVELS) do
		if levels:GetFrameLevelStart(name) > floor then questPinLevel = name; break end
	end
	Pins.questPinLevel = questPinLevel
	self.provider = CreateFromMixins(HearthAndHustleMapDataProviderMixin)
	local ok, err = pcall(WorldMapFrame.AddDataProvider, WorldMapFrame, self.provider)
	if not ok then
		self.provider = nil
		FP:ReportError("worldmap-provider", err)
	end
end

function Pins:OnWaypointsChanged()
	if self.provider and WorldMapFrame and WorldMapFrame:IsShown() then
		FP.pcall("worldmap-refresh", self.provider.RefreshAllData, self.provider)
	end
	if #FP.Waypoints.list == 0 then self.mini:Hide() end
	self.lastStopMarkers = nil
	self:UpdateStopMarkers(FP.Pos.cache)
end

function Pins:UpdateMinimap(pos)
	local m = self.mini
	if not FP.settings.minimapPin then m:Hide(); return end
	local wp = FP.Waypoints:GetActive()
	if not wp or not pos.valid then m:Hide(); return end
	local d, bearing = FP.Pos:VectorTo(wp)
	if not d then m:Hide(); return end
	local radiusYards = API.GetMinimapViewRadius()
	local half = (Minimap:GetWidth() or 140) / 2
	local px = d * half / radiusYards
	local rel = bearing
	if API.IsMinimapRotating() and pos.facing then rel = bearing - pos.facing end
	local edge = false
	local maxPx = half - 6
	if px > maxPx then px, edge = maxPx, true end
	local x, y = U.RadialOffset(rel, px)
	m:ClearAllPoints()
	m:SetPoint("CENTER", Minimap, "CENTER", x, y)
	m:SetAlpha(edge and 0.55 or 1)
	m:Show()
end

-- The other stops of a rare hunt (Modules/Hunt.lua): small markers for those
-- inside the minimap's range. The stop the arrow leads to is the pin above,
-- which also shows on the rim when it is farther away. A stop passed in this
-- round is dimmed.
function Pins:UpdateStopMarkers(pos)
	self.stopMarkers = self.stopMarkers or {}
	local shown = 0
	local stops = (FP.Hunt and FP.settings.minimapPin and pos and pos.valid) and FP.Hunt:MinimapStops() or {}
	if #stops > 0 then
		local now = API.Time()
		if self.lastStopMarkers and now - self.lastStopMarkers < .1 then return end
		self.lastStopMarkers = now
		local radius = API.GetMinimapViewRadius()
		local half = (Minimap:GetWidth() or 140) / 2
		local rotating = API.IsMinimapRotating()
		for _, stop in ipairs(stops) do
			local d, bearing = FP.Pos:VectorTo(stop.wp)
			if d and radius and radius > 0 and d * half / radius <= half - 6 then
				shown = shown + 1
				local frame = self.stopMarkers[shown]
				if not frame then
					frame = CreateFrame("Frame", nil, Minimap)
					frame:SetSize(12, 12); frame:SetFrameStrata("MEDIUM")
					frame:SetFrameLevel((Minimap:GetFrameLevel() or 1) + 4)
					frame.tex = frame:CreateTexture(nil, "OVERLAY"); frame.tex:SetAllPoints()
					if atlasExists(PIN_ATLAS) then frame.tex:SetAtlas(PIN_ATLAS, false) else frame.tex:SetTexture("Interface\\AddOns\\HearthAndHustle\\Media\\pin") end
					frame:EnableMouse(true)
					frame:SetScript("OnEnter", function(f)
						if not f.wp then return end
						GameTooltip:SetOwner(f, "ANCHOR_LEFT")
						GameTooltip:AddLine("Hearth & Hustle: " .. tostring(f.wp.title), 1, 0.82, 0)
						if f.wp.desc then GameTooltip:AddLine(tostring(f.wp.desc), 1, 1, 1, true) end
						local away = FP.Pos:DistanceTo(f.wp)
						if away then GameTooltip:AddLine(U.FormatDistance(away), 0.7, 0.7, 0.7) end
						GameTooltip:Show()
					end)
					frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
					self.stopMarkers[shown] = frame
				end
				frame.wp, frame.passed = stop.wp, stop.passed
				frame:SetAlpha(stop.passed and 0.4 or 1)
				if frame.tex.SetDesaturated then frame.tex:SetDesaturated(stop.passed) end
				local rel = bearing - ((rotating and pos.facing) or 0)
				local x, y = U.RadialOffset(rel, d * half / radius)
				frame:ClearAllPoints(); frame:SetPoint("CENTER", Minimap, "CENTER", x, y); frame:Show()
			end
		end
	end
	for i = shown + 1, #self.stopMarkers do self.stopMarkers[i]:Hide() end
end

-- The client can report a parent or child of the map a source is stored on
-- (the continent map inside outdoor caves, a city inside its zone). Project
-- the source once per reported map; false caches an unrelated map.
local function minimapPoint(self, p, mapID)
	if p.mapID == mapID then return p end
	self.miniProjection = self.miniProjection or {}
	local cache = self.miniProjection[mapID]
	if not cache then cache = setmetatable({}, { __mode = "k" }); self.miniProjection[mapID] = cache end
	local hit = cache[p]
	if hit == nil then
		hit = false
		local target, source = API.GetMapInfo(mapID), API.GetMapInfo(p.mapID)
		if (target and target.parentMapID == p.mapID) or (source and source.parentMapID == mapID) then
			local cont, wx, wy = FP.Pos:WorldOf(p)
			local id, x, y
			if cont and wx and wy then id, x, y = API.GetMapPosFromWorld(cont, wx, wy, mapID) end
			if id == mapID and U.ValidMapPoint(id, x, y) then hit = { x = x, y = y } end
		end
		cache[p] = hit
	end
	return hit or nil
end

-- Pool only nearby points (no clamping distant sources onto the minimap rim).
-- Map-space prefilter avoids world conversions for every distant spawn.
function Pins:UpdateObjectiveMinimap(pos)
	self.objectiveMini = self.objectiveMini or {}
	local function hideAll() for _,frame in ipairs(self.objectiveMini) do frame:Hide() end;if self.questDirection then self.questDirection:Hide() end end
	if not FP.settings.questMinimapPins or not FP.settings.minimapPin or not pos.valid then hideAll(); return end
	local now = API.Time()
	if self.lastObjectiveMini and now-self.lastObjectiveMini < .25 then return end
	self.lastObjectiveMini = now
	self:UpdateQuestDirection(pos)
	local radius, nearby, seen = API.GetMinimapViewRadius(), {}, {}
	local cellYards=radius and radius*18/((Minimap:GetWidth() or 140)/2)
	local w,h = API.GetMapWorldSize(pos.mapID)
	if not w or not h or not radius or radius <= 0 then hideAll(); return end
	for _,group in ipairs(FP.QuestObjectives:VisibleGroups()) do
		for _,p in ipairs(group.points) do
			local at=minimapPoint(self,p,pos.mapID)
			if at then
				local dx,dy=(at.x-pos.x)*w,(at.y-pos.y)*h
				if dx*dx+dy*dy <= radius*radius then
					local key=math.floor(at.x*w/cellYards)..":"..math.floor(at.y*h/cellYards)
					local pin=seen[key]
					if not pin then
						local d,bearing=FP.Pos:VectorTo(p)
						if d and d <= radius then
							-- x/y stay the source's own coordinates for the tooltip; mx/my are on the reported map.
							pin={mapID=p.mapID,x=p.x,y=p.y,mx=at.x,my=at.y,d=d,bearing=bearing,entries={}}
							seen[key],nearby[#nearby+1]=pin,pin
						end
					end
					if pin then pin.entries[#pin.entries+1]={point=p,group=group} end
				end
			end
		end
	end
	table.sort(nearby,function(a,b) return a.d < b.d end)
	local half=(Minimap:GetWidth() or 140)/2
	-- Grid cells alone can leave two icons touching across a cell boundary.
	-- Merge those into the nearest marker too, preserving every tooltip entry.
	local spaced={}
	for _,pin in ipairs(nearby) do
		local overlap
		for _,shown in ipairs(spaced) do
			local dx,dy=(pin.mx-shown.mx)*w*half/radius,(pin.my-shown.my)*h*half/radius
			if dx*dx+dy*dy < 14*14 then overlap=shown;break end
		end
		if overlap then
			for _,entry in ipairs(pin.entries) do overlap.entries[#overlap.entries+1]=entry end
		elseif #spaced<24 then spaced[#spaced+1]=pin end
	end
	nearby=spaced
	local rotating=API.IsMinimapRotating()
	for i=1,#nearby do
		local pin,frame=nearby[i],self.objectiveMini[i]
		if not frame then
			frame=CreateFrame("Button",nil,Minimap)
			frame:SetSize(10,10); frame:SetFrameStrata("MEDIUM")
			frame:SetFrameLevel((Minimap:GetFrameLevel() or 1)+3)
			frame.Icon=frame:CreateTexture(nil,"BACKGROUND");frame.Icon:SetPoint("CENTER")
			frame:RegisterForClicks("LeftButtonUp","RightButtonUp")
			frame:SetScript("OnEnter",function(f) if f.point then FP.QuestObjectives:Tooltip(f.point,f) end end)
			frame:SetScript("OnLeave",function(f) if GameTooltip:IsOwned(f) then GameTooltip:Hide() end end)
			frame:SetScript("OnClick",function(f,button)
				if f.point then
					if button=="RightButton" then FP.QuestObjectives:Focus(f.point.entries[1].group.questID)
					else FP.QuestObjectives:Guide(f.point) end
				end
			end)
			self.objectiveMini[i]=frame
		end
		frame.point=pin
		self:StyleObjectivePin(frame,pin,true)
		local rel=pin.bearing-(rotating and pos.facing or 0)
		local x,y=U.RadialOffset(rel,pin.d*half/radius)
		frame:ClearAllPoints(); frame:SetPoint("CENTER",Minimap,"CENTER",x,y); frame:Show()
	end
	for i=#nearby+1,#self.objectiveMini do self.objectiveMini[i]:Hide() end
	if FP.db.questLocations then
		local cue=self.questDirection
		FP.db.questLocations.minimap={at=API.Now(),mapID=pos.mapID,pins=#nearby,questID=FP.QuestObjectives:AttentionQuest(),
			cue=cue and cue:IsShown() or false,distance=cue and cue:IsShown() and cue.distance or nil}
	end
end

-- One labelled edge cue for the focused/tracked quest. Nearby source icons
-- still represent only locations actually inside the minimap's range.
function Pins:UpdateQuestDirection(pos)
	local frame=self.questDirection
	local function hide() if frame then frame:Hide() end end
	if not pos.valid or not FP.settings.questMinimapPins or not FP.settings.minimapPin then hide();return end
	local Q=FP.QuestObjectives
	local questID=Q:AttentionQuest()
	local radius=API.GetMinimapViewRadius()
	if not questID or not radius or radius<=0 then hide();return end
	local best,distance,bearing
	for _,g in ipairs(Q:VisibleGroups()) do if g.questID==questID and g.kind~="Hint" then
		for _,p in ipairs(g.points) do
			local at=minimapPoint(self,p,pos.mapID)
			if at then
				local d,b=FP.Pos:VectorTo(p)
				if d and (not distance or d<distance) then best,distance,bearing={group=g,point=p},d,b end
			end
		end
	end end
	if not best or distance<=radius then hide();return end
	if not frame then
		frame=CreateFrame("Button",nil,Minimap);self.questDirection=frame
		frame:SetSize(18,18);frame:SetFrameStrata("MEDIUM");frame:SetFrameLevel((Minimap:GetFrameLevel() or 1)+6)
		frame.Icon=frame:CreateTexture(nil,"ARTWORK");frame.Icon:SetAllPoints();frame.Icon:SetTexture("Interface\\AddOns\\HearthAndHustle\\Media\\arrow")
		frame.label=frame:CreateFontString(nil,"OVERLAY","GameFontNormalSmall");frame.label:SetPoint("TOP",frame,"BOTTOM",0,-1)
		frame.label:SetShadowColor(0,0,0,1);frame.label:SetShadowOffset(1,-1)
		frame:SetScript("OnEnter",function(f)
			GameTooltip:SetOwner(f,"ANCHOR_LEFT");GameTooltip:AddLine("Quest search area: "..f.entry.point.name,1,.82,0)
			GameTooltip:AddLine(f.entry.group.title.." — "..f.entry.group.text,1,1,1,true)
			GameTooltip:AddLine(U.FormatDistance(f.distance).." away, outside minimap view. Known location; search nearby.",.7,.8,1,true)
			GameTooltip:AddLine("Click: guide. Right-click: all quest locations.",.7,.8,1);GameTooltip:Show()
		end)
		frame:SetScript("OnLeave",function()GameTooltip:Hide() end)
		frame:RegisterForClicks("LeftButtonUp","RightButtonUp")
		frame:SetScript("OnClick",function(f,button)
			if button=="RightButton" then FP.QuestLocationPanel:Open(f.entry.group.questID)
			else Q:Guide({entries={f.entry}}) end
		end)
	end
	frame.entry,frame.distance=best,distance
	local rel=bearing-(API.IsMinimapRotating() and pos.facing or 0)
	local x,y=U.RadialOffset(rel,math.max(0,(Minimap:GetWidth() or 140)/2-10))
	frame.Icon:SetRotation(rel);frame.label:SetText(U.FormatDistance(distance))
	frame:ClearAllPoints();frame:SetPoint("CENTER",Minimap,"CENTER",x,y);frame:Show()
end

-- A small round button on the map, beside the game's map pin button and the
-- gathering button, dressed like them: a list. Click hides or shows the
-- Hearth & Hustle panel in the map's corner (the queue while it is on, else
-- the quest key): the "Show clickable quest legend" setting, on a click only.
function Pins:PlaceListButton(b,map)
	local pin=map.WorldMapTrackingPinButton
	local gather=rawget(_G,"HearthAndHustleGatherMapButton")
	local canvas=map.GetCanvasContainer and map:GetCanvasContainer() or map.ScrollContainer or map
	local pinShown=pin and pin.IsShown and pin:IsShown()
	local anchor=(gather and gather:IsShown() and gather:GetParent()==map and gather) or (pinShown and pin) or nil
	b:ClearAllPoints()
	if not anchor then b:SetPoint("TOPRIGHT",canvas,"TOPRIGHT",-4,-34);return end
	local px=pinShown and pin.GetCenter and pin:GetCenter()
	local cx=canvas.GetCenter and canvas:GetCenter()
	-- the buttons run along the top from the left, or down the side at the right
	if (px and cx and px>cx) or not pinShown then b:SetPoint("TOP",anchor,"BOTTOM",0,0)
	else b:SetPoint("LEFT",anchor,"RIGHT",0,0) end
end

function Pins:UpdateListButton(map)
	map=map or WorldMapFrame
	if not map then return end
	local b=self.listButton
	if not b then
		b=CreateFrame("Button","HearthAndHustleQuestMapButton",map);self.listButton=b
		b:SetSize(32,32);b:SetFrameStrata("HIGH")
		b.back=b:CreateTexture(nil,"BACKGROUND");b.back:SetSize(25,25);b.back:SetPoint("TOPLEFT",3,-4)
		b.back:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
		-- the list mark: three dots and three lines
		b.marks={}
		for i=1,3 do
			local dot=b:CreateTexture(nil,"ARTWORK");dot:SetSize(3,3);dot:SetPoint("CENTER",b,"CENTER",-6,5-(i-1)*5-1);dot:SetColorTexture(1,1,1,1)
			local line=b:CreateTexture(nil,"ARTWORK");line:SetSize(9,2);line:SetPoint("CENTER",b,"CENTER",2,5-(i-1)*5-1);line:SetColorTexture(1,1,1,1)
			b.marks[#b.marks+1]=dot;b.marks[#b.marks+1]=line
		end
		b.border=b:CreateTexture(nil,"OVERLAY");b.border:SetSize(54,54);b.border:SetPoint("TOPLEFT")
		b.border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
		b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight","ADD")
		b:RegisterForClicks("LeftButtonUp")
		b:SetScript("OnClick",function(btn)
			FP.settings.questMapLegend=(FP.settings.questMapLegend==false)
			Pins:UpdateLegend(map,map:GetMapID());Pins:UpdateListButton(map)
			if GameTooltip:IsOwned(btn) then btn:GetScript("OnEnter")(btn) end
		end)
		b:SetScript("OnEnter",function(btn)
			GameTooltip:SetOwner(btn,"ANCHOR_RIGHT")
			local on=FP.settings.questMapLegend~=false
			local queue=FP.Queue and FP.Queue:IsOn()
			GameTooltip:AddLine(queue and "Quest queue (Hearth & Hustle)" or "Quests (Hearth & Hustle)",1,.82,0)
			GameTooltip:AddLine((on and "Click: hide " or "Click: show ")..(queue and "the queue" or "the quest key").." on the world map.",1,1,1,true)
			if not queue then GameTooltip:AddLine("Turn the queue on (/hh queue) to see it here.",.7,.7,.7,true) end
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave",function(btn) if GameTooltip:IsOwned(btn) then GameTooltip:Hide() end end)
	end
	self:PlaceListButton(b,map)
	local on=FP.settings.questMapLegend~=false
	for _,t in ipairs(b.marks) do if on then t:SetVertexColor(.55,1,.25) else t:SetVertexColor(.5,.5,.5) end end
	b.on=on
	b:Show()
end

-- Compact, paged map key. Focusing/hiding changes markers only, never the route.
function Pins:UpdateLegend(map,mapID)
	local Q=FP.QuestObjectives
	if not self.legend then
		local f=CreateFrame("Frame","HearthAndHustleQuestLegend",map,"BackdropTemplate")
		self.legend=f; f:SetSize(254,266); f:SetPoint("BOTTOMLEFT",map,"BOTTOMLEFT",18,38)
		f:SetFrameLevel((map:GetFrameLevel() or 1)+40);f:EnableMouse(true)
		f:SetBackdrop({bgFile="Interface\\Tooltips\\UI-Tooltip-Background",edgeFile="Interface\\Tooltips\\UI-Tooltip-Border",tile=true,tileSize=16,edgeSize=12,insets={left=3,right=3,top=3,bottom=3}})
		f:SetBackdropColor(.025,.035,.05,.94)
		local function button(text,x,y,w,fn)
			local b=CreateFrame("Button",nil,f,"UIPanelButtonTemplate");b:SetSize(w,20);b:SetPoint("TOPLEFT",x,y);b:SetText(text);b:SetScript("OnClick",fn);return b
		end
		f.title=f:CreateFontString(nil,"OVERLAY","GameFontNormal");f.title:SetPoint("TOPLEFT",10,-10);f.title:SetText("Hearth & Hustle quests")
		f.collapse=button("-",226,-5,20,function() f.collapsed=not f.collapsed; self:UpdateLegend(map,map:GetMapID()) end)
		-- while the queue is on, its list sits here; "Queue" brings it back after "Map key"
		f.queue=button("Queue",166,-5,56,function() if FP.QueueUI then FP.QueueUI.mapKey=nil end; self:UpdateLegend(map,map:GetMapID()) end)
		f.all=button("Show all",8,-30,70,function() Q:ShowAll() end)
		f.settings=button("Settings",82,-30,70,function() FP.Hub:Open("display") end)
		f.locations=button("Locations",156,-30,80,function() FP.QuestLocationPanel:Open() end)
		f.pageLabel=f:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall");f.pageLabel:SetPoint("TOPLEFT",205,-238)
		f.rows={}
		for i=1,6 do
			local b=CreateFrame("Button",nil,f);b:SetSize(236,27);b:SetPoint("TOPLEFT",9,-55-(i-1)*28)
			b:RegisterForClicks("LeftButtonUp","RightButtonUp")
			b.text=b:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall");b.text:SetAllPoints();b.text:SetJustifyH("LEFT")
			b:SetScript("OnClick",function(row,button)
				if row.questID then if button=="RightButton" then Q:ToggleHidden(row.questID) else Q:Focus(row.questID) end end
			end)
			b:SetScript("OnEnter",function(row)
				if not row.questID then return end
				GameTooltip:SetOwner(row,"ANCHOR_RIGHT");GameTooltip:AddLine(Q:QuestLabel(row.questID,row.questTitle))
				GameTooltip:AddLine("Click: focus/unfocus. Right-click: hide/show.",1,1,1,true)
				if FP.settings.questDots then
					GameTooltip:AddLine("Dot: a place for the quest of that color. Where quests share places, their colors alternate; hover for all.",.8,.8,.8,true)
				else
					GameTooltip:AddLine("Sword: kill · Bag: loot · Gear: interact · Spyglass: event",.8,.8,.8,true)
					GameTooltip:AddLine("! Pickup · ? Turn-in · White +: shared location",.8,.8,.8,true)
				end
				GameTooltip:AddLine("Line: the route a target walks · Outline: the area it roams",.8,.8,.8,true);GameTooltip:Show()
			end)
			b:SetScript("OnLeave",function(row) if GameTooltip:IsOwned(row) then GameTooltip:Hide() end end)
			f.rows[i]=b
		end
		f.prev=button("<",8,-226,25,function() f.page=math.max(1,(f.page or 1)-1);self:UpdateLegend(map,map:GetMapID()) end)
		f.next=button(">",38,-226,25,function() f.page=(f.page or 1)+1;self:UpdateLegend(map,map:GetMapID()) end)
		f.hint=f:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall");f.hint:SetPoint("TOPLEFT",72,-230);f.hint:SetWidth(174);f.hint:SetJustifyH("LEFT");f.hint:SetText("Click quest: focus\nRight-click: hide/show")
	end
	local f=self.legend
	local panel=FP.settings.questMapLegend~=false
	local QU=FP.QueueUI
	if QU and QU:MapCorner(map,mapID,panel) then f:Hide();return end
	if not FP.settings.worldMapPins or not FP.settings.questWorldPins or not panel then f:Hide();return end
	f.queue:SetShown(QU and FP.Queue and FP.Queue:IsOn() and QU.mapKey and true or false)
	local rows=Q:Legend(mapID)
	if f.mapID~=mapID then f.page=1;f.mapID=mapID end
	local pages=math.max(1,math.ceil(#rows/6));f.page=math.min(f.page or 1,pages)
	f.collapse:SetText(f.collapsed and "+" or "-");f:SetHeight(f.collapsed and 28 or 260)
	for _,control in ipairs({f.all,f.settings,f.locations,f.prev,f.next,f.hint,f.pageLabel}) do control:SetShown(not f.collapsed) end
	f.pageLabel:SetText(f.page.." / "..pages)
	for i,b in ipairs(f.rows) do
		local row=rows[(f.page-1)*6+i]
		b.questID,b.questTitle=row and row.questID,row and row.title
		if row then
			local hidden=(FP.cdb.questMapHidden or {})[row.questID]
			local state=hidden and "Hidden" or (Q.focusedQuest==row.questID and "Focused" or (row.markers>0 and (row.markers.." markers") or "Locations unavailable here"))
			b.text:SetText(Q:QuestLabel(row.questID,U.Truncate(row.title,31)).."\n"..FP.GREY..state.."|r")
		elseif i==1 then b.text:SetText("No quest markers on this map.") end
		b:SetShown(not f.collapsed and (row~=nil or i==1))
	end
	f:Show()
end
