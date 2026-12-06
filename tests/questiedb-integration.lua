-- Optional offline integration against the actual packaged provider. Run from
-- a QuestieDB source checkout (its emulator), passing this repo and an unpacked
-- QuestieDB Forever addon directory (1.0.13, 1.1.3 or 1.1.4; check out the matching tag
-- of the source for its emulator). Record counts are floors from 1.0.13: later
-- releases add quests. No game/client files are written.
local repo, root = assert(arg[1], "Hearth & Hustle repo path"), assert(arg[2], "unpacked QuestieDB path")
local em = dofile("emulator/metadata.lua")
dofile("emulator/client.lua").install({expansion="Forever",faction="Horde",classFile="SHAMAN",classId=7,raceName="Orc",raceFile="Orc",raceId=2,level=38})
local metadata = em.parse(root .. "/QuestieDB_Forever.toc")
em.install("QuestieDB", metadata)
local db = em.loadAddon(root .. "/QuestieDB_Forever.toc", "QuestieDB", root)
assert(db.readMode == "baked" and db.flavor.expansion == "Forever")
package.path = repo .. "/tests/?.lua;" .. package.path
local M = require("wowmock")
local FP = {}
for line in io.lines(repo .. "/HearthAndHustle/HearthAndHustle.toc") do
	if line:match("%.lua$") then assert(loadfile(repo .. "/HearthAndHustle/" .. line:gsub("\\", "/")))("HearthAndHustle", FP) end
