"""Rare hunt (/hh hunt, v0.36.0). Mock-only.

The request (2026-12-05): a level 38 hunter looking for Broken Tooth in the Badlands
wants the known spawn places on the minimap and the arrow leading round them, "run a
loop and look for him, and if he isn't there... I could layerswap, and then
rinse/repeat".

The fixture is the record itself: creature 2850 as QuestieDB Forever 1.1.4 lists it
(four places in area 3, level 37-60, rank 4), on a Badlands of the real size (2487.8 by
1658.5 yards, fitted from 37 creatures against the Classic spawn rows on 2026-12-06),
so two of the four places are 41 yards apart exactly as in the game. Creature GUIDs
have the shape read from the owner's saved data (Creature-0-6829-0-54-<id>-<spawn>).
"""

HUNT = r'''
local H,W,Pins=FP.Hunt,FP.Waypoints,FP.Pins
local BW,BH=2487.8,1658.5
local vec=CreateVector2D
C_Map.GetWorldPosFromMapPos=function(mapID,v) if mapID==1418 then return 0,vec(-v.y*BH,-v.x*BW) end return 1,vec(10000-v.y*10000,10000-v.x*10000) end
C_Map.GetMapWorldSize=function(mapID) if mapID==1418 then return BW,BH end return 10000,10000 end
C_Map.GetMapInfo=function(id) return {mapID=id,name=(id==1418 and "Badlands" or id==1434 and "Stranglethorn Vale" or id==1413 and "The Barrens" or ("Map "..id)),mapType=3,parentMapID=1415} end
UnitPlayerControlled=function(unit) return M.units[unit] and M.units[unit].controlled or false end
local scattered={};for i=1,40 do scattered[i]={5+(i%8)*11,5+math.floor(i/8)*14} end
local data={Quest={},Object={},Item={},Npc={
 [2850]={name="Broken Tooth",minLevel=37,maxLevel=60,rank=4,spawns={[3]={{59.69,29.37},{59.68,26.92},{53.65,15.53},{45.8,36.5}}}},
 [2851]={name="Snaggletooth",minLevel=30,maxLevel=30,spawns={[3]={{10,10}}}},
 [731]={name="King Bangalash",minLevel=43,maxLevel=43,rank=4,spawns={[33]={{38.2,35.6}}}},
 [6490]={name="Azshir the Sleepless",rank=2,spawns={[796]={{-1,-1}}}},
 [2727]={name="Crag Coyote",minLevel=35,maxLevel=36,spawns={[3]=scattered}},
 [2752]={name="Rumbler",rank=4,minLevel=45,maxLevel=45,spawns={[3]={{20,60}}}},
 [248463]={name="Rumbler",minLevel=40,maxLevel=41,spawns={[3]={{30,70}}}},
 [391]={name="Old Murk-Eye",rank=4,spawns={[3]={{30,80}}},waypoints={[3]={{{30,80},{32,82}}}}},
 [9000]={name="Nowhere Man"},
 [9200]={name="Young Rumbler",spawns={[3]={{80,80}}}},
 [9100]={name="Nine Places",rank=4,spawns={[3]={{10,10},{90,12},{50,50},{12,88},{88,90},{30,30},{70,28},{28,72},{72,70}}}},
}}
local support={private={areaIdToUiMapId="return {[3]=1418,[33]=1434,[85]=1420,[796]=435}",dungeons={[796]={"Scarlet Monastery",nil,85,{{85,82.6,33.8}}}}}}
LibQuestieDB={flavor={expansion="Forever"},readMode="baked",RequireContract=function(v)return v==1 end,Support={Get=function()return support end}}
for _,kind in ipairs({"Quest","Npc","Object","Item"}) do
 local k=kind
 LibQuestieDB[k]={Get=function(id,key) return data[k][id] and data[k][id][key] end,
  GetAllIds=function() local ids={};for id in pairs(data[k]) do ids[#ids+1]=id end;table.sort(ids);return ids end}
end
M.quests={}
local function stand(x,y,map) M.mapID=map or 1418;M.px=x/100;M.py=y/100;FP.Pos:Refresh(true);M.Tick(1) end
local function said(text) local n=0;for _,line in ipairs(M.Chat()) do if tostring(line):find(text,1,true) then n=n+1 end end;return n end
local function hush() M.chat={};M.notices={};M.played={} end
local function hunt() return FP.cdb.hunt end
local function marks() local out={};for _,wp in ipairs(W.list) do if wp.source and wp.source.type=="hunt" then out[#out+1]=wp end end;return out end
local function open() local n=0;for _,s in ipairs(hunt().stops) do if s.lap~=hunt().lap then n=n+1 end end;return n end
local function stopAt(i) local s=hunt().stops[i];return s.x*100,s.y*100 end
local function arrowOn() local a=W:GetActive();if a and a.source and a.source.type=="hunt" then return a.source.stop end end
local function creature(unit,id,spawn,extra)
 local u={name="Crag Coyote",level=36,guid="Creature-0-6829-0-54-"..id.."-"..spawn}
 for k,v in pairs(extra or {}) do u[k]=v end
 M.SetUnit(unit,u)
 if unit:find("^nameplate") then M.FireEvent("NAME_PLATE_UNIT_ADDED",unit) elseif unit=="target" then M.FireEvent("PLAYER_TARGET_CHANGED") else M.FireEvent("UPDATE_MOUSEOVER_UNIT") end
end
local function near(a,b,tol) return math.abs(a-b)<=(tol or 1e-4) end
stand(58,30)
'''

