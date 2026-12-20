"""Find NPCs (/hh find, v0.38.0). Mock-only.

The request (2026-12-19): the owner keeps another addon installed only for its list of
useful NPCs, "VERY easy to find professional trainers, weapon trainers, etc.", and wants
it here so that the other addon can go.

The cases use a small catalog of their own on the mock's world (every map the same
10000 yd square), except the one that reads the shipped catalog.
"""

FIND = r'''
local F,W,H=FP.Finder,FP.Waypoints,FP.Hub
M.quests={}
C_Map.GetWorldPosFromMapPos=function(mapID,v) return (mapID==1434 or mapID==1453) and 0 or 1,CreateVector2D(10000-v.y*10000,10000-v.x*10000) end
local function catalog(text) FP.NpcCatalog=text;F.entries=nil end
catalog("1\tAlda\tWeapon Master\tH\ttrainer_weapon\t1454:5000,5000\n"..
 "2\tBorn\tWeapon Master\tH\ttrainer_weapon\t1413:5000,5100\n"..
 "3\tCleo\tWeapon Master\tA\ttrainer_weapon\t1413:5000,5001\n"..
 "4\tDora\tMage Trainer\tH\ttrainer_class_mage\t1413:5000,5300\n"..
 "5\tEgon\tWarrior Trainer\tH\ttrainer_class_warrior\t1413:5000,5010\n"..
 "6\tFinn\t\tAH\ttrainer_profession_firstaid,vendor\t1413:9000,9000;1413:5000,5200\n"..
 "7\tGrom Vendor\tLeather Armor Merchant\tH\trepair,vendor\t1434:5000,5000\n"..
 "8\tHale\t\tAH\tbanker\t1434:1000,1000\n"..
 "9\tIvo\t\tAH\tinnkeeper\t~1453:5000,5000\n"..
 "-10\tMailbox\t\tH\tmailbox\t1413:5000,5050\n")
FP.db.data.npcs={};FP.db.data.trainers={}
local function stand(x,y,map) M.mapID=map or 1413;M.px=x/100;M.py=y/100;FP.Pos:Refresh(true) end
local function said(text) for _,line in ipairs(M.Chat()) do if tostring(line):find(text,1,true) then return true end end return false end
local function hush() M.chat={} end
local function names(rows) local out={};for _,r in ipairs(rows) do out[#out+1]=r.entry.name end;return table.concat(out,",") end
local function found() local out={};for _,wp in ipairs(W.list) do if wp.source and wp.source.type=="find" then out[#out+1]=wp end end;return out end
stand(50,50)
'''


# The owner's three examples (2026-12-19), with vendors in the quest database's shape.
ITEMS = FIND + r'''
local npcs={
 [1]={name="Alda",subName="Weapon Master",friendlyToFaction="H",spawns={[14]={{50,50}}}},
 [20]={name="Innkeeper Gry",subName="Innkeeper",friendlyToFaction="H",spawns={[14]={{50,53}}}},
 [21]={name="Trak'gen",subName="General Goods",friendlyToFaction="H",spawns={[14]={{50,60}}}},
 [22]={name="Allie",friendlyToFaction="A",spawns={[14]={{50,50}}}},
 [23]={name="Rekkul",subName="Poison Vendor",friendlyToFaction="H",spawns={[14]={{50,70}}}},
 [24]={name="Reagan",subName="Reagent Vendor",friendlyToFaction="H",spawns={[14]={{50,50}}}},
 [25]={name="Xen'to",subName="Cooking Supplier",friendlyToFaction="H",spawns={[14]={{50,55}}}},
 [26]={name="Farah",friendlyToFaction="AH",spawns={[33]={{50,50}}}},
 [27]={name="Nowhere",friendlyToFaction="AH",spawns={}},
 [28]={name="Unfriendly",spawns={[14]={{50,50}}}},
}
local items={
 [1179]={name="Ice Cold Milk",vendors={21,20,22,27,28}},
 [5140]={name="Flash Powder",vendors={23}},
 [4536]={name="Shiny Red Apple",vendors={25,21}},
 [4539]={name="Goldenbark Apple",vendors={21}},
 [11583]={name="Cactus Apple",vendors={}},
 [2892]={name="Deadly Poison",vendors={23}},
 [900]={name="Far Fish",vendors={26}},
 [901]={name="Secret Sauce"},
}
local reads=0
local data={Quest={},Object={},Npc=npcs,Item=items}
LibQuestieDB={flavor={expansion="Forever"},readMode="baked",RequireContract=function(v)return v==1 end,
 Support={Get=function()return {private={areaIdToUiMapId="return {[14]=1413,[33]=1434}",dungeons={}}} end}}
for kind,rows in pairs(data) do LibQuestieDB[kind]={Get=function(id,key) if key=="vendors" then reads=reads+1 end return rows[id] and rows[id][key] end,
 GetAllIds=function() local ids={};for id in pairs(rows) do ids[#ids+1]=id end;table.sort(ids);return ids end} end
-- in the catalog without a title, as the shipped one has him
catalog(FP.NpcCatalog.."23\tRekkul\t\tH\tvendor\t1413:5000,6900\n")
F.sold=nil;stand(50,52)
'''


