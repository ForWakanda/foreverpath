-- HearthAndHustle / UI / Queue.lua
-- The quest queue, one list per zone: a small window of its own (/hh queue)
-- and the same lists on the Quest queue page of the tools window. A list shows
-- the zone you are in unless you page to another with < and >.
-- Reordering follows the usual drag and drop of a list: drag a row from
-- anywhere on it, or drag the selection; a copy of the row follows the cursor
-- with a count when there are more, a line shows where they land, Escape
-- cancels. Rows are selected like files: a click selects one, Shift-click a
-- range, Ctrl- or Cmd-click adds or takes away one; the selection keeps its
-- list order. By the keys: Up/Down, Space, then Enter to pick up, Up/Down to
-- place, Enter to put down. Put first and Put last are shortcuts for long
-- lists. A row that must come along (a Do above its Turn in) is shown in the
-- preview and named after the move. A double-click sends the
-- arrow to that row's quest; a right-click offers another zone's list, taking
-- the quests out of the queue, and the quest's locations. Rows finished or not
-- ticked in the quest log wait folded under the list. Nothing in the game
-- changes: no quest is tracked, ticked, accepted or turned in.
local ADDON, FP = ...
local U, API = FP.Util, FP.API
local QU = FP:NewModule("QueueUI")

local ROW_H = 20
local BAR_W = 12          -- the scrollbar
local CHECK = "Interface\\Buttons\\UI-CheckBox-Check"
local GRIP = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-"
local DOUBLE = .4         -- seconds between the two clicks of a double-click
local DRAG_PX = 6         -- how far the mouse moves, held down, before it drags

local function key(row) return row.q .. row.k end

local function cursorY(frame)
	local _, y = GetCursorPosition()
	return y / frame:GetEffectiveScale()
end

local function modifiers()
	local shift = IsShiftKeyDown and IsShiftKeyDown() and true or false
	local add = (IsControlKeyDown and IsControlKeyDown()) or (IsMetaKeyDown and IsMetaKeyDown())
	return shift, add and true or false
end

-- Rows the list shows open and moves: not finished, ticked in the quest log.
local function open(row)
	local w = FP.Queue:Waiting(row, FP.Planner.deferred)
	return w ~= "done" and w ~= "unticked"
end

local function receipt(field)
	local r = FP.db.queueui
	if type(r) ~= "table" then r = {}; FP.db.queueui = r end
	r[field] = (r[field] or 0) + 1
	r.t, r.version = time and time() or nil, FP.version
end

-- Tooltips here are at least this wide, and every long line wraps, so the
-- objectives, rates and places are never cut off. The width is put back when
-- the tooltip closes (the game does not reset it).
local TIP_W = 340
local function wideTip(owner)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	if GameTooltip.SetMinimumWidth then
		if not QU.tipHooked and GameTooltip.HookScript then
			QU.tipHooked = true
			local function reset(tip) if QU.wideTip then QU.wideTip = nil; tip:SetMinimumWidth(0) end end
			GameTooltip:HookScript("OnHide", reset)
			pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipCleared", reset)
		end
		GameTooltip:SetMinimumWidth(TIP_W)
		QU.wideTip = true
	end
end

local DONE = "|TInterface\\Buttons\\UI-CheckBox-Check:14:14:0:0|t "

-- The row tooltip: the quest, its objectives and where the step is. The
-- explanations and the mouse help are kept for while Shift is held, so the
-- tooltip stays short; it redraws when Shift is pressed or let go.
local function rowTooltip(btn)
	local item = btn.item
	if not item or item.header or btn.list.drag then return end
	local help = IsShiftKeyDown and IsShiftKeyDown() and true or false
	wideTip(btn)
	QU.tipRow = btn
	local function more(text, r, g, b) if help then GameTooltip:AddLine(text, r or .8, g or .8, b or .8, true) end end
	GameTooltip:AddLine((item.row.k == "do" and "Do: " or "Turn in: ") .. FP.Queue:Label(item), 1, .82, 0, true)
	local w = item.waiting
	if w == "done" then GameTooltip:AddLine(item.row.k == "do" and "Done: ready to turn in." or "Turned in.", .5, 1, .5, true)
	elseif w == "unticked" then GameTooltip:AddLine("Not ticked in your quest log.", .9, .9, .9, true); more("The arrow passes over it. Tick it there to make it active.")
	elseif w == "later" then GameTooltip:AddLine("Not ready: objectives unfinished" .. (item.otherZone and (" (Do on the " .. item.otherZone .. " list)") or "") .. ".", .9, .9, .9, true)
	elseif w == "deferred" then GameTooltip:AddLine("Deferred (/hh skip).", 1, .82, 0, true); more("The queue passes over it until you bring it back.") end
	-- every objective, as the tracker lists them, with drop rates when QuestDropRates knows them
	local open = 0
	for _, o in ipairs(FP.Queue:Objectives(item.row.q)) do
		if o.done then GameTooltip:AddLine(DONE .. o.text, .55, .55, .55, true)
		else open = open + 1; GameTooltip:AddLine("- " .. o.text .. (o.tag and ("  " .. o.tag) or ""), 1, 1, 1, true) end
	end
	if item.otherZone and w ~= "later" then GameTooltip:AddLine((item.row.k == "do" and "Turn in" or "Do") .. " on the " .. item.otherZone .. " list.", .8, .8, .8, true) end
	local s = item.step
	if s and s.mapID then
		-- which objective the place is for, only when that is not plain
		local next = (s.kind == "objective" and open > 1) and ("Next: " .. s.text .. "  ·  ") or ""
		GameTooltip:AddLine((item.target and "Arrow: " or "") .. next .. API.GetMapName(s.mapID) .. " " .. U.FormatCoords(s.x, s.y)
			.. (s.dist and ("  ·  " .. U.FormatDistance(s.dist)) or ""), item.target and .4 or .8, item.target and .9 or .8, item.target and 1 or .8, true)
	elseif not item.done then
		GameTooltip:AddLine("No known place for this step.", .9, .5, .5, true); more("Follow the quest text.")
	end
	if item.row.guess then more("On this list by the quest log's zone heading: no place for this step is known yet.") end
	if item.target then more("Arrow: this is the first row that can be done now, so the arrow points here.", .4, .9, 1) end
	if help then
		GameTooltip:AddLine("Drag: reorder; selected rows move together.", .5, .8, 1, true)
		GameTooltip:AddLine("Shift-click: a range. Ctrl- or Cmd-click: add or take away one.", .5, .8, 1, true)
		GameTooltip:AddLine("Double-click: the arrow goes there now.", .5, .8, 1, true)
		GameTooltip:AddLine("Right-click: another zone's list, take out, locations.", .5, .8, 1, true)
	else
		GameTooltip:AddLine("Hold Shift for help.", .5, .5, .5)
	end
	GameTooltip:Show()
end

-------------------------------------------------------------------------------
-- A list
-------------------------------------------------------------------------------

