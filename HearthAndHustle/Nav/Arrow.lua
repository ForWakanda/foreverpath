-- HearthAndHustle / Nav / Arrow.lua
-- TomTom-style arrow: rotation = bearing(target) - facing(player).
local ADDON, FP = ...
local U, API = FP.Util, FP.API
local Arrow = FP:NewModule("Arrow")

local ARROW_TEXTURE = "Interface\\AddOns\\HearthAndHustle\\Media\\arrow"
local FALLBACK_TEXTURE = "Interface\\Minimap\\MinimapArrow"

local function displayedWaypoint()
	return FP.Waypoints:GetActive() or (FP.Planner and FP.Planner.waiting)
end

local function savePosition(frame)
	local s = FP.settings.arrow
	local point, _, _, x, y = frame:GetPoint(1)
	if point then s.point, s.x, s.y = point, x, y end
end

function Arrow:OnInit()
	local f = CreateFrame("Frame", "HearthAndHustleArrow", UIParent)
	self.frame = f
	f:SetSize(96, 72)
	f:SetFrameStrata("HIGH")
	f:SetMovable(true)
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(frame)
		if not FP.settings.arrow.locked then frame:StartMoving() end
	end)
	f:SetScript("OnDragStop", function(frame)
		frame:StopMovingOrSizing()
		savePosition(frame)
	end)
	f:SetScript("OnMouseUp", function(frame, button)
		if button == "RightButton" then
			if API.IsShiftDown() then FP.Waypoints:Clear() else FP.Waypoints:Next() end
		end
	end)
	f:SetScript("OnEnter", function(frame)
		local wp = displayedWaypoint()
		if not wp then return end
		GameTooltip:SetOwner(frame, "ANCHOR_BOTTOM")
		GameTooltip:AddLine(tostring(wp.title), 1, 0.82, 0)
		if wp.desc then GameTooltip:AddLine(tostring(wp.desc), 1, 1, 1, true) end
		local travel = FP.Waypoints:GetActive() == wp and FP.Travel:Describe(wp) or nil
		if travel then GameTooltip:AddLine(travel, 0.6, 0.9, 1, true) end
		GameTooltip:AddLine(API.GetMapName(wp.mapID) .. "  " .. U.FormatExactCoords(wp.x, wp.y), 0.7, 0.7, 0.7)
		GameTooltip:AddLine("Drag to move. Right-click: next waypoint. Shift-right-click: clear all.", 0.5, 0.8, 1, true)
		GameTooltip:Show()
	end)
	f:SetScript("OnLeave", function() GameTooltip:Hide() end)

	local tex = f:CreateTexture(nil, "ARTWORK")
	self.tex = tex
	tex:SetSize(44, 44)
	tex:SetPoint("TOP", f, "TOP", 0, -2)
	local ok = tex:SetTexture(ARROW_TEXTURE)
	if ok == false or (tex.GetTexture and not tex:GetTexture()) then
		tex:SetTexture(FALLBACK_TEXTURE)
		self.usingFallback = true
	end

	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	self.title = title
	title:SetPoint("TOP", tex, "BOTTOM", 0, -1)
	title:SetWidth(180)
	title:SetJustifyH("CENTER")

	local dist = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	self.dist = dist
	dist:SetPoint("TOP", title, "BOTTOM", 0, -1)

	-- Travel note: the rest of a long trip (sea crossing, known flight point).
	local leg = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	self.leg = leg
	leg:SetTextColor(0.62, 0.62, 0.62)
	leg:SetPoint("TOP", dist, "BOTTOM", 0, -1)
	leg:SetWidth(220)
	leg:SetJustifyH("CENTER")

	self:ApplySettings()
	f:Hide()
	f:SetScript("OnUpdate", function(frame, elapsed) FP.pcall("arrow-render", self.OnUpdate, self, elapsed) end)
end

function Arrow:ApplySettings()
	local s = FP.settings.arrow
	local f = self.frame
	f:ClearAllPoints()
	f:SetPoint(s.point or "CENTER", UIParent, s.point or "CENTER", s.x or 0, s.y or 180)
	f:SetScale(s.scale or 1)
end

function Arrow:ResetPosition()
	local s = FP.settings.arrow
	s.point, s.x, s.y, s.scale = "CENTER", 0, 180, 1
	self:ApplySettings()
end

function Arrow:OnEnable()
	FP:On("WAYPOINTS_CHANGED", function() self:Refresh() end)
	self:Refresh()
