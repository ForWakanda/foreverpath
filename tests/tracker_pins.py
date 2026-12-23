"""Quest tracker pins (v0.42.0): a pin after each quest name in the game's tracker. Mock-only.

The stand-in has the shape of Blizzard's Forever QuestObjectiveTracker module
(UpdateSingle(quest) laying out a block with HeaderText, GetExistingBlock(id)).
"""

TRACKER = r'''
local T,P=FP.TrackerPins,FP.Planner
local blocks,updates={},0
QuestObjectiveTracker=M.NewFrame("Frame","QuestObjectiveTracker")
function QuestObjectiveTracker:GetExistingBlock(id) return blocks[id] end
function QuestObjectiveTracker:UpdateSingle(quest)
 updates=updates+1
 local id=quest:GetID()
 local b=blocks[id]
 if not b then b=M.NewFrame("Frame",nil,self); b.HeaderText=M.NewFrame("FontString",nil,b); b.HeaderText:SetWidth(140); blocks[id]=b end
 b.id=id; b.HeaderText:SetText(quest.title)
 return true
end
local function questObj(id,title) return {title=title,GetID=function() return id end} end
local function update(id,title) return QuestObjectiveTracker:UpdateSingle(questObj(id,title)) end
local function keys(t) local out={} for k in pairs(t) do out[#out+1]=tostring(k) end table.sort(out) return table.concat(out,",") end
M.AddQuest({questID=501,title="Short",waypoint={1413,.7,.7},objectives={{text="Boar: 0/2",type="monster",numFulfilled=0,numRequired=2,finished=false}}})
M.AddQuest({questID=502,title="[12] At War With The Scarlet Crusade",waypoint={1413,.3,.3},objectives={{text="Captain: 0/1",type="monster",numFulfilled=0,numRequired=1,finished=false}}})
FP.Recorder.RescanLog("pins"); M.RunTimers(1)
M.FireEvent("ADDON_LOADED","Blizzard_ObjectiveTracker")
'''


def cases(hub):
    return {
        'tracker_pins_sit_after_the_title_and_send_the_arrow': TRACKER + r'''
assert(T.hooked.QuestObjectiveTracker and FP.settings.trackerPins)
assert(update(501,"Short")==true, "the tracker's own result is kept")
local b=blocks[501]; local before=keys(b)..";"..keys(QuestObjectiveTracker)..";"..keys(b.HeaderText)
local pin=assert(T.pins[b]); assert(pin._parent==b and pin:IsShown() and pin.questID==501)
local p=pin._point; assert(p[1]=="TOPLEFT" and p[2]==b.HeaderText and p[4]==5*7+4, "after one short line: "..tostring(p[4]))
-- a wrapped title: after the last line's last word
update(502,"[12] At War With The Scarlet Crusade")
local h=blocks[502].HeaderText; h._numLines=2; h.GetStringHeight=function() return 28 end
update(502,"[12] At War With The Scarlet Crusade")
local p2=T.pins[blocks[502]]._point
assert(p2[4]==#"Scarlet Crusade"*7+4 and math.abs(p2[5]-(-14-(14-15)/2))<1e-9, "second line: "..tostring(p2[4]).." "..tostring(p2[5]))
-- a full last line: just past the title's right edge, not beyond
update(502,"Averyveryverylongwordthatfillsthewholeline"); assert(T.pins[blocks[502]]._point[4]==142)
-- measured in the header's own font
h:SetFont("Fonts\\FRIZQT__.TTF",24,""); h._numLines=nil; h.GetStringHeight=nil
update(502,"Short"); assert(T.pins[blocks[502]]._point[4]==5*14+4)
-- nothing of Blizzard's was written
assert(keys(b)..";"..keys(QuestObjectiveTracker)..";"..keys(b.HeaderText)==before, "no writes to the tracker")
-- the click points the arrow at that quest and holds it
FP.API.GetSelectedQuest=function() return 502 end
pin:GetScript("OnClick")(pin)
local wp=active(); assert(wp and wp.source.questID==501 and P.choice.questID==501)
M.RunTimers(1); assert(pin.on and not T.pins[blocks[502]].on, "the pin of the arrow's quest is lit")
local old=blocks[501]; blocks[501]=nil; update(501,"Short"); assert(T.pins[blocks[501]].on, "a new pin for it is lit at once"); blocks[501]=old
P:Auto("t"); assert(active().source.questID==501, "held against the tracker's selection")
-- with the queue leading elsewhere, the click still jumps, and the queue leads after
FP.Queue:SetOn(true); FP.Queue:Move("The Barrens",FP.Queue:Index(502,"do"),1); M.RunTimers(1); assert(active().source.questID==502)
pin:GetScript("OnClick")(pin); assert(active().source.questID==501)
M.complete[501]=true; FP.API.GetQuestObjectives(501)[1].finished=true; FP.Recorder.RescanLog("x"); M.RunTimers(1); P:Auto("t")
assert(active().source.questID==502, "objectives done: the queue leads again")
-- tooltip names the next step
pin:GetScript("OnEnter")(pin); local said=false
for _,l in ipairs(GameTooltip._lines or {}) do if tostring(l[1]):find("Turn in",1,true) then said=true end end; assert(said)
assert(#FP.db.errors==0)
''',
        'tracker_pins_wait_for_layout_switch_off_and_fail_safely': hub + TRACKER + r'''
-- not laid out yet: placed on the next frame
local b=M.NewFrame("Frame",nil,QuestObjectiveTracker); b.HeaderText=M.NewFrame("FontString",nil,b); b.HeaderText:SetWidth(0); blocks[501]=b
update(501,"Short"); assert(not T.pins[b]:IsShown())
cmd("tracker off"); cmd("tracker on"); assert(not T.pins[b]:IsShown(), "a pin not yet placed stays hidden")
b.HeaderText:SetWidth(140); M.RunTimers(1); assert(T.pins[b]:IsShown() and T.pins[b].placed)
-- the switch, from the Display page and the command
page("display"); check("trackerPins",false); assert(not FP.settings.trackerPins and not T.pins[b]:IsShown())
update(501,"Short"); assert(not T.pins[b]:IsShown(), "stays hidden on updates")
cmd("tracker on"); assert(FP.settings.trackerPins and T.pins[b]:IsShown(), "a placed pin shows at once")
cmd("tracker"); assert(T:Status():find("QuestObjectiveTracker",1,true))
-- an error: pins gone for the session, said once, the tracker keeps working
QuestObjectiveTracker.GetExistingBlock=function() error("changed") end
assert(update(501,"Short")==true and T.failed and not T.pins[b]:IsShown())
local n=#FP.db.errors; assert(n==1 and FP.db.errors[1].where=="trackerpins")
assert(update(501,"Short")==true and #FP.db.errors==n)
cmd("tracker on"); assert(not T.pins[b]:IsShown() and T:Status():find("error",1,true))
FP.db.errors={}
''',
        'tracker_pins_without_the_games_tracker_do_nothing': r'''
local T=FP.TrackerPins
assert(QuestObjectiveTracker==nil and next(T.hooked)==nil)
assert(T:Status():find("not found",1,true))
M.FireEvent("ADDON_LOADED","Blizzard_ObjectiveTracker"); assert(next(T.hooked)==nil)
cmd("tracker off"); cmd("tracker on"); assert(#FP.db.errors==0)
''',
    }