end
M.FireEvent("ADDON_LOADED", "HearthAndHustle"); M.FireEvent("PLAYER_LOGIN"); M.RunTimers(12)
assert(FP.API.QuestDatabaseStatus())
local cases = {
	{1322, "The Black Shield", "Acidic Venom Sac: 0/5", "item", 106, 1445},
	{788, "Cutting Teeth", "Mottled Boar slain: 0/10", "monster", 64, 1411},
	{815, "Break a Few Eggs", "Taillasher Egg: 0/3", "item", 19, 1411},
	{2863, "Alpha Strike", "Woodpaw Alpha slain: 4/5", "monster", 12, 1444},
}
for _,case in ipairs(cases) do
	M.quests = {}
	M.mapID = case[6]; M.px, M.py = .45, .45; FP.Pos:Refresh(true)
	local q={questID=case[1],title=case[2],objectives={{text=case[3],type=case[4],finished=false,numRequired=5,numFulfilled=0}}}
	M.AddQuest(q)
	local started=os.clock()
	FP.QuestObjectives:Refresh(true)
	assert(FP.QuestObjectives.matched==1, FP.QuestObjectives:Summary())
	local group=FP.QuestObjectives.groups[1]
	assert(#group.points==case[5], "provider source points changed")
	FP.Pins.provider:RefreshAllData()
	local point=group.points[1];M.px,M.py=point.x,point.y;FP.Pos:Refresh(true)
	FP.Pins.lastObjectiveMini=nil;FP.Pins:UpdateObjectiveMinimap(FP.Pos.cache)
	assert(#FP.QuestObjectives:WorldPins(case[6])>0 and #FP.Pins.objectiveMini>0)
	local pin=FP.QuestObjectives:WorldPins(case[6])[1]
	FP.QuestObjectives:Guide(pin);assert(FP.Waypoints:GetActive().source.questID==case[1])
	q.objectives[1].finished=true;FP.QuestObjectives:Refresh()
	assert(#FP.QuestObjectives.groups==0 and not FP.Waypoints:GetActive())
	print("PASS packaged provider",case[1],case[2],case[5].." source points",string.format("%.3fs",os.clock()-started))
end
-- Same quest, deliberately reversed live order: database ordering cannot decide
-- which finished objective to hide.
M.quests={};M.AddQuest({questID=784,title="Vanquish the Betrayers",objectives={
	{text="Lieutenant Benedict slain: 0/1",type="monster",finished=false},
	{text="Kul Tiras Marine slain: 0/8",type="monster",finished=false},
	{text="Kul Tiras Sailor slain: 8/8",type="monster",finished=true}}})
FP.QuestObjectives:Refresh(true)
assert(FP.QuestObjectives.matched==2)
assert(FP.QuestObjectives.groups[1].name=="Lieutenant Benedict" and #FP.QuestObjectives.groups[1].points==1)
assert(FP.QuestObjectives.groups[2].name=="Kul Tiras Marine" and #FP.QuestObjectives.groups[2].points==20)
assert(#FP.db.errors==0)
print("PASS packaged provider: mixed objective order and completion; zero stored mock errors")
print("Provider quest records:",#db.Quest.GetAllIds(),"(not a count of mapped Hearth & Hustle quests)")

-- Quest chain integration: actual prerequisite, reverse-edge, pickup and search
-- fields from the same pinned distribution, exercised through the tools UI.
local C,H=FP.QuestChains,FP.Hub
local before=collectgarbage("count")
local started=os.clock()
H:Open("chains")
assert(C.loading and C.scanned==40)
local batches=0
while C.loading do M.RunTimers(.03);batches=batches+1;assert(batches<200,"chain index did not finish")end
assert(C.indexed and #C.searchRows>=5233)
local q=C:Get(1322)
assert(q.name=="The Black Shield" and q.preQuestSingle[1]==1321)
assert(C:Get(1321).preQuestSingle[1]==1251)
assert(C.followups[1322][1323] and C.followups[1323][1276])
local context=C:Context()
local rows=C:Search("The Black Shield",false,context)
assert(#rows>=6,"same-name quest stages collapsed")
local seen={};for _,row in ipairs(C:Links(1322,context))do seen[row.id]=true end
assert(seen[1321] and seen[1251] and seen[1323])
local starts=C:Starters(1322)
assert(starts[1].name=="Do'gol" and #starts[1].points>0 and starts[1].points[1].mapID==1445)
H:OpenQuestChain(1322)
assert(FP.ChainPanel.questID==1322 and FP.ChainPanel.detailText:GetText():find("Do'gol",1,true))
assert(H.pages.chains.body:GetHeight()>432)
print("PASS packaged chain index:",#C.searchRows,"records",batches.." async batches",string.format("%.3fs CPU, %.0f KiB growth",os.clock()-started,collectgarbage("count")-before))
print("PASS Black Shield chain: 1251 -> 1321 -> 1322 -> 1323 -> 1276; distinct stages, Do'gol pickup, UI details")
assert(#FP.db.errors==0,"chain UI stored errors")

-- Actual packaged event records, including labels previously observed in saved
-- quest data. Fixtures replay the client shape; they do not prove live rendering.
local Q=FP.QuestObjectives
local eventCases={
 {870,"The Forgotten Pools","Explore the waters of the Forgotten Pools",1413,.4506,.2253},
 {1273,"Questioning Reethe","Question Reethe with Ogron",1445,.4247,.3807},
 {25,"Stonetalon Standstill","Scout the gazebo on Mystral Lake that overlooks the nearby Alliance outpost.",1440,.4892,.6956},
 {898,"Free From the Hold","Escort Gilthares Firebough back to Ratchet",1413,.6227,.3909},
}
for _,case in ipairs(eventCases)do
 M.quests={};M.complete[case[1]]=false;M.mapID=case[4];M.px=case[5];M.py=case[6];FP.Pos:Refresh(true)
 local q={questID=case[1],title=case[2],objectives={{text=case[3],type="event",finished=false,numRequired=1,numFulfilled=0}}}
 M.AddQuest(q);Q:Refresh(true)
 assert(Q.events==1 and Q.missing==0,case[2].." did not map")
 local point=Q.groups[1].points[1]
 assert(point.mapID==case[4] and math.abs(point.x-case[5])<.000001 and math.abs(point.y-case[6])<.000001)
 local pins=Q:WorldPins(case[4]);assert(#pins>0 and Q:Guide(pins[1]))
 assert(FP.Waypoints:GetActive().desc:find("Event completion area",1,true))
 local clicked=FP.Waypoints:GetActive()
 q.objectives[1].finished=true;Q:Refresh();assert(Q.events==0)
 for _,wp in ipairs(FP.Waypoints.list)do assert(wp~=clicked,"completed event waypoint survived")end
 -- The older planner waypoint may become active again; it is not this event.
 print("PASS packaged event",case[1],case[2],case[4],case[5],case[6])
end
M.quests={};M.complete[5561]=false
M.AddQuest({questID=5561,title="Kodo Roundup",objectives={{text="Kodos Tamed: 0/5",type="monster",finished=false,numRequired=5,numFulfilled=0}}})
Q:Refresh(true);assert(Q.events==1 and Q.hints==1)
local targets={};for _,p in ipairs(Q.groups[1].points)do targets[p.entityID]=true end
assert(targets[4700] and targets[4701] and targets[4702])
assert(Q.groups[2].kind=="Hint" and not Q.groups[2].objIndex)
print("PASS packaged credit+hint: Kodo Roundup, all three target species and separate lure destination")
M.quests={};M.complete[1136]=false
M.AddQuest({questID=1136,title="Frostmaw",objectives={{text="Frostmaw's Mane: 0/1",type="item",finished=false}}})
Q:Refresh(true);assert(Q.hints==1)
local found=false;for _,g in ipairs(Q.groups)do if g.kind=="Hint"then
 assert(g.name=="Use a Fresh Carcass at the Flame of Uzel" and #g.points>0)
 for _,p in ipairs(g.points)do assert(p.entityID==1770)end
 found=true
end end;assert(found)
print("PASS packaged interaction hint: Frostmaw's Flame of Uzel")
M.quests={};M.complete[92401]=false
M.AddQuest({questID=92401,title="A Frightened Request",objectives={{text="Investigate the disappearance of Edward Heartweaver in the Ruins of Lordaeron.",type="event",finished=false}}})
Q:Refresh(true);assert(Q.events==1 and Q.missing==0,"authored dungeon event entrance missing")
assert(#Q.groups[1].points==1 and Q.groups[1].points[1].entrance)
local eventPoint=Q.groups[1].points[1]
assert(eventPoint.mapID==1458 and math.abs(eventPoint.x-.7241)<.000001 and math.abs(eventPoint.y-.1137)<.000001)
print("PASS packaged dungeon event: A Frightened Request -> Ruins of Lordaeron entrance",eventPoint.mapID,eventPoint.x,eventPoint.y)
M.quests={};M.complete[92474]=false
M.AddQuest({questID=92474,title="Falling With Style",objectives={{text="Use Walk on Air",type="spell",finished=false}}})
Q:Refresh(true);assert(Q.matched==0 and Q.missing==1,"spell with no reference location invented a destination")
print("PASS packaged unknown: locationless spell remains unmapped")
assert(#FP.db.errors==0,"event integration stored errors")

-- Entrance crosswalk, real sentinel aliases and known quest contacts.
local D=FP.Dungeons
local count=0
for _,dungeon in ipairs(D:List())do
 local points=D:Entrances(dungeon.key)
 if #points>0 then count=count+1 end
 for _,p in ipairs(points)do assert(p.entrance and p.x>=0 and p.y>=0 and p.x<=1 and p.y<=1)end
end
assert(count==30,"dungeon coverage changed: "..count)
local rfc=D:Entrances("ragefire-chasm")[1];assert(rfc.mapID==1454 and rfc.x==.526 and rfc.y==.49)
local strat=D:Entrances("stratholme-service-gate")[1];assert(strat.mapID==1423 and math.abs(strat.x-.4145)<.000001 and math.abs(strat.y-.1774)<.000001)
local wc=D:Entrances("wailing-caverns")[1];assert(wc.mapID==1413 and wc.x==.46 and wc.y==.365)
for _,qid in ipairs({7461,5382})do
 local refs=FP.API.GetQuestReference(qid);local points=0
 for _,ref in ipairs(refs or {})do for _,p in ipairs(ref.points)do
  assert(p.entrance and p.mapID==(qid==7461 and 1444 or 1422),"instance floor escaped as outdoor coordinate")
  points=points+1
 end end
 assert(points>0,"actual dungeon alias objective missing")
 print("PASS packaged dungeon objective",qid,points,"entrance points")
end
local pickup=FP.API.GetQuestChainStarters(7461)
assert(#pickup>0 and pickup[1].points[1].entrance,"Shen'dralar Ancient pickup entrance missing")
local itemStart=FP.API.GetQuestChainStarters(6981)
assert(#itemStart==1 and itemStart[1].kind=="Item" and #itemStart[1].points==0,"item start invented pickup coordinates")
local enders=FP.API.GetQuestEnders(1486)
assert(#enders>0 and #enders[1].points>0,"Deviate Hides turn-in missing")
M.instance=nil;M.quests={};M.mapID=1413;M.px=.4;M.py=.4;FP.Pos:Refresh(true)
FP.Waypoints:Clear();FP.DungeonPanel:Open("wailing-caverns")
FP.DungeonPanel.entranceButton:GetScript("OnClick")()
assert(FP.Waypoints:GetActive().source.entrance)
M.instance={type="party"};M.FireEvent("ZONE_CHANGED_NEW_AREA");M.RunTimers(.5)
assert(not FP.Waypoints:GetActive() and not FP.DungeonPanel.entranceButton:IsEnabled())
assert(#FP.db.errors==0,"dungeon integration stored errors")
print("PASS packaged dungeon checklist: 30/35 entrances, converted Stratholme, pickup/turn-in contacts, entry cleanup; zero stored mock errors")

-- Gear source lookup uses the installed provider's item->reward quest relation.
local sources=FP.API.GetGearQuestSources(6504) -- Wingblade
local fang
for _,q in ipairs(sources) do if q.id==914 then fang=q end end
assert(fang and fang.name=="Leaders of the Fang", "Wingblade reward source missing")
local oldChar=FP.API.GetCharInfo
FP.API.GetCharInfo=function() return {name="Gear fixture",class="HUNTER",level=30} end
H:Open("gear")
FP.GearPanel.filter={slot="MAIN",source="Quest",query="6504",level=30,unknown=true}
H:Refresh()
assert(#H.controls.gearItems.items==1 and H.controls.gearItems.items[1].key==6504)
assert(#FP.GearPanel.questSources>0 and H.controls.gearQuestSource:IsEnabled())
assert(FP.GearPanel.details:GetText():find("Leaders of the Fang",1,true))
FP.API.GetCharInfo=oldChar
assert(#FP.db.errors==0)
print("PASS packaged gear: Wingblade -> Leaders of the Fang, filtered gear UI, source details; zero stored mock errors")

-- Replayed client labels, not hand-authored Classic text. Missing Forever-only
-- quests remain explicit coverage gaps rather than inferred locations.
local corpus=dofile(repo.."/tests/fixtures/recorded-objectives.lua")
local matched,total=0,0
for _,o in ipairs(corpus) do
 local ref=Q:Match(o,FP.API.GetQuestReference(o.questID))
 if ref and #ref.points>0 then matched=matched+1 end
 total=total+1
end
assert(total==516 and matched>=227,string.format("recorded coverage regressed: %d/%d",matched,total))
print("PASS recorded client objective corpus:",matched,total)

-- New Forever quest ID absent from provider, but its exact unique objective
-- item has known drop sources. No quest-ID override or guessed coordinates.
M.instance=nil;M.quests={};M.pois={};M.mapID=1445;M.px=.50;M.py=.70
local skin={questID=98192,title="Skin Careful, Skin Sharp",header="Dustwallow Marsh",objectives={
 {text="0/8 Intact Raptor Hide",type="item",finished=false,numRequired=8,numFulfilled=0}}}
M.AddQuest(skin);Q:Refresh(true)
for i=1,1000 do M.RunTimers(.02); if Q.matched==1 then break end end
assert(Q.matched==1 and Q.missing==0,Q:Summary())
local raptor=Q.groups[1]
-- 1.0.13 does not know the quest (matched by the item's name); 1.1.x does.
assert(raptor.fallback==(db.Quest.Get(98192,"name")==nil or nil) and raptor.name=="Intact Raptor Hide" and #raptor.points==30)
local creatures={};for _,p in ipairs(raptor.points) do
 assert(p.mapID==1445);creatures[p.entityID]=p.name
end
assert(creatures[4356]=="Bloodfen Razormaw" and creatures[4357]=="Bloodfen Lashtail")
assert(#Q:WorldPins(1445)>0)
local legend=Q:Legend(1445);assert(#legend==1 and legend[1].questID==98192)
FP.Pins.provider:RefreshAllData();assert(FP.Pins.legend.rows[1].questID==98192)
local p=raptor.points[1];M.px=p.x;M.py=p.y;FP.Pos:Refresh(true);FP.Pins.lastObjectiveMini=nil;FP.Pins:UpdateObjectiveMinimap(FP.Pos.cache)
assert(FP.Pins.objectiveMini[1]:IsShown() and FP.Pins.objectiveMini[1].questID==98192)
skin.objectives[1].finished=true;Q:Refresh(true)
assert(#Q:WorldPins(1445)==0,"completed item sources must disappear")
assert(#FP.db.errors==0,"new quest mapping stored errors")
print("PASS new Forever quest 98192: exact Item279601 -> Bloodfen Razormaw/Lashtail, 30 Dustwallow points, map/minimap/legend and completion")

-- Routes and roaming areas (v0.30.0), on the provider's own records.
-- Old Murk-Eye walks a stored route; Zarrat Wormwing (1.1.x) has only the many
-- places it was seen, and the quest needs its drop once.
M.quests={};M.complete={};Q.focusedQuest=nil
M.AddQuest({questID=104,title="The Coastal Menace",objectives={{text="0/1 Scale of Old Murk-Eye",type="item",finished=false,numRequired=1,numFulfilled=0}}})
M.mapID=1436;M.px=.5;M.py=.5;FP.Pos:Refresh(true);Q:Refresh(true)
local murk=Q.groups[1];assert(murk and #murk.points==1 and #murk.paths==1 and murk.paths[1].name=="Old Murk-Eye" and #murk.paths[1].points==50)
WorldMapFrame:Show();WorldMapFrame.mapID=nil;WorldMapFrame:SetMapID(1436);FP.Pins.provider:RefreshAllData()
local drawn=FP.db.questLocations.world.paths;assert(drawn.routes==1 and drawn.areas==0 and drawn.lines==49,drawn.lines)
local spot,moving=Q:Nearest(104,1);assert(spot.role=="path" and moving=="route")
print("PASS packaged route: Old Murk-Eye, 50 points, 49 lines on Westfall; the arrow takes the nearest stretch")
if db.Quest.Get(91883,"name") then
 M.quests={}
 M.AddQuest({questID=91883,title="Spear of the Skylord",objectives={{text="0/1 Omnuron's Spear",type="item",finished=false,numRequired=1,numFulfilled=0}}})
 M.mapID=2482;M.px=.6;M.py=.6;FP.Pos:Refresh(true);Q:Refresh(true)
 local spear=Q.groups[1];assert(Q.matched==1 and spear.name=="Omnuron's Spear" and #spear.points>=30 and #spear.paths==0)
 local area=Q:Movement(spear).areas[1];assert(area and area.name=="Zarrat Wormwing" and area.count==#spear.points)
 WorldMapFrame.mapID=nil;WorldMapFrame:SetMapID(2482);FP.Pins.provider:RefreshAllData()
 drawn=FP.db.questLocations.world.paths;assert(drawn.areas==1 and drawn.routes==0 and drawn.lines==#area.points-1)
 print("PASS packaged roaming area: Spear of the Skylord -> Zarrat Wormwing,",area.count,"places,",drawn.lines,"outline lines on Mount Hyjal")
else print("SKIP roaming area: this provider does not know quest 91883 (QuestieDB older than 1.1)") end
assert(#FP.db.errors==0,"route drawing stored errors")

-- Gear the bundled reference lacks (v0.31.0), on the provider's own item records.
-- The provider names the item and where it comes from; a stand-in client that
-- knows three items supplies what they are. Every other id "does not exist".
do
 local G=FP.Gear
 M.class="SHAMAN";M.level=60;M.quests={};FP.cdb.gear.profile="healer"
 local CLIENT={
  [20134]={"Skyfury Helm",4,62,0,"INVTYPE_HEAD",3,{ITEM_MOD_STRENGTH_SHORT=13,ITEM_MOD_STAMINA_SHORT=14,ITEM_MOD_SPIRIT_SHORT=12}},
  [20133]={"Skyfury Gauntlets",4,62,0,"INVTYPE_HAND",3,{ITEM_MOD_INTELLECT_SHORT=14}},
  [13944]={"Tombstone Breastplate",3,62,57,"INVTYPE_CHEST",3,{ITEM_MOD_STRENGTH_SHORT=10}},
 }
 local function idOf(link) return type(link)=="number" and link or tonumber(tostring(link):match("item:(%d+)")) end
 C_Item.GetItemInfo=function(link) local id=idOf(link);local it=CLIENT[id];if it then return it[1],"|Hitem:"..id.."|h",it[2],it[3],it[4],"Armor","Mail",1,it[5],1,1,4,it[6],1 end end
 C_Item.GetItemStats=function(link) local it=CLIENT[idOf(link)];return it and it[7] end
 C_Item.DoesItemExistByID=function(id) return CLIENT[id]~=nil end
 M.AddQuest({questID=8258,title="The Darkreaver Menace",objectives={}})
 GetNumQuestLogChoices=function(id) return id==8258 and 2 or 0 end
 GetNumQuestLogRewards=function() return 0 end
 GetQuestLogChoiceInfo=function(i,id) if id==8258 then local item=i==1 and 20134 or 20133;return CLIENT[item][1],nil,1,4,true,item end end
 GetQuestLogRewardInfo=function() end
 assert(FP.API.EnsureGearCatalog())
 local reference=0;for _ in pairs(G:CatalogIds()) do reference=reference+1 end
 local started=os.clock()
 G.live=nil;G:LiveStart()
 local steps=0
 repeat M.RunTimers(.5);steps=steps+1 until not G:LiveStatus().busy or steps>2000
 local L=G:LiveState()
 assert(not G:LiveStatus().busy and L.scan.done and not L.scan.unavailable,"the provider's item list was not walked to the end")
 assert(L.scan.scanned==#db.Item.GetAllIds(),"scanned "..tostring(L.scan.scanned).." of "..#db.Item.GetAllIds())
 -- thousands of weapons and armor pieces the provider knows and the reference does not
 assert(L.known>3000 and L.counts.asked>1000,"missing "..tostring(L.known)..", asked "..tostring(L.counts.asked))
 local helm,gloves,chest=L.items[20134],L.items[20133],L.items[13944]
 assert(helm and helm.sourceTypes[1]=="Quest" and helm.logQuest.questID==8258,"Skyfury Helm: quest reward in the log")
 assert(gloves and gloves.logQuest and gloves.sourceTypes[1]=="Quest","Skyfury Gauntlets: listed from the quest log")
 assert(chest and chest.sourceTypes[1]=="Dungeon" and chest.sources[1]=="Scholomance" and chest.bosses[1]=="Darkmaster Gandling",
  "Tombstone Breastplate: "..tostring(chest and chest.sourceTypes[1]).." / "..tostring(chest and chest.sources[1]))
 assert(L.counts.listed==3 and L.counts.unknown==L.counts.asked-3)
 local rows=G:Rows({slot="HEAD",query="skyfury"});assert(#rows==1 and rows[1].key==20134)
 local sources=FP.API.GetGearQuestSources(20134);assert(#sources>=1 and sources[1].name=="The Darkreaver Menace")
 assert(#FP.db.errors==0,"live gear stored errors")
 print("PASS packaged live gear:",L.scan.scanned,"provider items,",L.known,"weapons/armor outside the "..reference.."-item reference,",L.counts.asked,"asked of the client for a shaman,",string.format("%.2fs in %d steps",os.clock()-started,steps))
end

-- A dungeon quest held under its other number (v0.32.0), on the provider's own
-- records. The bundled dungeon list knows the shaman quest The Darkreaver Menace
-- as 7668; the game hands out 8258; the provider marks the two exclusive to each
-- other. With 8258 in the log the Scholomance list must not send the player to
-- its giver. A second dungeon checks the amulet quest's four per-dungeon versions.
do
 local D=FP.Dungeons
 M.class="SHAMAN";M.level=60;M.quests={};M.complete={}
 FP.QuestChains.records={};FP.QuestChains.starters={};FP.DungeonPlan.memo=nil
 local variants=D:Variants(7668)
 assert(#variants==1 and variants[1]==8258,"the provider no longer marks 7668 and 8258 as versions of one quest")
 local function row(key,id) local rows,counts,ctx=D:Todo(key,false);for _,r in ipairs(rows) do if r.id==id then return r,ctx,rows,counts end end end
 local before=row("scholomance",7668)
 assert(before and before.code~="active" and before.as==nil)
 M.AddQuest({questID=8258,title="The Darkreaver Menace",objectives={}})
 local held,ctx,rows,counts=row("scholomance",7668)
 assert(held.code=="active" and held.as==8258,"held under 8258 but listed as "..tostring(held.code))
 assert(D:Where(held,ctx):find("Turn in: Sagorne Creststrider",1,true),D:Where(held,ctx))
 local starts=0;for _,r in ipairs(rows) do if r.step then starts=starts+1;assert(FP.QuestChains:Get(r.id) and #r.opens>=1) end end
 M.quests={}
 local amulet=D:Variants(8969);assert(#amulet==3,"The Left Piece of Lord Valthalak's Amulet: "..#amulet.." other versions")
 M.AddQuest({questID=8967,title="The Left Piece of Lord Valthalak's Amulet",objectives={}})
 local closed,ctx2=row("scholomance",8969)
 assert(closed.code=="closed" and D:Where(closed,ctx2)=="Because you have the Dire Maul: North version of this quest",closed.code.." "..D:Where(closed,ctx2))
 M.quests={}
 assert(#FP.db.errors==0,"dungeon list stored errors")
 print("PASS packaged dungeon quest versions: 7668 is in the log as 8258; the amulet quest has",#amulet+1,"versions;",starts,"chain starts on the Scholomance list")
end

-- Rare hunt (v0.36.0): the request was Broken Tooth in the Badlands, four pasted
-- places. The packaged record must still be those four, and /hh hunt must turn
-- them into three stops (two of the places are 41 yards apart in the game).
do
 local spawns=db.Npc.Get(2850,"spawns")
 assert(db.Npc.Get(2850,"name")=="Broken Tooth" and type(spawns)=="table" and type(spawns[3])=="table" and #spawns[3]==4,"Broken Tooth is no longer four places in area 3")
 local want={["59.69:29.37"]=true,["59.68:26.92"]=true,["53.65:15.53"]=true,["45.8:36.5"]=true}
 for _,xy in ipairs(spawns[3]) do assert(want[xy[1]..":"..xy[2]],"an unexpected place for Broken Tooth: "..xy[1]..", "..xy[2]) end
 local found=FP.API.FindCreatures("broken tooth")
 assert(#found.exact==1 and found.exact[1].id==2850)
 local several=FP.API.FindCreatures("tooth");assert(#several.exact==0 and #several.partial>5)
 local places=FP.API.GetCreaturePlaces(2850)
 assert(#places.points==4 and places.inside==0 and places.rank==4 and places.minLevel==37 and not places.route)
 for _,pt in ipairs(places.points) do assert(pt.mapID==1418,"Broken Tooth is not on the Badlands map: "..tostring(pt.mapID)) end
 -- the mock's maps are 10,000 yards square: give the Badlands its own size for the merge
 local worldPos,mapInfo=C_Map.GetWorldPosFromMapPos,C_Map.GetMapInfo
 C_Map.GetWorldPosFromMapPos=function(mapID,v) if mapID==1418 then return 0,CreateVector2D(-v.y*1658.5,-v.x*2487.8) end return worldPos(mapID,v) end
 M.mapID=1418;M.px,M.py=.58,.30;FP.Pos:Refresh(true)
 M.chat={};SlashCmdList.HEARTHANDHUSTLE("hunt broken tooth")
 local h=assert(FP.cdb.hunt,"no hunt: "..table.concat(M.Chat()," | "))
 assert(h.name=="Broken Tooth" and h.places==4 and #h.stops==3 and h.stops[1].n==2 and h.length>1000 and h.length<1060)
 local active=FP.Waypoints:GetActive();assert(active.source.type=="hunt" and active.source.stop==1)
 local dungeonOnly=FP.API.GetCreaturePlaces(6490);assert(dungeonOnly and #dungeonOnly.points==0 and dungeonOnly.inside>0,"Azshir the Sleepless should be listed only inside a dungeon")
 SlashCmdList.HEARTHANDHUSTLE("hunt stop");assert(FP.cdb.hunt==nil)
 C_Map.GetWorldPosFromMapPos=worldPos
 assert(#FP.db.errors==0,"the hunt stored errors")
 print("PASS packaged rare hunt: Broken Tooth =",#places.points,"places,",#h.stops,"stops, a round of",h.length,"yards")
end
