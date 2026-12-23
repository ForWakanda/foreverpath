-- HearthAndHustle / UI / TrackerPins.lua
-- A small map pin after each quest name in the game's quest tracker. A click
-- points Hearth & Hustle's arrow at that quest's next step (its nearest
-- unfinished objective, or its turn-in once it is ready) and holds it there
-- until that step is done. It changes nothing in the game: no quest is tracked
-- or super-tracked, and the tracker's own click, menu and item button are
-- untouched.
--
-- Taint: the tracker's quest item button uses a protected action, so nothing
-- here writes to Blizzard's tables or frames. One post-hook on each quest
-- module's UpdateSingle reads the block it laid out; the pin is our own frame,
-- a child of that block, placed after the last line of its title.
local ADDON, FP = ...
local U, API = FP.Util, FP.API
local T = FP:NewModule("TrackerPins")

local SIZE = 15
local ATLAS, ATLAS_ON = "Waypoint-MapPin-Untracked", "Waypoint-MapPin-Tracked"
local FALLBACK = "Interface\\AddOns\\HearthAndHustle\\Media\\pin"
local MODULES = { "QuestObjectiveTracker", "CampaignQuestObjectiveTracker" }

function T:OnInit()
	self.hooked, self.pins = {}, setmetatable({}, { __mode = "k" })
end

local function arrowQuest()
	local wp = FP.Waypoints:GetActive()
	return wp and wp.source and wp.source.type == "plan" and wp.source.questID or nil
end

local function setIcon(pin, on)
	if pin.on == on then return end
	pin.on = on
	local atlas = on and ATLAS_ON or ATLAS
	if API.AtlasExists(atlas) then pin.icon:SetAtlas(atlas, false) else pin.icon:SetTexture(FALLBACK) end
	pin.icon:SetAlpha(on and 1 or .8)
end

local function tooltip(pin)
	local q = pin.questID
	if not q then return end
	GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
	GameTooltip:AddLine("Hearth & Hustle: arrow to this quest", 1, .82, 0)
	local s = FP.Planner:StepForQuest(q)
	if s then
		local what = s.kind == "turnin" and "Turn in" or (s.text .. (s.progress and (" " .. s.progress) or ""))
		GameTooltip:AddLine(what .. (s.dist and ("  ·  " .. U.FormatDistance(s.dist)) or ""), 1, 1, 1, true)
	else
		GameTooltip:AddLine("No known place for its next step yet; a click looks again.", .8, .8, .8, true)
	end
	if arrowQuest() == q then GameTooltip:AddLine("The arrow is on this quest now.", .4, .9, 1) end
	GameTooltip:AddLine("Click: point the arrow at its next step and keep it there until that step is done. Nothing in the game is tracked or changed.", .5, .8, 1, true)
	GameTooltip:Show()
end

function T:PinFor(block)
	local pin = self.pins[block]
	if pin then return pin end
	pin = CreateFrame("Button", nil, block)
	pin:SetSize(SIZE, SIZE)
	pin:SetFrameLevel(block:GetFrameLevel() + 5)
	pin.icon = pin:CreateTexture(nil, "ARTWORK")
	pin.icon:SetAllPoints()
	local hl = pin:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, .25)
	setIcon(pin, false)
	pin:SetScript("OnClick", function(btn)
		if btn.questID then FP.Planner:GoQuest(btn.questID) end
	end)
	pin:SetScript("OnEnter", tooltip)
	pin:SetScript("OnLeave", function(btn) if GameTooltip:IsOwned(btn) then GameTooltip:Hide() end end)
	self.pins[block] = pin
	return pin
end

-- Width of text on one line, in the header's font.
function T:Measure(header, text)
	if not self.measure then
		self.measureFrame = CreateFrame("Frame", nil, UIParent)
		self.measureFrame:Hide()
		self.measure = self.measureFrame:CreateFontString(nil, "OVERLAY")
	end
	local font, size, flags = header:GetFont()
	if font then self.measure:SetFont(font, size, flags) end
	self.measure:SetText(text)
	return self.measure:GetUnboundedStringWidth() or 0
end