# Workplaces: a Horde smithy (two anvils), an Alliance one nearer, one in the wild.
WORK = ITEMS + r'''
items[2901]={name="Mining Pick",vendors={24}}
local objects={
 [1]={name="Anvil",spawns={[14]={{50,54},{50,54.5}}}},
 [2]={name="Anvil",spawns={[14]={{60,52}}}},
 [3]={name="Stone Anvil",spawns={[14]={{50,70}}}},
 [4]={name="Anvil",spawns={[2597]={{50,52.1}},[90]={{-1,-1}}}},
 [5]={name="Forge",spawns={[14]={{50,54.2}}}},
 [6]={name="Cozy Fire",spawns={[14]={{50,54.1}}}},
 [7]={name="Alchemy Lab",spawns={[90]={{-1,-1}}}},
 [8]={name="Dwarven Brazier",spawns={[14]={{50,52}}}},
}
LibQuestieDB.Object={Get=function(id,key) return objects[id] and objects[id][key] end,GetAllIds=function() return {1,2,3,4,5,6,7,8} end}
LibQuestieDB.Support={Get=function() return {private={areaIdToUiMapId="return {[14]=1413,[33]=1434,[2597]=1413,[90]=1413}",
 dungeons={[90]={"Deep Hole",{},0,{{14,30,30}}}}}} end}
catalog("40\tSmith\t\tH\trepair\t1413:5000,5410\n41\tAlly\t\tA\trepair\t1413:6000,5210\n42\tElaria Anvilwind\t\tAH\trepair\t1434:5000,5000\n24\tReagan\t\tH\tvendor\t1413:5000,5000\n")
F.places=nil;stand(58,52)
'''


