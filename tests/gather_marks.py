"""GatherMate2's places as small marks and rings (v0.40.0). Mock-only.

The stand-in below has GatherMate2's shape (module names, pin fields, the order it
calls things in) and none of its code. tests/gathermate2-integration.lua runs the
same module against an installed copy of the real addon.
"""

GATHER = r'''
local G=FP.GatherMarks
local profile={showWorldMap=true,showMinimap=true,nodeRange=true,miniscale=.75,minimapAlpha=1}
local worldNodes={{4510550000,401,"Peacebloom","Herb Gathering"},{4600560000,401,"Peacebloom","Herb Gathering"},{4555555500,411,"Kingsblood","Herb Gathering"},
 {4700570000,203,"Iron Deposit","Mining"},{4710570000,202,"Tin Vein","Mining"},{4720570000,999,"Odd Chest","Treasure"}}
local px,py=0,0
local miniPins,calls={},{world=0,mini=0,config=0}
local Display={updateFrame={}}
local gm={db={profile=profile},HBD={GetPlayerWorldPosition=function() return px,py,1 end}}
local function newPin(coords,id,title,kind,world)
 local pin=M.NewFrame("Button");pin.texture=M.NewFrame("Texture");pin.coords,pin.nodeID,pin.title,pin.nodeType,pin.worldmap=coords,id,title,kind,world
 pin.texture:SetTexture("their icon");return pin
end
-- places on the minimap: yards east and north of the player
local near={{0,40,401,"Peacebloom","Herb Gathering",4510550000},{100,0,203,"Iron Deposit","Mining",4700570000},{400,0,203,"Iron Deposit","Mining",4710570000}}
function Display:addMiniPin(pin)
 calls.mini=calls.mini+1
 local dx,dy=px-pin.x1,py-pin.y1;local r=FP.API.GetMinimapViewRadius();local x,y=dx/r,dy/r
 local d=math.sqrt(x*x+y*y)/.9;if d>1 then x,y=x/d,y/d end
 pin:Show();pin:SetPoint("CENTER",Minimap,"CENTER",x*Minimap:GetWidth()/2,-y*Minimap:GetHeight()/2)
end
function Display:UpdateMiniMap()
 if not profile.showMinimap then return end
 for i,n in ipairs(near) do
  local pin=miniPins[i]
  if not pin then pin=newPin(n[6],n[3],n[4],n[5],false);pin.x1,pin.y1=n[1],n[2];miniPins[i]=pin end
  self:addMiniPin(pin)
 end
end
Display.WorldMapDataProvider={GetMap=function() return WorldMapFrame end}
function Display.WorldMapDataProvider:RefreshAllData()
 calls.world=calls.world+1
 WorldMapFrame:RemoveAllPinsByTemplate("GatherMate2WorldMapPinTemplate")
 if not profile.showWorldMap then return end
 for _,n in ipairs(worldNodes) do local pin=newPin(n[1],n[2],n[3],n[4],true);pin._pinTemplate="GatherMate2WorldMapPinTemplate";table.insert(WorldMapFrame._pins,pin) end
end
function Display:UpdateMaps() for i,pin in pairs(miniPins) do pin.coords=nil;pin:Hide();miniPins[i]=nil end;self:UpdateMiniMap();self.WorldMapDataProvider:RefreshAllData() end
function Display:ConfigChanged() calls.config=calls.config+1;self:UpdateMaps() end
function gm:GetModule(name) if name=="Display" then return Display elseif name=="Config" then return {UpdateConfig=function() Display:ConfigChanged() end} end end
local function worldPins() local out={};for p in WorldMapFrame:EnumeratePinsByTemplate("GatherMate2WorldMapPinTemplate") do out[#out+1]=p end;return out end
local function art(pin) return (pin.hhMark:GetTexture():gsub(".*gather%-","")) end
local function native(pin) return pin.texture:IsShown() and not (pin.hhMark and pin.hhMark:IsShown()) end
local function start() _G.GatherMate2=gm;G:OnEnable();M.RunTimers(2) end
'''