# A second login on the saved character.
BOOT2 = r'''
local function boot()
 M.frames,M.timers,M.tickers={},{},{}
 local nextFP={}
 for line in io.lines("HearthAndHustle/HearthAndHustle.toc") do
  line=line:gsub("\r","")
  if line:match("%.lua$") then assert(loadfile("HearthAndHustle/"..line:gsub("\\","/")))("HearthAndHustle",nextFP) end
 end
 M.FireEvent("ADDON_LOADED","HearthAndHustle");M.FireEvent("PLAYER_LOGIN");M.RunTimers(10);M.RunTimers(2)
 return nextFP
end
'''


def cases(hub):
    return {
        # the request itself
        'rare_hunt_broken_tooth_puts_its_spawn_places_on_the_map_and_the_arrow_on_the_nearest': HUNT + r'''
cmd("hunt broken tooth")
local h=assert(hunt(),"no hunt started")
assert(h.name=="Broken Tooth" and #h.ids==1 and h.ids[1]==2850 and h.places==4)
assert(h.minLevel==37 and h.maxLevel==60 and h.rank==4)
-- the two places 41 yards apart share one stop, at their middle
assert(#h.stops==3,"stops: "..#h.stops)
local first=h.stops[1]
assert(first.n==2 and near(first.x,.59685) and near(first.y,.28145),first.x..","..first.y)
local rest={}
for i=2,3 do rest[#rest+1]=h.stops[i].x..":"..h.stops[i].y;assert(h.stops[i].n==1) end
table.sort(rest);assert(rest[1]=="0.458:0.365" and rest[2]=="0.5365:0.1553",table.concat(rest," "))
assert(h.length>1000 and h.length<1060,"round length "..tostring(h.length))
-- three markers, the arrow on the nearest one, nothing claims to be an arrival
local m=marks();assert(#m==3)
for i,wp in ipairs(m) do assert(wp.persistent and wp.mapID==1418 and wp.radius==H.CHECK_RADIUS and wp.source.stop==i and wp.id==h.stops[i].wp) end
assert(arrowOn()==1 and W:GetActive().title=="Broken Tooth: place 1 of 3",W:GetActive().title)
assert(said("Hunting Broken Tooth")==1 and said("(rare, level 37-60)")==1 and said("4 recorded spawn places in Badlands")==1,table.concat(M.Chat(),"\n"))
assert(said("3 stops")==1 and said("One round is about 1.03k yd")==1 and said("Known places, not live spawns")==1)
assert(said("/targetexact Broken Tooth")==1 and said("Arrived:")==0)
-- the arrow says how the round stands
FP.Arrow:Refresh();FP.Arrow:OnUpdate(1)
assert(FP.Arrow.title:GetText()=="Broken Tooth: place 1 of 3" and FP.Arrow.leg:GetText()=="0 of 3 passed",tostring(FP.Arrow.leg:GetText()))
-- quest guidance says why it is waiting
local title,why=FP.Planner:Guidance();assert(title=="Rare hunt" and why:find("Broken Tooth",1,true) and why:find("/hh hunt stop",1,true))
-- world map: three pins on the Badlands, none elsewhere
WorldMapFrame:Show();WorldMapFrame.mapID=nil;WorldMapFrame:SetMapID(1418);Pins.provider:RefreshAllData()
local pins=0;for _,pin in ipairs(WorldMapFrame._pins) do if pin._pinTemplate=="HearthAndHustleMapPinTemplate" then pins=pins+1;assert(pin.Icon._alpha==1) end end
assert(pins==3,"world pins "..pins)
WorldMapFrame:SetMapID(1413);Pins.provider:RefreshAllData()
for _,pin in ipairs(WorldMapFrame._pins) do assert(pin._pinTemplate~="HearthAndHustleMapPinTemplate") end
-- receipts
assert(FP.db.hunt.counts.start==1 and FP.db.hunt.last.name=="Broken Tooth" and FP.db.hunt.last.stops==3 and FP.db.hunt.last.places==4)
-- status
hush();cmd("hunt")
assert(said("Hunting Broken Tooth")==1 and said("(2 places)")==1 and said("<- arrow")==1 and said("Rounds finished: 0")==1,table.concat(M.Chat(),"\n"))
''',

        'rare_hunt_passing_a_place_ticks_it_and_a_full_round_starts_the_next': HUNT + r'''
cmd("hunt Broken Tooth");hush()
local h=hunt()
-- 40 yards short of the first stop: nothing yet
local x,y=stopAt(1)
stand(x+100*40/BW,y);assert(open()==3 and arrowOn()==1)
stand(x+100*25/BW,y)
assert(h.stops[1].lap==1 and open()==2 and arrowOn()==2,"arrow on "..tostring(arrowOn()))
assert(said("Hunt: place 1 of 3 passed, 2 to go this round.")==1 and said("Arrived:")==0,table.concat(M.Chat(),"\n"))
-- standing there does not tick twice, and neither does leaving and coming back in the same round
stand(x,y);stand(x,y);assert(said("place 1 of 3 passed")==1 and FP.db.hunt.counts.checked==1)
stand(x+100*60/BW,y);stand(x,y);assert(said("place 1 of 3 passed")==1 and FP.db.hunt.counts.checked==1 and open()==2)
-- the passed stop is dimmed on the world map, the others are not
WorldMapFrame:Show();WorldMapFrame.mapID=nil;WorldMapFrame:SetMapID(1418);Pins.provider:RefreshAllData()
local dim,bright=0,0
for _,pin in ipairs(WorldMapFrame._pins) do if pin._pinTemplate=="HearthAndHustleMapPinTemplate" then if pin.Icon._alpha<1 then dim=dim+1;assert(pin.wp.id==h.stops[1].wp) else bright=bright+1 end end end
assert(dim==1 and bright==2)
assert(W:Get(h.stops[1].wp).desc:find("passed this round",1,true) and W:Get(h.stops[2].wp).desc:find("not passed this round",1,true))
-- riding past the third stop on the way to the second ticks it without taking the arrow
hush();x,y=stopAt(3);stand(x,y)
assert(h.stops[3].lap==1 and open()==1 and arrowOn()==2 and said("place 3 of 3 passed, 1 to go")==1)
FP.Arrow:OnUpdate(1);assert(FP.Arrow.leg:GetText()=="2 of 3 passed",FP.Arrow.leg:GetText())
-- the last one closes the round and opens the next
hush();x,y=stopAt(2);stand(x,y)
assert(said("Round 1 done: all 3 places passed, no Broken Tooth seen. Change layer and go round again.")==1,table.concat(M.Chat(),"\n"))
assert(h.rounds==1 and h.lap==2 and open()==3 and arrowOn()==3 and FP.db.hunt.counts.rounds==1)
FP.Arrow:OnUpdate(1);assert(FP.Arrow.leg:GetText()=="0 of 3 passed · round 2",FP.Arrow.leg:GetText())
-- still standing on the second stop: it is not ticked for the new round until left and reached again
stand(x,y);assert(open()==3)
stand(x+10,y);stand(x,y);assert(h.stops[2].lap==2 and open()==2 and arrowOn()==3)
-- an arrow that came back to a passed stop moves on to an open one
W:SetActive(h.stops[2].wp);assert(arrowOn()==2)
stand(x,y);assert(arrowOn()==3)
-- a waypoint of the player's own holds the arrow: the hunt ticks places but does not take it back
local own=W:Add(1418,.5,.5,"My own waypoint")
x,y=stopAt(3);stand(x,y)
assert(h.stops[3].lap==2 and W:GetActive().id==own.id)
-- not even when the round ends under it
hush();x,y=stopAt(1);stand(x,y)
assert(h.rounds==2 and h.lap==3 and said("Round 2 done")==1 and W:GetActive().id==own.id)
-- once it is gone the arrow returns to the round, and not to the stop the player is standing at
W:Remove(own.id);assert(arrowOn()==1)
stand(x,y);assert(arrowOn()==2 and open()==3)
''',

        'rare_hunt_alerts_when_the_creature_is_a_unit_the_client_shows': HUNT + r'''
-- no hunt: creatures are nobody's business
creature("nameplate1",2850,"AA01",{name="Broken Tooth"});assert(#M.notices==0 and #M.played==0 and FP.db.hunt.counts.units==nil)
cmd("hunt broken tooth");hush()
creature("nameplate2",2727,"AA02");assert(#M.notices==0 and #M.played==0 and FP.db.hunt.counts.units==1)
-- on a nameplate
creature("nameplate1",2850,"AA01",{name="Broken Tooth",level=37,classification="rare"})
assert(said("FOUND: Broken Tooth (level 37), a nameplate near you!")==1,table.concat(M.Chat(),"\n"))
assert(#M.notices==1 and M.notices[1]:find("FOUND: Broken Tooth",1,true) and #M.played==1 and M.played[1].kit==8959)
assert(hunt().found.how=="nameplate" and not hunt().found.dead and FP.db.hunt.counts.found==1 and FP.db.hunt.counts["seen:nameplate"]==1)
-- the same sighting again within a minute is not a second alert
creature("mouseover",2850,"AA01",{name="Broken Tooth",level=37});assert(#M.played==1 and #M.notices==1)
M.now=M.now+61
creature("target",2850,"AA01",{name="Broken Tooth",level=37})
assert(#M.played==2 and said("your target!")==1 and hunt().found.how=="target")
-- dead: said at once, no fanfare
hush();creature("target",2850,"AA01",{name="Broken Tooth",level=37,dead=true})
assert(said("Broken Tooth is here, but dead")==1 and #M.notices==1 and #M.played==0 and hunt().found.dead==true and FP.db.hunt.counts.foundDead==1)
-- by id when the name is not given, by name when the id is not
M.now=M.now+61;hush();M.SetUnit("mouseover",{guid="Creature-0-6829-0-54-2850-AA09",level=37});M.FireEvent("UPDATE_MOUSEOVER_UNIT")
assert(said("FOUND: Broken Tooth")==1)
M.now=M.now+61;hush();M.SetUnit("mouseover",{name="broken tooth",level=37});M.FireEvent("UPDATE_MOUSEOVER_UNIT")
assert(said("FOUND: Broken Tooth")==1)
-- a player of that name, and a unit the client keeps secret, are not sightings
M.now=M.now+61;hush()
M.SetUnit("target",{name="Broken Tooth",player=true,guid="Player-1-0001"});M.FireEvent("PLAYER_TARGET_CHANGED")
M.SetUnit("nameplate3",{secret=true,name="Broken Tooth",guid="Creature-0-6829-0-54-2850-AA10"});M.FireEvent("NAME_PLATE_UNIT_ADDED","nameplate3")
assert(#M.notices==0 and #M.played==0 and FP.db.hunt.counts.secretName==1)
-- sound off: still said and shown
cmd("hunt sound off");assert(FP.settings.hunt.sound==false and said("Hunt alert sound off.")==1)
hush();creature("target",2850,"AA01",{name="Broken Tooth",level=37});assert(#M.played==0 and #M.notices==1 and said("FOUND: Broken Tooth")==1)
cmd("hunt sound on");assert(FP.settings.hunt.sound==true)
-- a minimap vignette of that name, and not one of another
M.now=M.now+61;hush();M.vignettes={{guid="v1",name="Somebody Else"}}
M.FireEvent("VIGNETTES_UPDATED");M.RunTimers(1)
assert(#M.notices==0 and #M.played==0 and FP.db.hunt.counts.vignettes==1 and FP.db.hunt.counts["seen:vignette"]==nil)
M.vignettes={{guid="v1",name="Somebody Else"},{guid="v2",name="Broken Tooth"}}
M.FireEvent("VIGNETTE_MINIMAP_UPDATED");M.RunTimers(1)
assert(said("FOUND: Broken Tooth, marked on your minimap!")==1 and #M.played==1,table.concat(M.Chat(),"\n"))
assert(FP.db.hunt.counts.vignettes==3 and FP.db.hunt.counts["seen:vignette"]==1)
-- a round in which it was seen does not say it was not
hush();local h=hunt()
for i=1,3 do local x,y=stopAt(i);stand(x,y) end
assert(said("Round 1 done: all 3 places passed. Change layer")==1 and said("no Broken Tooth seen")==0,table.concat(M.Chat(),"\n"))
-- inside a dungeon the hunt reads nothing
M.now=M.now+61;hush();M.instance={name="Uldaman",type="party"}
creature("target",2850,"AA01",{name="Broken Tooth"});assert(#M.notices==0 and said("FOUND")==0)
-- a new hunt starts clean: the alert just given for the old one does not mute the new one
M.instance=nil;creature("target",2850,"AA01",{name="Broken Tooth"});assert(#M.played==1)
cmd("hunt king bangalash");hush()
creature("nameplate1",731,"AB01",{name="King Bangalash",level=43});assert(#M.played==1 and said("FOUND: King Bangalash (level 43)")==1)
''',

        'rare_hunt_a_layer_change_starts_the_round_over_and_remembers_finished_layers': HUNT + r'''
cmd("hunt broken tooth");hush()
local h=hunt()
assert(h.layer==nil)
-- the first creature read gives the layer its name, quietly
creature("mouseover",2727,"B001");assert(h.layer=="6829-54" and #M.Chat()==0 and h.layers["6829-54"])
creature("nameplate1",2727,"B002");assert(h.layer=="6829-54" and FP.db.hunt.uids["6829-54"]==2)
FP.Arrow:OnUpdate(1);assert(FP.Arrow.leg:GetText()=="0 of 3 passed · layer 6829-54",FP.Arrow.leg:GetText())
-- pass the first stop, then finish the round here
local x,y=stopAt(1);stand(x,y);assert(open()==2)
-- one creature with another value is not a layer change, however often it is seen
creature("nameplate2",2727,"C001",{guid="Creature-0-7001-0-9-2727-C001"});creature("mouseover",2727,"C001",{guid="Creature-0-7001-0-9-2727-C001"})
assert(h.layer=="6829-54" and open()==2 and said("Layer changed")==0)
-- pets, guardians and creatures seen from another map do not vote
M.SetUnit("mouseover",{name="Cat",guid="Pet-0-7001-0-9-1234-C002"});M.FireEvent("UPDATE_MOUSEOVER_UNIT")
creature("mouseover",5,"C003",{guid="Creature-0-7001-0-9-5-C003",controlled=true})
assert(h.layer=="6829-54")
-- a creature of the old value in between takes the vote back
creature("mouseover",2727,"B001")
creature("nameplate3",2727,"C004",{guid="Creature-0-7001-0-9-2727-C004"});assert(h.layer=="6829-54")
-- two different creatures agree: new layer, new round; the stop stood on counts as looked at
creature("nameplate4",2727,"C005",{guid="Creature-0-7001-0-9-2727-C005"})
assert(h.layer=="7001-9" and h.lap==2,"layer "..tostring(h.layer))
assert(said("Layer changed (now 7001-9): new round, all 3 places are open again.")==1,table.concat(M.Chat(),"\n"))
assert(h.stops[1].lap==2 and open()==2 and arrowOn()~=1 and FP.db.hunt.counts.layerChange==1)
-- finish the round on this layer
hush();for i=2,3 do x,y=stopAt(i);stand(x,y) end
assert(h.rounds==1 and said("Change layer: I start the next round when I see the new one.")==1 and h.layers["7001-9"].full,table.concat(M.Chat(),"\n"))
-- on to a third layer, then back to the finished one: it says so
hush();M.now=M.now+200
creature("nameplate5",2727,"D001",{guid="Creature-0-7002-0-3-2727-D001"});creature("nameplate6",2727,"D002",{guid="Creature-0-7002-0-3-2727-D002"})
assert(h.layer=="7002-3" and said("Layer changed (now 7002-3)")==1)
M.now=M.now+200
creature("nameplate5",2727,"C005",{guid="Creature-0-7001-0-9-2727-C005"});creature("nameplate6",2727,"C004",{guid="Creature-0-7001-0-9-2727-C004"})
assert(h.layer=="7001-9" and said("Layer changed: back on layer 7001-9, where you finished a round 6m40s ago.")==1,table.concat(M.Chat(),"\n"))
-- status names the layer
hush();cmd("hunt");assert(said("layer 7001-9 (3 layers seen)")==1,table.concat(M.Chat(),"\n"))
-- from another map nothing is read
hush();stand(50,50,1413)
creature("nameplate5",2727,"E001",{guid="Creature-0-7100-1-2-2727-E001"});creature("nameplate6",2727,"E002",{guid="Creature-0-7100-1-2-2727-E002"})
assert(h.layer=="7001-9" and #M.Chat()==0)
-- switched off: nothing is read, and the round says so differently
stand(58,30);cmd("hunt layers off");assert(FP.settings.hunt.layers==false)
creature("nameplate5",2727,"D001",{guid="Creature-0-7002-0-3-2727-D001"});creature("nameplate6",2727,"D002",{guid="Creature-0-7002-0-3-2727-D002"})
assert(h.layer=="7001-9")
FP.Arrow:OnUpdate(1);assert(not FP.Arrow.leg:GetText():find("layer",1,true),FP.Arrow.leg:GetText())
''',

        'rare_hunt_layer_reading_that_will_not_hold_still_is_dropped_for_the_hunt': HUNT + r'''
cmd("hunt broken tooth");hush()
local h=hunt()
local function flip(server,copy,tag)
 creature("nameplate1",2727,tag.."1",{guid="Creature-0-"..server.."-0-"..copy.."-2727-"..tag.."1"})
 creature("nameplate2",2727,tag.."2",{guid="Creature-0-"..server.."-0-"..copy.."-2727-"..tag.."2"})
end
flip(6829,54,"A0");assert(h.layer=="6829-54" and h.lap==1)
flip(6829,55,"A1");flip(6829,54,"A2");flip(6829,55,"A3")
assert(h.lap==4 and not h.layerNoise and said("Layer changed")==3)
-- the fourth change inside two minutes: this is not a layer
flip(6829,54,"A4")
assert(h.layerNoise==true and h.lap==4 and said("keeps flipping")==1 and FP.db.hunt.noise.changes==4,table.concat(M.Chat(),"\n"))
hush();flip(6829,55,"A5");assert(#M.Chat()==0 and h.lap==4)
cmd("hunt");assert(said("layer reading unsteady here, not used")==1)
-- the round still works by hand
hush();local x,y=stopAt(1);stand(x,y);assert(open()==2)
cmd("hunt again");assert(open()==2 and h.stops[1].lap==5 and h.lap==5 and arrowOn()==2 and said("Hunt: new round, this place counts as looked at, 2 to go.")==1,table.concat(M.Chat(),"\n"))
stand(58,30);hush();cmd("hunt again");assert(open()==3 and h.lap==6 and said("Hunt: new round, all 3 places are open again.")==1)
-- and the reading can be tried again
cmd("hunt layers on");assert(h.layerNoise==nil)
M.now=M.now+300;flip(6829,60,"A6");assert(h.layer=="6829-60" and h.lap==7)
''',

        'rare_hunt_survives_a_reload_and_a_malformed_save_is_dropped': HUNT + BOOT2 + r'''
cmd("hunt broken tooth")
creature("mouseover",2727,"B001")
local x,y=stopAt(1);stand(x,y)
local before=hunt();assert(before.stops[1].lap==1 and arrowOn()==2)
local manual=W:Add(1418,.2,.2,"Mine",{persistent=true,activate=false})
-- reload
local F=boot()
local h=assert(HearthAndHustleCharDB.hunt);assert(h==F.cdb.hunt and h.name=="Broken Tooth" and #h.stops==3 and h.layer=="6829-54")
local n=0;for _,wp in ipairs(F.Waypoints.list) do if wp.source and wp.source.type=="hunt" then n=n+1;assert(F.Hunt:StopOf(wp.id)) end end
assert(n==3 and #F.Waypoints.list==4,"markers after reload: "..n.." of "..#F.Waypoints.list)
assert(h.stops[1].lap==h.lap and F.Hunt:Left()==2)
local a=F.Waypoints:GetActive();assert(a.source.type=="hunt" and a.source.stop==2 and a.id==h.stops[2].wp)
assert(#F.db.errors==0)
-- a paused hunt stays paused over a reload
F.Hunt:Command("pause");assert(h.paused)
F=boot();h=HearthAndHustleCharDB.hunt
assert(h.paused and F.Hunt:Active())
for _,stop in ipairs(h.stops) do assert(F.Waypoints:Get(stop.wp).suspended) end
local a2=F.Waypoints:GetActive();assert(not (a2 and a2.source and a2.source.type=="hunt"))
-- a save from a version without the hunt has no field for it
HearthAndHustleCharDB.hunt=nil
for i=#HearthAndHustleCharDB.waypoints,1,-1 do table.remove(HearthAndHustleCharDB.waypoints,i) end
F=boot();assert(F.Hunt:Active()==nil and #F.db.errors==0)
F.Hunt:Command("");assert(#F.db.errors==0)
-- a damaged save: the hunt is dropped with its markers, nothing throws
for _,stops in ipairs({ {{mapID=1418,x=.5,y=.5},7}, {{mapID=1418,x=.5,y=.5},{mapID=1418,x=.5,y="oops"}}, {} }) do
 HearthAndHustleCharDB.hunt={name="Broken Tooth",ids={2850},lap=1,stops=stops}
 HearthAndHustleCharDB.waypoints={{id=77,mapID=1418,x=.5,y=.5,title="left over",persistent=true,source={type="hunt",stop=1}},{id=78,mapID=1418,x=.2,y=.2,title="Mine",persistent=true}}
 F=boot()
 assert(HearthAndHustleCharDB.hunt==nil and #F.Waypoints.list==1 and F.Waypoints.list[1].id==78 and #F.db.errors==0,"a damaged hunt survived the login")
end
-- markers left behind without a hunt are cleared too
HearthAndHustleCharDB.waypoints={{id=79,mapID=1418,x=.5,y=.5,title="left over",persistent=true,source={type="hunt",stop=1}}}
F=boot();assert(#F.Waypoints.list==0 and #F.db.errors==0)
-- odd but repairable fields are repaired
HearthAndHustleCharDB.hunt={name="Broken Tooth",ids={2850},lap=3,rounds="x",layer=5,layers={[1]={},ok={first=1}},found="x",
 stops={{mapID=1418,x=.5,y=.5,lap="x",t="y"},{mapID=1418,x=.6,y=.6,n=2,lap=3}}}
F=boot();h=HearthAndHustleCharDB.hunt
assert(h and h.rounds==0 and h.layer==nil and h.layers.ok and h.layers[1]==nil and h.found==nil and h.stops[1].n==1 and h.stops[1].lap==nil and F.Hunt:Left()==1 and #F.db.errors==0)
''',

        'rare_hunt_says_what_it_cannot_hunt': HUNT + r'''
local function refused(text,expect)
 hush();cmd("hunt "..text)
 assert(hunt()==nil and #marks()==0,"a hunt started for "..text)
 assert(said(expect)==1,text.." -> "..table.concat(M.Chat()," | "))
end
refused("zzz","No creature named 'zzz' in the quest database.")
refused("tooth","Several creatures match 'tooth': Broken Tooth, Snaggletooth. Type more of the name.")
refused("azshir","Azshir the Sleepless is listed only inside a dungeon")
refused("nowhere man","Nowhere Man has no recorded place in the quest database.")
refused("crag coyote","Crag Coyote has 40 recorded places in 40 different spots: too many for a round.")
-- part of a name is enough when only one creature has it
hush();cmd("hunt bangal");assert(hunt().name=="King Bangalash" and #hunt().stops==1 and W:GetActive().title=="King Bangalash")
assert(said("1 recorded spawn place in Stranglethorn Vale.")==1 and said("One round")==0,table.concat(M.Chat(),"\n"))
-- an exact name wins over longer names that contain it; two creatures of one name are both hunted
hush();cmd("hunt rumbler");assert(hunt() and hunt().name=="Rumbler" and #hunt().ids==2 and hunt().places==2 and #marks()==2,"a new hunt replaces the old one: "..#marks())
assert(said("level 40-45")==1)
-- a stored route is mentioned, not walked
hush();cmd("hunt old murk-eye");assert(said("The database also lists a route it walks")==1 and #marks()==1)
-- a one-place hunt: every pass is a round
hush();stand(30,80);assert(hunt().rounds==1 and said("Round 1 done: the place passed, no Old Murk-Eye seen.")==1,table.concat(M.Chat(),"\n"))
-- nine places are ordered into a round no longer than the shortest by hand
hush();stand(50,50);cmd("hunt nine places")
assert(#hunt().stops==9 and hunt().length)
local best=hunt().length
-- (the ring round the outside with the middle taken on the way is 2 * (width + height) scaled; any order found must not beat geometry)
local pts={};for i,s in ipairs(hunt().stops) do pts[i]={s.x*BW,s.y*BH} end
local total=0;for i=1,9 do local a,b=pts[i],pts[i%9+1];total=total+math.sqrt((a[1]-b[1])^2+(a[2]-b[2])^2) end
assert(math.abs(total-best)<=1,"stored length "..best.." but the stops add up to "..total)
local naive=0;local raw=data.Npc[9100].spawns[3]
for i=1,9 do local a,b=raw[i],raw[i%9+1];naive=naive+math.sqrt(((a[1]-b[1])/100*BW)^2+((a[2]-b[2])/100*BH)^2) end
assert(best<naive*0.75,"round "..best.." against the listed order "..naive)
local function leg(a,b) return math.sqrt((a[1]-b[1])^2+(a[2]-b[2])^2) end
for i=1,8 do for j=i+1,9 do
 local a,b,c,d=pts[i],pts[i%9+1],pts[j],pts[j%9+1]
 if a~=c and b~=d and a~=d then assert(leg(a,c)+leg(b,d)+1e-6>=leg(a,b)+leg(c,d),"legs "..i.." and "..j.." of the round cross") end
end end
assert(hunt().stops[1].x==.5 and hunt().stops[1].y==.5,"the round starts at the stop nearest the player")
-- without the quest database it says what is missing
LibQuestieDB=nil;hush();cmd("hunt stop");cmd("hunt broken tooth")
assert(hunt()==nil and said("install/enable QuestieDB")==1,table.concat(M.Chat(),"\n"))
''',

        'rare_hunt_stop_pause_and_cleared_markers_keep_the_hunt_and_the_map_in_step': HUNT + r'''
local manual=W:Add(1418,.2,.2,"Mine",{persistent=true,activate=false})
cmd("hunt broken tooth");local h=hunt()
assert(#W.list==4 and arrowOn()==1)
-- next: on to the following stop without ticking this one
hush();cmd("hunt next");assert(arrowOn()==2 and open()==3 and said("Hunt: on to Broken Tooth: place 2 of 3.")==1)
-- pause: markers stay, the arrow lets go, passing a place ticks nothing
hush();cmd("hunt pause")
assert(h.paused and #marks()==3 and arrowOn()==nil and said("paused")==1)
for _,wp in ipairs(marks()) do assert(wp.suspended) end
local x,y=stopAt(1);stand(x,y);assert(open()==3)
assert(#H:MinimapStops()==0)
-- resume
hush();cmd("hunt resume");assert(not h.paused and arrowOn()==1 and said("Hunt for Broken Tooth resumed.")==1)
for _,wp in ipairs(marks()) do assert(not wp.suspended) end
-- "Resume guide" on the panel pauses the hunt rather than fighting it
hush();FP.Planner:ResumeGuidance()
assert(h.paused and said("Hunt for Broken Tooth paused")==1 and arrowOn()==nil)
-- choosing a stop on the map takes the hunt up again, on that stop
hush();W:SetActive(h.stops[3].wp)
assert(not h.paused and arrowOn()==3 and said("Hunt for Broken Tooth resumed.")==1)
for _,wp in ipairs(marks()) do assert(not wp.suspended) end
-- removing one marker (right-click on the map) shortens the round
hush();W:Remove(h.stops[2].wp)
assert(#h.stops==2 and #marks()==2 and W:Get(h.stops[1].wp).title=="Broken Tooth: place 1 of 2" and W:Get(h.stops[2].wp).source.stop==2)
-- stop: only the hunt's markers go
hush();cmd("hunt stop")
assert(hunt()==nil and #marks()==0 and #W.list==1 and W.list[1].id==manual.id and said("Hunt for Broken Tooth ended. 0 rounds finished.")==1,table.concat(M.Chat(),"\n"))
hush();cmd("hunt stop");assert(said("No hunt running.")==1)
hush();cmd("hunt next");assert(said("No hunt running. /hh hunt <creature name> starts one.")==1)
hush();cmd("hunt");assert(said("No hunt running. /hh hunt <creature name> starts one, e.g. /hh hunt Broken Tooth")==1)
-- clearing every waypoint ends the hunt and says so
cmd("hunt broken tooth");hush();W:Clear()
assert(hunt()==nil and #W.list==0 and said("Hunt for Broken Tooth ended (its markers were cleared).")==1,table.concat(M.Chat(),"\n"))
-- the help lists it
hush();cmd("help");assert(said("/hh hunt <creature name>")==1)
''',

        'rare_hunt_other_stops_show_on_the_minimap_when_in_range': HUNT + r'''
cmd("hunt broken tooth");local h=hunt()
local function shown() local out={};for _,f in ipairs(Pins.stopMarkers or {}) do if f:IsShown() then out[#out+1]=f end end;return out end
-- far from everything: only the arrow's own pin, on the rim
stand(20,80);M.Tick(1)
assert(#shown()==0 and Pins.mini:IsShown() and Pins.mini._alpha==0.55)
-- between the first two stops (they are 258 yards apart; the minimap shows 233): the arrow is on stop 1, stop 2 gets a small marker
local ax,ay=stopAt(1);local bx,by=stopAt(2)
stand((ax+bx)/2,(ay+by)/2);M.Tick(1)
assert(arrowOn()==1)
local s=shown();assert(#s==1 and s[1].wp.id==h.stops[2].wp and s[1]._alpha==1,"markers "..#s)
-- a passed stop is dimmed
h.stops[2].lap=h.lap;Pins.lastStopMarkers=nil;M.Tick(1)
s=shown();assert(#s==1 and s[1]._alpha==0.4)
-- its tooltip names the place
M.tooltipLines={};GameTooltip.SetOwner=function(self,owner) self._owner=owner;M.tooltipLines={} end
GameTooltip.AddLine=function(_,text) M.tooltipLines[#M.tooltipLines+1]=tostring(text) end
s[1]:GetScript("OnEnter")(s[1]);assert(M.tooltipLines[1]=="Hearth & Hustle: Broken Tooth: place 2 of 3" and M.tooltipLines[2]:find("passed this round",1,true),table.concat(M.tooltipLines,"|"))
-- the minimap pin setting hides them, and so does the end of the hunt
FP.settings.minimapPin=false;Pins.lastStopMarkers=nil;M.Tick(1);assert(#shown()==0)
FP.settings.minimapPin=true;Pins.lastStopMarkers=nil;M.Tick(1);assert(#shown()==1)
cmd("hunt stop");M.Tick(1);assert(#shown()==0)
''',
    }
