#!/usr/bin/env python3
"""Build HearthAndHustle/Data/NpcCatalog.lua: who offers which service, and where.

Source: the MIT-licensed "WaypointTracker_Data" addon folder (version pinned below),
which compiles pfQuest (MIT), All The Things (MIT), Efficient Games' EG Link output
(CC BY 4.0) and player observations (MIT). Only facts are taken: ids, names, titles,
faction, service and coordinates.

World.lua of that folder is GPL data (QuestieDB, ForeverCore, ForeverDB.net). This
addon is MIT, so the file is never opened; see THIRD_PARTY_NOTICES.txt.

Usage: tools/import-npc-catalog.py ".../Interface/AddOns/WaypointTracker_Data"
"""
import collections
import re
import sys
from pathlib import Path

VERSION = "1.6.0"
FILES = ("Data.lua", "Names_enUS.lua", "Trainers.lua", "Curated.lua", "Forever.lua")
OUT = Path(__file__).resolve().parent.parent / "HearthAndHustle/Data/NpcCatalog.lua"

# Classic area id -> Forever uiMapID, for the pfQuest rows (which are keyed by area).
AREA = {14: 1411, 215: 1412, 17: 1413, 36: 1416, 45: 1417, 3: 1418, 4: 1419, 85: 1420, 130: 1421,
        28: 1422, 139: 1423, 267: 1424, 47: 1425, 1: 1426, 51: 1427, 46: 1428, 12: 1429, 41: 1430,
        10: 1431, 38: 1432, 44: 1433, 33: 1434, 8: 1435, 40: 1436, 11: 1437, 141: 1438, 148: 1439,
        331: 1440, 400: 1441, 406: 1442, 405: 1443, 357: 1444, 15: 1445, 440: 1446, 16: 1447,
        361: 1448, 490: 1449, 493: 1450, 1377: 1451, 618: 1452, 1519: 1453, 1637: 1454, 1537: 1455,
        1638: 1456, 1657: 1457, 1497: 1458}
# Forever reshaped these maps: a Classic percentage there is converted in game ("~").
RESHAPED = {1412, 1423, 1433, 1453}
# Classic lists a city NPC on the city map and again on the zone around it.
CITY_ZONE = {1453: 1429, 1454: 1411, 1455: 1426, 1456: 1412, 1457: 1438, 1458: 1420}
CONTINENTS = {947, 1414, 1415}
SERVICES = ("mailbox", "innkeeper", "flight", "repair", "vendor", "banker", "auctioneer", "stablemaster",
            "spirithealer", "battlemaster", "meetingstone")


def block(text, name):
    found = re.search(r"\b" + name + r" = \[(=*)\[\n(.*?)\]\1\]", text, re.S)
    if not found:
        raise SystemExit(f"section not found: {name}")
    return [line for line in found.group(2).split("\n") if line]


def faction(value):
    return ("A" if "A" in value else "") + ("H" if "H" in value else "")


def thousandths(text, maps):
    """"1429:414,658,416,656;1453:..." -> [(map, x, y)] with x, y in 0..1."""
    out = []
    for key, numbers in re.findall(r"(\d+):([\d,]+)", text):
        values = [int(v) for v in numbers.split(",") if v]
        mapped = maps(int(key))
        if mapped:
            out += [(mapped, values[i] / 1000, values[i + 1] / 1000) for i in range(0, len(values) - 1, 2)]
    return out


def precise(text):
    return [(int(m), float(x), float(y)) for m, x, y in re.findall(r"(\d+):([\d.]+),([\d.]+)", text)]