def cases(hub):
    return {
        'gather_marks_draw_shapes_colors_and_own_finds': GATHER + r'''
start();assert(G.hooked and not G.failed)
Display:UpdateMaps();for _,p in ipairs(worldPins()) do assert(native(p) and not p.hhMark,"off by default: GatherMate2 is untouched") end
FP.settings.gatherMarks.enabled=true;G:Apply()
local pins=worldPins();assert(#pins==6)
for i,p in ipairs(pins) do assert(not p.texture:IsShown() and p.hhMark:IsShown() and p.hhMark:GetWidth()==((i==4 or i==5) and 10 or 7),"herbs 7 px, ore outlines 10") end
assert(art(pins[1])=="diamond" and art(pins[4])=="ore" and art(pins[5])=="ore-dark" and art(pins[6])=="cross")
assert(pins[1].hhMark._color[2]==1 and pins[3].hhMark._color[1]==.35,"a color per kind")
assert(pins[1].hhMark._alpha==.8 and pins[3].hhMark._alpha==1 and G:IsOwn(4555555500) and not G:IsOwn(4600560000),"own finds are solid")
-- no kind is yellow or gold: the game's own marker on the minimap, the parchment on the world map
for _,c in ipairs({"Herb Gathering","Mining","Treasure","Fishing","Other"}) do for id=200,4401 do
 local kind,name=G:Look(c,id);local p=G.colors[name];assert(p,name)
 assert(not (p[1]>.6 and p[2]>.5 and p[3]<.5),"yellowish: "..name)
end end
FP.settings.gatherMarks.enabled=false;G:Apply()
for _,p in ipairs(worldPins()) do assert(native(p)) end
for _,p in ipairs(pins) do assert(native(p),"a mark survived switching off") end
''',
        'gather_marks_minimap_rings_leave_the_marker_and_the_rim_clear': GATHER + r'''
FP.settings.gatherMarks.enabled=true;start()
local a,b,c=miniPins[1],miniPins[2],miniPins[3]
assert(art(a)=="ring" and a.hhMark:GetWidth()==16 and not a.texture:IsShown() and a:IsShown() and b:IsShown())
assert(not c:IsShown(),"a place out of view must not sit on the rim")
-- a minimap wider than it is tall must not hide places that are in view
near[1][1],near[1][2]=0,190;Minimap:SetHeight(90);M.RunTimers(1);Display:UpdateMaps();a,b,c=miniPins[1],miniPins[2],miniPins[3]
assert(a:IsShown() and b:IsShown() and not c:IsShown());near[1][2]=40;Minimap:SetHeight(140);M.RunTimers(1);Display:UpdateMaps();a,b,c=miniPins[1],miniPins[2],miniPins[3]
Minimap:SetScale(2);M.RunTimers(1);Display:UpdateMiniMap();assert(a.hhMark:GetWidth()==8,"16 px on screen at any minimap scale");Minimap:SetScale(1)
-- walking there brings it into view
px=350;M.RunTimers(1);Display:UpdateMiniMap();assert(c:IsShown() and c.hhMark:IsShown())
-- two places of one kind almost on top of each other: one ring, the own find stays
px=0;near[4]={4,40,401,"Peacebloom","Herb Gathering",4512550700};near[5]={6,40,411,"Kingsblood","Herb Gathering",4512550100}
M.RunTimers(1);Display:UpdateMaps();a=miniPins[1];local own,other=miniPins[4],miniPins[5]
assert(not a.hhMark:IsShown() and own.hhMark:IsShown() and other.hhMark:IsShown(),"same kind merges, another kind does not")
Display:addMiniPin(a);assert(not a.hhMark:IsShown() and not a.texture:IsShown(),"moving must not bring a merged ring back")
FP.settings.gatherMarks.enabled=false;G:Apply();assert(native(miniPins[1]) and native(miniPins[3]) and miniPins[3]:IsShown(),"off: the rim is GatherMate2's again")
''',
        'gather_marks_buttons_flip_gathermate2s_own_settings': GATHER + hub + r'''
start();page("display");check("gatherMarksEnabled",true);assert(FP.settings.gatherMarks.enabled)
local key,button=G.key,G.button
assert(key:IsShown() and button:IsShown() and key.on and key:GetWidth()==32,"one small round button, not a box")
assert(key._point[1]=="TOPRIGHT","no map pin button: the right column")
local function tip() GameTooltip._lines={};key:GetScript("OnEnter")(key);local t={} for _,l in ipairs(GameTooltip._lines) do t[#t+1]=l[1] end return t end
local t=tip();assert(t[2]:find("hide",1,true))
assert(t[3]:find("Peacebloom",1,true) and t[3]:find("2",1,true),"herbs first, most common first: "..tostring(t[3]))
assert(t[5]:find("gather%-ore") and t[7]:find("Odd Chest",1,true) and not t[8])
assert(t[3]:find("|T",1,true) and t[3]:find(":255:255:255|t",1,true),"the key shows each kind's mark in its color")
key:GetScript("OnClick")(key)
assert(profile.showWorldMap==false and profile.showMinimap and #worldPins()==0 and calls.config==1)
assert(key:IsShown() and not key.on and key.icon._color[1]==.5,"the way back stays on the map, greyed")
t=tip();assert(t[2]:find("show",1,true) and t[3]:find("keeps recording",1,true) and not t[4],"hidden: no key")
key:GetScript("OnClick")(key);assert(profile.showWorldMap and #worldPins()==6 and key.on)
-- beside the game's own map pin button: right of it at the left, below it at the right
local pinButton=M.NewFrame("Button");pinButton:Show();WorldMapFrame.WorldMapTrackingPinButton=pinButton
pinButton.GetCenter=function() return 20,500 end;WorldMapFrame.ScrollContainer.GetCenter=function() return 400,300 end
G:UpdateKey();assert(key._point[1]=="LEFT" and key._point[2]==pinButton and key._point[3]=="RIGHT")
FP.Pins:UpdateListButton(WorldMapFrame);local list=FP.Pins.listButton;list._point=nil
G:UpdateKey();assert(list._point[2]==key and list._point[1]=="LEFT","Hearth & Hustle's list button follows the gathering button")
pinButton.GetCenter=function() return 20,500 end
pinButton.GetCenter=function() return 780,500 end;G:UpdateKey();assert(key._point[1]=="TOP" and key._point[3]=="BOTTOM")
pinButton:Hide();G:UpdateKey();assert(key._point[1]=="TOPRIGHT");WorldMapFrame.WorldMapTrackingPinButton=nil
button:GetScript("OnClick")();assert(profile.showMinimap==false and not next(miniPins) and button:IsShown())
button:GetScript("OnClick")();assert(profile.showMinimap and miniPins[1].hhMark:IsShown())
-- changed inside GatherMate2: the buttons follow
profile.showWorldMap=false;Display:ConfigChanged();assert(not key.on);profile.showWorldMap=true;Display:ConfigChanged()
G:Toggle("nodeRange");assert(profile.nodeRange==true,"no other GatherMate2 setting is ever written")
check("gatherMarksButton",false);assert(not button:IsShown());check("gatherMarksButton",true);assert(button:IsShown())
check("gatherMarksEnabled",false);assert(not key:IsShown() and not button:IsShown() and profile.showWorldMap and profile.showMinimap)
''',
        'gather_marks_do_nothing_when_gathermate2_is_missing_or_changed': GATHER + hub + r'''
FP.settings.gatherMarks.enabled=true
_G.GatherMate2=nil;G:OnEnable();assert(not G.hooked and not G:Active() and G.reason=="GatherMate2 is not loaded")
G:Apply();G:Toggle("showWorldMap");G:RefreshControls();page("display");assert(not H.controls.gatherMarksEnabled,"no section without GatherMate2")
_G.GatherMate2=gm
for _,name in ipairs({"addMiniPin","UpdateMiniMap","UpdateMaps","ConfigChanged","WorldMapDataProvider"}) do
 local old=Display[name];Display[name]=nil;G:OnEnable();assert(not G.hooked and G.reason and G:Status():find("Not available",1,true),name);Display[name]=old
end
local hbd=gm.HBD;gm.HBD=nil;G:OnEnable();assert(not G.hooked);gm.HBD=hbd
gm.GetModule=function() error("renamed") end;G:OnEnable();assert(not G.hooked)
assert(profile.showWorldMap and #FP.db.errors==0)
''',
        'gather_marks_an_error_puts_the_icons_back_once': GATHER + r'''
FP.settings.gatherMarks.enabled=true;start()
local pins=worldPins();assert(not native(pins[1]))
M.chat={}
worldNodes[2][4]=nil -- a later GatherMate2 renames a pin field
local ok=pcall(Display.UpdateMaps,Display);assert(ok,"GatherMate2's own code must not be interrupted")
assert(G.failed and not G:Active());M.RunTimers(1)
for _,p in ipairs(worldPins()) do assert(native(p)) end;for _,p in pairs(miniPins) do assert(native(p) and p:IsShown()) end
assert(not G.key:IsShown() and not G.button:IsShown() and G:Status():find("Switched off for this session",1,true))
local said=0;for _,line in ipairs(M.chat) do if line:find("its own icons again",1,true) then said=said+1 end end
Display:UpdateMaps();G:Apply();assert(said==1 and #FP.db.errors==1 and FP.db.errors[1].where=="gathermarks")
FP.db.errors={}
''',
    }
