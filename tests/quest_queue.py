"""The quest queue (v0.41.0): the player's own order of Do and Turn in rows. Mock-only."""

QUEUE = r'''
local Q,P=FP.Queue,FP.Planner
local Z="The Barrens"
local function quest(id,x,y,complete)
 M.AddQuest({questID=id,title="Quest "..id,waypoint={1413,x,y},
  objectives={{text="Thing: "..(complete and "1/1" or "0/1"),type="monster",numFulfilled=complete and 1 or 0,numRequired=1,finished=complete or false}}})
 M.complete[id]=complete or nil
end
local function scan() FP.Recorder.RescanLog("queue"); M.RunTimers(1) end
local function shape() local out={} for _,r in ipairs(Q:Data().rows) do out[#out+1]=(r.k=="do" and "D" or "T")..r.q end return table.concat(out," ") end
local function finish(id)
 M.complete[id]=true
 for _,q in ipairs(M.quests) do if q.questID==id then for _,o in ipairs(q.objectives) do o.finished=true; o.numFulfilled=o.numRequired end end end
 scan(); P:Auto("t")
end
local function turnIn(id) M.RemoveQuest(id); M.complete[id]=nil; FP:Fire("QUEST_TURNED_IN",id); scan(); P:Auto("t") end
local function at() local wp=active(); return wp and wp.source and wp.source.questID, wp and wp.source and wp.source.kind end
M.mapID=1413; M.px=.45; M.py=.55; FP.Pos:Refresh(true)
-- quest 2 is the nearest, quest 1 the farthest
quest(1,.80,.80); quest(2,.46,.56); quest(3,.60,.60); quest(4,.65,.65)
scan()
'''

ZONES = r'''
local Q,P=FP.Queue,FP.Planner
M.mapInfo={[1411]={mapID=1411,name="Durotar",mapType=3,parentMapID=1414},[1454]={mapID=1454,name="Orgrimmar",mapType=3,parentMapID=1414},
 [1455]={mapID=1455,name="Cleft of Shadow",mapType=5,parentMapID=1454},[1421]={mapID=1421,name="Silverpine Forest",mapType=3,parentMapID=1415},
 [1414]={mapID=1414,name="Kalimdor",mapType=2,parentMapID=947}}
local function quest(id,m,x,y,objs)
 M.AddQuest({questID=id,title="Quest "..id,waypoint={m,x,y},objectives=objs or {{text="Thing: 0/1",type="monster",numFulfilled=0,numRequired=1,finished=false}}})
end
local function scan() FP.Recorder.RescanLog("zones"); M.RunTimers(1) end
local function finish(id) M.complete[id]=true; for _,q in ipairs(M.quests) do if q.questID==id then for _,o in ipairs(q.objectives) do o.finished=true end end end; scan(); P:Auto("t") end
local function at() local wp=active(); return wp and wp.source and wp.source.questID, wp and wp.source and wp.source.kind end
local function list(z) local out={} for _,it in ipairs(Q:View(z)) do out[#out+1]=(it.row.k=="do" and "D" or "T")..it.row.q end return table.concat(out," ") end
M.mapID=1411; M.px=.5; M.py=.5; FP.Pos:Refresh(true)
-- 41: kill in Durotar, hand in at Orgrimmar (recorded); 42: in Orgrimmar; 43: Durotar, not ticked;
-- 44: filed under the log's heading (The Barrens) but a delivery to Silverpine Forest
quest(41,1411,.52,.52); FP.data.quests[41]={epos={m=1454,x=.5,y=.5}}
quest(42,1454,.4,.4); quest(43,1411,.51,.51); M.unwatched={[43]=true}
quest(44,1421,.45,.42,{})
-- 46: already complete when it reaches the queue; its kills were in Durotar, it is handed in at Orgrimmar
M.AddQuest({questID=46,title="Quest 46",objectives={{text="Thing: 1/1",type="monster",numFulfilled=1,numRequired=1,finished=true}}}); M.complete[46]=true
FP.data.quests[46]={epos={m=1454,x=.6,y=.6},obj={{pos={{m=1411,x=.5,y=.5}}}}}
scan()
'''


UIH = r'''
local function rowY(l,n) return (l.rows[1]._top-(n-1)*20-10)*l:GetEffectiveScale() end
local function press(l,n) M.mouseDown=true; l.rows[n]:GetScript("OnMouseDown")(l.rows[n],"LeftButton") end
local function release(l,n,mouse) M.mouseDown=false; l.rows[n]:GetScript("OnMouseUp")(l.rows[n],mouse or "LeftButton") end
local function click(l,n,mods)
 mods=mods or {}; M.shift,M.ctrl,M.meta=mods.shift,mods.ctrl,mods.meta
 M.cursorY=rowY(l,n); press(l,n); release(l,n)
 M.shift,M.ctrl,M.meta=nil,nil,nil
 if not mods.quick then M.now=M.now+1 end
end
local function drag(l,n,slot,keep)
 M.cursorY=rowY(l,n); press(l,n)
 M.cursorY=(l.rows[1]._top-(slot-1)*20)*l:GetEffectiveScale(); l:GetScript("OnUpdate")(l,.01)
 if not keep then release(l,n) end
end
local function selected(l) local out={} for _,it in ipairs(l.items) do if l.sel[it.key] then out[#out+1]=it.key end end return table.concat(out," ") end
'''