-- parent: the frame it lives in; count: rows visible (more with SizeList).
-- Above the rows: the zone bar, then a small bar with the selection.
function QU:NewList(parent, x, y, width, count)
	local list = CreateFrame("Frame", nil, parent)
	list.rows, list.offset, list.sel, list.parent = {}, 0, {}, parent
	-- the zone switcher
	local bar = CreateFrame("Frame", nil, parent)
	bar:SetPoint("TOPLEFT", x, y); bar:SetSize(width, 22)
	list.zoneBar = bar
	local function button(holder, text, w, fn)
		local b = CreateFrame("Button", nil, holder, "UIPanelButtonTemplate")
		b:SetSize(w, 20); b:SetText(text); b:SetScript("OnClick", fn)
		return b
	end
	list.prevZone = button(bar, "<", 24, function() QU:PageZone(list, -1) end); list.prevZone:SetPoint("LEFT", 0, 0)
	list.nextZone = button(bar, ">", 24, function() QU:PageZone(list, 1) end); list.nextZone:SetPoint("RIGHT", 0, 0)
	list.zoneText = bar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	list.zoneText:SetPoint("LEFT", list.prevZone, "RIGHT", 6, 0); list.zoneText:SetPoint("RIGHT", list.nextZone, "LEFT", -6, 0)
	list.zoneText:SetJustifyH("CENTER")
	-- the selection bar: what is selected, and two shortcuts for long lists
	local moves = CreateFrame("Frame", nil, parent)
	moves:SetPoint("TOPLEFT", x, y - 24); moves:SetSize(width, 22)
	list.moveBar = moves
	list.first = button(moves, "Put first", 66, function() QU:MoveSelection(list, "first") end); list.first:SetPoint("LEFT", 0, 0)
	list.last = button(moves, "Put last", 64, function() QU:MoveSelection(list, "last") end); list.last:SetPoint("LEFT", list.first, "RIGHT", 3, 0)
	list.selText = moves:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	list.selText:SetPoint("LEFT", list.last, "RIGHT", 8, 0); list.selText:SetPoint("RIGHT", 0, 0); list.selText:SetJustifyH("RIGHT")
	-- the rows
	list:SetPoint("TOPLEFT", x, y - 48)
	list:EnableMouseWheel(true)
	list:SetScript("OnMouseWheel", function(frame, delta) QU:Scroll(frame, -delta * 3) end)
	local line = list:CreateTexture(nil, "OVERLAY")
	line:SetColorTexture(.37, .84, 1, .95); line:SetHeight(2); line:Hide()
	list.dropLine = line
	-- the scrollbar: a track you click to page, a thumb you drag
	local track = CreateFrame("Button", nil, list)
	track:SetPoint("TOPRIGHT", 0, 0); track:SetPoint("BOTTOMRIGHT", 0, 0); track:SetWidth(BAR_W)
	local tbg = track:CreateTexture(nil, "BACKGROUND"); tbg:SetAllPoints(); tbg:SetColorTexture(1, 1, 1, .06)
	track:SetScript("OnClick", function(frame)
		local thumbTop = list.thumb:GetTop()
		if not thumbTop then return end
		QU:Scroll(list, cursorY(frame) > thumbTop and -list.count or list.count)
	end)
	local thumb = CreateFrame("Button", nil, track)
	thumb:SetWidth(BAR_W - 2)
	local th = thumb:CreateTexture(nil, "ARTWORK"); th:SetAllPoints(); th:SetColorTexture(.37, .84, 1, .55)
	local thh = thumb:CreateTexture(nil, "HIGHLIGHT"); thh:SetAllPoints(); thh:SetColorTexture(1, 1, 1, .2)
	thumb:SetScript("OnMouseDown", function(frame) list.thumbDrag = { y = cursorY(frame), offset = list.offset }; QU:Watch(list) end)
	thumb:SetScript("OnMouseUp", function() list.thumbDrag = nil end)
	list.track, list.thumb = track, thumb
	-- the keys: a frame that listens only while the list has the keyboard
	local keys = CreateFrame("Frame", nil, list)
	keys:SetScript("OnKeyDown", function(frame, k) QU:Key(list, frame, k) end)
	keys:SetScript("OnKeyUp", function(frame)
		if frame.SetPropagateKeyboardInput and not (InCombatLockdown and InCombatLockdown()) then frame:SetPropagateKeyboardInput(true) end
	end)
	keys:SetScript("OnHide", function() QU:Unfocus(list) end)
	list.keys = keys
	self.lists = self.lists or {}
	table.insert(self.lists, list)
	self:SizeList(list, width, count)
	return list
end

-- Width and rows visible; rows are made as they are first needed.
function QU:SizeList(list, width, count)
	list.width, list.count = width, math.max(1, count)
	list:SetSize(width, list.count * ROW_H)
	list.zoneBar:SetWidth(width); list.moveBar:SetWidth(width)
	list.dropLine:SetWidth(width - BAR_W - 2)
	for i = #list.rows + 1, list.count do list.rows[i] = self:NewRow(list, i) end
	for i, row in ipairs(list.rows) do
		row:SetWidth(width - BAR_W - 2)
		if i > list.count then row:Hide() end
	end
	if list.items then self:Fill(list) end
end

local function edge(row, a, b)
	local t = row:CreateTexture(nil, "OVERLAY"); t:SetColorTexture(1, .82, 0, .9)
	t:SetPoint(a, 0, 0); t:SetPoint(b, 0, 0)
	return t
end

function QU:NewRow(list, i)
	local row = CreateFrame("Button", nil, list)
	row.list = list
	row:SetHeight(ROW_H); row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
	local bg = row:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(1, 1, 1, 0); row.bg = bg
	local hl = row:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, .08)
	row.mark = row:CreateTexture(nil, "ARTWORK"); row.mark:SetColorTexture(.37, .84, 1, 1)
	row.mark:SetPoint("TOPLEFT", 0, 0); row.mark:SetPoint("BOTTOMLEFT", 0, 0); row.mark:SetWidth(3); row.mark:Hide()
	-- the keyboard's place: a thin frame around the row
	row.ring = { edge(row, "TOPLEFT", "TOPRIGHT"), edge(row, "BOTTOMLEFT", "BOTTOMRIGHT"), edge(row, "TOPLEFT", "BOTTOMLEFT"), edge(row, "TOPRIGHT", "BOTTOMRIGHT") }
	row.ring[1]:SetHeight(1); row.ring[2]:SetHeight(1); row.ring[3]:SetWidth(1); row.ring[4]:SetWidth(1)
	for _, t in ipairs(row.ring) do t:Hide() end
	row.num = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.num:SetPoint("LEFT", 2, 0); row.num:SetWidth(22); row.num:SetJustifyH("RIGHT")
	row.check = row:CreateTexture(nil, "OVERLAY"); row.check:SetTexture(CHECK); row.check:SetSize(16, 16)
	row.check:SetPoint("LEFT", 8, 0); row.check:Hide()
	row.tag = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.tag:SetPoint("LEFT", 30, 0); row.tag:SetWidth(46); row.tag:SetJustifyH("LEFT")
	row.info = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.info:SetPoint("RIGHT", -4, 0); row.info:SetWidth(72); row.info:SetJustifyH("RIGHT")
	row.title = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.title:SetPoint("LEFT", 78, 0); row.title:SetPoint("RIGHT", row.info, "LEFT", -4, 0)
	row.title:SetJustifyH("LEFT"); row.title:SetWordWrap(false)
	row:SetScript("OnMouseDown", function(btn, mouse) QU:Press(list, btn, mouse) end)
	row:SetScript("OnMouseUp", function(btn, mouse) QU:Release(list, btn, mouse) end)
	row:SetScript("OnEnter", rowTooltip)
	row:SetScript("OnLeave", function(btn) if GameTooltip:IsOwned(btn) then GameTooltip:Hide() end end)
	return row
end

function QU:Scroll(list, delta)
	local n = #(list.display or {})
	local before = list.offset
	list.offset = math.max(0, math.min(math.max(0, n - list.count), list.offset + delta))
	if list.offset ~= before then self:Fill(list) end
end

-------------------------------------------------------------------------------
-- Selecting and moving
-------------------------------------------------------------------------------

function QU:SelectedCount(list)
	local n = 0
	for _ in pairs(list.sel) do n = n + 1 end
	return n
end

local function indexOf(list, k)
	for i, it in ipairs(list.display or {}) do if it.key == k then return i end end
end

-- Select like a file list: plain replaces, add (Ctrl/Cmd) toggles one,
-- shift takes the range from the last row chosen (adding to the selection
-- when add is held too).
function QU:Choose(list, k, shift, add)
	if shift and list.pivot and indexOf(list, list.pivot) then
		local a, b = indexOf(list, list.pivot), indexOf(list, k)
		if not add then list.sel = {} end
		for i = math.min(a, b), math.max(a, b) do
			local it = list.display[i]
			if not it.header then list.sel[it.key] = true end
		end
	elseif add then
		list.sel[k] = (not list.sel[k]) or nil
		list.pivot = k
	else
		list.sel = { [k] = true }; list.pivot = k
	end
end

-- A click on a row (the mouse went up where it went down, without a drag).
function QU:Click(list, item, mouse)
	self:Focus(list, item.key)
	if item.header then list.showRest = not list.showRest; self:Build(list); return end
	local k = item.key
	if mouse == "RightButton" then
		if not list.sel[k] then list.sel = { [k] = true }; list.pivot = k end
		self:Fill(list)
		self:ZoneMenu(list, item)
		return
	end
	local shift, add = modifiers()
	local now = API.Time()
	if not shift and not add and list.lastClick == k and now - (list.lastClickAt or 0) <= DOUBLE then
		list.lastClick = nil
		FP.Planner:GoQuest(item.row.q)
		return
	end
	list.lastClick, list.lastClickAt = k, now
	self:Choose(list, k, shift, add)
	self:Fill(list)
end

