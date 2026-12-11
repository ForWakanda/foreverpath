-- HearthAndHustle / Modules / Maelstrom.lua
-- Instant Lightning Bolt alert for a shaman (v0.37.0, owner's request
-- 2026-12-10): a large mark on the screen and one sound the moment Lightning
-- Bolt can be cast instantly (five stacks of Maelstrom Weapon), until it is
-- spent. It shows; the player casts.
--
-- The buff itself is hidden from addons in combat, so the mark is decided by
-- what the game still tells about the player's own spell. Each is read afresh
-- at every look; an event is only a reason to look, never the answer:
--   cast  Lightning Bolt's cast time reads 0 after it was seen longer
--   aura  the Maelstrom Weapon buff reads five stacks (only where the game
--         marks that one buff readable)
--   glow  the game glows Lightning Bolt itself
-- Which of them answers in combat on Forever is not known yet. The receipts in
-- HearthAndHustleDB.maelstrom say so after a session.
local ADDON, FP = ...
local API, U = FP.API, FP.Util
local MW = FP:NewModule("Maelstrom")

MW.BOLT  = { 403, 529, 548, 915, 943, 6041, 10391, 10392, 15207, 15208 }   -- Lightning Bolt ranks 1-10 (Classic spell ids)
MW.AURAS = { 53817 }   -- the Maelstrom Weapon buff (Classic id; not confirmed on Forever)
MW.FULL  = 5
MW.SWIFT = 16188   -- Nature's Swiftness (on the owner's healing-spec bar in the client save of 2026-12-06; Stormstrike 17364 on the other)

local POLL      = 0.3    -- seconds between looks while fighting or while the mark is up
local SETTLE    = 0.15   -- a second look after an event: the cast time can follow the buff
local SOUND_GAP = 1.5    -- never two sounds closer than this
local SAMPLE    = 4      -- seconds the sample stays
local MAX_STEPS = 16     -- distinct cast times kept as receipts
local ICON      = "Interface\\Icons\\Spell_Nature_Lightning"
local DEFAULT   = { point = "CENTER", x = 0, y = 150, scale = 1 }

local function s() return FP.settings.maelstrom end
local function store() return FP.db.maelstrom end
local function bump(key) local c = store().counts; c[key] = (c[key] or 0) + 1 end

function MW:IsShaman() return API.GetCharInfo().class == "SHAMAN" end

-- A spec that has Nature's Swiftness is the healing or caster spec, not the
-- Maelstrom Weapon one (owner, 2026-12-10): the alert rests there. Only a
-- spellbook that says "known" rests it; "would not say" does not.
function MW:Resting()
	local known = API.KnowsSpell(self.SWIFT)
	if FP.dbReady and known ~= self.swiftSeen then
		self.swiftSeen = known
		store().swift[API.ActiveSpecGroup() or 0] = (known == nil) and "unknown" or known
	end
	return known == true
end

function MW:Active() return (FP.dbReady and self.shaman and s().enabled and not self:Resting()) and true or false end

-- The highest Lightning Bolt rank the character knows; its name if the
-- spellbook would not say (a name asks the game for the rank in use).
function MW:Bolt()
	if self.bolt == nil then
		self.bolt = false
		for i = #self.BOLT, 1, -1 do
			if API.KnowsSpell(self.BOLT[i]) == true then self.bolt = self.BOLT[i]; break end
		end
		if not self.bolt then self.bolt = API.GetSpellName(self.BOLT[1]) or false end
	end
	return self.bolt or nil
end