-- Where the title's last line ends: the game wraps at spaces, so lay the
-- words out the same way in an unseen copy of the header.
function T:LastLine(header, width)
	local text = header:GetText()
	if type(text) ~= "string" or text == "" then return nil end
	local line, lines = "", 1
	for word in text:gmatch("%S+") do
		local try = line == "" and word or (line .. " " .. word)
		if line ~= "" and self:Measure(header, try) > width then lines, line = lines + 1, word else line = try end
	end
	return self:Measure(header, line), lines
end

function T:Place(block, questID)
	local header = block.HeaderText
	if not header or not U.Finite(questID) then return end
	local pin = self:PinFor(block)
	pin.questID, pin.placed = questID, nil
	local width = header:GetWidth()
	if not U.Finite(width) or width <= 0 then
		-- not laid out yet: look again on the next frame
		FP.After(0, function() if not T.failed and block.HeaderText == header then T:Guarded(T.Place, block, questID) end end)
		pin:Hide()
		return
	end
	local last, lines = self:LastLine(header, width)
	if not last then pin:Hide(); return end
	local shown = header.GetNumLines and header:GetNumLines()
	local lineH = (header:GetStringHeight() or SIZE) / math.max(1, U.Finite(shown) and shown > 0 and shown or lines)
	-- after the last word; with no room left on that line, just past the title's right edge
	pin:ClearAllPoints()
	pin:SetPoint("TOPLEFT", header, "TOPLEFT", math.min(last + 4, width + 2), -(lines - 1) * lineH - (lineH - SIZE) / 2)
	pin.placed = true
	setIcon(pin, arrowQuest() == questID)
	pin:SetShown(FP.settings.trackerPins == true)
end

function T:Guarded(fn, ...)
	if self.failed then return end
	local ok, err = pcall(fn, self, ...)
	if not ok then self:Fail(err) end
end

-- The first error: take the pins away for this session and say so once.
function T:Fail(err)
	self.failed = true
	for _, pin in pairs(self.pins) do pin:Hide() end
	FP:ReportError("trackerpins", err)
	FP:Print("The quest tracker pins hit an error and are off until you reload. The tracker itself is unchanged.")
end

local function afterUpdate(module, quest)
	T:Guarded(function()
		local id = quest and type(quest.GetID) == "function" and quest:GetID()
		if not U.Finite(id) then return end
		local block = module:GetExistingBlock(id)
		if block then T:Place(block, id) end
	end)
end

function T:Hook()
	if type(hooksecurefunc) ~= "function" then return end
	for _, name in ipairs(MODULES) do
		local m = _G[name]
		if not self.hooked[name] and type(m) == "table" and type(m.UpdateSingle) == "function" and type(m.GetExistingBlock) == "function" then
			hooksecurefunc(m, "UpdateSingle", afterUpdate)
			self.hooked[name] = true
		end
	end
end

-- The arrow moved, or the setting changed: update the pins already placed.
function T:Refresh()
	if self.failed then return end
	local q = arrowQuest()
	for _, pin in pairs(self.pins) do
		pin:SetShown(FP.settings.trackerPins == true and pin.placed == true)
		setIcon(pin, pin.questID ~= nil and pin.questID == q)
	end
end

-- Never asks the tracker to redraw: that would write to its state. A pin
-- placed while the setting was off shows at once; others with the next update.
function T:Apply() self:Refresh() end

function T:Status()
	if self.failed then return "Quest tracker pins: off after an error until you reload." end
	local names = {}
	for _, name in ipairs(MODULES) do if self.hooked[name] then names[#names + 1] = name end end
	if #names == 0 then return "Quest tracker pins: the game's quest tracker was not found." end
	return "Quest tracker pins: " .. (FP.settings.trackerPins and "on" or "off") .. " (" .. table.concat(names, ", ") .. ")."
end

function T:OnEnable()
	self:Hook()
	FP:RegisterEvent("ADDON_LOADED", function(_, name) if name == "Blizzard_ObjectiveTracker" then T:Hook() end end)
	FP:On("WAYPOINTS_CHANGED", function() FP.Throttle("tracker-pins", .1, function() T:Refresh() end) end)
end