def cases(hub):
    return {
        'npc_finder_points_the_arrow_at_the_nearest_one_of_my_faction': FIND + r'''
local manual=W:Add(1413,.1,.1,"Mine",{persistent=true})
stand(50,52);hush();cmd("find weapon master")
-- Born is 100 yd away, Alda 200 yd, and Cleo nearer than both but Alliance
local wp=active();assert(wp.source.type=="find" and wp.source.npc==2 and wp.title=="Born (Weapon Master)",wp.title)
assert(wp.mapID==1413 and wp.x==.5 and wp.y==.51)
assert(said("Heading to Born (Weapon Master) — The Barrens, 100 yd") and said("then Alda (Weapon Master) — Map 1454, 200 yd"),table.concat(M.Chat(),"\n"))
assert(not said("Cleo"))
-- the next search replaces it and keeps the player's own waypoint
cmd("find mail");assert(#found()==1 and active().source.npc==-10 and active().title=="Mailbox" and W:Get(manual.id))
-- an NPC with several places is offered at the nearest one; without a title the service names it
cmd("find first aid");assert(active().y==.52 and active().title=="Finn (first aid trainer)",active().title)
''',
        'npc_finder_understands_the_words_for_a_service': FIND + r'''
for text,key in pairs({["weapon master"]="trainer_weapon",Weapon="trainer_weapon",inn="innkeeper",fp="flight",["flight master"]="flight",
 bank="banker",ah="auctioneer",["auction house"]="auctioneer",["First Aid"]="trainer_profession_firstaid",["tailoring trainer"]="trainer_profession_tailoring",
 trainer="class",["class trainer"]="class",riding="trainer_riding",merchant="vendor",vendor="vendor",mailbox="mailbox"}) do
 assert(F:ServiceFor(text)==key,text..": "..tostring(F:ServiceFor(text)))
end
assert(F:ServiceFor("born")==nil)
-- every service and profession has rows in the shipped data (checked below) and its own words only
local seen={}
for _,list in ipairs({F.services,F.professions,F.workplaces}) do for _,s in ipairs(list) do for i=3,#s do assert(not seen[s[i]],"two services answer to "..s[i]);seen[s[i]]=true end end end
''',
        'npc_finder_class_trainer_is_the_one_for_my_class': FIND + r'''
assert(names(F:Rows({service="class"}))=="Dora")
M.class="WARRIOR";assert(names(F:Rows({service="class"}))=="Egon")
M.class="PRIEST";hush();cmd("find class trainer");assert(#found()==0 and said("No class trainer known for your character."))
''',
        'npc_finder_searches_names_and_titles': FIND + r'''
stand(50,52)
assert(names(F:Rows({text="leather merchant"}))=="Grom Vendor")
assert(names(F:Rows({text="WEAPON"}))=="Born,Cleo,Alda")
assert(names(F:Rows({text="weapon",faction=true}))=="Born,Alda")
assert(names(F:Rows({text="weapon",faction=true,zone=true}))=="Born")
assert(#F:Rows({text="+ ["})==0 and #F:Search({text="+ ["})==0)
assert(names(F:Rows({text="GROM vendors"}))=="Grom Vendor")
hush();cmd("find alda");assert(active().source.npc==1)
hush();cmd("find nobody at all");assert(active().source.npc==1 and said("Nobody called \"nobody at all\""))
''',
        'npc_finder_other_continent_and_no_position_never_pick_at_random': FIND + r'''
hush();cmd("find bank");assert(#found()==0 and said("No banker known on this continent."))
local rows=F:Rows({});assert(names(rows):find("Grom Vendor,Hale$"),names(rows))
assert(F:RowLabel(rows[#rows])=="Hale (banker) — Map 1434, another continent")
-- a name the player typed is still a destination: the sea crossing is the travel hint's job
cmd("find hale");assert(active().source.npc==8)
-- inside a dungeon there is no position
W:Clear();C_Map.GetPlayerMapPosition=function() return nil end
hush();cmd("find weapon");assert(#found()==0 and said("Your position cannot be read here."))
''',
        'npc_finder_classic_place_on_a_reshaped_map_is_converted_or_left_out': FIND + r'''
-- the game cannot place it: no row rather than one hundreds of yards off
C_Map.GetMapPosFromWorldPos=function() return nil end
assert(#F:Rows({service="innkeeper"})==0)
local asked
C_Map.GetMapPosFromWorldPos=function(c,v,mapID) local n,w=v:GetXY();asked={c,n,w,mapID};return mapID,CreateVector2D(.61,.62) end
local rows=F:Rows({service="innkeeper"})
assert(#rows==1 and rows[1].point.x==.61 and rows[1].point.y==.62 and not rows[1].point.classic)
-- the middle of Classic Stormwind's map, in world yards
assert(asked[1]==0 and asked[4]==1453 and math.abs(asked[2]+8727.03)<.1 and math.abs(asked[3]-708.84)<.1,asked[2].." "..asked[3])
-- another map's answer is not this map's place
F.entries=nil;C_Map.GetMapPosFromWorldPos=function() return 1429,CreateVector2D(.5,.5) end
assert(#F:Rows({service="innkeeper"})==0)
''',
        'npc_finder_uses_where_the_recorder_met_them': FIND + r'''
local N,T=FP.db.data.npcs,FP.db.data.trainers
-- Born moved: the place on that map is replaced, not added
N[2]={n="Born",flags={trainer=true},pos={{m=1413,x=.3,y=.3}}}
local row=F:Rows({text="born"})[1];assert(row.point.x==.3 and row.point.met)
-- met only as a quest giver: the catalog stands
N[1]={n="Alda",flags={quest=true},pos={{m=1454,x=.1,y=.1}}}
assert(F:Rows({text="alda"})[1].point.x==.5)
-- new on Forever: added with what was recorded
N[900]={n="Newt",flags={taxi=true},pos={{m=1413,x=.5,y=.5}}}
N[901]={n="Olga",flags={trainer=true},pos={{m=1413,x=.5,y=.5}}};T[901]={tradeskill=true,services={a={skill="Tailoring"},b={skill="Tailoring"},c={}}}
N[902]={n="Pim",flags={trainer=true},pos={{m=1413,x=.5,y=.5}}};T[902]={class="MAGE",services={a={}}}
N[903]={n="Quin",flags={inn=true},pos={{m=1413,x=.5,y=.5}}}
N[904]={n="Rolf",flags={quest=true},pos={{m=1413,x=.5,y=.5}}}
N[905]={n="Sven",flags={vendor=true},pos={}}
assert(names(F:Rows({service="flight"}))=="Newt" and names(F:Rows({service="trainer_profession_tailoring"}))=="Olga" and names(F:Rows({service="innkeeper"})):find("Quin"))
-- the recorder notes the player's class at every trainer, so it does not make one a class trainer
assert(names(F:Rows({service="class"}))=="Dora" and #F:Rows({text="pim"})==1)
assert(#F:Rows({text="rolf"})==0 and #F:Rows({text="sven"})==0)
-- looking writes nothing
assert(N[2].pos[1].x==.3 and #F.entries[2].points==1 and F.entries[2].points[1].x==.5)
''',
        'npc_finder_page_buttons_search_and_filters': hub + FIND + r'''
stand(50,52);hush();cmd("find");assert(H.selected=="npcs" and #found()==0,"opening the page must not move the arrow")
local list=H.controls.findList
assert(H.controls.find_trainer_pet_hunter==nil,"pet trainer is for hunters")
for _,s in ipairs(F.professions) do assert(H.controls["find_"..s[1]],s[1]) end
click("find_trainer_weapon")
assert(active().source.npc==2 and list.selected==2 and #list.items==2 and H.controls.findShowing:GetText()=="Showing: weapon master, nearest first.")
list.rows[2]:GetScript("OnClick")(list.rows[2]);assert(active().source.npc==2,"choosing a row only selects it")
click("findGuide");assert(active().source.npc==1)
check("findFaction",false);assert(FP.settings.finder.faction==false and #list.items==3)
check("findZone",true);assert(FP.settings.finder.zone==true and #list.items==2)
check("findZone",false);check("findFaction",true)
field("findSearch","leather");H.controls.findSearch:GetScript("OnTextChanged")(H.controls.findSearch)
assert(#list.items==1 and list.items[1].key==7 and H.controls.findShowing:GetText()=="Matching \"leather\", nearest first.")
click("findAll");H:Refresh();assert(#list.items==8 and H.controls.findSearch:GetText()=="")
M.combat=true;click("find_mailbox");assert(active().source.npc==-10);M.combat=false
''',
        'npc_finder_shipped_catalog_is_complete_and_well_formed': r'''
local F=FP.Finder
assert(F.entries==nil,"read only when asked for")
local lines,n=0,0
for _ in FP.NpcCatalog:gmatch("[^\n]+") do lines=lines+1 end
local count={}
for id,e in pairs(F:Catalog()) do
 n=n+1;assert(#e.points>0 and e.name~="" and next(e.services),id)
 for _,p in ipairs(e.points) do assert(FP.Util.ValidMapPoint(p.mapID,p.x,p.y),id) end
 for s in pairs(e.services) do for f in e.fac:gmatch(".") do count[s..f]=(count[s..f] or 0)+1 end end
end
assert(n==lines and n>1700,n.." of "..lines)
for _,list in ipairs({F.services,F.professions}) do for _,s in ipairs(list) do
 if s[1]~="class" then assert((count[s[1].."H"] or 0)>0 and (count[s[1].."A"] or 0)>0,s[1]) end
end end
for _,c in ipairs({"warrior","paladin","hunter","rogue","priest","shaman","mage","warlock","druid"}) do
 assert(count["trainer_class_"..c.."H"] and count["trainer_class_"..c.."A"],c)
end
-- a known one: Hanashi, Orgrimmar's weapon master
local e=F.entries[2704];assert(e.name=="Hanashi" and e.services.trainer_weapon and e.points[1].mapID==1454 and math.abs(e.points[1].x-.8142)<1e-9)
''',
        'npc_finder_owner_examples_ice_cold_milk_flash_powder_apples': ITEMS + r'''
-- typed as the owner wrote it; Gry is 100 yd away, Trak'gen 800, Allie (Alliance) and the unfriendly one nearer
hush();cmd("find ice-cold milk")
local wp=active();assert(wp.title=="Ice Cold Milk: Innkeeper Gry" or wp.title=="Ice Cold Milk: Innkeeper Gry (Innkeeper)",wp.title)
assert(wp.source.type=="find" and wp.source.npc==20 and wp.source.item==1179 and wp.y==.53)
assert(said("then Ice Cold Milk: Trak'gen (General Goods) — The Barrens, 800 yd") and not said("Allie") and not said("Unfriendly") and not said("Nowhere"),table.concat(M.Chat(),"\n"))
-- not every reagent vendor: only who sells it
hush();cmd("find flash powder");assert(active().source.npc==23 and not said("Reagan") and #found()==1)
-- apples: two different items are for sale. The player says which; the arrow stays
hush();cmd("find apples");assert(active().source.item==5140)
assert(said("Nothing is called exactly \"apples\", so the arrow stays. 2 names") and said("Shiny Red Apple: Xen'to (Cooking Supplier) — The Barrens, 300 yd") and said("Goldenbark Apple: Trak'gen") and not said("Cactus"),table.concat(M.Chat(),"\n"))
cmd("find shiny red apples");assert(active().source.npc==25)
-- a shift-clicked link
cmd("find |cffffffff|Hitem:1179::::::::38:::::|h[Ice Cold Milk]|h|r");assert(active().source.item==1179 and active().source.npc==20)
-- the title comes from the quest database: people first, and the items of that name are mentioned
hush();cmd("find poison");assert(active().source.npc==23 and active().source.item==nil and said("1 item on sale with that name too"),table.concat(M.Chat(),"\n"))
''',
        'npc_finder_a_piece_of_a_name_never_moves_the_arrow': ITEMS + r'''
-- the owner typed "anvil" and was sent to Elaria Anvilwind, another continent away (an
-- anvil is a destination of its own since, so the piece here is "anvi")
catalog(FP.NpcCatalog.."30\tElaria Anvilwind\t\tAH\trepair\t1434:5000,5000\n31\tNear Anvilson\t\tAH\tvendor\t1413:5000,5200\n")
cmd("find alda");local keep=active().id
hush();cmd("find anvi")
assert(active().id==keep and said("Nothing is called exactly \"anvi\"") and said("Elaria Anvilwind") and said("Near Anvilson"),table.concat(M.Chat(),"\n"))
-- a piece of one item's name neither
hush();cmd("find powde");assert(active().id==keep and said("Flash Powder: Rekkul"))
-- a whole word of the name goes there, also across the sea
cmd("find anvilwind");assert(active().source.npc==30)
cmd("find anvilson");assert(active().source.npc==31)
-- a whole word of a title only on this continent: Grom's is "Leather Armor Merchant", map 1434
keep=active().id;hush();cmd("find leather armor");assert(active().id==keep and said("Grom Vendor"))
''',
        'npc_finder_matches_words_not_pieces_and_ranks_them': ITEMS + r'''
items[910]={name="Claymore",vendors={25}};items[911]={name="Iron Ore",vendors={21}};items[912]={name="Orecrusher Axe",vendors={25}}
items[913]={name="Recipe: Iron Ore Soup",vendors={25}};items[914]={name="Red Delicious Stormapple",vendors={25}}
items[915]={name="Apple Pie",vendors={21}};items[916]={name="Applejack",vendors={25}}
F.sold=nil
local function list(text) F:Index(true);local out={};for _,r in ipairs(F:Search({text=text,faction=true})) do out[#out+1]=r.item and r.item.name or r.entry.name end;return table.concat(out,", ") end
-- the thing, then its recipe, then words that only start like it; never a piece from inside a word
assert(list("ore")=="Iron Ore, Recipe: Iron Ore Soup, Orecrusher Axe",list("ore"))
assert(list("recipe ore")=="Recipe: Iron Ore Soup" or list("recipe ore"):find("^Recipe: Iron Ore Soup"),list("recipe ore"))
assert(not list("apple"):find("Stormapple") and list("apple"):find("Applejack$"),list("apple"))
assert(list("jack")=="" and list("flash po")=="Flash Powder")
-- one thing has the word: go there, whatever else starts like it
cmd("find ore");assert(active().source.item==911)
-- several: only those, the arrow stays
local keep=active().id;hush();cmd("find apple")
assert(active().id==keep and said("3 names") and said("Apple Pie") and not said("Applejack") and not said("Stormapple"),table.concat(M.Chat(),"\n"))
''',
        'npc_finder_item_nobody_near_or_nobody_at_all': ITEMS + r'''
cmd("find flash powder");local keep=active().id
hush();cmd("find far fish");assert(active().id==keep and said("No vendor for Far Fish known on this continent."))
hush();cmd("find secret sauce");assert(active().id==keep and said("Nobody called \"secret sauce\" and no vendor item of that name"))
hush();cmd("find cactus apple");assert(active().id==keep and said("no vendor item of that name"))
-- the whole list is never read in a fight; people are still found
F.sold=nil;local quiet=FP.API.InCombat;FP.API.InCombat=function() return true end
hush();cmd("find ice cold milk");assert(F.sold==nil and active().id==keep and said("read out of combat"))
cmd("find rekkul");assert(active().source.npc==23 and F.sold==nil)
FP.API.InCombat=quiet;cmd("find ice cold milk");assert(active().source.item==1179)
-- every item is read once, however often it is asked for
local before=reads;cmd("find ice cold milk");assert(reads-before<=2,reads-before)
-- without the quest database it says what is missing
LibQuestieDB=nil;F.sold=nil;F.entries=nil;hush();cmd("find flash powder");assert(said("needs the QuestieDB addon"))
''',
        'npc_finder_shops_seen_fill_in_what_the_database_lacks': ITEMS + r'''
FP.settings.record=true;FP.settings.recordDataset=false
local N=FP.db.data.npcs
local function shop(id,name,stock) M.SetUnit("npc",{guid="Creature-0-4379-1-13-"..id.."-00003BB8F0",name=name,level=30,reaction=5})
 C_MerchantFrame=C_MerchantFrame or {};C_MerchantFrame.GetItemInfo=function(i) return stock[i] and {name="x",price=5,stackCount=1,numAvailable=-1} end
 GetMerchantNumItems=function() return #stock end;GetMerchantItemLink=function(i) return "|Hitem:"..stock[i].."|h[x]|h" end
 M.FireEvent("MERCHANT_SHOW");M.SetUnit("npc",nil) end
stand(50,51);shop(24,"Reagan",{5140,901})
assert(N[24].sells[5140] and N[24].sells[901] and next(FP.db.data.vendors)==nil and next(FP.db.data.items)==nil,"ids only, no price list")
stand(50,52);hush();cmd("find flash powder")
assert(active().source.npc==24 and said("seen on sale") and said("then Flash Powder: Rekkul"),table.concat(M.Chat(),"\n"))
-- an item no vendor is listed for
cmd("find secret sauce");assert(active().source.npc==24 and active().source.item==901)
-- a later visit replaces what it sold; a window that shows nothing does not
stand(50,51);shop(24,"Reagan",{901});stand(50,52);assert(N[24].sells[5140]==nil and N[24].sells[901])
shop(24,"Reagan",{});assert(N[24].sells[901])
-- a merchant neither list has
shop(999,"Newcomer",{5140});cmd("find flash powder");assert(active().source.npc==999)
-- recording off writes nothing
FP.settings.record=false;shop(998,"Quiet",{5140});assert(N[998]==nil)
''',
        'npc_finder_prefers_the_quest_databases_places': ITEMS + r'''
-- the catalog has Alda on map 1454; the quest database, which is right more often, in the Barrens
assert(F:Rows({service="trainer_weapon"})[1].point.mapID==1413 or F:Rows({text="alda"})[1].point.mapID==1413)
-- where the player met her beats both
FP.db.data.npcs[1]={n="Alda",flags={trainer=true},pos={{m=1413,x=.2,y=.2}}}
local p=F:Rows({text="alda"})[1].point;assert(p.x==.2 and p.met)
-- an NPC it has no place for keeps the catalog's
npcs[2]={name="Born",spawns={}};F.entries=nil;assert(F:Rows({text="born"})[1].point.y==.51)
''',
        'npc_finder_page_searches_items_and_lists_every_seller': hub + ITEMS + r'''
cmd("find");local list=H.controls.findList
local function search(text) field("findSearch",text);H.controls.findSearch:GetScript("OnTextChanged")(H.controls.findSearch) end
search("apple")
assert(#list.items==0 and H.controls.findShowing:GetText():find("Still reading the item list",1,true))
M.RunTimers(1);M.RunTimers(1)
assert(F.sold.done and #list.items==2 and not H.controls.findShowing:GetText():find("Still",1,true),#list.items)
assert(list.items[1].item.name=="Shiny Red Apple" and list.items[2].item.name=="Goldenbark Apple")
assert(not H.controls.findSellers:IsEnabled())
list.rows[1]:GetScript("OnClick")(list.rows[1]);click("findSellers")
assert(H.controls.findSearch:GetText()=="Shiny Red Apple" and #list.items==2 and list.items[1].entry.name=="Xen'to" and list.items[2].entry.name=="Trak'gen")
list.rows[2]:GetScript("OnClick")(list.rows[2]);click("findGuide");assert(active().source.npc==21 and active().source.item==4536)
-- people and items together
search("poison");assert(#list.items==2)
-- a service button empties the search and marks its own choice
click("find_trainer_weapon");assert(H.controls.findSearch:GetText()=="" and H:Selected(list).entry.name==FP.Waypoints:GetActive().title:match("^%a+"))
''',
        'npc_finder_anvil_forge_and_fire': WORK + r'''
-- the Alliance smithy is nearest and left out; the two Horde anvils side by side are one row
hush();cmd("find anvil")
local wp=active();assert(wp.y==.54 and wp.title=="Anvil",wp.title.." "..wp.y)
assert(said("then Stone Anvil — The Barrens, 1.97k yd, no town there") and not said("Anvilwind"),table.concat(M.Chat(),"\n"))
local rows=F:Rows({service="anvil",faction=true});assert(#rows==2,#rows)
assert(#F:Rows({service="anvil"})==3 and #F:Rows({service="anvil",faction=true,zone=true})==2)
cmd("find smelter");assert(active().title=="Forge" and #found()==1)
cmd("find campfire");assert(active().title=="Cozy Fire")
-- in a dungeon only: the entrance, and only for those that have no other place
hush();cmd("find alchemy lab");assert(active().title=="Alchemy Lab (inside Deep Hole)" and active().x==.3,active().title)
hush();local keep=active().id;cmd("find moonwell");assert(active().id==keep and said("No moonwell known for your character."))
-- battlegrounds are left out
for _,w in ipairs(F:Workplaces()) do assert(w.point.y~=.521) end
''',
        'npc_finder_workplaces_wait_for_the_fight_and_need_the_database': WORK + r'''
local quiet=FP.API.InCombat;FP.API.InCombat=function() return true end
hush();cmd("find anvil");assert(#found()==0 and F.places==nil and said("read out of combat"))
FP.API.InCombat=quiet;cmd("find anvil");assert(#found()==1)
-- once read, also in a fight
W:Clear();FP.API.InCombat=function() return true end;cmd("find anvil");assert(#found()==1);FP.API.InCombat=quiet
W:Clear();LibQuestieDB=nil;F.places=nil;F.entries=nil;hush();cmd("find anvil");assert(#found()==0 and said("needs the QuestieDB addon"))
''',
        'npc_finder_page_workplaces_and_tools': hub + WORK + r'''
cmd("find");local list=H.controls.findList
click("find_anvil");assert(#list.items==2 and H:Selected(list).point.y==.54 and H.controls.findShowing:GetText():find("anvil",1,true))
assert(not H.controls.find_blackforge and H.controls.find_alchemylab)
click("find_item2901");assert(H.controls.findSearch:GetText()=="Mining Pick" and active().source.item==2901 and active().source.npc==24)
for _=1,3 do M.RunTimers(1) end;H:Refresh()
assert(H:Selected(list) and H:Selected(list).item.id==2901,"the list follows once the items are read")
for _,tool in ipairs(F.tools) do assert(H.controls["find_item"..tool[1]]) end
-- typed into the search box
field("findSearch","forge");H.controls.findSearch:GetScript("OnTextChanged")(H.controls.findSearch)
assert(list.items[1].entry.name=="Forge")
''',
    }