-- Move the selection; a row that had to come along (a Do above its Turn in)
-- joins the selection and is named, in the window and in chat.
function QU:MoveSelection(list, where, anchor)
	if next(list.sel) and list.shown then
		local _, carried = FP.Queue:MoveSet(list.shown, list.sel, where, anchor, open)
		self:Announce(list, carried)
	end
	self:Build(list)
	self:Reveal(list)
end

local function rowName(row)
	return (row.k == "do" and "Do: " or "Turn in: ") .. (API.GetQuestTitle(row.q) or ("Quest " .. row.q))
end

function QU:Announce(list, carried)
	if not carried or #carried == 0 then return end
	local names = {}
	for _, row in ipairs(carried) do list.sel[row.q .. row.k] = true; names[#names + 1] = rowName(row) end
	local text = table.concat(names, ", ") .. (#names == 1 and " came along" or " came along")
	list.notice, list.noticeAt = text, API.Time()
	FP:Print(text .. ": on one list a quest's Do stays above its Turn in.")
end

-- Keep the keyboard's row, else the first selected row, in sight.
function QU:Reveal(list, k)
	local want = k
	if not want then
		for _, item in ipairs(list.display or {}) do
			if not item.header and list.sel[item.key] then want = item.key; break end
		end
	end
	local i = want and indexOf(list, want)
	if not i then return end
	if i <= list.offset then list.offset = i - 1
	elseif i > list.offset + list.count then list.offset = i - list.count end
	self:Fill(list)
end

-------------------------------------------------------------------------------
-- Mouse: press, drag, release
-------------------------------------------------------------------------------

function QU:Press(list, btn, mouse)
	if mouse ~= "LeftButton" or not btn.item or list.drag then return end
	list.press = { item = btn.item, y = cursorY(list) }
	self:Watch(list)
end

function QU:Release(list, btn, mouse)
	if list.drag and not list.drag.keys then self:EndDrag(list); return end
	local press = list.press
	list.press = nil
	local item = btn.item
	if not item or list.drag then return end
	if mouse == "RightButton" or (press and press.item == item) then self:Click(list, item, mouse) end
end

-- While the mouse is held: start a drag once it has moved; follow it.
function QU:Watch(list)
	list:SetScript("OnUpdate", function(frame, elapsed) QU:Update(frame, elapsed) end)
end

function QU:Update(list, elapsed)
	local held = not IsMouseButtonDown or IsMouseButtonDown("LeftButton")
	if list.thumbDrag then
		if not held then list.thumbDrag = nil
		else
			local n = #(list.display or {})
			local span = list:GetHeight() - list.thumb:GetHeight()
			if n > list.count and span > 0 then
				local d = (list.thumbDrag.y - cursorY(list)) / span * (n - list.count)
				local target = math.floor(list.thumbDrag.offset + d + .5)
				self:Scroll(list, target - list.offset)
			end
			return
		end
	end
	if list.press and not list.drag then
		if not held then list.press = nil
		elseif math.abs(cursorY(list) - list.press.y) >= DRAG_PX then self:BeginDrag(list, list.press.item) end
	end
	if list.drag and not list.drag.keys then
		if not held then self:EndDrag(list) else self:DragUpdate(list, elapsed) end
	end
	if not list.press and not (list.drag and not list.drag.keys) and not list.thumbDrag then list:SetScript("OnUpdate", nil) end
end

-- Pick up the selection (or just this row, when it is not selected): by the
-- mouse, or by the keys (byKeys) with the drop place starting where it is.
function QU:BeginDrag(list, item, byKeys)
	list.press = nil
	if not item or item.header or not open(item.row) then return end
	if not list.sel[item.key] then list.sel = { [item.key] = true }; list.pivot = item.key end
	local n, firstAt, rows = 0, nil, {}
	for i, it in ipairs(list.display) do
		if not it.header and list.sel[it.key] and open(it.row) then
			n = n + 1; firstAt = firstAt or i; rows[#rows + 1] = it
		end
	end
	list.drag = { n = n, rows = rows, keys = byKeys or nil, slot = firstAt }
	receipt(byKeys and "keyDrags" or "drags")
	if GameTooltip:IsShown() then GameTooltip:Hide() end
	self:Listen(list)   -- Escape cancels
	self:Preview(list)
	self:DragUpdate(list, 0)
	self:Fill(list)
end

-- Insertion slot under the cursor, among the open rows: 1 = above the first,
-- #open + 1 = below the last.
function QU:SlotAt(list)
	local top = list.rows[1] and list.rows[1]:GetTop()
	if not top then return nil end
	local rel = (top - cursorY(list)) / ROW_H
	return math.max(1, math.min(list.openCount + 1, math.floor(rel + .5) + 1 + list.offset)), rel
end

-- Where a drop at a slot lands: before the first unselected open row at or
-- after it, else last.
function QU:DropPlace(list, slot)
	for i = slot, list.openCount do
		local it = list.display[i]
		if it and not list.sel[it.key] then return "before", it.key end
	end
	return "last", nil
end

function QU:DragUpdate(list, elapsed)
	local drag = list.drag
	local slot, rel
	if drag.keys then slot = drag.slot else slot, rel = self:SlotAt(list) end
	if not slot then return end
	if not drag.keys then
		-- past an edge: scroll a row at a time
		list.scrollWait = (list.scrollWait or 0) - (elapsed or 0)
		if list.scrollWait <= 0 and (rel < 0 or rel > list.count) then
			list.scrollWait = .1
			self:Scroll(list, rel < 0 and -1 or 1)
		end
	end
	if slot ~= drag.planned then
		-- what a drop here would also move
		drag.planned = slot
		local where, anchor = self:DropPlace(list, slot)
		local _, _, carried = FP.Queue:PlanMove(list.shown, list.sel, where, anchor, open)
		drag.carried = carried or {}
		self:Preview(list)
	end
	drag.slot = slot
	local visible = slot - 1 - list.offset
	if visible >= 0 and visible <= list.count then
		list.dropLine:ClearAllPoints(); list.dropLine:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -visible * ROW_H + 1)
		list.dropLine:Show()
	else list.dropLine:Hide() end
	local g = self.preview
	if g then
		g:ClearAllPoints()
		if drag.keys then
			g:SetPoint("LEFT", list, "TOPRIGHT", 8, -math.max(0, math.min(list.count, visible)) * ROW_H)
		else
			local x, y = GetCursorPosition()
			local scale = UIParent:GetEffectiveScale()
			g:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale + 16, y / scale + 6)
		end
	end
end

-- Drop where the line is. cancel: put nothing down.
function QU:EndDrag(list, cancel)
	local drag = list.drag
	list.drag = nil
	list.dropLine:Hide()
	if self.preview then self.preview:Hide() end
	if not list.focus then self:Unlisten(list) end
	if not drag then return end
	local slot = (not drag.keys and not cancel) and self:SlotAt(list) or drag.slot
	if cancel then
		receipt("cancels")
	elseif slot then
		receipt("drops")
		local where, anchor = self:DropPlace(list, slot)
		local _, carried = FP.Queue:MoveSet(list.shown, list.sel, where, anchor, open)
		self:Announce(list, carried)
	end
	self:Build(list)
	if drag.keys then self:Reveal(list, list.focus) end
end

-- The drag preview: a copy of the row picked up, a count when there are more,
-- and what will come along.
function QU:Preview(list)
	local g = self.preview
	if not g then
		g = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
		g:SetFrameStrata("TOOLTIP"); g:SetClampedToScreen(true)
		g:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 10, insets = { left = 2, right = 2, top = 2, bottom = 2 } })
		g:SetBackdropColor(.05, .12, .18, .96); g:SetBackdropBorderColor(.37, .84, 1, 1)
		g.tag = g:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); g.tag:SetPoint("TOPLEFT", 8, -5); g.tag:SetWidth(46); g.tag:SetJustifyH("LEFT")
		g.title = g:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); g.title:SetPoint("TOPLEFT", 56, -5); g.title:SetJustifyH("LEFT"); g.title:SetWordWrap(false)
		g.more = g:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"); g.more:SetPoint("TOPLEFT", 8, -20); g.more:SetJustifyH("LEFT")
		g.badge = CreateFrame("Frame", nil, g, "BackdropTemplate"); g.badge:SetSize(22, 16); g.badge:SetPoint("TOPRIGHT", 8, 8)
		g.badge:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 8, edgeSize = 8, insets = { left = 2, right = 2, top = 2, bottom = 2 } })
		g.badge:SetBackdropColor(.37, .84, 1, 1); g.badge:SetBackdropBorderColor(1, 1, 1, .9)
		g.count = g.badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); g.count:SetPoint("CENTER", 0, 0)
		g:Hide()
		self.preview = g
	end
	local drag = list.drag
	if not drag or not drag.rows[1] then g:Hide(); return end
	local first = drag.rows[1]
	local isDo = first.row.k == "do"
	g.tag:SetText(isDo and "Do" or "Turn in"); g.tag:SetTextColor(isDo and .85 or .35, isDo and .92 or 1, isDo and 1 or .45)
	g.title:SetText(FP.Queue:Label(first)); g.title:SetWidth(math.min(260, list.width - 140))
	g.badge:SetShown(drag.n > 1); g.count:SetText(tostring(drag.n))
	local extra = {}
	if drag.n > 1 then extra[#extra + 1] = "and " .. (drag.n - 1) .. " more" end
	for _, row in ipairs(drag.carried or {}) do extra[#extra + 1] = "+ " .. rowName(row) .. " comes along" end
	g.more:SetText(table.concat(extra, "\n"))
	g:SetSize(math.min(330, list.width - 70), 24 + #extra * 13)
	g:Show()
end

-------------------------------------------------------------------------------
-- Keys. The list takes the keyboard after a click on one of its rows, out of
-- combat, and gives it back on a click anywhere else, in combat, when hidden,
-- or on Escape. Even then it keeps only the keys it uses, and only while the
-- cursor is over its window or a drag by the keys is under way: everything
-- else, movement included, goes on to the game.
--   Up/Down: move the keyboard's row (Shift: extend the selection; Ctrl/Cmd:
--   move without selecting). Space: select or unselect that row.
--   Enter: pick up the selection; then Up/Down move the drop line, Enter puts
--   it down, Escape cancels. Escape during a mouse drag cancels it too.
-------------------------------------------------------------------------------

function QU:Listen(list)
	if InCombatLockdown and InCombatLockdown() then return end
	local keys = list.keys
	if keys.EnableKeyboard then keys:EnableKeyboard(true) end
	if keys.SetPropagateKeyboardInput then keys:SetPropagateKeyboardInput(true) end
	list.listening = true
end

function QU:Unlisten(list)
	if not list.listening then return end
	list.listening = nil
	if InCombatLockdown and InCombatLockdown() then return end
	local keys = list.keys
	if keys.SetPropagateKeyboardInput then keys:SetPropagateKeyboardInput(true) end
	if keys.EnableKeyboard then keys:EnableKeyboard(false) end
end

function QU:Focus(list, k)
	list.focus = k
	self:Listen(list)
end

function QU:Unfocus(list)
	if list.drag then self:EndDrag(list, true) end
	list.focus = nil
	self:Unlisten(list)
	if list.items then self:Fill(list) end
end

-- One key, while listening. Keys it does not use always go on.
function QU:Key(list, frame, k)
	local used = self:UseKey(list, k)
	if frame.SetPropagateKeyboardInput and not (InCombatLockdown and InCombatLockdown()) then
		frame:SetPropagateKeyboardInput(not used)
	end
end

local MOVE = { UP = -1, DOWN = 1 }

function QU:UseKey(list, k)
	local drag = list.drag
	if drag and not drag.keys then
		if k == "ESCAPE" then self:EndDrag(list, true); return true end
		return false
	end
	if drag then
		if MOVE[k] then
			drag.slot = math.max(1, math.min(list.openCount + 1, drag.slot + MOVE[k]))
			local visible = drag.slot - 1 - list.offset
			if visible < 0 then self:Scroll(list, visible) elseif visible > list.count then self:Scroll(list, visible - list.count) end
			self:DragUpdate(list, 0)
			return true
		end
		if k == "ENTER" then self:EndDrag(list); return true end
		if k == "ESCAPE" then self:EndDrag(list, true); return true end
		return true   -- nothing else while carrying rows
	end
	if not list.focus then return false end
	local over = not list.parent.IsMouseOver or list.parent:IsMouseOver()
	if k == "ESCAPE" then self:Unfocus(list); return false end   -- and the window closes as usual
	if not over then return false end
	local i = indexOf(list, list.focus)
	if MOVE[k] then
		if not i then i = 0 end
		local j = math.max(1, math.min(#list.display, i + MOVE[k]))
		local item = list.display[j]
		if not item then return true end
		local shift, add = modifiers()
		list.focus = item.key
		if not item.header and not add then
			if shift then self:Choose(list, item.key, true, false) else self:Choose(list, item.key, false, false) end
		end
		self:Reveal(list, item.key)
		self:Fill(list)
		return true
	end
	local item = i and list.display[i]
	if k == "SPACE" and item then
		if item.header then list.showRest = not list.showRest; self:Build(list)
		else self:Choose(list, item.key, false, true); self:Fill(list) end
		return true
	end
	if k == "ENTER" and item then
		if item.header then list.showRest = not list.showRest; self:Build(list); return true end
		self:BeginDrag(list, item, true)
		return true
	end
	return false
end

local function infoText(item)
	if item.done then return "" end
	if item.waiting == "unticked" then return FP.GREY .. "not ticked|r" end
	if item.waiting == "later" then return FP.GREY .. "later|r" end
	local s = item.step
	local parts = {}
	if item.progress then parts[#parts + 1] = item.progress end
	if s and s.dist then parts[#parts + 1] = U.FormatDistance(s.dist)
	elseif s and s.mapID then parts[#parts + 1] = FP.GREY .. "far|r"
	elseif not s then parts[#parts + 1] = FP.GREY .. "?|r" end
	return table.concat(parts, " ")
end


-------------------------------------------------------------------------------
-- What a list shows
-------------------------------------------------------------------------------

-- The rows to show: the open ones in order, numbered, then a folding header
-- over the finished and unticked ones.
function QU:Build(list)
	local zone = list.shown
	list.items = zone and FP.Queue:View(zone) or {}
	local display, rest, n = {}, {}, 0
	local present = {}
	for _, item in ipairs(list.items) do
		present[item.key] = true
		if item.done or item.waiting == "unticked" then rest[#rest + 1] = item
		else n = n + 1; item.number = n; display[#display + 1] = item end
	end
	list.openCount = n
	if #rest > 0 then
		display[#display + 1] = { header = true, key = "header", n = #rest }
		if list.showRest then for _, item in ipairs(rest) do display[#display + 1] = item end end
	end
	for k in pairs(list.sel) do if not present[k] then list.sel[k] = nil end end
	list.display = display
	self:Fill(list)
end

function QU:Fill(list)
	local display = list.display or {}
	list.offset = math.max(0, math.min(list.offset, math.max(0, #display - list.count)))
	local dragging = list.drag ~= nil
	for i, row in ipairs(list.rows) do
		local item = i <= list.count and display[i + list.offset] or nil
		row.item = item
		if not item then
			row:Hide()
		elseif item.header then
			row:Show(); row:SetAlpha(1)
			row.num:SetText(""); row.check:Hide(); row.mark:Hide(); row.tag:SetText(""); row.info:SetText("")
			row.title:SetTextColor(.6, .6, .6)
			row.title:SetText((list.showRest and "[-] " or "[+] ") .. "Finished or not ticked in your quest log (" .. item.n .. ")")
			row.bg:SetColorTexture(1, 1, 1, .04)
			local ring = list.listening and list.focus == item.key
			for _, t in ipairs(row.ring) do t:SetShown(ring) end
		else
			row:Show()
			local selected = list.sel[item.key]
			row:SetAlpha(dragging and selected and .45 or 1)
			row.num:SetText(item.number and tostring(item.number) or "")
			row.check:SetShown(item.done)
			row.mark:SetShown(item.target and true or false)
			local isDo = item.row.k == "do"
			row.tag:SetText(isDo and "Do" or "Turn in")
			if item.done or item.waiting == "unticked" then
				row.tag:SetTextColor(.55, .55, .55); row.title:SetTextColor(.55, .55, .55)
			elseif isDo then
				row.tag:SetTextColor(.85, .92, 1); row.title:SetTextColor(1, 1, 1)
			elseif item.complete then
				row.tag:SetTextColor(.35, 1, .45); row.title:SetTextColor(.75, 1, .78)
			else
				row.tag:SetTextColor(.6, .75, .6); row.title:SetTextColor(.72, .72, .72)
			end
			row.title:SetText((item.waiting == "deferred" and (FP.GREY .. "[deferred]|r ") or "") .. FP.Queue:Label(item))
			row.info:SetText(infoText(item))
			local ring = list.listening and list.focus == item.key
			for _, t in ipairs(row.ring) do t:SetShown(ring) end
			if selected then row.bg:SetColorTexture(.37, .84, 1, .30)
			elseif item.target then row.bg:SetColorTexture(.2, .55, .7, .25)
			else row.bg:SetColorTexture(1, 1, 1, 0) end
		end
	end
	-- the scrollbar
	local n = #display
	if n > list.count then
		local h = list.count * ROW_H
		local th = math.max(16, h * list.count / n)
		list.thumb:SetHeight(th)
		list.thumb:ClearAllPoints()
		list.thumb:SetPoint("TOP", list.track, "TOP", 0, -(h - th) * list.offset / (n - list.count))
		list.track:Show()
	else
		list.track:Hide()
	end
	-- the selection bar
	local count = self:SelectedCount(list)
	for _, b in ipairs({ list.first, list.last }) do
		if count > 0 then b:Enable() else b:Disable() end
	end
	if list.drag and list.drag.keys then
		list.selText:SetText("|cff5fd7ffUp/Down: move the line · Enter: put down · Esc: cancel|r")
	elseif list.notice and API.Time() - (list.noticeAt or 0) < 8 then
		list.selText:SetText("|cffffd200" .. list.notice .. "|r")
	elseif count > 0 then
		list.selText:SetText(count == 1 and "1 selected" or (count .. " selected"))
	else
		list.selText:SetText(FP.GREY .. "click a row to select|r")
	end
	if list.caption then
		list.caption:SetText(n == 0 and "" or (n > list.count and ("rows " .. (list.offset + 1) .. "–" .. math.min(n, list.offset + list.count) .. " of " .. n) or "")
			.. FP.GREY .. (n > 0 and "   Drag to reorder · Shift/Cmd-click: more · Enter: move by keys · double-click: arrow" or "") .. "|r")
	end
end

-- A list follows the zone you are in until you page to another one; coming
-- back to yours makes it follow again.
function QU:ListZone(list)
	local here = FP.Queue:CurrentZone()
	if list.zone == here then list.zone = nil end
	return list.zone or here or "?", here
end

function QU:PageZone(list, delta)
	local zones = FP.Queue:Zones()
	if #zones == 0 then return end
	local current, at = self:ListZone(list), 1
	for i, z in ipairs(zones) do if z == current then at = i end end
	list.zone = zones[(at - 1 + delta) % #zones + 1]
	list.offset = 0
	self:RefreshList(list)
	if self.frame and self.frame:IsShown() then self.summary:SetText(FP.Queue:Summary(self:ListZone(self.list))) end
end



function QU:RefreshList(list)
	local zone, here = self:ListZone(list)
	if list.shown ~= zone then list.offset = 0; self:Unfocus(list) end   -- the selection is pruned by Build
	list.shown = zone
	self:Build(list)
	local n = FP.Queue:Open(zone)
	list.zoneText:SetText(zone .. (zone == here and (FP.GREY .. " · you are here|r") or "") .. FP.GREY .. "  ·  " .. n .. " to do|r")
	if #FP.Queue:Zones() > 1 then list.prevZone:Enable(); list.nextZone:Enable() else list.prevZone:Disable(); list.nextZone:Disable() end
end

-- The selected rows, in list order.
function QU:Selection(list)
	local out = {}
	for _, item in ipairs(list.items or {}) do if list.sel[item.key] then out[#out + 1] = item end end
	return out
end

-- Right-click: put the selection on another zone's list, take its quests out
-- of the queue, or open a quest's locations. The zones offered: the one you
-- are in, the one where the step happens, those with a list, and the headings
-- of your quest log.
function QU:ZoneMenu(list, item)
	local picked = self:Selection(list)
	if #picked == 0 then picked = { item } end
	local zones, seen = {}, {}
	local function offer(z) if z and z ~= "?" and not seen[z] then seen[z] = true; zones[#zones + 1] = z end end
	offer(FP.Queue:CurrentZone())
	offer((FP.Queue:ZoneOf(item.row.q, item.row.k)))
	for _, z in ipairs(FP.Queue:Zones()) do offer(z) end
	for _, info in ipairs(API.GetQuestLog()) do offer(info.header) end
	local rows = #picked == 1 and "" or (#picked .. " rows ")
	local entries = {}
	for _, z in ipairs(zones) do
		if z ~= list.shown then
			entries[#entries + 1] = { "Move " .. rows .. "to the " .. z .. " list", function()
				for _, it in ipairs(picked) do
					local at = FP.Queue:Index(it.row.q, it.row.k)
					if at then FP.Queue:SetZone(at, z) end
				end
				list.sel = {}
			end }
		end
	end
	local quests, names = {}, {}
	for _, it in ipairs(picked) do if not quests[it.row.q] then quests[it.row.q] = true; names[#names + 1] = it.title end end
	entries[#entries + 1] = { #names == 1 and "Take this quest out of the queue" or ("Take " .. #names .. " quests out of the queue"), function()
		for q in pairs(quests) do FP.Queue:Remove(q) end
		list.sel = {}
		FP:Print("Taken out of the queue (still in your quest log): " .. table.concat(names, ", "))
	end }
	if #picked == 1 then entries[#entries + 1] = { "Quest locations", function() FP.QuestLocationPanel:Open(item.row.q) end } end
	self:ShowMenu(#picked == 1 and ((item.row.k == "do" and "Do: " or "Turn in: ") .. U.Truncate(FP.Queue:Label(item), 34)) or (#picked .. " rows selected"), entries)
end

-- A small menu at the cursor: a title and one button per entry, then Close.
function QU:ShowMenu(title, entries)
	local m = self.menu
	if not m then
		m = CreateFrame("Frame", "HearthAndHustleQueueMenu", UIParent, "BackdropTemplate")
		m:SetFrameStrata("DIALOG"); m:SetClampedToScreen(true); m:EnableMouse(true)
		m:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
		m:SetBackdropColor(.035, .045, .065, .97); m:SetBackdropBorderColor(.22, .48, .60, .9)
		m.title = m:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"); m.title:SetPoint("TOPLEFT", 10, -8)
		m.buttons = {}
		if UISpecialFrames then table.insert(UISpecialFrames, "HearthAndHustleQueueMenu") end
		self.menu = m
	end
	entries[#entries + 1] = { "Close", function() end }
	m.title:SetText(title)
	for i, e in ipairs(entries) do
		local b = m.buttons[i]
		if not b then
			b = CreateFrame("Button", nil, m, "UIPanelButtonTemplate")
			b:SetSize(256, 20); b:SetPoint("TOPLEFT", 10, -8 - i * 22)
			m.buttons[i] = b
		end
		b:SetText(e[1]); b:SetScript("OnClick", function() m:Hide(); e[2]() end); b:Show()
	end
	for i = #entries + 1, #m.buttons do m.buttons[i]:Hide() end
	m.entries = entries
	m:SetSize(276, 16 + (#entries + 1) * 22)
	local x, y = GetCursorPosition()
	local scale = UIParent:GetEffectiveScale()
	m:ClearAllPoints(); m:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale + 4, y / scale)
	m:Show()
end

-------------------------------------------------------------------------------
-- The window
-------------------------------------------------------------------------------
-------------------------------------------------------------------------------
-- The arrow's order, at the top of the window: the quests as one row and each
-- saved place (Find, a map click, /hh way, a rare hunt) as another, in the
-- order the arrow takes them (Waypoints:Order). Drag a row to reorder;
-- double-click: the arrow goes there now; right-click: a menu.
-------------------------------------------------------------------------------
local ORDER_H, ORDER_MAX, ORDER_HEAD = 18, 4, 16

function QU:NewOrder(parent, x, y, width)
	local o = CreateFrame("Frame", nil, parent)
	o:SetPoint("TOPLEFT", x, y); o:SetSize(width, ORDER_HEAD + ORDER_H)
	o.rows, o.offset, o.width = {}, 0, width
	o.head = o:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	o.head:SetPoint("TOPLEFT", 4, 0); o.head:SetText("Arrow order")
	o.hint = o:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	o.hint:SetPoint("TOPRIGHT", -2, 0); o.hint:SetJustifyH("RIGHT")
	o.hint:SetText("drag to reorder · double-click: go now · right-click: more")
	local line = o:CreateTexture(nil, "OVERLAY")
	line:SetColorTexture(.37, .84, 1, .95); line:SetHeight(2); line:Hide()
	o.dropLine = line
	o:EnableMouseWheel(true)
	o:SetScript("OnMouseWheel", function(frame, delta)
		local n = #(frame.entries or {})
		frame.offset = math.max(0, math.min(n - ORDER_MAX, frame.offset - delta))
		QU:FillOrder(frame)
	end)
	return o
end

function QU:OrderRow(o, i)
	local row = CreateFrame("Button", nil, o)
	row:SetHeight(ORDER_H)
	row:SetPoint("TOPLEFT", 0, -(ORDER_HEAD + (i - 1) * ORDER_H))
	row:SetPoint("RIGHT", o, "RIGHT", 0, 0)
	row.bg = row:CreateTexture(nil, "BACKGROUND"); row.bg:SetAllPoints()
	row.hl = row:CreateTexture(nil, "HIGHLIGHT"); row.hl:SetAllPoints(); row.hl:SetColorTexture(1, 1, 1, .08)
	row.mark = row:CreateTexture(nil, "ARTWORK"); row.mark:SetWidth(3); row.mark:SetPoint("TOPLEFT"); row.mark:SetPoint("BOTTOMLEFT")
	row.mark:SetColorTexture(.37, .84, 1, 1)
	row.num = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); row.num:SetPoint("LEFT", 8, 0); row.num:SetWidth(16)
	row.detail = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall"); row.detail:SetPoint("RIGHT", -4, 0); row.detail:SetJustifyH("RIGHT")
	row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); row.text:SetPoint("LEFT", 26, 0)
	row.text:SetPoint("RIGHT", row.detail, "LEFT", -6, 0); row.text:SetJustifyH("LEFT")
	if row.text.SetWordWrap then row.text:SetWordWrap(false) end
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row:SetScript("OnMouseDown", function(btn, button)
		if button ~= "LeftButton" or not btn.entry then return end
		o.press = { entry = btn.entry, y = cursorY(o) }
		o:SetScript("OnUpdate", function() QU:OrderUpdate(o) end)
	end)
	row:SetScript("OnMouseUp", function(btn, button)
		if button == "RightButton" then if btn.entry then QU:OrderMenu(o, btn.entry) end; return end
		QU:OrderRelease(o, btn)
	end)
	row:SetScript("OnEnter", function(btn)
		local e = btn.entry
		if not e or o.drag then return end
		GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
		GameTooltip:AddLine(QU:OrderLabel(e), 1, .82, 0, true)
		local d = btn.detail:GetText()
		if d and d ~= "" then GameTooltip:AddLine(d, .8, .8, .8, true) end
		if e.active then GameTooltip:AddLine("The arrow points here now.", .4, .9, 1, true)
		elseif e.paused then GameTooltip:AddLine("Paused (Resume guidance): the arrow skips it until you drag it or double-click it.", .8, .8, .8, true)
		elseif e.behind then GameTooltip:AddLine("Behind the quests: next when they have nothing to show.", .8, .8, .8, true) end
		if IsShiftKeyDown and IsShiftKeyDown() then
			GameTooltip:AddLine("Drag: reorder. Above the quests, a place takes the arrow first; below, it waits for them.", .5, .8, 1, true)
			GameTooltip:AddLine("Double-click: the arrow goes there now. Right-click: go now, remove.", .5, .8, 1, true)
		else GameTooltip:AddLine("Hold Shift for help.", .5, .5, .5) end
		GameTooltip:Show()
	end)
	row:SetScript("OnLeave", function(btn) if GameTooltip:IsOwned(btn) then GameTooltip:Hide() end end)
	o.rows[i] = row
	return row
end

function QU:OrderLabel(e)
	if e.quests then return FP.Queue:IsOn() and "Quest queue" or "Quests (automatic)" end
	if e.hunt then
		local h = FP.Hunt and FP.Hunt.Active and FP.Hunt:Active()
		return "Rare hunt" .. (h and h.name and (": " .. h.name) or "") .. " (" .. #e.wps .. (#e.wps == 1 and " stop)" or " stops)")
	end
	return tostring(e.wps[1].title)
end

function QU:OrderDetail(e)
	if e.quests then
		local P = FP.Planner
		local wp = e.wps[1]
		if wp then return wp.title end
		if not FP.settings.autoNext or P.paused then return "paused" end
		if P.waiting then return "working here" end
		return "nothing to show here"
	end
	local wp = e.wps[1]
	local d = FP.Pos:DistanceTo(wp)
	return (e.paused and "paused  ·  " or "") .. API.GetMapName(wp.mapID) .. (d and ("  ·  " .. U.FormatDistance(d)) or "")
end

-- Rows to show: every entry up to four, then a wheel scrolls.
function QU:OrderCount()
	local n = #FP.Waypoints:Order()
	return math.max(1, math.min(ORDER_MAX, n))
end

function QU:OrderHeight() return ORDER_HEAD + self:OrderCount() * ORDER_H + 6 end

function QU:FillOrder(o)
	if o.drag or o.press then return end
	local entries = FP.Waypoints:Order()
	o.entries = entries
	local count = math.max(1, math.min(ORDER_MAX, #entries))
	o.offset = math.max(0, math.min(#entries - count, o.offset))
	o:SetHeight(ORDER_HEAD + count * ORDER_H)
	for i = 1, math.max(count, #o.rows) do
		local row = o.rows[i] or (i <= count and self:OrderRow(o, i))
		if row then
			local e = i <= count and entries[i + o.offset]
			row.entry = e or nil
			if e then
				row.num:SetText(e.index .. ".")
				row.text:SetText(self:OrderLabel(e))
				row.detail:SetText(self:OrderDetail(e))
				if e.quests then row.text:SetTextColor(1, .82, 0) elseif e.paused then row.text:SetTextColor(.55, .55, .55) else row.text:SetTextColor(1, 1, 1) end
				row.mark:SetShown(e.active and true or false)
				local sel = o.sel == e.key
				row.bg:SetColorTexture(.37, .84, 1, sel and .25 or (e.active and .10 or 0))
				row:Show()
			else row:Hide() end
		end
	end
end

-- The slot the dragged row would land in: 1 .. #entries + 1.
function QU:OrderSlot(o)
	local top = o:GetTop()
	local n = #(o.entries or {})
	if not top then return nil end
	local slot = math.floor((top - ORDER_HEAD - cursorY(o)) / ORDER_H + .5) + 1 + o.offset
	return math.max(1, math.min(n + 1, slot))
end

function QU:OrderUpdate(o)
	local p = o.press
	if not p then o:SetScript("OnUpdate", nil); return end
	if not (IsMouseButtonDown and IsMouseButtonDown("LeftButton")) then self:OrderRelease(o); return end
	if not o.drag and math.abs(cursorY(o) - p.y) >= DRAG_PX then o.drag = p.entry; o.sel = p.entry.key end
	if o.drag then
		local slot = self:OrderSlot(o)
		o.slot = slot
		if slot then
			o.dropLine:ClearAllPoints()
			o.dropLine:SetPoint("TOPLEFT", o, "TOPLEFT", 0, -(ORDER_HEAD + (slot - 1 - o.offset) * ORDER_H) + 1)
			o.dropLine:SetWidth(o.width); o.dropLine:Show()
		end
	end
end

function QU:OrderRelease(o, btn)
	local p, drag, slot = o.press, o.drag, o.slot
	o.press, o.drag, o.slot = nil, nil, nil
	o:SetScript("OnUpdate", nil); o.dropLine:Hide()
	if not p then return end
	if drag then
		local entries, from = o.entries or {}, nil
		for i, e in ipairs(entries) do if e == drag then from = i end end
		if from and slot and slot ~= from and slot ~= from + 1 then
			table.remove(entries, from)
			table.insert(entries, slot > from and slot - 1 or slot, drag)
			FP.Waypoints:ApplyOrder(entries, drag)
		end
	elseif btn and btn.entry == p.entry then
		local now = API.Time()
		if o.lastKey == p.entry.key and o.lastAt and now - o.lastAt <= DOUBLE then
			o.lastKey, o.lastAt = nil, nil
			self:OrderGo(p.entry)
		else
			o.lastKey, o.lastAt = p.entry.key, now
			o.sel = p.entry.key
		end
	end
	self:FillOrder(o)
end

function QU:OrderGo(e)
	if e.quests then
		local behind = FP.Waypoints:PutQuestsFirst()
		FP.Planner:Auto("order")
		FP:Print(FP.GOLD .. "Arrow:|r the quests first" .. (#behind > 0 and (FP.GREY .. "; after them: " .. table.concat(behind, ", ") .. "|r") or "."))
	else
		local wp = e.wps[1]
		if e.hunt and FP.Hunt and FP.Hunt.Nearest then
			-- a hunt goes on from its nearest open stop
			local ok, i = pcall(FP.Hunt.Nearest, FP.Hunt, true)
			local h = FP.Hunt:Active()
			if ok and i and h and h.stops and h.stops[i] and FP.Waypoints:Get(h.stops[i].wp) then wp = FP.Waypoints:Get(h.stops[i].wp) end
		end
		FP.Waypoints:GoNow(wp.id)
		FP:Print(FP.GOLD .. "Arrow:|r " .. self:OrderLabel(e))
	end
	if self.order then self:FillOrder(self.order) end
end

function QU:OrderMenu(o, e)
	o.sel = e.key; self:FillOrder(o)
	local entries = {}
	if e.quests then
		entries[#entries + 1] = { "Put the quests first", function() QU:OrderGo(e) end }
	else
		entries[#entries + 1] = { "Go there now", function() QU:OrderGo(e) end }
		if e.hunt then
			entries[#entries + 1] = { "End the hunt (/hh hunt stop)", function() FP.Commands:Handle("hunt stop") end }
		else
			entries[#entries + 1] = { "Remove this place", function() FP.Waypoints:Remove(e.wps[1].id); FP:Print("Removed: " .. tostring(e.wps[1].title)) end }
		end
	end
	self:ShowMenu(U.Truncate(self:OrderLabel(e), 38), entries)
end

local WIDTH, ROWS = 440, 24
local HEAD, BOTTOM = 70, 58   -- title, switch and summary above the arrow order; what is below the rows

-- What sits above the zone bar: the head and the arrow order.
function QU:Top() return HEAD + self:OrderHeight() end
local function rowsFor(height) return math.max(4, math.floor((height - QU:Top() - 48 - BOTTOM) / ROW_H)) end
local function heightFor(rows) return HEAD + ORDER_HEAD + 2 * ORDER_H + 6 + 48 + rows * ROW_H + BOTTOM end

-- Anchors a list's zone bar, selection bar and rows at x, y.
function QU:PlaceList(list, x, y)
	list.zoneBar:ClearAllPoints(); list.zoneBar:SetPoint("TOPLEFT", x, y)
	list.moveBar:ClearAllPoints(); list.moveBar:SetPoint("TOPLEFT", x, y - 24)
	list:ClearAllPoints(); list:SetPoint("TOPLEFT", x, y - 48)
end

function QU:Layout()
	local f = self.frame
	local w, h = f:GetWidth(), f:GetHeight()
	local top = self:Top()
	self.layoutTop = top
	self.summary:SetWidth(w - 24)
	self.order.width = w - 16; self.order:SetWidth(w - 16)
	self:PlaceList(self.list, 8, -top)
	self:SizeList(self.list, w - 16, rowsFor(h))
	self.list.caption:ClearAllPoints()
	self.list.caption:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -(top + 48 + self.list.count * ROW_H + 4))
	self.list.caption:SetWidth(w - 24)
end

function QU:Create()
	if self.frame then return self.frame end
	local s = FP.settings.queueWindow
	local f = CreateFrame("Frame", "HearthAndHustleQueue", UIParent, "BackdropTemplate")
	self.frame = f
	-- tall enough for 24 rows, but never taller than most of the screen
	local fit = math.floor(((UIParent:GetHeight() or 768) * .85 - heightFor(0)) / ROW_H)
	local width = U.Finite(s.w) and s.w or WIDTH
	local height = U.Finite(s.h) and s.h or heightFor(math.max(8, math.min(ROWS, fit)))
	f:SetSize(width, height)
	f:SetPoint(s.point, UIParent, s.point, s.x, s.y)
	f:SetFrameStrata("MEDIUM"); f:SetClampedToScreen(true); f:SetMovable(true); f:EnableMouse(true)
	if f.SetResizable then f:SetResizable(true) end
	if f.SetResizeBounds then f:SetResizeBounds(380, heightFor(6), 900, heightFor(60)) end
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(frame) frame:StartMoving() end)
	f:SetScript("OnDragStop", function(frame)
		frame:StopMovingOrSizing()
		local point, _, _, x, y = frame:GetPoint(1)
		if point then s.point, s.x, s.y = point, x, y end
	end)
	f:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
	f:SetBackdropColor(.035, .045, .065, .94)
	f:SetBackdropBorderColor(.22, .48, .60, .9)
	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOPLEFT", 12, -10); title:SetText(FP.COLOR .. "Quest queue|r " .. FP.GREY .. "your order|r")
	local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", 2, 2); close:SetScript("OnClick", function() QU:Toggle(false) end)
	local use = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
	use:SetSize(22, 22); use:SetPoint("TOPLEFT", 8, -28)
	local useText = use:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	useText:SetPoint("LEFT", use, "RIGHT", 2, 0); useText:SetText("Use the queue: the arrow follows it")
	use:SetScript("OnClick", function(btn) FP.Queue:SetOn(btn:GetChecked() == true) end)
	self.useCheck = use
	self.summary = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	self.summary:SetPoint("TOPLEFT", 12, -52); self.summary:SetJustifyH("LEFT")
	self.order = self:NewOrder(f, 8, -HEAD, width - 16)
	self.list = self:NewList(f, 8, -self:Top(), width - 16, rowsFor(height))
	self.list.caption = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	self.list.caption:SetJustifyH("LEFT")
	local function button(text, x, w, fn)
		local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
		b:SetSize(w, 22); b:SetPoint("BOTTOMLEFT", x, 10); b:SetText(text); b:SetScript("OnClick", fn)
		return b
	end
	self.addAll = button("Add the rest of my log", 10, 170, function()
		local n = 0
		for _, item in ipairs(FP.Queue:Unqueued()) do if FP.Queue:Add(item.questID, true) then n = n + 1 end end
		FP.Queue:Changed()
		FP:Print(n == 1 and "1 quest added to the end of the queue." or (n .. " quests added to the end of the queue."))
	end)
	self.more = button("More in tools", 186, 110, function() FP.Hub:Open("queue") end)
	-- the corner grip: drag to resize
	local grip = CreateFrame("Button", nil, f)
	grip:SetSize(16, 16); grip:SetPoint("BOTTOMRIGHT", -3, 3)
	grip:SetNormalTexture(GRIP .. "Up"); grip:SetHighlightTexture(GRIP .. "Highlight"); grip:SetPushedTexture(GRIP .. "Down")
	grip:SetScript("OnMouseDown", function() if f.StartSizing then f:StartSizing("BOTTOMRIGHT") end end)
	grip:SetScript("OnMouseUp", function()
		f:StopMovingOrSizing()
		s.w, s.h = math.floor(f:GetWidth() + .5), math.floor(f:GetHeight() + .5)
		QU:Layout(); QU:Refresh()
	end)
	self.grip = grip
	f:SetScript("OnSizeChanged", function() if QU.list then QU:Layout() end end)
	self:Layout()
	if UISpecialFrames then table.insert(UISpecialFrames, "HearthAndHustleQueue") end
	f:Hide()
	-- the minimap button shows whether the window is open, however it closed
	f:HookScript("OnShow", function() QU:UpdateMinimapButton() end)
	f:HookScript("OnHide", function() QU:UpdateMinimapButton() end)
	return f
end

-------------------------------------------------------------------------------
-- A small round button on the minimap's edge: click opens or closes the
-- queue window, as /hh queue does; drag moves it round the edge, where it
-- stays (queueWindow.angle). Lit while the window is open.
-------------------------------------------------------------------------------
local function placeMinimapButton(b)
	local angle = math.rad(FP.settings.queueWindow.angle or 240)
	local r = (Minimap:GetWidth() or 140) / 2 + 6
	b:ClearAllPoints()
	b:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * r, math.sin(angle) * r)
end

function QU:UpdateMinimapButton()
	local b = self.minimapButton
	if not Minimap or FP.settings.queueWindow.button == false then if b then b:Hide() end; return end
	if not b then
		b = CreateFrame("Button", "HearthAndHustleQueueButton", Minimap)
		self.minimapButton = b
		b:SetSize(20, 20)
		b:SetFrameStrata("MEDIUM")
		b:SetFrameLevel((Minimap:GetFrameLevel() or 1) + 8)
		b.back = b:CreateTexture(nil, "BACKGROUND"); b.back:SetAllPoints()
		b.back:SetTexture("Interface\\AddOns\\HearthAndHustle\\Media\\dot"); b.back:SetVertexColor(.06, .07, .09)
		-- the list mark: three dots and three lines
		b.marks = {}
		for i = 1, 3 do
			local y = 4 - (i - 1) * 4
			local dot = b:CreateTexture(nil, "ARTWORK"); dot:SetSize(2, 2); dot:SetPoint("CENTER", b, "CENTER", -4, y); dot:SetColorTexture(1, 1, 1, 1)
			local line = b:CreateTexture(nil, "ARTWORK"); line:SetSize(7, 2); line:SetPoint("CENTER", b, "CENTER", 1.5, y); line:SetColorTexture(1, 1, 1, 1)
			b.marks[#b.marks + 1] = dot; b.marks[#b.marks + 1] = line
		end
		b:RegisterForClicks("LeftButtonUp")
		b:RegisterForDrag("LeftButton")
		b:SetScript("OnClick", function(f)
			QU:Toggle()
			if GameTooltip:IsOwned(f) then f:GetScript("OnEnter")(f) end
		end)
		b:SetScript("OnDragStart", function(f)
			f:SetScript("OnUpdate", function()
				local x, y = GetCursorPosition()
				local cx, cy = Minimap:GetCenter()
				local scale = Minimap:GetEffectiveScale()
				if not x or not cx or not scale or scale == 0 then return end
				FP.settings.queueWindow.angle = math.floor(math.deg(math.atan2(y / scale - cy, x / scale - cx)) + .5)
				placeMinimapButton(f)
			end)
		end)
		b:SetScript("OnDragStop", function(f) f:SetScript("OnUpdate", nil) end)
		b:SetScript("OnEnter", function(f)
			GameTooltip:SetOwner(f, "ANCHOR_LEFT")
			local open = QU.frame and QU.frame:IsShown()
			GameTooltip:AddLine("Hearth & Hustle: quest queue", 1, .82, 0)
			GameTooltip:AddLine(open and "Click: close the queue window." or "Click: open the queue window (/hh queue).", 1, 1, 1)
			GameTooltip:AddLine("Drag: move this button round the minimap.", .7, .7, .7, true)
			if not FP.Queue:IsOn() then GameTooltip:AddLine("The queue is off: the arrow does not follow it.", .7, .7, .7, true) end
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function(f) if GameTooltip:IsOwned(f) then GameTooltip:Hide() end end)
	end
	placeMinimapButton(b)
	local open = self.frame and self.frame:IsShown() and true or false
	for _, t in ipairs(b.marks) do if open then t:SetVertexColor(.55, 1, .25) else t:SetVertexColor(.6, .6, .6) end end
	b:SetAlpha(open and 1 or .8)
	b.on = open
	b:Show()
end

function QU:Toggle(show)
	local f = self:Create()
	if show == nil then show = not f:IsShown() end
	FP.settings.queueWindow.shown = show and true or false
	if show then f:Show(); FP.Planner:Build(); self:Refresh() else f:Hide() end
	self:UpdateMinimapButton()
end

function QU:Refresh()
	if self.frame and self.frame:IsShown() then
		if self.layoutTop ~= self:Top() and not self.list.drag and not self.list.press then self:Layout() end
		self:FillOrder(self.order)
		self.useCheck:SetChecked(FP.Queue:IsOn())
		self.summary:SetText(FP.Queue:Summary(self:ListZone(self.list)))
		local rest = #FP.Queue:Unqueued()
		self.addAll:SetText(rest > 0 and ("Add the rest of my log (" .. rest .. ")") or "Add the rest of my log")
		if rest > 0 then self.addAll:Enable() else self.addAll:Disable() end
	end
	for _, list in ipairs(self.lists or {}) do
		if list:IsVisible() and not list.drag and not list.press then self:RefreshList(list) end
	end
end

-------------------------------------------------------------------------------
-- The map's corner (bottom left, where Hearth & Hustle's quest key sits, also
-- on the small map): while the queue is on, its list is shown there in place
-- of the key, for the zone the map shows when the queue has rows there. "Map
-- key" brings the key back until the map closes; the key's "Queue" button
-- returns. The map's list button hides and shows the corner. Nothing is laid
-- over the game's quest list (the user, 2026-12-23: the corner, the map's list
-- button and the minimap button are enough).
-------------------------------------------------------------------------------
local CORNER_W, CORNER_ROWS = 300, 10

function QU:MapCorner(map, mapID, allowed)
	-- after L or "Quest log" the player asked for the game's quest log: no queue on the map at all
	local want = allowed and FP.Queue:IsOn() and not self.mapKey
	local c = self.corner
	if not want then if c then c:Hide() end; return false end
	if not c then
		c = CreateFrame("Frame", "HearthAndHustleMapCornerQueue", map, "BackdropTemplate")
		self.corner = c
		c:SetSize(CORNER_W, 30 + 48 + CORNER_ROWS * ROW_H + 8)
		c:SetPoint("BOTTOMLEFT", map, "BOTTOMLEFT", 18, 38)
		c:SetFrameLevel((map:GetFrameLevel() or 1) + 40); c:EnableMouse(true)
		c:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
		c:SetBackdropColor(.025, .035, .05, .94)
		local title = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		title:SetPoint("TOPLEFT", 10, -10); title:SetText("Quest queue")
		local function button(text, w, fn)
			local b = CreateFrame("Button", nil, c, "UIPanelButtonTemplate")
			b:SetSize(w, 20); b:SetText(text); b:SetScript("OnClick", fn)
			return b
		end
		c.key = button("Map key", 66, function()
			QU.mapKey = true
			if FP.Pins and FP.Pins.UpdateLegend then FP.Pins:UpdateLegend(map, map:GetMapID()) else c:Hide() end
		end)
		c.key:SetPoint("TOPRIGHT", -6, -5)
		c.show = button("Show Queue", 86, function() QU:Toggle(true) end)
		c.show:SetPoint("RIGHT", c.key, "LEFT", -3, 0)
		c.list = self:NewList(c, 6, -30, CORNER_W - 12, CORNER_ROWS)
	end
	if c.mapID ~= mapID then
		c.mapID = mapID
		local zone = FP.Queue:ZoneName(mapID)
		c.list.zone = nil
		for _, z in ipairs(FP.Queue:Zones()) do if z == zone then c.list.zone = zone end end
		c.list.offset = 0
	end
	c:Show()
	if not c.list.drag and not c.list.press then self:RefreshList(c.list) end
	return true
end

-- The corner follows the queue being turned on or off.
function QU:RefreshMapCorner()
	local map = WorldMapFrame
	if not (map and map.IsShown and map:IsShown()) then return end
	if FP.Pins and FP.Pins.legend then
		FP.pcall("worldmap-legend", FP.Pins.UpdateLegend, FP.Pins, map, map:GetMapID())
	end
end

function QU:OnEnable()
	local function refresh() FP.Throttle("queue-ui", .2, function() QU:Refresh() end) end
	for _, event in ipairs({ "QUEUE_CHANGED", "QUESTLOG_SCANNED", "WAYPOINTS_CHANGED", "PLAN_UPDATED" }) do FP:On(event, refresh) end
	if C_Timer and C_Timer.NewTicker then
		-- distances change as you walk
		self.ticker = C_Timer.NewTicker(2, function() if QU.frame and QU.frame:IsShown() then refresh() end end)
	end
	-- the keyboard goes back to the game before combat locks it, and on a
	-- click outside the list's window
	FP:RegisterEvent("PLAYER_REGEN_DISABLED", function() for _, list in ipairs(QU.lists or {}) do QU:Unfocus(list) end end)
	-- Shift shows the help in an open row tooltip, and letting go hides it
	FP:RegisterEvent("MODIFIER_STATE_CHANGED", function()
		local row = QU.tipRow
		if row and GameTooltip:IsOwned(row) and row:IsVisible() then rowTooltip(row) else QU.tipRow = nil end
	end)
	FP:RegisterEvent("GLOBAL_MOUSE_DOWN", function()
		for _, list in ipairs(QU.lists or {}) do
			if list.listening and not list.drag and list.parent.IsMouseOver and not list.parent:IsMouseOver() then QU:Unfocus(list) end
		end
	end)
	-- the map's corner follows the queue being turned on or off
	FP:On("QUEUE_CHANGED", function() QU:RefreshMapCorner() end)
	if WorldMapFrame and WorldMapFrame.HookScript then
		WorldMapFrame:HookScript("OnHide", function() QU.mapKey = nil end)
	end
	if FP.settings.queueWindow.shown then self:Toggle(true) end
	self:UpdateMinimapButton()
end