-- One look. source = which read says "instant now", or nil.
function MW:Read()
	local r = {}
	local bolt = self:Bolt()
	if bolt then
		r.cast, r.castWhy = API.GetSpellCastTime(bolt)
		if type(bolt) == "number" then r.glow = API.SpellOverlayed(bolt) end
	else
		r.castWhy = "unknown"
	end
	for _, id in ipairs(self.AURAS) do
		local n = API.PlayerAuraStacks(id)
		if n and n >= (r.stacks or 0) then r.stacks = n end
	end
	if r.cast and r.cast > 0 then
		if r.cast > (self.full or 0) then self.full = r.cast end
		-- a cast time between full and zero is Maelstrom Weapon at work, not a
		-- cooldown that makes one spell instant from a standing start
		self.shortened = r.cast < self.full * 0.9
	end
	-- a zero counts only after a longer cast time was seen: spell data that is
	-- not loaded yet must not look like an instant cast
	if r.cast == 0 and self.full then r.source = "cast"
	elseif r.stacks and r.stacks >= self.FULL then r.source = "aura"
	elseif r.glow == true then r.source = "glow" end
	r.maelstrom = ((r.stacks or 0) >= self.FULL) or (r.source == "cast" and self.shortened == true)
	return r
end

local function receipts(r)
	local st = store()
	if r.stacks and r.stacks > (st.auraMax or 0) then st.auraMax = r.stacks end
	if not API.InCombat() then return end
	if r.cast then
		bump("castCombat")
		local key = tostring(math.floor(r.cast * 1000 + 0.5))
		if st.steps[key] or U.Count(st.steps) < MAX_STEPS then st.steps[key] = (st.steps[key] or 0) + 1 end
	elseif r.castWhy == "secret" then bump("castSecret")
	else bump("castNone"); st.castWhy = r.castWhy end
	if r.stacks then bump("auraCombat") end
	if r.glow == true then bump("glowCombat") end
end

function MW:Evaluate()
	if not self:Active() then
		if self.ready then self.ready = nil; self:Refresh() end
		return
	end
	local r = self:Read()
	self.last = r
	receipts(r)
	if r.source then
		local was = self.ready
		self.ready, self.maelstrom = r.source, r.maelstrom
		if not was then self:Raise(r) end
		self:Refresh()
	elseif self.ready then
		self.ready = nil
		self:Refresh()
	end
	self:Tick()
end

function MW:Raise(r)
	bump("alerts"); bump("by:" .. r.source)
	store().lastAlert = { t = API.Now(), version = FP.version, build = FP.clientBuild, source = r.source,
		combat = API.InCombat() and true or false, maelstrom = r.maelstrom and true or false }
	self:Sound()
end

function MW:Sound()
	if not s().sound then return end
	local now = API.Time()
	if self.soundAt and now - self.soundAt < SOUND_GAP then return end
	self.soundAt = now
	if API.PlayProcAlert(s().tone) then bump("sound") else bump("soundSilent") end
end

-- A look now and one shortly after; many events in a burst still cost two looks.
function MW:Poke()
	if not self.shaman then return end
	self:Evaluate()
	FP.Throttle("maelstrom-settle", SETTLE, function() MW:Evaluate() end)
end

-- Looks keep coming while fighting or while the mark is up, so a missed event
-- cannot leave the mark standing or keep it away.
function MW:Tick()
	if self.ticking or not self:Active() then return end
	if not (API.InCombat() or self.ready) then return end
	self.ticking = true
	FP.After(POLL, function()
		MW.ticking = nil
		MW:Evaluate()
	end)
end

-------------------------------------------------------------------------------
-- The mark
-------------------------------------------------------------------------------
function MW:ApplySettings()
	local f, set = self.frame, s()
	if not f then return end
	f:ClearAllPoints()
	f:SetPoint(set.point or DEFAULT.point, UIParent, set.point or DEFAULT.point, set.x or DEFAULT.x, set.y or DEFAULT.y)
	f:SetScale(set.scale or DEFAULT.scale)
end