def cases(fixture, hub):
    return {
        'queue_lists_per_zone_follow_where_each_step_happens': ZONES + r'''
Q:SetOn(true)
assert(list("Durotar")=="D41 D43" or list("Durotar")=="D43 D41", "Durotar: "..list("Durotar"))
assert(Q:Data().rows[Q:Index(46,"do")].z=="Orgrimmar", "a quest already done: its Do goes where it is handed in")
assert(list("Orgrimmar"):find("T41",1,true) and list("Orgrimmar"):find("D42",1,true), "the turn-in where it is handed in: "..list("Orgrimmar"))
assert(list("Silverpine Forest")=="D44 T44", "a delivery filed under another zone goes where it is delivered: "..list("Silverpine Forest"))
-- the log's heading only for a step with no known place (here: 42's and 43's hand-in), marked to be looked at again
for _,it in ipairs(Q:View("The Barrens")) do assert(it.row.k=="turnin" and (it.row.q==42 or it.row.q==43) and it.row.guess, it.key) end
-- in Durotar: quest 41; quest 43 is not ticked in the log, so it is passed over
Q:Move("Durotar",Q:ZoneRows("Durotar")[2].row.q==43 and 2 or 1,1); M.RunTimers(1)
assert(list("Durotar")=="D43 D41" and at()==41, "unticked passed over")
M.unwatched={}; FP:Fire("QUEUE_CHANGED"); M.RunTimers(1); assert(at()==43, "ticked: it leads")
M.unwatched={[43]=true}; FP:Fire("QUEUE_CHANGED"); M.RunTimers(1)
-- in Orgrimmar before 41 is done: its turn-in waits, the arrow takes the next row that can be done
M.mapID=1454; FP.Pos:Refresh(true); M.FireEvent("ZONE_CHANGED_NEW_AREA"); M.RunTimers(2)
Q:Move("Orgrimmar",(function() for i,it in ipairs(Q:ZoneRows("Orgrimmar")) do if it.row.q==41 then return i end end end)(),1); M.RunTimers(1)
assert(Q:ZoneRows("Orgrimmar")[1].row.q==41 and at()~=41, "not ready: passed over")
M.mapID=1411; FP.Pos:Refresh(true); M.FireEvent("ZONE_CHANGED_NEW_AREA"); M.RunTimers(2)
-- Durotar done: the arrow rests and says where else there is work
finish(41)
assert(not active() or active().source.type~="plan", "nothing left here: the arrow rests")
local title,detail=P:Guidance()
assert(title=="Quest queue: nothing here" and detail:find("Orgrimmar 3",1,true), tostring(title).." / "..tostring(detail))
-- in Orgrimmar (a micro map inside it): its own list; a turn-in not yet ready is passed over
M.mapID=1455; FP.Pos:Refresh(true); M.FireEvent("ZONE_CHANGED_NEW_AREA"); M.RunTimers(2)
assert(Q:CurrentZone()=="Orgrimmar" and at()==41, "turn in 41 here")
local function pos(q,k) for i,it in ipairs(Q:ZoneRows("Orgrimmar")) do if it.row.q==q and it.row.k==k then return i end end end
Q:Move("Orgrimmar",pos(42,"do"),1); M.RunTimers(1); assert(at()==42)
local v=Q:View("Orgrimmar"); assert(v[pos(41,"turnin")].otherZone=="Durotar")
-- moved by hand to another list: kept there, at its end
local d42=Q:Index(42,"do"); assert(Q:SetZone(d42,"Durotar") and list("Durotar")=="D43 D41 D42" and not Q:Data().rows[Q:Index(42,"do")].guess)
FP.Recorder.RescanLog("again"); M.RunTimers(1); assert(Q:Data().rows[Q:Index(42,"do")].z=="Durotar", "not guessed again")
local t42=Q:Index(42,"turnin"); assert(Q:Data().rows[t42].guess); Q:SetZone(t42,"Orgrimmar"); assert(not Q:Data().rows[Q:Index(42,"turnin")].guess, "a hand-placed guess is settled")
-- a quest with no place yet: the log's heading, until a place is known
M.AddQuest({questID=45,title="Quest 45",objectives={{text="Thing: 0/1",type="monster",numFulfilled=0,numRequired=1,finished=false}}})
scan(); local r=Q:Data().rows[Q:Index(45,"do")]; assert(r.z=="The Barrens" and r.guess)
for _,q in ipairs(M.quests) do if q.questID==45 then q.waypoint={1421,.3,.3} end end
scan(); r=Q:Data().rows[Q:Index(45,"do")]; assert(r.z=="Silverpine Forest" and not r.guess, r.z)
-- a step's place inside a dungeon map belongs to the zone around it; above zone level there is none
assert(FP.API.GetZoneMap(1455)==1454 and FP.API.GetZoneMap(1414)==nil)
assert(#FP.db.errors==0)
''',
        'queue_window_pages_zones_and_moves_rows_by_right_click': ZONES + UIH + r'''
local QU=FP.QueueUI
Q:SetOn(true); cmd("queue"); M.RunTimers(1); QU:Refresh()
local l=QU.list
assert(l.shown=="Durotar" and l.zoneText:GetText():find("you are here",1,true))
l.rows[1]._top=500; click(l,1); assert(next(l.sel))
QU:PageZone(l,1); assert(l.shown~="Durotar" and l.zone==l.shown and not l.zoneText:GetText():find("you are here",1,true))
assert(next(l.sel)==nil, "another list: nothing selected on it")
QU:PageZone(l,-1); click(l,1); assert(l.listening); QU:PageZone(l,1); assert(not l.listening and not l.focus, "paging gives the keyboard back")
assert(QU.summary:GetText():find("list:",1,true), "the summary is about the list shown")
-- dragging on a list paged to reorders that list, not the one you are in
while l.shown~="Orgrimmar" do QU:PageZone(l,1) end
local first=l.rows[1].item.key
drag(l,1,3); M.RunTimers(1); QU:RefreshList(l)
assert(l.rows[1].item.key~=first and l.rows[2].item.key==first, "reordered the Orgrimmar list")
-- with The Barrens holding no list, the quest log's heading is still offered
for _,q in ipairs({42,43}) do local t=Q:Index(q,"turnin"); if Q:Data().rows[t].z=="The Barrens" then Q:SetZone(t,"Durotar") end end
while l.shown~="Silverpine Forest" do QU:PageZone(l,1) end
assert(l.rows[1].item.row.q==44)
-- right-click: move it to the Durotar list
release(l,1,"RightButton")
local m=QU.menu; assert(m:IsShown())
local pick
for i,e in ipairs(m.entries) do if e[1]=="Move to the Durotar list" then pick=m.buttons[i] end end
assert(pick, "the zone you are in is offered")
local barrens=false; for _,e in ipairs(m.entries) do if e[1]=="Move to the The Barrens list" then barrens=true end end
assert(barrens, "the quest log's headings are offered")
for _,e in ipairs(m.entries) do assert(e[1]~="Move to the Silverpine Forest list", "not the list it is on") end
pick:GetScript("OnClick")(pick); assert(not m:IsShown() and Q:Data().rows[Q:Index(44,"do")].z=="Durotar")
-- paging back to your zone makes the list follow you again
while l.shown~="Durotar" do QU:PageZone(l,1) end
assert(l.zone==nil or QU:ListZone(l)=="Durotar"); QU:RefreshList(l); assert(l.zone==nil)
M.mapID=1454; FP.Pos:Refresh(true); QU:Refresh(); assert(l.shown=="Orgrimmar", "it follows you into Orgrimmar")
cmd("queue list"); assert(#FP.db.errors==0)
''',
        'queue_rows_keep_do_before_turnin_and_follow_the_log': QUEUE + r'''
assert(not Q:IsOn() and #Q:Data().rows==0, "off and empty by default")
FP.settings.autoNext=false; P.paused=true
Q:SetOn(true)
assert(not P.paused, "turning the queue on asks to be guided by it")
assert(Q:IsOn() and FP.settings.autoNext and #Q:Data().rows==8, "turning it on fills it from the log")
assert(shape():find("^D2 T2"), "in the automatic order, each Do then its Turn in: "..shape())
-- the player's order from the request
Q:Data().rows={{q=1,k="do",z=Z},{q=2,k="do",z=Z},{q=2,k="turnin",z=Z},{q=3,k="do",z=Z},{q=4,k="do",z=Z},{q=1,k="turnin",z=Z},{q=3,k="turnin",z=Z},{q=4,k="turnin",z=Z}}
assert(shape()=="D1 D2 T2 D3 D4 T1 T3 T4")
-- one row moved: a turn-in put above its Do takes the Do along, a Do put below its turn-in takes the turn-in along
assert(Q:Move(Z,3,1)==2 and shape()=="D2 T2 D1 D3 D4 T1 T3 T4", shape())
assert(Q:Move(Z,3,8)==7 and shape()=="D2 T2 D3 D4 T3 T4 D1 T1", shape())
assert(Q:Move(Z,1,1)==1 and Q:Move(Z,99,1)==nil and shape()=="D2 T2 D3 D4 T3 T4 D1 T1")
-- accepting a quest puts it at the end; one taken out is not put back by a scan
quest(5,.5,.5); scan()
assert(shape():find("D5 T5$"), shape())
Q:Remove(3); scan()
assert(not Q:Has(3) and Q:Data().skip[3] and not shape():find("3"), shape())
-- the quest leaving the log drops its rows; an empty (not yet loaded) log changes nothing
turnIn(4); assert(not shape():find("4"), shape())
local before=shape(); local saved=M.quests; M.quests={}; Q:Sync(); assert(shape()==before); M.quests=saved
-- a quest taken out and later abandoned is forgotten
M.RemoveQuest(3); FP:Fire("QUEST_REMOVED",3); M.RunTimers(1); scan(); assert(Q:Data().skip[3]==nil)
-- a broken save is repaired: unknown rows dropped, a lone row dropped, a turn-in above its Do moved below
Q:Data().rows={{q=1,k="turnin",z=Z},{q=1,k="do",z=Z},{q=5,k="do",z=Z},{q="x",k="do"},{q=9,k="maybe"},{q=2,k="turnin",z="Orgrimmar"},{q=2,k="do",z=Z}}
Q:Repair(); assert(shape()=="D1 T1 T2 D2", "on two lists a turn-in may come first: "..shape())
assert(#FP.db.errors==0)
''',
        'queue_moves_the_arrow_in_the_players_order': QUEUE + r'''
Q:SetOn(true)
Q:Data().rows={{q=1,k="do",z=Z},{q=2,k="do",z=Z},{q=2,k="turnin",z=Z},{q=3,k="do",z=Z},{q=4,k="do",z=Z},{q=1,k="turnin",z=Z},{q=3,k="turnin",z=Z},{q=4,k="turnin",z=Z}}
Q:Changed(); M.RunTimers(1)
local q,k=at(); assert(q==1 and k=="objective", "the first row, though quest 2 is nearer: "..tostring(q))
-- the game's tracker selection does not take the arrow while the queue leads
FP.API.GetSelectedQuest=function() return 4 end; P:Auto("t"); assert(at()==1)
-- arrived and working at quest 2 (it is close): the hold gives way to the queue's quest 1
P.waiting={questID=2,kind="objective",objIndex=1,mapID=1413,x=.45,y=.55,radius=35}
assert(P:WaitingValid()); P:Auto("t"); assert(at()==1 and not P.waiting, "a hold on another quest ends")
-- a click on Do 4 holds while quest 4 is unfinished, then the queue leads again
assert(P:GoQuest(4) and at()==4); P.pinned=nil; P:Auto("t"); assert(at()==4)
finish(4); q,k=at(); assert(q==1 and k=="objective", "quest 4's objectives done: back to the queue, not to its turn-in")
M.complete[4]=nil; for _,qq in ipairs(M.quests) do if qq.questID==4 then qq.objectives[1].finished=false end end; scan()
finish(1); q,k=at(); assert(q==2 and k=="objective", "quest 1 done: on to Do 2, not its turn-in")
finish(2); q,k=at(); assert(q==2 and k=="turnin", "then turn in 2")
turnIn(2); q,k=at(); assert(q==3 and k=="objective")
-- deferring passes over a row; restoring brings it back
cmd("skip 5"); assert(at()==4, "deferred: next row"); cmd("skip clear"); M.RunTimers(1); P:Auto("t"); assert(at()==3)
finish(3); finish(4); q,k=at(); assert(q==1 and k=="turnin", "then the turn-ins in their order: "..tostring(q)..tostring(k))
-- a click on another row goes there now and holds until that step is done, then the queue resumes
assert(P:GoQuest(4)); q,k=at(); assert(q==4 and k=="turnin")
P.pinned=nil; P:Auto("t"); assert(at()==4, "the click holds after arriving")
turnIn(4); q,k=at(); assert(q==1 and k=="turnin", "and the queue leads again")
-- a reorder moves the arrow at once, even while waiting in an area
P.waiting={questID=1,kind="turnin",mapID=1413,x=.8,y=.8}
Q:Move(Z,Q:Index(3,"turnin"),1); M.RunTimers(1); assert(at()==3 and not P.waiting, "reorder")
-- the queue off: the automatic order again, rows kept
Q:SetOn(false); assert(#Q:Data().rows>0 and P:Target()==nil)
assert(#FP.db.errors==0)
''',
        'queue_step_without_a_place_stops_and_says_so': QUEUE + r'''
M.AddQuest({questID=6,title="Lost Letter",objectives={{text="Letter: 0/1",type="item",numFulfilled=0,numRequired=1,finished=false}}})
scan(); Q:SetOn(true)
Q:Move(Z,Q:Index(6,"do"),1); M.RunTimers(1)
assert(not active() or active().source.type~="plan", "no place: no made-up destination")
local title,detail=P:Guidance()
assert(title=="Quest queue: no known place" and detail:find("Lost Letter",1,true) and detail:find("down the queue",1,true), title)
assert(not P:GoQuest(6))
local said=false; for _,l in ipairs(M.Chat()) do if tostring(l):find("No known place for the next step of Lost Letter",1,true) then said=true end end; assert(said)
-- moving it down lets the queue lead on
Q:Move(Z,1,3); M.RunTimers(1); assert(active() and active().source.type=="plan")
assert(#FP.db.errors==0)
''',
        'queue_finished_steps_leave_the_list': QUEUE + r'''
local QU=FP.QueueUI
UIParent._h=1000
Q:SetOn(true)
Q:Data().rows={{q=1,k="do",z=Z},{q=1,k="turnin",z=Z},{q=2,k="do",z=Z},{q=2,k="turnin",z=Z},{q=3,k="do",z=Z},{q=3,k="turnin",z=Z},{q=4,k="do",z=Z},{q=4,k="turnin",z=Z}}
cmd("queue"); M.RunTimers(1); QU:Refresh()
local l=QU.list
local function open() local out={} for _,it in ipairs(l.display) do if not it.header then if it.number then out[#out+1]=(it.row.k=="do" and "D" or "T")..it.row.q end end end return table.concat(out," ") end
local function folded() for _,it in ipairs(l.display) do if it.header then return it.n end end return 0 end
assert(open()=="D1 T1 D2 T2 D3 T3 D4 T4" and at()==1)
-- 1. objectives done: the Do row is finished, folds away under the list, and the arrow goes to the turn-in
finish(1); M.RunTimers(1); QU:Refresh()
assert(open()=="T1 D2 T2 D3 T3 D4 T4" and folded()==1, "the finished Do left the list: "..open())
local q,k=at(); assert(q==1 and k=="turnin", "then the turn-in")
-- 2. turned in: both rows leave the queue itself, not just the list
-- (the game's turn-in event alone does it, before any rescan of the log)
M.RemoveQuest(1); M.complete[1]=nil; FP:Fire("QUEST_TURNED_IN",1); assert(not Q:Has(1), "the turn-in event removes it")
scan(); P:Auto("t"); M.RunTimers(1); QU:Refresh()
assert(not Q:Has(1) and not shape():find("1") and open()=="D2 T2 D3 T3 D4 T4" and folded()==0, "turned in: gone "..shape())
assert(at()==2, "the arrow moves on")
-- 3. abandoned: gone once the game says the quest is no longer in the log
M.RemoveQuest(2); FP:Fire("QUEST_REMOVED",2); M.RunTimers(1); QU:Refresh()
assert(not Q:Has(2) and open()=="D3 T3 D4 T4", "abandoned: gone")
-- 4. a turn-in whose event was missed: the next quest log scan drops it
M.RemoveQuest(3); M.complete[3]=nil; scan(); QU:Refresh()
assert(not Q:Has(3) and open()=="D4 T4", "missed event: the log scan drops it "..shape())
-- 5. a quest still in the log stays in the queue
assert(Q:Has(4) and FP.API.IsOnQuest(4))
assert(#FP.db.errors==0)
''',
        'queue_tooltip_shows_level_objectives_and_drop_rates': QUEUE + r'''
local QU=FP.QueueUI
UIParent._h=1000
M.AddQuest({questID=7,title="Poison Water",level=8,waypoint={1413,.47,.57},objectives={
 {text="Prairie Wolf Paw: 4/6",type="item",numFulfilled=4,numRequired=6,finished=false},
 {text="Plainstrider Talon: 4/4",type="item",numFulfilled=4,numRequired=4,finished=true},
 {text="Kodo slain: 1/5",type="monster",numFulfilled=1,numRequired=5,finished=false}}})
scan(); Q:SetOn(true); cmd("queue"); M.RunTimers(1); QU:Refresh()
local l=QU.list; local row
for _,r in ipairs(l.rows) do if r.item and r.item.key=="7do" then row=r end end
assert(row and row.title:GetText()=="[8] Poison Water", "the level in front: "..tostring(row and row.title:GetText()))
local function hover()
 GameTooltip._lines={}; row:GetScript("OnEnter")(row)
 local out={} for _,ln in ipairs(GameTooltip._lines) do out[#out+1]=tostring(ln[1]) end return out
end
local function has(lines,text) for _,ln in ipairs(lines) do if ln:find(text,1,true) then return ln end end end
-- without QuestDropRates: every objective, tracker style; finished ones ticked; wide and wrapped
local lines=hover()
assert(has(lines,"Do: [8] Poison Water") and has(lines,"- 4/6 Prairie Wolf Paw") and has(lines,"- 1/5 Kodo slain"), table.concat(lines," | "))
assert(has(lines,"UI-CheckBox-Check") and has(lines,"4/4 Plainstrider Talon") and not has(lines,"- 4/4"))
assert(not has(lines,"[FDB"), "no rates without the addon")
assert(GameTooltip:GetMinimumWidth()==340, "a wide tooltip")
-- short by default: the place (with which objective, as there are two open), no help, a hint
assert(has(lines,"Next: Prairie Wolf Paw  ·  The Barrens"), table.concat(lines," | "))
assert(has(lines,"Hold Shift for help.") and not has(lines,"Drag: reorder") and not has(lines,"Double-click"))
-- Shift held while hovering: the help appears at once, and goes when it is let go
M.shift=true; GameTooltip._lines={}; M.FireEvent("MODIFIER_STATE_CHANGED","LSHIFT",1)
local held={} for _,ln in ipairs(GameTooltip._lines) do held[#held+1]=tostring(ln[1]) end
assert(has(held,"Drag: reorder") and has(held,"Double-click: the arrow goes there now.") and has(held,"Right-click:") and not has(held,"Hold Shift"), table.concat(held," | "))
M.shift=false; GameTooltip._lines={}; M.FireEvent("MODIFIER_STATE_CHANGED","LSHIFT",0)
held={} for _,ln in ipairs(GameTooltip._lines) do held[#held+1]=tostring(ln[1]) end
assert(has(held,"Hold Shift for help.") and not has(held,"Drag: reorder"))
-- another tooltip owns it now: Shift leaves it alone
GameTooltip:SetOwner(UIParent); GameTooltip._lines={}; M.shift=true; M.FireEvent("MODIFIER_STATE_CHANGED","LSHIFT",1); M.shift=false
assert(#GameTooltip._lines==0, "only our row tooltip is redrawn"); hover()
-- one objective left: the place alone, no "Next:" repeating it
for _,q in ipairs(M.quests) do if q.questID==7 then q.objectives[3].finished=true; q.objectives[3].numFulfilled=5 end end
lines=hover(); assert(not has(lines,"Next:") and has(lines,"The Barrens 47.0, 57.0"), table.concat(lines," | "))
for _,q in ipairs(M.quests) do if q.questID==7 then q.objectives[3].finished=false; q.objectives[3].numFulfilled=1 end end
hover()
row:GetScript("OnLeave")(row); assert(GameTooltip:GetMinimumWidth()==0, "the width is put back for other tooltips")
-- with QuestDropRates: its own tag for each item still to collect, asked by item name and quest
local asked={}
QuestDropRates={BuildObjectiveTag=function(self,name,qid,compact,tier) asked[#asked+1]={self,name,qid,compact,tier}; return "[FDB:65%]" end}
lines=hover()
assert(has(lines,"- 4/6 Prairie Wolf Paw  [FDB:65%]"), table.concat(lines," | "))
assert(#asked==1 and asked[1][1]==QuestDropRates and asked[1][2]=="Prairie Wolf Paw" and asked[1][3]==7 and asked[1][4]==true and asked[1][5]==2, "only the unfinished item objective, by name")
assert(not has(lines,"Kodo slain  ["), "a kill objective has no drop rate")
-- an addon that fails or answers oddly changes nothing and breaks nothing
QuestDropRates.BuildObjectiveTag=function() error("broken") end; lines=hover(); assert(has(lines,"- 4/6 Prairie Wolf Paw") and not has(lines,"Paw  ["))
QuestDropRates.BuildObjectiveTag=function() return 42 end; lines=hover(); assert(not has(lines,"Paw  ["))
QuestDropRates=nil
-- the "Name: n/m" form and the "n/m Name" form are both read
assert(Q:Objectives(7)[1].text=="4/6 Prairie Wolf Paw")
for _,q in ipairs(M.quests) do if q.questID==7 then q.objectives[1].text="Prairie Wolf Paw: 4/6" end end
local seen; QuestDropRates={BuildObjectiveTag=function(_,name) seen=name; return "[x]" end}
assert(Q:Objectives(7)[1].text=="4/6 Prairie Wolf Paw" and seen=="Prairie Wolf Paw", "the other form, read the same way")
QuestDropRates=nil
assert(#FP.db.errors==0)
''',
        'queue_leaves_the_games_quest_list_alone': QUEUE + r'''
local QU=FP.QueueUI
-- the user, 2026-12-23: no panel over the game's quest list; the map's corner,
-- its list button and the minimap button are enough
QuestMapFrame=M.NewFrame("Frame","QuestMapFrame")
local host=M.NewFrame("Frame",nil,QuestMapFrame); host._w,host._h=300,480; QuestMapFrame.QuestsFrame=host
local made={}; local create=CreateFrame
CreateFrame=function(kind,name,parent,...) local f=create(kind,name,parent,...); if parent==host or parent==QuestMapFrame then made[#made+1]=f end; return f end
local toggled=0; ToggleQuestLog=function() toggled=toggled+1; QuestMapFrame:Show() end
local toggle=ToggleQuestLog
M.mapID=1413
Q:SetOn(true); M.RunTimers(1)
WorldMapFrame:Show(); QuestMapFrame:Show(); host:Show()
FP.Pins.provider:RefreshAllData(); QU:Refresh(); M.RunTimers(1)
ToggleQuestLog(); Q:SetOn(false); M.RunTimers(1); Q:SetOn(true); M.RunTimers(1)
FP.Pins.provider:RefreshAllData()
CreateFrame=create
assert(#made==0, "nothing made on the game's quest list")
assert(_G.HearthAndHustleMapQueue==nil and QU.mapPanel==nil and QU.MapPanel==nil and QU.HookQuestLog==nil)
assert(ToggleQuestLog==toggle and toggled==1, "the game's quest log key is not hooked")
-- the queue on the map is the corner, shown and hidden by the map's list button
assert(QU.corner and QU.corner:IsShown(), "the corner still shows the queue")
ToggleQuestLog=nil; QuestMapFrame=nil
assert(#FP.db.errors==0, FP.db.errors[1] and FP.db.errors[1].message)
''',
        'queue_takes_the_map_corner_and_a_list_button_hides_it': QUEUE + r'''
local QU=FP.QueueUI
M.mapID=1413
WorldMapFrame:Show()
FP.Pins.provider:RefreshAllData()
local legend=FP.Pins.legend
local b=FP.Pins.listButton
assert(b and b:IsShown() and b.on, "a list button on the map")
-- queue off: the quest key, as before, with no Queue button on it
assert(legend:IsShown() and not legend.queue:IsShown() and not (QU.corner and QU.corner:IsShown()))
-- queue on: the queue in the corner at once, for the zone the map shows
-- (even when the arrow's target does not change and the map is not redrawn)
local redraw=FP.Pins.OnWaypointsChanged; FP.Pins.OnWaypointsChanged=function() end
Q:SetOn(true)
FP.Pins.OnWaypointsChanged=redraw
local c=QU.corner
assert(c and c:IsShown() and not legend:IsShown(), "the queue takes the key's place")
assert(c.list.shown=="The Barrens" and c.list.rows[1].item, "the map's zone: "..tostring(c.list.shown))
-- the map shows another zone the queue has rows in: that list
M.AddQuest({questID=9,title="Far",waypoint={1411,.5,.5},objectives={{text="Thing: 0/1",type="monster",numFulfilled=0,numRequired=1,finished=false}}})
scan(); M.RunTimers(1)
WorldMapFrame.mapID=1411; FP.Pins.provider:RefreshAllData(); assert(c.list.shown=="Map 1411", "the map's zone: "..tostring(c.list.shown))
WorldMapFrame.mapID=1413; FP.Pins.provider:RefreshAllData(); assert(c.list.shown=="The Barrens")
-- Show Queue opens the window like /hh queue
c.show:GetScript("OnClick")(c.show); assert(QU.frame:IsShown()); QU:Toggle(false)
-- Map key: the key until the map closes; its Queue button returns
c.key:GetScript("OnClick")(c.key); assert(not c:IsShown() and legend:IsShown() and legend.queue:IsShown())
FP.Pins.provider:RefreshAllData(); assert(not c:IsShown(), "stays on the key while the map is open")
legend.queue:GetScript("OnClick")(legend.queue); assert(c:IsShown() and not legend:IsShown())
c.key:GetScript("OnClick")(c.key); WorldMapFrame:GetScript("OnHide")(WorldMapFrame); WorldMapFrame:Show()
FP.Pins.provider:RefreshAllData(); assert(c:IsShown(), "the queue again next time the map opens")
-- the list button hides and shows the corner, and says what it does
GameTooltip._lines={}; b:GetScript("OnEnter")(b); assert(GameTooltip._lines[2][1]:find("hide the queue",1,true))
b:GetScript("OnClick")(b); assert(FP.settings.questMapLegend==false and not c:IsShown() and not legend:IsShown() and not b.on)
assert(b.marks[1]._color[1]==.5 and b.marks[2]._color[1]==.5, "greyed while hidden")
FP.Pins.provider:RefreshAllData(); assert(not c:IsShown(), "stays hidden")
b:GetScript("OnClick")(b); assert(FP.settings.questMapLegend==true and c:IsShown() and b.on and b.marks[1]._color[2]==1, "lit while shown")
-- queue off: the key comes back
Q:SetOn(false); M.RunTimers(1); assert(not c:IsShown() and legend:IsShown())
-- placed beside the gathering button when there is one, else beside the game's pin button
local pin=M.NewFrame("Button"); pin:Show(); WorldMapFrame.WorldMapTrackingPinButton=pin
pin.GetCenter=function() return 20,500 end; WorldMapFrame.ScrollContainer.GetCenter=function() return 400,300 end
FP.Pins:UpdateListButton(WorldMapFrame); assert(b._point[1]=="LEFT" and b._point[2]==pin and b._point[3]=="RIGHT")
local g=M.NewFrame("Button","HearthAndHustleGatherMapButton",WorldMapFrame); g:Show()
FP.Pins:UpdateListButton(WorldMapFrame); assert(b._point[2]==g and b._point[1]=="LEFT", "right of the gathering button")
pin.GetCenter=function() return 780,500 end; FP.Pins:UpdateListButton(WorldMapFrame); assert(b._point[2]==g and b._point[1]=="TOP" and b._point[3]=="BOTTOM", "below it on the right")
pin:Hide(); FP.Pins:UpdateListButton(WorldMapFrame); assert(b._point[2]==g and b._point[1]=="TOP", "below the gathering button when it sits alone at the right"); pin:Show()
g:Hide(); FP.Pins:UpdateListButton(WorldMapFrame); assert(b._point[2]==pin)
pin:Hide(); FP.Pins:UpdateListButton(WorldMapFrame); assert(b._point[1]=="TOPRIGHT")
WorldMapFrame.WorldMapTrackingPinButton=nil; _G.HearthAndHustleGatherMapButton=nil
assert(#FP.db.errors==0, FP.db.errors[1] and FP.db.errors[1].message)
''',
        'queue_moves_a_selection_in_list_order': QUEUE + r'''
local function K(...) local t={} for _,k in ipairs({...}) do t[k]=true end return t end
local function zs() local out={} for _,it in ipairs(Q:ZoneRows(Z)) do out[#out+1]=(it.row.k=="do" and "D" or "T")..it.row.q end return table.concat(out," ") end
-- quest 9's rows are on another list, in slots 2 and 9: they never move
Q:Data().rows={{q=1,k="do",z=Z},{q=9,k="do",z="Orgrimmar"},{q=1,k="turnin",z=Z},{q=2,k="do",z=Z},{q=2,k="turnin",z=Z},{q=3,k="do",z=Z},{q=3,k="turnin",z=Z},{q=4,k="do",z=Z},{q=9,k="turnin",z="Orgrimmar"},{q=4,k="turnin",z=Z}}
local function others() local r=Q:Data().rows; assert(r[2].q==9 and r[2].k=="do" and r[9].q==9 and r[9].k=="turnin", "another list's rows keep their places") end
-- first: selected rows in their list order; Turn in 2 takes its Do along
assert(Q:MoveSet(Z,K("3do","2turnin"),"first") and zs()=="D2 T2 D3 D1 T1 T3 D4 T4", zs()); others()
assert(Q:MoveSet(Z,K("1do","1turnin"),"last") and zs()=="D2 T2 D3 T3 D4 T4 D1 T1", zs())
assert(Q:MoveSet(Z,K("3do"),"first") and zs()=="D3 D2 T2 T3 D4 T4 D1 T1", zs())
assert(Q:MoveSet(Z,K("4do"),"before","3turnin") and Q:MoveSet(Z,K("1do"),"before","4turnin") and zs()=="D3 D2 T2 D4 T3 D1 T4 T1", zs())
assert(not Q:MoveSet(Z,K("3do","2do"),"first"), "already first: no change")
-- planning a move changes nothing, and names what would come along
local plan,slots,carried=Q:PlanMove(Z,K("1turnin"),"first")
assert(zs()=="D3 D2 T2 D4 T3 D1 T4 T1" and #carried==1 and carried[1].q==1 and carried[1].k=="do" and #plan==#slots)
local _,_,c3=Q:PlanMove(Z,K("3do"),"last"); assert(#c3==1 and c3[1].k=="turnin", "a Do put below its Turn in takes it along")
assert(Q:PlanMove(Z,{},"first")==nil)
local m0,c0=Q:MoveSet(Z,K("2turnin"),"before","2do"); assert(not m0 and #c0==0 and zs()=="D3 D2 T2 D4 T3 D1 T4 T1", "no change: nothing came along "..zs())
-- after and before a row; Turn in 1 takes its Do along, Turn in 4 too
local moved,came=Q:MoveSet(Z,K("1turnin"),"after","3turnin")
assert(moved and #came==1 and came[1].k=="do" and zs()=="D3 D2 T2 D4 T3 D1 T1 T4", "Do 1 came along: "..zs())
assert(Q:MoveSet(Z,K("4turnin"),"before","3do") and zs()=="D4 T4 D3 D2 T2 T3 D1 T1", zs())
-- an anchor that is itself selected puts them last; Do 3 below its turn-in takes the turn-in along
assert(Q:MoveSet(Z,K("3do"),"after","3do") and zs()=="D4 T4 D2 T2 D1 T1 D3 T3", zs()); others()
assert(not Q:MoveSet(Z,{},"first") and not Q:MoveSet(Z,K("77do"),"first") and zs()=="D4 T4 D2 T2 D1 T1 D3 T3")
-- with rows out of sight (quest 1's finished Do), only the shown rows move, into the places they held
M.complete[1]=true
local function shown(row) return not (row.q==1 and row.k=="do") end
assert(Q:MoveSet(Z,K("1turnin"),"first",nil,shown) and zs()=="T1 D4 T4 D2 D1 T2 D3 T3", zs()); others()
-- and a repair does not undo it: a finished Do's place no longer matters
Q:Repair(); assert(zs()=="T1 D4 T4 D2 D1 T2 D3 T3", zs())
-- at load nothing is reordered, even an unfinished Do below its turn-in
M.complete[1]=nil; Q:Repair(true); assert(zs()=="T1 D4 T4 D2 D1 T2 D3 T3", zs())
Q:OnInit(); assert(zs()=="T1 D4 T4 D2 D1 T2 D3 T3", "loading reorders nothing: "..zs())
Q:Repair(); assert(zs()=="D4 T4 D2 D1 T1 T2 D3 T3", "once the log is known it is: "..zs())
assert(#FP.db.errors==0)
''',
        'queue_window_selects_moves_and_drags_like_files': QUEUE + UIH + r'''
local QU=FP.QueueUI
UIParent._h=1000
Q:SetOn(true)
Q:Data().rows={{q=1,k="do",z=Z},{q=1,k="turnin",z=Z},{q=2,k="do",z=Z},{q=2,k="turnin",z=Z},{q=3,k="do",z=Z},{q=3,k="turnin",z=Z},{q=4,k="do",z=Z},{q=4,k="turnin",z=Z}}
cmd("queue"); local f=QU.frame; assert(f:IsShown() and FP.settings.queueWindow.shown)
M.RunTimers(1); QU:Refresh()
local l=QU.list; local rows=l.rows
assert(l.count==24, "tall enough for 24 rows: "..l.count)
assert(rows[1].item.key=="1do" and rows[1].tag:GetText()=="Do" and rows[2].tag:GetText()=="Turn in" and rows[1].num:GetText()=="1")
rows[1]._top=500
assert(not l.first:IsEnabled() and l.selText:GetText():find("click a row",1,true), "nothing selected: the move bar waits")
-- a click selects; Ctrl-click and Cmd-click add or take away one
click(l,5); assert(selected(l)=="3do" and not P.choice, "a click selects, it does not send the arrow")
click(l,3,{ctrl=true}); click(l,8,{meta=true}); assert(selected(l)=="2do 3do 4turnin", selected(l))
click(l,8,{meta=true}); assert(selected(l)=="2do 3do" and l.selText:GetText()=="2 selected")
-- Put first: in their list order, not the order they were clicked
l.first:GetScript("OnClick")(l.first); M.RunTimers(1)
assert(shape()=="D2 D3 D1 T1 T2 T3 D4 T4", shape()); assert(selected(l)=="2do 3do", "the selection stays")
-- Shift-click: a range from the last row clicked
click(l,3); click(l,1,{shift=true}); assert(selected(l)=="2do 3do 1do", selected(l))
click(l,4,{shift=true,ctrl=true}); assert(selected(l)=="2do 3do 1do 1turnin", "Shift with Ctrl adds the range")
click(l,6,{ctrl=true}); click(l,8,{shift=true}); assert(selected(l)=="3turnin 4do 4turnin", "a Shift-click alone replaces the selection: "..selected(l))
-- Put first with a Turn in alone: its Do comes along, and the window and chat say so
click(l,8); assert(selected(l)=="4turnin")
l.first:GetScript("OnClick")(l.first); M.RunTimers(1)
assert(shape()=="D4 T4 D2 D3 D1 T1 T2 T3", shape())
assert(selected(l)=="4do 4turnin", "what came along joins the selection: "..selected(l))
assert(l.selText:GetText():find("Do: Quest 4 came along",1,true), l.selText:GetText())
local said=false; for _,c in ipairs(M.Chat()) do if tostring(c):find("Do: Quest 4 came along: on one list",1,true) then said=true end end; assert(said)
M.now=M.now+9; QU:Fill(l); assert(l.selText:GetText()=="2 selected", "the notice fades")
l.last:GetScript("OnClick")(l.last); assert(shape()=="D2 D3 D1 T1 T2 T3 D4 T4", shape())
-- the keys: a click gives the list the keyboard, only while the cursor is over its window
local function key(k,mods)
 mods=mods or {}; M.shift,M.ctrl,M.meta=mods.shift,mods.ctrl,mods.meta
 l.keys:GetScript("OnKeyDown")(l.keys,k); local passed=l.keys._propagate
 l.keys:GetScript("OnKeyUp")(l.keys,k); M.shift,M.ctrl,M.meta=nil,nil,nil
 return passed
end
f._mouseOver=true
click(l,1); assert(l.listening and l.keys._keyboard and l.focus=="2do" and rows[1].ring[1]:IsShown())
assert(key("W")==true and selected(l)=="2do", "keys it does not use go on to the game")
assert(key("DOWN")==false and l.focus=="3do" and selected(l)=="3do", "Down moves and selects")
assert(l.keys._propagate==true, "after the key goes up, keys pass again")
key("DOWN",{shift=true}); assert(l.focus=="1do" and selected(l)=="3do 1do", "Shift+Down extends")
key("UP",{ctrl=true}); assert(l.focus=="3do" and selected(l)=="3do 1do", "Ctrl+Up moves without selecting")
key("SPACE"); assert(selected(l)=="1do", "Space toggles the row: "..selected(l))
key("SPACE"); key("DOWN"); assert(selected(l)=="1do")
-- Enter picks up; Up/Down move the line; Enter puts down
key("ENTER"); assert(l.drag and l.drag.keys and l.drag.slot==3 and l.selText:GetText():find("Enter: put down",1,true))
assert(QU.preview:IsShown() and QU.preview.title:GetText()=="[20] Quest 1" and not QU.preview.badge:IsShown())
key("DOWN"); key("DOWN"); key("DOWN"); assert(l.drag.slot==6 and l.dropLine:IsShown())
for _=1,12 do key("DOWN") end; assert(l.drag.slot==l.openCount+1, "the line stops below the last row")
for _=1,12 do key("UP") end; assert(l.drag.slot==1, "and above the first")
for _=1,5 do key("DOWN") end; assert(l.drag.slot==6)
assert(key("W")==false, "while carrying rows, other keys wait")
key("ENTER"); M.RunTimers(1)
assert(not l.drag and not QU.preview:IsShown() and shape()=="D2 D3 T2 D1 T1 T3 D4 T4", "Do 1 below its Turn in takes it along: "..shape())
assert(l.selText:GetText():find("Turn in: Quest 1 came along",1,true) and l.focus=="1do")
-- a Turn in carried above its Do: the preview says the Do comes along; Escape cancels
key("DOWN"); assert(l.focus=="1turnin", tostring(l.focus))
key("ENTER"); key("UP"); key("UP"); key("UP")
assert(l.drag.slot==2 and QU.preview.more:GetText():find("+ Do: Quest 1 comes along",1,true), QU.preview.more:GetText())
assert(key("ESCAPE")==false and not l.drag and shape()=="D2 D3 T2 D1 T1 T3 D4 T4", "Escape cancels, and the window stays")
-- the cursor off the window: arrows go to the game; Escape without a drag gives the keyboard back
f._mouseOver=false; assert(key("DOWN")==true and l.focus=="1turnin")
f._mouseOver=true; assert(key("ESCAPE")==true and not l.listening and not l.keys._keyboard, "Escape lets go, and the window closes as usual")
-- a click elsewhere, or combat, gives the keyboard back; in combat it is not taken
click(l,1); f._mouseOver=false; M.FireEvent("GLOBAL_MOUSE_DOWN"); assert(not l.listening and not l.keys._keyboard)
f._mouseOver=true; click(l,1); M.FireEvent("PLAYER_REGEN_DISABLED"); assert(not l.listening)
M.combatLockdown=true; click(l,1); assert(not l.listening and not l.keys._keyboard); M.combatLockdown=false
-- Escape cancels a mouse drag too
local was=shape(); click(l,1); drag(l,1,6,true); assert(l.drag and not l.drag.keys)
assert(key("ESCAPE")==false and not l.drag and shape()==was and not QU.preview:IsShown())
release(l,1); assert(shape()==was and selected(l)=="2do", "the release after a cancel does nothing")
f._mouseOver=false; M.FireEvent("GLOBAL_MOUSE_DOWN")
-- a double-click sends the arrow to that quest now
local n2; for i,r in ipairs(rows) do if r.item and r.item.key=="2do" then n2=i end end
click(l,n2,{quick=true}); click(l,n2); assert(at()==2 and P.choice.questID==2, "double-click: arrow there")
assert(rows[2].item.row.q~=2)
click(l,2,{quick=true}); click(l,2,{shift=true,quick=true}); click(l,2,{ctrl=true}); assert(P.choice.questID==2, "a Shift- or Ctrl-click is no double-click")
-- drag one unselected row: it alone moves, and the window may be scaled
f:SetScale(2)
Q:Data().rows={{q=1,k="do",z=Z},{q=1,k="turnin",z=Z},{q=2,k="do",z=Z},{q=2,k="turnin",z=Z},{q=3,k="do",z=Z},{q=3,k="turnin",z=Z},{q=4,k="do",z=Z},{q=4,k="turnin",z=Z}}
QU:Refresh(); click(l,1)
drag(l,5,2,true)
assert(l.drag and QU.preview:IsShown() and l.dropLine:IsShown() and selected(l)=="3do", "dragging shows where it goes")
assert(QU.preview.tag:GetText()=="Do" and QU.preview.title:GetText()=="[20] Quest 3" and not QU.preview.badge:IsShown(), "a copy of the row")
local arrowBefore=P.choice
release(l,5); M.RunTimers(1)
assert(shape()=="D1 D3 T1 D2 T2 T3 D4 T4", shape()); assert(not QU.preview:IsShown() and P.choice==arrowBefore, "the release is no click")
-- drag a selection: all of it moves, in order, before the row under the drop
click(l,2); click(l,6,{ctrl=true}); drag(l,6,8,true)
assert(QU.preview.badge:IsShown() and QU.preview.count:GetText()=="2" and QU.preview.more:GetText():find("and 1 more",1,true), "a count badge for more rows")
release(l,6); M.RunTimers(1)
assert(shape()=="D1 T1 D2 T2 D4 D3 T3 T4", shape())
-- dropped onto its own selection: nothing moves
click(l,2); click(l,3,{ctrl=true}); local was=shape(); drag(l,2,3); assert(shape()==was, "dropped on itself: "..shape())
-- a small wobble while clicking is no drag; a release on another row is no click
click(l,5); M.cursorY=rowY(l,1); press(l,1); M.cursorY=M.cursorY+2*2; l:GetScript("OnUpdate")(l,.01)
assert(not l.drag); release(l,1); assert(selected(l)==rows[1].item.key, "it was a click")
M.now=M.now+1; M.cursorY=rowY(l,4); press(l,4); release(l,6); assert(selected(l)==rows[1].item.key, "pressed on one row, let go on another: no click")
-- a release the row never hears still ends the drag
QU:Refresh(); drag(l,1,9,true); assert(l.drag); M.mouseDown=false; l:GetScript("OnUpdate")(l,.01); assert(not l.drag and not l:GetScript("OnUpdate"))
assert(FP.db.queueui.drags>=3 and FP.db.queueui.drops>=3, "receipts for the next in-game check")
-- rows folded away keep their places when the shown rows move
local hid=rows[1].item.row.q; local fold=Q:Index(hid,rows[1].item.row.k); assert(fold==1)
M.unwatched={[hid]=true}; FP:Fire("QUEUE_CHANGED"); M.RunTimers(1); QU:Refresh()
click(l,3); l.first:GetScript("OnClick")(l.first)
assert(Q:Data().rows[1].q==hid, "the unticked quest's row stayed in its slot")
M.unwatched={}; FP:Fire("QUEUE_CHANGED"); M.RunTimers(1); QU:Refresh()
-- a selected row whose quest leaves the queue leaves the selection
click(l,1); local gone=rows[1].item.row.q; Q:Remove(gone); M.RunTimers(1); M.now=M.now+9; QU:Refresh()
assert(next(l.sel)==nil and l.selText:GetText():find("click a row",1,true)); Q:Add(gone)
-- right-click a selection: take both quests out of the queue
f:SetScale(1); QU:Refresh(); click(l,1); click(l,3,{ctrl=true})
local q1,q3=rows[1].item.row.q,rows[3].item.row.q
release(l,3,"RightButton"); local m=QU.menu; assert(m:IsShown() and m.title:GetText()=="2 rows selected")
local take; for i,e in ipairs(m.entries) do if e[1]:find("quests out of the queue",1,true) then take=m.buttons[i] end end
assert(take); take:GetScript("OnClick")(take); M.RunTimers(1)
assert(not Q:Has(q1) and not Q:Has(q3) and FP.API.IsOnQuest(q1) and next(l.sel)==nil)
QU:Refresh(); assert(QU.addAll:IsEnabled()); QU.addAll:GetScript("OnClick")(QU.addAll); assert(Q:Has(q1) and Q:Has(q3))
-- unticked and finished rows fold under the list
M.unwatched={[4]=true}; FP:Fire("QUEUE_CHANGED"); M.RunTimers(1); QU:Refresh()
local hdr; for i,r in ipairs(rows) do if r.item and r.item.header then hdr=i end end
assert(hdr==7 and rows[hdr].title:GetText():find("(2)",1,true) and not rows[hdr+1]:IsShown(), "folded")
click(l,hdr); assert(rows[hdr+1]:IsShown() and rows[hdr+1].item.row.q==4 and rows[hdr+1].num:GetText()=="")
-- more rows than fit: the wheel, the scrollbar track and its thumb
for i=10,30 do quest(i,.5,.5) end; scan(); QU:Refresh()
assert(#l.display>l.count and l.track:IsShown() and rows[1].item.number==1)
l:GetScript("OnMouseWheel")(l,-1); assert(l.offset==3 and rows[1].item.number==4 and l.caption:GetText():find("rows 4",1,true), "the wheel scrolls three rows")
l.thumb._top=400; M.cursorY=0; l.track:GetScript("OnClick")(l.track); assert(l.offset>3, "a click below the thumb pages down")
M.mouseDown=true; M.cursorY=300; l.thumb:GetScript("OnMouseDown")(l.thumb); M.cursorY=200; l:GetScript("OnUpdate")(l,.01); assert(l.offset==#l.display-l.count, "dragging the thumb down")
M.mouseDown=false; l:GetScript("OnUpdate")(l,.01); assert(not l.thumbDrag)
-- the corner grip resizes; the size is kept
f:SetSize(520, QU:Top()+48+10*20+58); QU.grip:GetScript("OnMouseDown")(QU.grip); assert(f._sizing=="BOTTOMRIGHT")
QU.grip:GetScript("OnMouseUp")(QU.grip); assert(l.count==10 and FP.settings.queueWindow.w==520 and rows[1]:GetWidth()==520-16-14)
cmd("queue"); assert(not f:IsShown() and not FP.settings.queueWindow.shown)
assert(#FP.db.errors==0)
''',
        'queue_minimap_button_opens_the_window_and_moves_round_the_edge': hub + QUEUE + r'''
local QU=FP.QueueUI
local b=QU.minimapButton
assert(b and b:IsShown() and b:GetParent()==Minimap and not b.on, "on the minimap at login, dim while the window is closed")
local function placed() return b._point[2]==Minimap and b._point[1]=="CENTER" end
-- the default place: 240 degrees, just outside the edge (radius 70 + 6)
assert(placed() and math.abs(b._point[4]-math.cos(math.rad(240))*76)<.01 and math.abs(b._point[5]-math.sin(math.rad(240))*76)<.01)
-- click: the window, like /hh queue; click again: closed
b:GetScript("OnClick")(b); assert(QU.frame:IsShown() and b.on and b.marks[1]._color[2]==1, "lit while open")
GameTooltip._lines={}; b:GetScript("OnEnter")(b); assert(GameTooltip._lines[2][1]:find("close",1,true))
b:GetScript("OnClick")(b); assert(not QU.frame:IsShown() and not b.on and b.marks[1]._color[2]==.6)
GameTooltip._lines={}; b:GetScript("OnEnter")(b); assert(GameTooltip._lines[2][1]:find("open the queue window",1,true))
-- closed some other way (its X, Escape, /hh queue): the button follows
QU:Toggle(true); assert(b.on); QU.frame:Hide(); assert(not b.on, "Escape closes it: the button dims")
-- drag: round the edge, and it stays there
Minimap.GetCenter=function() return 1000,600 end
b:GetScript("OnDragStart")(b); M.cursorX,M.cursorY=1000,700; b:GetScript("OnUpdate")(b)
assert(FP.settings.queueWindow.angle==90 and math.abs(b._point[4])<.01 and math.abs(b._point[5]-76)<.01, "at the top")
M.cursorX,M.cursorY=900,600; b:GetScript("OnUpdate")(b); assert(FP.settings.queueWindow.angle==180)
b:GetScript("OnDragStop")(b); assert(b:GetScript("OnUpdate")==nil)
QU:UpdateMinimapButton(); assert(math.abs(b._point[4]+76)<.01, "the place is kept")
-- the Settings switch hides and shows it
page("queue"); check("queueButton",false); assert(not b:IsShown() and FP.settings.queueWindow.button==false)
check("queueButton",true); assert(b:IsShown())
Minimap.GetCenter=nil
assert(#FP.db.errors==0)
''',
        'queue_arrow_order_puts_the_quests_before_or_after_saved_places': hub + QUEUE + r'''
local QU,W=FP.QueueUI,FP.Waypoints
Q:SetOn(true); M.RunTimers(1); P:Auto("t")
assert(at()==2, "the queue's first row")
-- a place found with Find: in front, the arrow goes there now
local kray=W:Add(1413,.30,.30,"Kray (Journeyman Alchemist)",{source={type="find"}})
P:Auto("t"); assert(W:GetActive()==kray)
cmd("queue"); M.RunTimers(1); QU:Refresh()
local o=QU.order
local function labels() local t={} for i,r in ipairs(o.rows) do if r:IsShown() and r.entry then t[#t+1]=r.num:GetText()..r.text:GetText()..(r.entry.active and "*" or "") end end return table.concat(t," | ") end
assert(labels()=="1.Kray (Journeyman Alchemist)* | 2.Quest queue", labels())
-- double-click a quest row: the quests go in front, the place waits behind them
local l=QU.list
M.now=(M.now or 0)+10
local row; for _,r in ipairs(l.rows) do if r.item and r.item.key=="2do" then row=r end end
row:GetScript("OnMouseDown")(row,"LeftButton"); row:GetScript("OnMouseUp")(row,"LeftButton")
row:GetScript("OnMouseDown")(row,"LeftButton"); row:GetScript("OnMouseUp")(row,"LeftButton")
assert(at()==2 and kray.behind, "the arrow on the quest, the alchemist behind")
local said=false; for _,line in ipairs(M.Chat()) do if tostring(line):find("After the quests: Kray",1,true) then said=true end end; assert(said)
QU:Refresh(); assert(labels()=="1.Quest queue* | 2.Kray (Journeyman Alchemist)", labels())
-- working in the quest area (the step's waypoint gone): the place still waits
P.waiting={questID=2,kind="objective",objIndex=1,mapID=1413,x=.46,y=.56,radius=35}; W:RemoveBySource("plan")
assert(W:GetActive()==nil and P:Busy(), "the alchemist does not take the arrow mid-quest")
local e=W:Order(); assert(e[1].quests and e[1].active and not e[2].active, "the quests row holds the arrow while working")
FP.cdb.activeId=kray.id; assert(W:GetActive()==nil, "even when it was the chosen one")
-- guidance paused while working here: the queue is not steering, so the place is next
P.paused=true; assert(W:GetActive()==kray); P.paused=nil
P.waiting=nil; FP.cdb.activeId=nil
-- nothing left to show here: the place is next, and says so
P.paused=true; W:RemoveBySource("plan")
assert(W:GetActive()==kray and select(1,P:Guidance())=="Next after the quests")
-- the quests have a step again: it takes the arrow back
P.paused=nil; P:Auto("t"); assert(at()==2 and W:GetActive()~=kray)
-- with nothing to show, a place in front comes before one behind
do
 P.paused=true; W:RemoveBySource("plan"); local inn=W:Add(1413,.6,.2,"Inn",{source={type="find"},activate=false})
 assert(W:GetActive()==inn, "in front before behind"); W:Remove(inn.id); P.paused=nil; P:Auto("t")
end
-- drag the alchemist above the quests: in front, the arrow goes there
o._top=500; QU:FillOrder(o)
local r2=o.rows[2]; assert(r2.entry.key=="wp"..kray.id)
M.mouseDown=true; M.cursorY=466; r2:GetScript("OnMouseDown")(r2,"LeftButton")
M.cursorY=484; o:GetScript("OnUpdate")(o); assert(o.drag and o.dropLine:IsShown() and o.slot==1)
M.mouseDown=false; r2:GetScript("OnMouseUp")(r2,"LeftButton")
assert(not kray.behind and W:GetActive()==kray and labels()=="1.Kray (Journeyman Alchemist)* | 2.Quest queue", labels())
P:Auto("t"); assert(W:GetActive()==kray, "a place in front holds the arrow")
assert(o.rows[1].mark:IsShown() and not o.rows[2].mark:IsShown(), "the arrow's row is marked")
-- a small wobble is a click, not a drag
M.mouseDown=true; M.cursorY=466; o.rows[2]:GetScript("OnMouseDown")(o.rows[2],"LeftButton"); M.cursorY=463; o:GetScript("OnUpdate")(o)
assert(not o.drag); M.mouseDown=false; o.rows[2]:GetScript("OnMouseUp")(o.rows[2],"LeftButton"); assert(W:GetActive()==kray and o.sel=="quests" and o.lastKey=="quests")
-- pressed on one row, let go on another: not a click
o.lastKey=nil; o.rows[1]:GetScript("OnMouseDown")(o.rows[1],"LeftButton"); o.rows[2]:GetScript("OnMouseUp")(o.rows[2],"LeftButton")
assert(o.lastKey==nil and o.sel=="quests")
-- double-click the quests row: the quests first again
M.now=M.now+10; local q=o.rows[2]
q:GetScript("OnMouseDown")(q,"LeftButton"); q:GetScript("OnMouseUp")(q,"LeftButton")
q:GetScript("OnMouseDown")(q,"LeftButton"); q:GetScript("OnMouseUp")(q,"LeftButton")
assert(kray.behind and W:GetActive()~=kray and at()==2)
-- double-click the alchemist: go now
M.now=M.now+10; local k=o.rows[2]; assert(k.entry.key=="wp"..kray.id)
k:GetScript("OnMouseDown")(k,"LeftButton"); k:GetScript("OnMouseUp")(k,"LeftButton")
k:GetScript("OnMouseDown")(k,"LeftButton"); k:GetScript("OnMouseUp")(k,"LeftButton")
assert(not kray.behind and W:GetActive()==kray)
-- two clicks far apart are not a double-click
W:PutQuestsFirst(); P:Auto("t"); QU:FillOrder(o); k=o.rows[2]
k:GetScript("OnMouseDown")(k,"LeftButton"); k:GetScript("OnMouseUp")(k,"LeftButton"); M.now=M.now+1
k:GetScript("OnMouseDown")(k,"LeftButton"); k:GetScript("OnMouseUp")(k,"LeftButton"); assert(kray.behind)
-- finding an NPC (Find, /hh find) while the quests are first: it goes in front, the arrow goes there now
W:PutQuestsFirst(); P:Auto("t"); assert(at()==2)
local found=FP.Finder:Guide({point={mapID=1413,x=.7,y=.7},entry={id=3009,name="Zayus",title="Weapon Master"},key="npc3009"})
P:Auto("t"); assert(found and not found.behind and W:GetActive()==found, "a found NPC jumps ahead of the queue")
QU:FillOrder(o); assert(o.entries[1].wps[1]==found and o.entries[1].active and o.entries[2].quests, labels())
-- arriving there: it is gone and the arrow is back on the quests, not on a place waiting behind
M.px,M.py=.7,.7; FP.Pos:Refresh(true); W:OnPosition(FP.Pos.cache); P:Auto("t")
assert(not W:Get(found.id) and at()==2, "back to the queue after arriving")
M.px,M.py=.45,.55; FP.Pos:Refresh(true); P:Auto("t")
assert(not W:Get(kray.id), "a new Find replaces the last one, as before")
kray=W:Add(1413,.30,.30,"Kray (Journeyman Alchemist)",{source={type="find"},activate=false}); W:PutQuestsFirst(); P:Auto("t")
-- /hh way lists the same order in chat, the arrow's entry starred
local before=#M.Chat(); cmd("way")
local out={} for i=before+1,#M.Chat() do out[#out+1]=tostring(M.Chat()[i]) end
local text=table.concat(out,"\n")
assert(text:find("Arrow order",1,true) and text:find("* 1. Quest queue — Thing 0/1",1,true) and text:find("2. #"..kray.id.." Kray",1,true) and text:find("(after the quests)",1,true), text)
-- a click on the map's pin: go now
W:PutQuestsFirst(); P:Auto("t")
local pin=CreateFromMixins(HearthAndHustleMapPinMixin); pin.wp=kray; pin:OnClick("LeftButton")
assert(not kray.behind and W:GetActive()==kray)
-- a paused place (Resume guidance) stays paused unless it is moved itself
local inn=W:Add(1413,.6,.2,"Innkeeper",{source={type="find"}}); P:ResumeGuidance(); P:Auto("t")
assert(inn.suspended and kray.suspended and at()==2)
QU:FillOrder(o); assert(labels():find("Quest queue*",1,true) and o.entries[#o.entries].paused)
-- dragged onto its own place: nothing changes, it stays paused
local n=#o.entries; local pr=o.rows[n]; assert(pr.entry.paused)
M.mouseDown=true; M.cursorY=484-(n-1)*18; pr:GetScript("OnMouseDown")(pr,"LeftButton"); M.cursorY=M.cursorY-7; o:GetScript("OnUpdate")(o)
assert(o.drag); M.mouseDown=false; pr:GetScript("OnMouseUp")(pr,"LeftButton"); assert(o.entries[n].paused and at()==2, "a drop where it was is no move")
-- dragged above the quests: unpaused, in front, the arrow goes there; the other stays paused
M.mouseDown=true; M.cursorY=484-(n-1)*18; pr=o.rows[n]; local moving=pr.entry.wps[1]; pr:GetScript("OnMouseDown")(pr,"LeftButton"); M.cursorY=484; o:GetScript("OnUpdate")(o)
M.mouseDown=false; pr:GetScript("OnMouseUp")(pr,"LeftButton")
assert(not moving.suspended and not moving.behind and W:GetActive()==moving)
local other=(moving==inn) and kray or inn; assert(other.suspended, "only the moved place is unpaused")
-- two places in front: the one holding the arrow is listed first
W:GoNow(other.id); QU:FillOrder(o); assert(o.entries[1].wps[1]==other and o.entries[2].wps[1]==moving)
W:SetActive(moving.id); QU:FillOrder(o); assert(o.entries[1].wps[1]==moving, labels())
W:PutQuestsFirst(); P:Auto("t"); QU:FillOrder(o)
-- right-click: remove a place
QU:FillOrder(o); local last=o.rows[#o.entries]; last:GetScript("OnMouseUp")(last,"RightButton")
local menu=QU.menu; assert(menu:IsShown())
for _,b in ipairs(menu.buttons) do if b:IsShown() and b:GetText()=="Remove this place" then b:GetScript("OnClick")(b) end end
assert(#W.list==2, "one place gone, one place and the quest step left")
-- more than four entries: four rows, the wheel scrolls
for i=1,4 do W:Add(1413,.1*i,.1,"Place "..i,{source={type="find"},activate=false}) end
QU:Refresh(); QU:FillOrder(o); assert(#o.entries==6 and o.rows[4]:IsShown() and (not o.rows[5] or not o.rows[5]:IsShown()))
o:GetScript("OnMouseWheel")(o,-1); assert(o.offset==1 and o.rows[1].num:GetText()=="2.")
-- the list below moves down to make room, and nothing overlaps
assert(QU:Top()==70+16+4*18+6 and l.zoneBar._point[5]==-QU:Top())
assert(#FP.db.errors==0)
''',
        'queue_page_and_commands_change_nothing_until_a_click': hub + QUEUE + r'''
local settings,character=snapshot(FP.settings),snapshot(FP.cdb)
page("queue"); assert(H.selected=="queue" and H.controls.queueRows)
assert(snapshot(FP.settings)==settings and snapshot(FP.cdb)==character, "opening the page changes nothing")
assert(not H.controls.queueOn:GetChecked())
check("queueOn",true); assert(Q:IsOn() and #Q:Data().rows==8)
H:Refresh(); assert(H.controls.queueRows.rows[1].item and #H.controls.queueUnqueued.items==0)
Q:Remove(4); H:Refresh(); assert(#H.controls.queueUnqueued.items==1)
selectRow("queueUnqueued"); click("queueAdd"); assert(Q:Has(4))
click("queueClear"); assert(#Q:Data().rows==8, "emptying asks first")
H.confirmYes:GetScript("OnClick")(); assert(#Q:Data().rows==0 and Q:Data().skip[1])
quest(30,.5,.5); scan(); assert(shape()=="D30 T30", "after emptying, new quests are still added")
cmd("queue list"); cmd("queue off"); assert(not Q:IsOn()); cmd("queue on"); assert(Q:IsOn())
cmd("queue nonsense")
FP.Panel.queueButton:GetScript("OnClick")(); assert(FP.QueueUI.frame:IsShown())
assert(#FP.db.errors==0)
''',
    }