end

function Arrow:Refresh()
	local wp = displayedWaypoint()
	local idle = FP.settings.autoNext and not FP.Planner.paused and not API.InBattleground()
	if FP.settings.arrow.shown and (wp or idle) then
		self.frame:Show()
		if wp then FP.Pos:Acquire("arrow") else FP.Pos:Release("arrow") end
		-- Paint immediately; a shown frame must not wait for a later OnUpdate
		-- to acquire its label or recover after being hidden.
		FP.pcall("arrow-render", self.OnUpdate, self, 0.1)
	else
		self.frame:Hide()
		FP.Pos:Release("arrow")
	end
end

local elapsedAcc = 0
function Arrow:OnUpdate(elapsed)
	elapsedAcc = elapsedAcc + elapsed
	if elapsedAcc < 0.05 then return end
	elapsedAcc = 0
	local wp = displayedWaypoint()
	self.leg:SetText("")
	if not wp then
		self.tex:Hide()
		local steps = FP.Planner.steps or {}
		self.title:SetText(#steps > 0 and "Quest directions unavailable" or "Looking for available quests")
		self.dist:SetText(#steps > 0 and "Check the quest's directions in your log" or "No pickup locations reported on this map")
		return
	end
	self.tex:Show()
	if not FP.Waypoints:GetActive() and FP.Planner.waiting then
		self.title:SetText(U.Truncate(wp.title, 40))
		self.tex:SetRotation(0)
		self.tex:SetVertexColor(0.2, 1, 0.2)
		local how = type(wp.how) == "string" and wp.how or ""
		local objective = how:find("^patrol route: ") and "On its route — it walks the line on your map"
			or how:find("^roaming area: ") and "It roams here — see the outline on your map"
			or "Objective area — search nearby"
		self.dist:SetText(wp.kind == "pickup" and "Talk to the quest giver here" or (wp.kind == "turnin" and "Turn in here" or objective))
		return
	end
	local pos = FP.Pos.cache
	local d, bearing, sameContinent = FP.Pos:VectorTo(wp)
	self.title:SetText(U.Truncate(wp.title, 40))
	-- Across the sea: lead to the zeppelin or ship that crosses, not nowhere.
	local leg = (not d and sameContinent == false) and FP.Travel:Leg(wp) or nil
	if leg then
		local name = FP.Travel:LegTitle(leg)
		self.leg:SetText(FP.Travel:Hint(wp, leg) or "")
		if leg.here then
			self.dist:SetText(FP.GREEN .. "Board here: " .. name .. "|r")
			self.tex:SetRotation(0)
			self.tex:SetVertexColor(0.2, 1, 0.2)
			return
		end
		self.dist:SetText(name .. "  " .. U.FormatDistance(leg.dist))
		d, bearing = leg.dist, leg.bearing
	elseif not d then
		self.tex:SetRotation(0)
		self.tex:SetVertexColor(0.5, 0.5, 0.5)
		if sameContinent == false then
			self.dist:SetText(FP.GREY .. "other continent: " .. API.GetMapName(wp.mapID) .. "|r")
		elseif not pos.valid then
			self.dist:SetText(FP.GREY .. "no position (instance?)|r")
		else
			self.dist:SetText(FP.GREY .. "?|r")
		end
		return
	end
	local facing = pos.facing
	if not leg then
		local text = U.FormatDistance(d)
		if pos.speed and pos.speed > 1 and d > 20 then
			text = text .. FP.GREY .. "  " .. U.FormatTime(d / pos.speed) .. "|r"
		end
		self.dist:SetText(text)
		-- a hunt stop says how the round stands; anything else, the rest of a long trip
		self.leg:SetText((FP.Hunt and FP.Hunt:ArrowLine(wp)) or FP.Travel:Hint(wp) or "")
	end
	if facing then
		local rel = U.NormalizeAngle(bearing - facing)
		if FP.settings.arrow.flip then rel = -rel end
		self.tex:SetRotation(rel)
		-- green when on target, red when facing away
		local a = math.abs(rel) / math.pi
		if a < 0.12 then self.tex:SetVertexColor(0.2, 1, 0.2)
		else self.tex:SetVertexColor(1, 1 - a * 0.9, 0.2 * (1 - a)) end
	else
		self.tex:SetRotation(0)
		self.tex:SetVertexColor(0.6, 0.6, 0.6)
	end
end