function MW:Frame()
	if self.frame then return self.frame end
	local f = CreateFrame("Frame", "HearthAndHustleMaelstrom", UIParent)
	self.frame = f
	f:Hide()
	f:SetSize(330, 56)
	f:SetFrameStrata("HIGH")
	f:SetMovable(true)
	f:SetClampedToScreen(true)
	f:EnableMouse(false)   -- it sits near the middle of the screen: it must never take a click in a fight
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function() if MW.moving then f:StartMoving() end end)
	f:SetScript("OnDragStop", function()
		f:StopMovingOrSizing()
		local point, _, _, x, y = f:GetPoint(1)
		if point then local set = s(); set.point, set.x, set.y = point, x, y end
	end)
	local bg = f:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0, 0, 0, 0.5)
	local icon = f:CreateTexture(nil, "ARTWORK")
	icon:SetSize(48, 48)
	icon:SetPoint("LEFT", 4, 0)
	icon:SetTexture(ICON)
	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	self.title = title
	title:SetPoint("TOPLEFT", 60, -8)
	title:SetWidth(264); title:SetJustifyH("LEFT")
	title:SetTextColor(0.45, 0.8, 1)
	local sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	self.sub = sub
	sub:SetPoint("TOPLEFT", 60, -34)
	sub:SetWidth(264); sub:SetJustifyH("LEFT")
	if f.CreateAnimationGroup then
		local ok, group = pcall(function()
			local g = f:CreateAnimationGroup()
			g:SetLooping("BOUNCE")
			local a = g:CreateAnimation("Alpha")
			a:SetFromAlpha(1); a:SetToAlpha(0.4); a:SetDuration(0.4)
			return g
		end)
		if ok then self.pulse = group end
	end
	self:ApplySettings()
	return f
end

function MW:Refresh()
	local show = self.moving or self.sample or (self.ready and self:Active())
	if not show then
		if self.frame then
			self.frame:EnableMouse(false)
			if self.frame:IsShown() then
				if self.pulse then pcall(self.pulse.Stop, self.pulse) end
				self.frame:Hide()
			end
		end
		return
	end
	local f = self:Frame()
	self.title:SetText("INSTANT LIGHTNING BOLT")
	if self.moving then self.sub:SetText("Drag me, then /hh maelstrom lock")
	elseif self.ready then self.sub:SetText(self.maelstrom and ("Maelstrom Weapon x" .. self.FULL) or "Cast it now")
	else self.sub:SetText("Sample: this is how it looks") end
	f:EnableMouse(self.moving and true or false)
	if not f:IsShown() then
		f:Show()
		if self.pulse then pcall(self.pulse.Play, self.pulse) end
	end
end

function MW:ShowSample()
	self.sample = (self.sample or 0) + 1
	local mine = self.sample
	self:Refresh()
	if s().sound then API.PlayProcAlert(s().tone) end
	FP.After(SAMPLE, function()
		if MW.sample == mine then MW.sample = nil; MW:Refresh() end
	end)
end

-------------------------------------------------------------------------------
-- Enable, status, commands
-------------------------------------------------------------------------------
function MW:OnEnable()
	self.shaman = self:IsShaman()
	if not self.shaman then return end
	local poke = function() MW:Poke() end
	for _, event in ipairs({ "SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", "SPELL_ACTIVATION_OVERLAY_GLOW_HIDE",
		"PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD", "PLAYER_DEAD", "ACTIVE_TALENT_GROUP_CHANGED" }) do
		FP:RegisterEvent(event, poke)
	end
	FP:RegisterEvent("SPELLS_CHANGED", function() MW.bolt = nil; MW:Poke() end)
	-- The player's own buffs changing is the usual reason to look. The event's
	-- payload is hidden in combat and is never read.
	local f = CreateFrame("Frame")
	self.auraFrame = f
	f:SetScript("OnEvent", function() FP.pcall("maelstrom:aura", MW.Poke, MW) end)
	self.auraEvent = pcall(f.RegisterUnitEvent, f, "UNIT_AURA", "player") and true or false
	self:Poke()
end

