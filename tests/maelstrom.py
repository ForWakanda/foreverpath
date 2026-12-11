"""Instant Lightning Bolt alert for a shaman (/hh maelstrom, v0.37.0). Mock-only.

The mock stands in for a client where Maelstrom Weapon shortens Lightning Bolt by a
fifth per stack. Whether Forever answers these reads in combat is not known; the
cases hold the module to "no read, no claim"."""

# Before login: a shaman with a spellbook, a Lightning Bolt whose cast time follows the
# stacks, the game's own glow, and the buff behind Blizzard's secrecy predicates.
SHAMAN = r'''
M.class="SHAMAN"
M.mw={stacks=0,base=2500,known={[403]=true,[15208]=true},asked={}}
C_SpellBook={IsSpellKnown=function(id) return M.mw.known[id] or false end}
C_Spell.GetSpellName=function(id) return (id==403 or id==15208) and "Lightning Bolt" or nil end
C_Spell.GetSpellInfo=function(spell)
 if spell~=403 and spell~=15208 and spell~="Lightning Bolt" then return nil end
 M.mw.asked.cast=spell
 local ms=M.mw.base*(1-0.2*math.min(M.mw.stacks,5))
 if M.mw.instant then ms=0 end
 if M.mw.secretCast then ms=M.Secret() end
 return {name="Lightning Bolt",castTime=ms,spellID=15208,iconID=1,minRange=0,maxRange=30}
end
C_SpellActivationOverlay={IsSpellOverlayed=function(id) return (M.mw.glow and id==15208) and true or false end}
C_Secrets.ShouldSpellAuraBeSecret=function(id) return M.mw.auraOpen~=true end
C_UnitAuras.GetPlayerAuraBySpellID=function(id)
 M.mw.asked.aura=(M.mw.asked.aura or 0)+1
 if id==53817 and (M.mw.buff or 0)>0 then return {spellId=id,applications=M.mw.buff} end
 return nil
end
'''

HELPERS = r'''
local MW=FP.Maelstrom
local DB=FP.db.maelstrom
local function mark() return _G.HearthAndHustleMaelstrom end
local function up() local f=mark(); return (f and f:IsShown()) and true or false end
local function sounds() return #M.played end
local function fight(on) M.combatLockdown=on;M.inCombat=on;M.FireEvent(on and "PLAYER_REGEN_DISABLED" or "PLAYER_REGEN_ENABLED");M.RunTimers(0.2) end
local function stacks(n) M.mw.stacks=n;M.FireEvent("UNIT_AURA","player",M.Secret());M.RunTimers(0.2) end
local function said(text) local n=0; for _,l in ipairs(M.Chat()) do if tostring(l):find(text,1,true) then n=n+1 end end return n end
'''


