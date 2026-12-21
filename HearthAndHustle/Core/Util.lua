-- HearthAndHustle / Core / Util.lua
local ADDON, FP = ...
local U = {}
FP.Util = U

local floor, sqrt, atan2, pi = math.floor, math.sqrt, math.atan2, math.pi

function U.Now()
	return FP.API.Now()
end

function U.Round(n, decimals)
	local m = 10 ^ (decimals or 0)
	return floor(n * m + 0.5) / m
end

-- Map coordinates are stored with 4 decimals (0.0001 of a map ~ 0.5 yd in a zone).
function U.Coord(v)
	return floor(v * 10000 + 0.5) / 10000
end

function U.FormatCoords(x, y)
	if not x or not y then return "?" end
	return string.format("%.1f, %.1f", x * 100, y * 100)
end

-- Two decimals, for a waypoint: the player may have typed an exact place.
function U.FormatExactCoords(x, y)
	if not x or not y then return "?" end
	return string.format("%.2f, %.2f", x * 100, y * 100)
end

function U.FormatDistance(yards)
	if not yards then return "?" end
	if yards >= 10000 then return string.format("%.1fk yd", yards / 1000) end
	if yards >= 1000 then return string.format("%.2fk yd", yards / 1000) end
	return string.format("%d yd", floor(yards + 0.5))
end

function U.FormatTime(seconds)
	if not seconds or seconds < 0 then return "?" end
	seconds = floor(seconds + 0.5)
	if seconds < 60 then return seconds .. "s" end
	local m = floor(seconds / 60)
	local s = seconds % 60
	if m < 60 then return string.format("%dm%02ds", m, s) end
	return string.format("%dh%02dm", floor(m / 60), m % 60)
end

function U.MoneyString(copper)
	copper = tonumber(copper) or 0
	local g = floor(copper / 10000)
	local s = floor((copper % 10000) / 100)
	local c = copper % 100
	if g > 0 then return string.format("%dg %ds %dc", g, s, c) end
	if s > 0 then return string.format("%ds %dc", s, c) end
	return string.format("%dc", c)
end

function U.Trim(s)
	return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Forever uses count-first labels; retain Classic suffix compatibility.
function U.ObjectiveText(text)
 local label=U.Trim((tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  :gsub("^%s*%d+%s*/%s*%d+%s*", ""):gsub(":%s*%d+%s*/%s*%d+%s*$", "")))
 if label=="" or label=="slain" or label=="killed" or label=="defeated" then return nil end
 return label
end

-- Text received from another player: no escape sequences or control bytes.
function U.PlainText(s)
	return (tostring(s or ""):gsub("[|%c]", ""))
end

function U.Split(s, sep)
	local out = {}
	sep = sep or "%s"
	for piece in tostring(s or ""):gmatch("([^" .. sep .. "]+)") do out[#out + 1] = piece end
	return out
end

function U.Count(t)
	local n = 0
	if type(t) == "table" then for _ in pairs(t) do n = n + 1 end end
	return n
end

function U.Copy(t)
	local o = {}
	for k, v in pairs(t) do o[k] = v end
	return o
end

function U.Equal(a,b)
 if type(a)~=type(b) then return false end
 if type(a)~="table" then return a==b end
 for k,v in pairs(a) do if not U.Equal(v,b[k]) then return false end end
 for k in pairs(b) do if a[k]==nil then return false end end
 return true
end

-- Bound optional observations by retaining the most recently seen records.
function U.TrimRecords(records,limit)
 if U.Count(records)<=limit then return end
 local keys={}
 for k,v in pairs(records) do
  local t=type(v)=="table" and (v.last or v.t or v.first) or v
  keys[#keys+1]={key=k,t=U.Finite(t) and t or 0}
 end
 table.sort(keys,function(a,b) if a.t~=b.t then return a.t>b.t end return tostring(a.key)<tostring(b.key) end)
 for i=limit+1,#keys do records[keys[i].key]=nil end
end

function U.Finite(n)
	return type(n) == "number" and n == n and n > -math.huge and n < math.huge
end

function U.ValidMapPoint(mapID, x, y)
	return U.Finite(mapID) and mapID > 0 and mapID == floor(mapID)
		and U.Finite(x) and x >= 0 and x <= 1 and U.Finite(y) and y >= 0 and y <= 1
end

-- Push onto a bounded list (ring semantics: oldest dropped).
function U.Push(list, value, max)
	list[#list + 1] = value
	if max then
		while #list > max do table.remove(list, 1) end
	end
	return value
end

-- GUID: "Creature-0-4379-0-13-3131-00003BB8D2" -> "Creature", 3131
-- Player GUIDs ("Player-<server>-<hex>") return "Player", nil.
function U.ParseGUID(guid)
	if type(guid) ~= "string" then return nil end
	local kind, rest = guid:match("^([A-Za-z]+)%-(.+)$")
	if not kind then return nil end
	if kind == "Creature" or kind == "Vehicle" or kind == "Pet" or kind == "GameObject" then
		local parts = U.Split(rest, "-")
		-- 0-serverID-instanceID-zoneUID-ID-spawnUID
		local id = tonumber(parts[5])
		return kind, id
	end
	return kind, nil
end

-- Full creature/pet/object GUID: kind, id, zoneUID (unique per instance
-- instance: a dungeon reset gives a new one), instanceID (map), spawnUID.
function U.ParseGUIDFull(guid)
	local kind, id = U.ParseGUID(guid)
	if not kind or (kind ~= "Creature" and kind ~= "Vehicle" and kind ~= "Pet" and kind ~= "GameObject") then return kind, id end
	local parts = U.Split(guid:match("^[A-Za-z]+%-(.+)$"), "-")
	return kind, id, parts[4], tonumber(parts[3]), parts[6]
end

-------------------------------------------------------------------------------
-- Geometry. World coordinates from C_Map.GetWorldPosFromMapPos are
-- (x = north, y = west). GetPlayerFacing is radians counter-clockwise from
-- north (pi/2 = west). Bearing uses the same convention so arrow = bearing - facing.
-------------------------------------------------------------------------------
function U.Distance(ax, ay, bx, by)
	local dx, dy = bx - ax, by - ay
	return sqrt(dx * dx + dy * dy)
end

function U.Bearing(px, py, tx, ty)
	return atan2(ty - py, tx - px)
end

function U.NormalizeAngle(a)
	while a > pi do a = a - 2 * pi end
	while a <= -pi do a = a + 2 * pi end
	return a
end

function U.Centroid(points)
	local n, sx, sy = 0, 0, 0
	for _, p in ipairs(points) do
		if p.x and p.y then
			n = n + 1
			sx, sy = sx + p.x, sy + p.y
		end
	end
	if n == 0 then return nil end
	return sx / n, sy / n, n
end

-- Screen offset of a target on a north-up (or facing-up) circular minimap.
-- rel = angle counter-clockwise from "up"; returns x (right), y (up).
function U.RadialOffset(rel, pixels)
	return -math.sin(rel) * pixels, math.cos(rel) * pixels
end

function U.Plural(n, word)
	return n .. " " .. word .. ((n == 1) and "" or "s")
end

function U.Truncate(s, n)
	s = tostring(s or "")
	local ends={}
 for i=1,#s do
  local b=s:byte(i)
  if b<128 or b>=192 then ends[#ends+1]=i end
 end
 if #ends<=n then return s end
 return s:sub(1,(ends[math.max(1,n)] or 1)-1).."…"
end