function MW:Lines()
	local out = {}
	if not self.shaman then
		out[1] = "The instant Lightning Bolt alert is for shamans."
		return out
	end
	local set, c = s(), store().counts
	out[1] = "Instant Lightning Bolt alert " .. (set.enabled and "on" or "off") .. " · sound " .. (set.sound and set.tone or "off")
	if set.enabled and self:Resting() then
		out[#out + 1] = "  Resting in this spec: it has Nature's Swiftness, so it is not your Maelstrom Weapon spec."
	end
	local r = self:Read()
	local now
	if not self:Bolt() then now = "this character does not know Lightning Bolt yet"
	elseif r.cast == 0 then now = "instant"
	elseif r.cast then now = string.format("%.1f s", r.cast)
	elseif r.castWhy == "secret" then now = "the game hides it right now"
	else now = "the game would not say" end
	out[#out + 1] = "  Lightning Bolt cast time now: " .. now
	local read, hidden = c.castCombat or 0, (c.castSecret or 0) + (c.castNone or 0)
	if read + hidden == 0 then
		out[#out + 1] = "  Not tried in a fight yet: whether the game lets an addon read this in combat shows after the first fight."
	else
		out[#out + 1] = string.format("  In fights so far: cast time read %d times, refused %d times · alerts %d (cast time %d, buff %d, glow %d)",
			read, hidden, c.alerts or 0, c["by:cast"] or 0, c["by:aura"] or 0, c["by:glow"] or 0)
		if read == 0 and (c.alerts or 0) == 0 then
			out[#out + 1] = "  " .. FP.RED .. "The game has refused every read in combat so far: the alert cannot work on this client as built.|r"
		end
	end
	return out
end

function MW:Command(rest)
	local p = function(...) FP:Print(...) end
	if not self.shaman then p("The instant Lightning Bolt alert is for shamans."); return end
	local parts = U.Split(rest or "", " ")
	local sub, arg = (parts[1] or ""):lower(), (parts[2] or ""):lower()
	local set = s()
	if sub == "on" or sub == "off" then
		set.enabled = (sub == "on")
		self:Evaluate()
		p("instant Lightning Bolt alert " .. sub)
	elseif sub == "sound" then
		if arg == "on" or arg == "off" then set.sound = (arg == "on")
		elseif arg ~= "" then
			local known
			for _, tone in ipairs(API.PROC_SOUNDS) do if tone == arg then known = true end end
			if not known then p("sounds: " .. table.concat(API.PROC_SOUNDS, ", ") .. ", or off"); return end
			set.sound, set.tone = true, arg
		end
		p("instant Lightning Bolt sound: " .. (set.sound and set.tone or "off"))
		if set.sound and arg ~= "" then API.PlayProcAlert(set.tone) end
	elseif sub == "test" or sub == "sample" then
		self:ShowSample()
	elseif sub == "move" or sub == "unlock" then
		self.moving = true
		self:Refresh()
		p("Drag the Lightning Bolt mark where you want it, then /hh maelstrom lock")
	elseif sub == "lock" then
		self.moving = nil
		self:Refresh()
		p("Lightning Bolt mark locked. It takes no clicks while locked.")
	elseif sub == "scale" then
		local n = tonumber(arg)
		if not U.Finite(n) or n < 0.5 or n > 3 then p("/hh maelstrom scale <0.5 to 3>"); return end
		set.scale = n
		self:ApplySettings()
		p("Lightning Bolt mark scale " .. n)
	elseif sub == "reset" then
		set.point, set.x, set.y, set.scale = DEFAULT.point, DEFAULT.x, DEFAULT.y, DEFAULT.scale
		self:ApplySettings()
		p("Lightning Bolt mark back at its first place and size")
	else
		for _, line in ipairs(self:Lines()) do p(line) end
		p("/hh maelstrom on|off · sound on|off|chime|proc|horn · test · move · lock · scale <n> · reset")
	end
end