def build(folder):
    folder = Path(folder)
    toc = (folder / "WaypointTracker_Data.toc").read_text(encoding="utf-8")
    if f"## Version: {VERSION}\n" not in toc.replace("\r", "") or "## X-License: MIT" not in toc:
        raise SystemExit(f"expected WaypointTracker_Data {VERSION} under MIT; review the source and its notices before changing the pin")
    text = {name: (folder / name).read_text(encoding="utf-8").replace("\r", "") for name in FILES}
    names, titles, access = {}, {}, {}
    services = collections.defaultdict(set)
    spots = collections.defaultdict(dict)      # id -> source -> points
    merged = set()                             # observed places that only add to the older ones

    def row(id_, name="", title=""):
        if name:
            names.setdefault(id_, name)
        if title:
            titles.setdefault(id_, title)

    def offer(id_, service, fac):
        services[id_].add(service)
        access[id_] = faction(access.get(id_, "") + fac)

    # 1. observed service rows (EG Link, All The Things): the most precise places
    for line in block(text["Forever.lua"], "serviceSupplement"):
        f = line.split("\t") + [""] * 3
        id_ = int(f[1]) * (-1 if f[0] == "SO" else 1)
        row(id_, f[3])
        for service in f[4].split(","):
            offer(id_, service, f[2])
        if f[5] == "M":
            merged.add(id_)
        spots[id_]["observed"] = precise(re.sub(r",(\d+)(?=;|$)", "", f[6]))
    # 2. trainers
    for line in block(text["Trainers.lua"], "trainers"):
        service, values = line.split("\t")
        for id_, fac in re.findall(r"(\d+):([AH]*)", values):
            offer(int(id_), service, fac)
    for line in block(text["Trainers.lua"], "trainerLocations"):
        f = line.split("\t") + [""]
        row(int(f[0]), f[1])
        spots[int(f[0])]["trainer"] = precise(f[2])
    # 3. the Classic service roster (pfQuest)
    for line in block(text["Data.lua"], "services"):
        service, values = line.split("\t")
        for id_, fac in re.findall(r"(-?\d+):([AH]*)", values):
            offer(int(id_), service, fac)
    # 4. curated (All The Things) and community rows: N id name hostile level services spots faction title
    for name in ("Curated.lua", "Forever.lua"):
        for line in text[name].split("\n"):
            f = line.split("\t")
            if f[0] != "N" or len(f) < 7 or not f[1].isdigit() or f[3] == "1":
                continue
            f += [""] * 3
            id_ = int(f[1])
            for service in f[5].split(","):
                if service in SERVICES or service.startswith("trainer_"):
                    offer(id_, service, f[7])
            row(id_, f[2], f[8])
            spots[id_]["curated" if name == "Curated.lua" else "community"] = thousandths(f[6], lambda m: m)
    # 5. Classic spawn rows, only where nothing newer knows the place
    for section, sign in (("units", 1), ("objects", -1)):
        for line in block(text["Data.lua"], section):
            f = line.split("\t")
            spots[int(f[0]) * sign]["classic"] = thousandths(f[-1], AREA.get)
        for line in block(text["Names_enUS.lua"], section):
            f = line.split("\t")
            row(int(f[0]) * sign, f[1])

    lines, lost = [], []
    for id_ in sorted(services):
        chosen = []
        for source in ("observed", "trainer", "curated", "community", "classic"):
            points = [p for p in spots[id_].get(source, []) if 0 <= p[1] <= 1 and 0 <= p[2] <= 1]
            zones = [p for p in points if p[0] not in CONTINENTS]
            if source == "classic" and id_ > 0:
                around = {CITY_ZONE[p[0]] for p in zones if p[0] in CITY_ZONE}
                zones = [p for p in zones if p[0] not in around]
            chosen += [(("~" if source == "classic" and m in RESHAPED else "") + str(m), round(x * 10000), round(y * 10000))
                       for m, x, y in zones or points]
            if chosen and id_ not in merged:
                break
        name = names.get(id_, "")
        if not chosen or not name:
            lost.append((id_, name, sorted(services[id_])))
            continue
        if any(c in name + titles.get(id_, "") for c in "\t\n|]"):
            raise SystemExit(f"unsafe text in {id_}: {name}")
        places = ";".join(f"{m}:{x},{y}" for m, x, y in sorted(set(chosen)))
        lines.append("\t".join((str(id_), name, titles.get(id_, ""), access[id_], ",".join(sorted(services[id_])), places)))
    return lines, lost


def main():
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    lines, lost = build(sys.argv[1])
    OUT.write_text(f"""-- HearthAndHustle / Data / NpcCatalog.lua
-- Generated by tools/import-npc-catalog.py from WaypointTracker_Data {VERSION} (MIT). Do not edit.
-- Sources and licences: THIRD_PARTY_NOTICES.txt. Data from Efficient Games
-- (https://efficient.games) is used under CC BY 4.0. Reference places, not a live scan.
-- id (negative: an object), name, title, faction (A/H), services, places (map:x,y in 0.01%;
-- "~" marks a Classic percentage on a map Forever reshaped).
local _, FP = ...
FP.NpcCatalog = [==[
""" + "\n".join(lines) + "\n]==]\n", encoding="utf-8")
    counts = collections.Counter(s for line in lines for s in line.split("\t")[4].split(","))
    print(f"{len(lines)} entries, {OUT.stat().st_size // 1024} KB -> {OUT}")
    for service, n in sorted(counts.items()):
        print(f"  {service:36}{n:5}")
    print(f"{len(lost)} left out (no name or place): {lost}")


if __name__ == "__main__":
    main()