def cases(hub):
    return {
        'maelstrom_mark_and_one_sound_when_lightning_bolt_turns_instant_until_it_is_spent': (SHAMAN, HELPERS + r'''
assert(MW.shaman and MW:Bolt()==15208, "the highest known rank is the one read")
assert(not up() and sounds()==0, "nothing at login")
local notices=#M.notices
fight(true)
for n=1,4 do stacks(n);assert(not up() and sounds()==0, n.." stacks is not an alert") end
stacks(5)
assert(up(), "five stacks: the mark is up")
assert(MW.title:GetText()=="INSTANT LIGHTNING BOLT" and MW.sub:GetText()=="Maelstrom Weapon x5", tostring(MW.sub:GetText()))
assert(sounds()==1 and M.played[1].kit==12867 and M.played[1].channel=="Master", "one built-in sound")
assert(not mark():IsMouseClickEnabled(), "a mark in the middle of the screen must never take a click")
-- more buff events while it stands, and the looks in between: still one sound
for _=1,6 do stacks(5) end
M.RunTimers(3);assert(up() and sounds()==1)
-- spent
stacks(0);assert(not up(), "cast: the mark goes")
-- the next five stacks alert again
stacks(3);stacks(5);assert(up() and sounds()==2)
-- a read that flickers inside a second and a half raises the mark again, not the noise
stacks(0);stacks(4);stacks(5);assert(up() and sounds()==2, "two sounds back to back")
assert(DB.counts.alerts==3 and DB.counts["by:cast"]==3 and DB.counts.sound==2 and DB.counts.castCombat>0 and not DB.counts.castSecret)
assert(DB.steps["2500"] and DB.steps["2000"] and DB.steps["500"] and DB.steps["0"], "the cast times seen in combat are the receipt for a stack counter")
assert(DB.lastAlert.source=="cast" and DB.lastAlert.combat==true and DB.lastAlert.maelstrom==true and DB.lastAlert.version==FP.version)
assert(#M.notices==notices, "no raid-warning text: the mark is the alert")
-- a missed event cannot leave it standing: the next look takes it down
M.mw.stacks=0;M.RunTimers(0.4);assert(not up(), "no event, still gone")
-- nor keep it away while fighting
M.mw.stacks=5;M.RunTimers(0.4);assert(up(), "no event, still raised")
-- out of combat it stays as long as the cast is instant, and the looks stop once it is gone
fight(false);assert(up())
M.mw.stacks=0;M.RunTimers(0.4);assert(not up() and not MW.ticking, "idle out of combat: no timer left running")
'''),
        'maelstrom_alert_claims_nothing_it_could_not_read': (SHAMAN + 'M.mw.instant=true\n', HELPERS + r'''
-- spell data answering 0 before any real cast time was seen is not an instant cast
assert(not up() and sounds()==0 and not MW.full)
fight(true);M.RunTimers(1);assert(not up() and sounds()==0)
-- a cast time seen, then instant from a standing start: an alert, but no Maelstrom claim
M.mw.instant=false;stacks(0);assert(MW.full==2.5 and not up())
M.mw.instant=true;stacks(0)
assert(up() and MW.sub:GetText()=="Cast it now", "instant without a shortened cast first is not called Maelstrom Weapon")
assert(DB.lastAlert.maelstrom==false)
M.mw.instant=false;stacks(0);assert(not up())
-- the game hides the cast time in combat: no alert, no error, and the status says so
M.mw.secretCast=true;M.mw.stacks=5
local before=sounds()
for _=1,5 do stacks(5) end
assert(not up() and sounds()==before, "a hidden value is not five stacks")
assert(DB.counts.castSecret>0)
cmd("maelstrom");assert(said("the game hides it right now")==1)
-- the buff: hidden in combat unless Blizzard marks that one aura readable
M.mw.buff=5;M.mw.asked.aura=0;stacks(5)
assert(not up() and M.mw.asked.aura==0, "a secret aura is not even asked for: a hidden buff can look absent")
M.mw.auraOpen=true;stacks(5)
assert(up() and MW.sub:GetText()=="Maelstrom Weapon x5" and DB.lastAlert.source=="aura" and DB.counts.auraCombat>0 and DB.auraMax==5)
M.mw.buff=4;stacks(5);assert(not up(), "four stacks of the buff")
-- the game's own glow on Lightning Bolt
M.mw.auraOpen=false;M.mw.buff=0;M.mw.glow=true
M.FireEvent("SPELL_ACTIVATION_OVERLAY_GLOW_SHOW",M.Secret());M.RunTimers(0.2)
assert(up() and DB.lastAlert.source=="glow" and MW.sub:GetText()=="Cast it now", "the event's payload is never read")
M.mw.glow=false;M.FireEvent("SPELL_ACTIVATION_OVERLAY_GLOW_HIDE",15208);M.RunTimers(0.2);assert(not up())
-- everything refused for a whole fight: the status names it
FP.db.maelstrom.counts={castSecret=40};cmd("maelstrom")
assert(said("refused every read in combat")==1)
'''),
        'maelstrom_alert_reads_the_rank_in_use_by_name_when_the_spellbook_is_silent': (SHAMAN + 'C_SpellBook=nil\nIsSpellKnown=nil\n', HELPERS + r'''
assert(MW:Bolt()=="Lightning Bolt", tostring(MW:Bolt()))
assert(not MW:Resting() and DB.swift[1]==nil, "a spellbook that would not say does not rest the alert")
fight(true);stacks(4);assert(not up());stacks(5)
assert(up() and M.mw.asked.cast=="Lightning Bolt" and DB.lastAlert.source=="cast")
-- a newly trained rank is picked up
C_SpellBook={IsSpellKnown=function(id) return id==15208 end}
M.FireEvent("SPELLS_CHANGED");M.RunTimers(0.2);assert(MW:Bolt()==15208)
'''),
        'maelstrom_alert_settings_sample_and_moving_the_mark': (SHAMAN, hub + HELPERS + r'''
fight(true);stacks(4)
-- off: nothing, and the fight costs no looks
cmd("maelstrom off");local looks=DB.counts.castCombat
stacks(5);M.RunTimers(2);assert(not up() and sounds()==0 and DB.counts.castCombat==looks and not MW.ticking)
cmd("maelstrom on");assert(up() and sounds()==1, "switched on while instant: it shows")
stacks(0)
-- sound off: the mark alone
cmd("maelstrom sound off");M.RunTimers(2);stacks(5);assert(up() and sounds()==1);stacks(0)
-- another built-in sound: heard at once, then used
cmd("maelstrom sound horn");assert(sounds()==2 and M.played[2].kit==8959 and FP.settings.maelstrom.tone=="horn" and FP.settings.maelstrom.sound==true)
cmd("maelstrom sound kazoo");assert(said("sounds: chime, proc, horn, or off")==1 and FP.settings.maelstrom.tone=="horn" and sounds()==2)
M.RunTimers(2);stacks(5);assert(sounds()==3 and M.played[3].kit==8959);stacks(0)
fight(false)
-- sample: up for a few seconds with the sound, then gone
cmd("maelstrom test");assert(up() and MW.sub:GetText():find("Sample",1,true) and sounds()==4)
M.RunTimers(4.1);assert(not up())
-- moving: only then does it take the mouse
cmd("maelstrom move");assert(up() and mark():IsMouseClickEnabled() and MW.sub:GetText():find("Drag me",1,true))
mark():SetPoint("TOP",UIParent,"TOP",12,-90);mark():GetScript("OnDragStop")(mark())
assert(FP.settings.maelstrom.point=="TOP" and FP.settings.maelstrom.x==12 and FP.settings.maelstrom.y==-90)
cmd("maelstrom lock");assert(not up() and not mark():IsMouseClickEnabled())
cmd("maelstrom scale 9");assert(FP.settings.maelstrom.scale==1)
cmd("maelstrom scale 1.5");assert(FP.settings.maelstrom.scale==1.5 and mark():GetScale()==1.5)
cmd("maelstrom reset");assert(FP.settings.maelstrom.point=="CENTER" and FP.settings.maelstrom.y==150 and mark():GetScale()==1)
-- the Display page
page("display")
assert(H.controls.maelstromEnabled and H.controls.maelstromSound and H.controls.maelstromTest)
check("maelstromEnabled",false);assert(FP.settings.maelstrom.enabled==false)
check("maelstromEnabled",true);check("maelstromSound",false);assert(FP.settings.maelstrom.sound==false and FP.settings.maelstrom.tone=="horn")
click("maelstromMove");assert(MW.moving and up());H:Refresh();click("maelstromLock");assert(not MW.moving and not up())
cmd("mw");assert(said("Instant Lightning Bolt alert on")>=1)
'''),
        'maelstrom_alert_rests_in_a_spec_that_has_natures_swiftness': (SHAMAN + 'M.mw.known[16188]=true\nM.specGroup=2\n', HELPERS + r'''
-- the healing spec: Nature's Swiftness is in the spellbook, so an instant Lightning Bolt is the player's own button
fight(true);for n=1,5 do stacks(n) end;M.RunTimers(2)
assert(not up() and sounds()==0 and not DB.counts.castCombat and not MW.ticking, "resting: no mark, no sound, no look, no timer")
M.mw.stacks=0;M.mw.instant=true;stacks(0);assert(not up() and sounds()==0, "Nature's Swiftness pressed")
M.mw.instant=false
assert(DB.swift[2]==true)
cmd("maelstrom");assert(said("Resting in this spec")==1)
cmd("maelstrom test");assert(up(), "the sample still shows, to place the mark from any spec");M.RunTimers(4.1);assert(not up())
local heard=sounds()
fight(false)
-- the other spec: the talent leaves the spellbook, the alert wakes
M.mw.known[16188]=nil;M.specGroup=1;M.FireEvent("ACTIVE_TALENT_GROUP_CHANGED");M.FireEvent("SPELLS_CHANGED");M.RunTimers(0.2)
assert(DB.swift[1]==false)
fight(true);stacks(4);assert(not up());stacks(5)
assert(up() and sounds()==heard+1 and MW.sub:GetText()=="Maelstrom Weapon x5")
M.Chat()[#M.Chat()+1]="";cmd("maelstrom");assert(said("Resting in this spec")==1, "not said in the Maelstrom spec")
-- back to the healing spec with the mark up: it goes
fight(false);M.mw.known[16188]=true;M.specGroup=2;M.FireEvent("ACTIVE_TALENT_GROUP_CHANGED");assert(not up(), "gone at the spec change itself")
M.RunTimers(0.4);assert(not up() and not MW.ticking, "and the last pending look ends the timer")
-- switched off entirely, the status does not talk about resting
cmd("maelstrom off");cmd("maelstrom");assert(said("Resting in this spec")==1)
'''),
        'maelstrom_alert_is_for_shamans_only': ('M.class="MAGE"\n' + SHAMAN.replace('M.class="SHAMAN"\n', ''), hub + HELPERS + r'''
assert(MW.shaman==false and not MW.auraFrame)
fight(true);stacks(5);M.RunTimers(2)
assert(not mark() and sounds()==0 and not DB.counts.castCombat and not MW.ticking, "another class: no look, no mark, no timer")
cmd("maelstrom on");cmd("maelstrom test");assert(said("for shamans")==2 and not mark())
fight(false);page("display");assert(not H.controls.maelstromEnabled)
'''),
    }
