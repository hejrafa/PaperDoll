#!/usr/bin/env python3
"""Builds PaperDoll/Data/*.lua from a checkout of github.com/wowsims/forever and wowhead_lists.json.

    python3 tools/generate.py /path/to/wowsims-forever
"""
import collections, json, os, re, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "Data")
SIMS = sys.argv[1]
db = json.load(open(f"{SIMS}/assets/database/db.json"))
wowhead = json.load(open(f"{HERE}/wowhead_lists.json"))
pvp = json.load(open(f"{HERE}/wowhead_pvp.json"))
items = {i["id"]: i for i in db["items"]}
zones = {z["id"]: z["name"] for z in db["zones"]}
npcs = {n["id"]: n["name"] for n in db["npcs"]}
factions = {f["id"]: f["name"] for f in db["factions"]}
PROF = {1: "Alchemy", 2: "Blacksmithing", 3: "Enchanting", 4: "Engineering", 5: "Herbalism", 8: "Leatherworking", 9: "Mining", 10: "Skinning", 11: "Tailoring"}
REP = {4: "Neutral", 5: "Friendly", 6: "Honored", 7: "Revered", 8: "Exalted"}
problems = []

def enum(name):
    text = open(f"{SIMS}/proto/common.proto").read()
    body = re.search(r"enum %s \{(.*?)\n\}" % name, text, re.S).group(1)
    return {k[len(name):]: int(v) for k, v in re.findall(r"^\s*(\w+)\s*=\s*(\d+);", body, re.M) if k.startswith(name)}
STAT, PSEUDO = enum("Stat"), enum("PseudoStat")

# --- gear lists -------------------------------------------------------------
slugs = json.load(open(f"{SIMS}/sim/siml/names.json"))["items"]
# Listed by wowsims but not in the game yet: what Wowhead's guide has for the slot instead.
STAND_IN = {22681: 16058, 17016: 22383, 18168: 19321}

def from_slug(slug, where):
    if slug not in slugs: problems.append(f"{where}: no item called '{slug}'")
    return slugs.get(slug)

def sims_list(path):
    text = open(f"{SIMS}/ui/specs/{path}").read()
    if path.endswith(".json"):
        return [e["id"] for e in json.loads(text)["items"] if e.get("id")]
    if "\ngear:" in text:
        text = re.search(r"\ngear:\n((?:  .*\n|\n)+)", text).group(1)
    slots = "head neck shoulder back chest wrist hands waist legs feet finger1 finger2 trinket1 trinket2 main_hand off_hand ranged".split()
    rows = re.findall(r"^\s*(%s)\s+(\w+)" % "|".join(slots), text, re.M)
    return [x for x in (from_slug(s, path) for _, s in rows) if x]

def gear(ref):
    ids = wowhead[ref[3:]]["items"] if ref.startswith("wh:") else sims_list(ref)
    return [STAND_IN.get(x, x) for x in ids]

# --- enchants ---------------------------------------------------------------
# slot name: inventory slot, item type
SLOTS = dict(head=(1, 1), neck=(2, 2), shoulder=(3, 3), back=(15, 4), chest=(5, 5), wrist=(9, 6), hands=(10, 7), legs=(7, 9), feet=(8, 10), main_hand=(16, 13), off_hand=(17, 13), ranged=(18, 14))
SLOT_ORDER = "head neck shoulder back chest wrist hands waist legs feet finger1 finger2 trinket1 trinket2 main_hand off_hand ranged".split()
enchant_slugs = json.load(open(f"{SIMS}/sim/siml/names.json"))["enchants"]
effects = json.load(open(f"{SIMS}/assets/enchants/descriptions.json"))
# The healers' lists are Wowhead's; the feral ones share wowsims' pre-raid preset.
ENCHANT_LISTS = {("PALADIN", "Holy"): "enchants_paladin_holy", ("PRIEST", "Holy"): "enchants_priest_holy", ("PRIEST", "Discipline"): "enchants_priest_disc",
    ("SHAMAN", "Restoration"): "enchants_shaman_resto", ("DRUID", "Restoration"): "enchants_druid_resto"}

def find_enchant(slot, match, where):
    fits = lambda e: SLOTS[slot][1] in [e["type"]] + e.get("extraTypes", [])
    # The same effect can come as several enchants: one that's out, and for any weapon.
    found = sorted((e for e in db["enchants"] if fits(e) and match(e)), key=lambda e: (e["phase"], e.get("enchantType", 0) == 1))
    if not found: problems.append(f"{where}: no enchant for {slot}"); return None
    if found[0]["phase"] > 1: problems.append(f"{where}: {found[0]['name']} is not out yet")
    return found[0]

def enchants(cls, name, raid, pre):
    where, out = f"{cls} {name} enchants", []
    if (cls, name) in ENCHANT_LISTS:
        for slot, x in wowhead[ENCHANT_LISTS[cls, name]]["slots"].items():
            out.append((slot, find_enchant(slot, lambda e: e.get("itemId") == x or x in e["applySpellIds"], where)))
    else:
        path = pre if raid.startswith("wh:") else raid
        text = open(f"{SIMS}/ui/specs/{path}").read()
        if path.endswith(".json"):
            ids = [(slot, e.get("enchant")) for slot, e in zip(SLOT_ORDER, json.loads(text)["items"])]
        else:
            if "\ngear:" in text: text = re.search(r"\ngear:\n((?:  .*\n|\n)+)", text).group(1)
            ids = [(slot, enchant_slugs[e]["effectId"]) for slot, e in re.findall(r"^\s*(%s)\s+\w+\s*\+\s*(\w+)" % "|".join(SLOT_ORDER), text, re.M)]
        out = [(slot, find_enchant(slot, lambda e: e["effectId"] == x, where)) for slot, x in ids if x]
    if len(out) < 8: problems.append(f"{where}: only {len(out)}")
    return [(SLOTS[slot][0], e) for slot, e in out if e]

def enchant_key(e): return e.get("itemId") or e["applySpellIds"][0]
def enchant_text(e):
    """'Agility +8' and '+8 Agility' both as '+8 Agility'; nothing where it only repeats the name."""
    text = effects.get(str(e["effectId"]), "")
    if not text.startswith("+"): text = re.sub(r"([A-Z][A-Za-z ]*?) (\+\d+%?)", r"\2 \1", text)
    return "" if text.replace(" Increase", "") in e["name"] else text

# --- stat weights -----------------------------------------------------------
def sims_weights(path, name):
    text = re.sub(r"^\s*//.*$", "", open(f"{SIMS}/ui/specs/{path}").read(), flags=re.M)
    start = text.index(f"const {name}")
    body = text[start:]
    body = body[body.index("Stats.fromMap("):]
    body = body[:body.index(");")]
    out = {}
    for kind, key, val in re.findall(r"\[(Stat|PseudoStat)\.\w*?Stat(\w+)\]:\s*(-?[\d.]+)", body):
        index = (STAT if kind == "Stat" else PSEUDO).get(key)
        if index is None: problems.append(f"{path}: unknown stat {kind}.{key}"); continue
        out[index if kind == "Stat" else 100 + index] = float(val)
    assert out, (path, name)
    return out

def guess(**kw):
    """Hand-set weights, for the specs wowsims publishes none for yet."""
    return {(100 + PSEUDO[k[1:]] if k[0] == "_" else STAT[k]): v for k, v in kw.items()}
def caster(**schools):
    return guess(Intellect=.23, Spirit=.02, SpellDamage=1, HitRating=1.15, CritRating=.75, HasteRating=1, MP5=.05, SpellPiercing=.5, **schools)
def healer(crit, spirit):
    return guess(Intellect=.3, Spirit=spirit, HealingPower=1, CritRating=crit, HasteRating=.4, MP5=.6)

R, W, H = "rogue/dps/gear_sets/", "warrior/", "hunter/dps/gear_sets/"
WL, MG = "warlock/dps/gear_sets/", "mage/dps/gear_sets/"
# class, talent tree, name, raid list, pre-raid list, weights, weapon style
SPECS = [
 ("WARRIOR",1,"Arms", W+"dps/gear_sets/bis_arms.gear.json", W+"dps/gear_sets/prebis_arms.gear.json", (W+"dps/presets.ts","BiSArmsEpWeights"), "2h"),
 ("WARRIOR",2,"Fury", W+"dps/gear_sets/bis_fury.gear.json", W+"dps/gear_sets/prebis_fury.gear.json", (W+"dps/presets.ts","BiSFuryEpWeights"), "dual"),
 ("WARRIOR",3,"Protection", W+"protection/gear_sets/bis_balanced.gear.json", W+"protection/gear_sets/prebis_balanced.gear.json", (W+"protection/presets.ts","BiSBalancedEpWeights"), "shield"),
 ("PALADIN",1,"Holy", "wh:paladin_holy_bis", "paladin/holy/gear_sets/default.gear.json", healer(.5,0), ""),
 ("PALADIN",2,"Protection", "paladin/protection/gear_sets/balanced_bis.gear.siml", "paladin/protection/gear_sets/default.gear.siml",
    guess(Stamina=1.15, Strength=.6, Agility=.6, Intellect=.1, SpellDamage=.45, HolyDamage=.45, AttackPower=.2, HitRating=.6, CritRating=.3, HasteRating=.25, ExpertiseRating=.8, DefenseRating=.5, BlockValue=.7, BlockRating=.1, DodgeRating=.2, ParryRating=.2, Armor=.08, BonusArmor=.08, _MainHandDps=1), "shield"),
 ("PALADIN",3,"Retribution", "paladin/retribution/gear_sets/p1_unsealed_wrath.gear.siml", "paladin/retribution/gear_sets/default.gear.siml", ("paladin/retribution/presets.ts","UnsealedWrathEpWeights"), "2h"),
 ("HUNTER",1,"Beast Mastery", H+"bis_turret.gear.siml", H+"prebis_turret.gear.siml", ("hunter/dps/presets.ts","TurretEpWeights"), ""),
 ("HUNTER",2,"Marksmanship", H+"bis_turret.gear.siml", H+"prebis_turret.gear.siml", ("hunter/dps/presets.ts","TurretEpWeights"), ""),
 ("HUNTER",3,"Survival", H+"bis_weave.gear.siml", H+"prebis_weave.gear.siml", ("hunter/dps/presets.ts","WeaveEpWeights"), "2h"),
 ("ROGUE",1,"Assassination", R+"muti/muti.gear.json", R+"muti/muti_preraid.gear.json", ("rogue/dps/presets.ts","EP_PRESET_ASSASSINATION"), "dagger"),
 ("ROGUE",2,"Combat", R+"sinister/sinister_ar.gear.json", R+"sinister/sinister_preraid.gear.json", ("rogue/dps/presets.ts","EP_PRESET_COMBAT_SINISTER"), "dual"),
 ("ROGUE",3,"Subtlety", R+"hemo/hemo.gear.json", R+"hemo/hemo_preraid.gear.json", ("rogue/dps/presets.ts","EP_PRESET_SUBTLETY"), "dual"),
 ("PRIEST",1,"Discipline", "wh:priest_holy_bis", "wh:priest_disc_pre", ("priest/healer/presets.ts","DiscRaidHealingEpWeights"), ""),
 ("PRIEST",2,"Holy", "wh:priest_holy_bis", "wh:priest_holy_pre", ("priest/healer/presets.ts","HolyRaidHealingEpWeights"), ""),
 ("PRIEST",3,"Shadow", "priest/dps/defaults.siml", "priest/dps/gear_sets/pre_raid.gear.siml", ("priest/dps/presets.ts","ShadowEpWeights"), ""),
 ("SHAMAN",1,"Elemental", "shaman/elemental/defaults.siml", "shaman/elemental/gear_sets/pre_raid.gear.siml", ("shaman/elemental/presets.ts","DefaultEpWeights"), ""),
 ("SHAMAN",2,"Enhancement", "shaman/enhancement/defaults.siml", "shaman/enhancement/gear_sets/pre_raid.gear.siml", ("shaman/enhancement/presets.ts","PreRaidEpWeights"), "2h"),
 ("SHAMAN",3,"Restoration", "wh:shaman_resto_bis", "wh:shaman_resto_pre", healer(.4,.05), ""),
 ("MAGE",1,"Arcane", MG+"raidArcane.gear.json", MG+"preraid.gear.json", caster(ArcaneDamage=1), ""),
 ("MAGE",2,"Fire", MG+"raidFire.gear.json", MG+"preraidFire.gear.json", caster(FireDamage=1), ""),
 ("MAGE",3,"Frost", MG+"raidFrost.gear.json", MG+"preraidFrost.gear.json", caster(FrostDamage=1), ""),
 ("WARLOCK",1,"Affliction", WL+"aff_wrack.gear.json", WL+"aff_wrack_preraid.gear.json", caster(ShadowDamage=1), ""),
 ("WARLOCK",2,"Demonology", WL+"demo_fire_brand.gear.json", WL+"demo_fire_brand_preraid.gear.json", caster(FireDamage=.8, ShadowDamage=.2), ""),
 ("WARLOCK",3,"Destruction", WL+"destro.gear.json", WL+"destro_preraid.gear.json", caster(FireDamage=.5, ShadowDamage=.5), ""),
 ("DRUID",1,"Balance", "druid/balance/defaults.siml", "druid/balance/gear_sets/pre_raid.gear.siml", ("druid/balance/presets.ts","DefaultEpWeights"), ""),
 ("DRUID",2,"Feral (Cat)", "wh:druid_cat_bis", "druid/feralcat/gear_sets/cat.gear.siml", ("druid/feral_ep.ts","CatEp"), ""),
 ("DRUID",2,"Feral (Bear)", "wh:druid_bear_bis", "druid/feralbear/gear_sets/bear.gear.siml", ("druid/feralbear/ep.ts","BearEp"), ""),
 ("DRUID",3,"Restoration", "wh:druid_resto_bis", "wh:druid_resto_pre", healer(.25,.25), ""),
]
CLASS_ID = dict(WARRIOR=1,PALADIN=2,HUNTER=3,ROGUE=4,PRIEST=5,SHAMAN=7,MAGE=8,WARLOCK=9,DRUID=11)
# The dungeon sets carry no class restriction, though each was made for one.
SET_CLASS = {181: "MAGE", 182: "PRIEST", 183: "WARLOCK", 184: "ROGUE", 185: "DRUID", 186: "HUNTER", 187: "SHAMAN", 188: "PALADIN", 189: "WARRIOR"}
ARMOR = dict(WARRIOR=4,PALADIN=4,HUNTER=3,ROGUE=2,PRIEST=1,SHAMAN=3,MAGE=1,WARLOCK=1,DRUID=2)

# --- how to get it ----------------------------------------------------------
def q(s): return json.dumps(s, ensure_ascii=False)
def sources(i):
    out = []
    def add(kind, title, place="", side=0, npc=0, count=0):
        row = (kind, title or "", place or "", side or 0, npc or 0, count or 0)
        if row[:4] not in [r[:4] for r in out]: out.append(row)
    for s in i.get("sources", []):
        (kind, v), = s.items()
        zone = zones.get(v.get("zoneId"), "")
        if kind == "drop":
            who = npcs.get(v.get("npcId")) or v.get("otherName")
            add("drop", who or zone, zone if who else "", 0, v.get("npcId"))
        elif kind == "quest": add("quest", v.get("name"), zone, v.get("faction"))
        elif kind == "crafted": add("craft", PROF.get(v.get("profession"), "Crafted"))
        elif kind == "soldBy": add("vendor", v.get("npcName") or npcs.get(v.get("npcId")), zone, v.get("faction"), v.get("npcId"))
        elif kind == "rep": add("rep", factions.get(v["repFactionId"], "Reputation"), REP.get(v.get("repLevel"), ""), v.get("factionId"), v["repFactionId"], v.get("repLevel"))
        elif kind == "pvp": add("pvp", "PvP reward", "", v.get("faction"))
    gold = pvp["gold"].get(str(i.get("id")))
    if gold: add("money", "", "", 0, gold)
    # "PvP reward" says nothing next to who hands it out.
    return [r for r in out if r[0] != "pvp"] or out

# The rare PvP sets, and the epic ones a seal turns them into.
PVP_SETS = {"Warlord's": "Champion's", "Field Marshal's": "Lieutenant Commander's"}
# The bracers and belts go with a set by their make ("Shadowhide"), though the game counts them apart.
def pvp_make(i): return re.sub(r"^Premier ((Field Marshal|Marshal|Lieutenant Commander|Knight-Champion|Knight-Captain|Warlord|General|Champion|Centurion|Legionnaire)'s )?", "", i["name"]).split()[0]
def add_wrists_and_belts():
    gear = [i for i in db["items"] if i["name"].startswith("Premier ") and i.get("classAllowlist")]
    key = lambda i: (pvp_make(i), i["quality"], tuple(i["classAllowlist"]))
    of = {key(i): i for i in gear if i.get("setId")}
    kinds = collections.defaultdict(set)
    for i in gear:
        if i.get("type") in (6, 8) and not i.get("setId") and key(i) in of:
            i["setId"], i["setName"] = of[key(i)]["setId"], of[key(i)]["setName"]
            if i["type"] in kinds[i["setId"]]: problems.append(f"{i['setName']} has two of {i['name']}")
            kinds[i["setId"]].add(i["type"])
    for i in of.values():
        if len(kinds[i["setId"]]) != 2: problems.append(f"{i['setName']} ({pvp_make(i)}) lacks a wrist or belt: {kinds[i['setId']]}")
add_wrists_and_belts()

def pvp_pairs():
    pieces = {(i["setName"], i["type"]): i for i in db["items"] if i.get("setName") and i["name"].startswith("Premier ")}  # by set and slot
    pairs = {}
    for (name, kind), epic in pieces.items():
        for grand, plain in PVP_SETS.items():
            if name.startswith(grand + " "):
                rare = pieces.get((name.replace(grand, plain, 1), kind))
                if rare and rare["quality"] == 3 and epic["quality"] == 4: pairs[epic["id"]] = rare["id"]
                else: problems.append(f"{epic['name']} has no rare piece")
    return pairs

# What the Premier gear takes: a vendor, honor and marks, or the rare piece, a seal and a rank.
def pvp_sources():
    out = {}
    for v in pvp["vendors"]:
        for honor, mark, marks, ids in v["costs"]:
            for x in ids:
                out[x] = [("vendor", v["name"], v["zone"], 0, v["id"])]
                if v.get("rank"): out[x].append(("rank", "", "", 0, v["rank"]))
                out[x] += [("honor", "", "", 0, honor), ("item", pvp["marks"][str(mark)], "", 0, mark, marks)]
    for epic, rare in PVP_PAIRS.items():
        seal, name, rank, honor, titles = pvp["seals"][str(items[epic]["type"])]
        if not any(items[epic]["name"].startswith(f"Premier {t} ") for t in titles): problems.append(f"{items[epic]['name']} is not of rank {rank}")
        out[epic] = [("item", items[rare]["name"], "", 0, rare), ("rank", "", "", 0, rank), ("item", name, ", ".join(out[rare][0][1:3]), 0, seal), ("honor", "", "", 0, honor)]
    return out
PVP_PAIRS = pvp_pairs()
PVP_SOURCES = pvp_sources()

# Sources wowsims has none for, from the items' Wowhead pages.
EXTRA_SOURCES = {
    266153: [("quest", "Healer legendary questline", "Raids", 0, 0)],
    276786: [("quest", "The Darkened Glaive", "The Barrow Deeps", 0, 0)],
}

# A source as a Lua table, without the empty fields at its end.
def source_row(r):
    r = list(r)
    while len(r) > 4 and not r[-1]: r.pop()
    return "{ " + ", ".join(q(f) if isinstance(f, str) else str(f) for f in r) + " }"

# --- write ------------------------------------------------------------------
def num(x): return ("%.3f" % x).rstrip("0").rstrip(".")
def write(name, body):
    with open(os.path.join(OUT, name), "w") as f:
        f.write("-- Generated by tools/generate.py. Do not edit.\nlocal _, ns = ...\n\n" + body)

specs, listed, enchanted = [], set(), {}
for cls, tree, name, raid, pre, weights, style in SPECS:
    worn = enchants(cls, name, raid, pre)
    enchanted.update({enchant_key(e): e for _, e in worn})
    raid, pre = gear(raid), gear(pre)
    for label, ids in (("raid", raid), ("pre", pre)):
        for x in ids:
            if x not in items: problems.append(f"{cls} {name} {label}: item {x} is not in the database")
            elif items[x]["phase"] > 1: problems.append(f"{cls} {name} {label}: {items[x]['name']} is not out yet")
        if not 14 <= len(ids) <= 17: problems.append(f"{cls} {name} {label}: {len(ids)} items")
    raid, pre = [x for x in raid if x in items], [x for x in pre if x in items]
    listed |= set(raid) | set(pre)
    w = weights if isinstance(weights, dict) else sims_weights(*weights)
    specs.append(f'\t{{ class = "{cls}", tree = {tree}, name = "{name}", style = "{style}",\n\t\traid = {{ {", ".join(map(str, raid))} }},\n\t\tpreraid = {{ {", ".join(map(str, pre))} }},\n'
                 f'\t\tenchants = {{ {", ".join("{ %d, %d }" % (slot, enchant_key(e)) for slot, e in worn)} }},\n'
                 f'\t\tweights = {{ {", ".join(f"[{k}] = {num(v)}" for k, v in sorted(w.items()))} }} }},\n')
# One side's gear in a list: the other side's item with the same slot, type and stats.
def side_of(i):
    if i.get("factionRestriction"): return i["factionRestriction"]
    sides = {(lambda v: v.get("faction") or v.get("factionId") or 0)(*s.values()) for s in i.get("sources", [])}
    return sides.pop() if len(sides) == 1 else 0
twins = {}
for x in sorted(listed):
    i, side = items[x], side_of(items[x])
    if not side: continue
    alike = lambda j: all(j.get(k) == i.get(k) for k in ("type", "armorType", "weaponType", "handType", "quality")) and j["scalingOptions"]["0"].get("stats") == i["scalingOptions"]["0"].get("stats")
    found = [j["id"] for j in db["items"] if j["id"] != x and side_of(j) == 3 - side and alike(j)]
    if len(found) != 1: problems.append(f"{i['name']} is for one side only, with {len(found)} counterparts"); continue
    pair = (x, found[0]) if side == 1 else (found[0], x)
    twins[pair[0]] = pair[1]
listed |= set(twins) | set(twins.values())

write("Specs.lua", "-- Alliance item = its Horde counterpart\nns.Twins = {" + "".join(f" [{a}] = {h}," for a, h in sorted(twins.items())) + " }\n\n" + "ns.Specs = {\n" + "".join(specs) + "}\n")

sets = collections.defaultdict(list)
for i in db["items"]:
    if i.get("setId") and i["phase"] == 1 and i["quality"] >= 3: sets[i["setId"]].append(i)
rows = []
for sid, pieces in sorted(sets.items()):
    if len({p.get("type") for p in pieces}) < 2: continue
    allow = {c for p in pieces for c in p.get("classAllowlist", [])}
    armor = max((p.get("armorType", 0) for p in pieces if p.get("type") != 4), default=0)
    if not armor: continue
    classes = [c for c in CLASS_ID if (CLASS_ID[c] in allow if allow else ARMOR[c] == armor)]
    if sid in SET_CLASS: classes = [SET_CLASS[sid]]
    if not classes: continue
    # Sold or handed out to one side only, or marked for one side.
    sides = {p.get("factionRestriction", 0) for p in pieces}
    side = sides.pop() if len(sides) == 1 else 0
    alliance, horde = ("Lieutenant Commander's", "Field Marshal's", "The Highlander's"), ("Champion's", "Warlord's", "The Defiler's")
    n = pieces[0]["setName"]
    side = 1 if n.startswith(alliance) else 2 if n.startswith(horde) else side
    pieces.sort(key=lambda p: (p.get("type", 99), -p["scalingOptions"]["0"]["ilvl"], p["id"]))
    level = max(p.get("reqLvl", 60) for p in pieces)
    ilvl = max(p["scalingOptions"]["0"]["ilvl"] for p in pieces)
    listed |= {p["id"] for p in pieces}
    # A rare PvP set stands right below the epic one it turns into.
    epic = {e for e, r in PVP_PAIRS.items() if r in {p["id"] for p in pieces}}
    shown = items[min(epic)]["setId"] if epic else sid
    tier = f"pvp = {pieces[0]['quality']}, " if pieces[0]["name"].startswith("Premier ") else ""
    top = max(items[e]["scalingOptions"]["0"]["ilvl"] for e in epic) if epic else ilvl
    rows.append(((-top, shown, bool(epic)), f'\t{{ id = {sid}, name = {q(n)}, level = {level}, ilvl = {ilvl}, side = {side}, {tier}classes = {{ {", ".join(c + " = true" for c in classes)} }},\n\t\titems = {{ {", ".join(str(p["id"]) for p in pieces)} }} }},\n'))
rows.sort(key=lambda r: r[0])
write("Sets.lua", "ns.Sets = {\n" + "".join(r for _, r in rows) + "}\n\n-- Rare PvP piece = the epic one it turns into\nns.PvPUpgrades = {" + "".join(f" [{r}] = {e}," for e, r in sorted(PVP_PAIRS.items())) + " }\n")

body, missing = [], []
for x in sorted(listed):
    src = PVP_SOURCES.get(x) or sources(items[x])
    if items[x]["name"].startswith("Premier ") and x not in PVP_SOURCES: problems.append(f"{items[x]['name']} has no PvP vendor")
    src = src or EXTRA_SOURCES.get(x, [])
    if not src: missing.append((x, items[x]["name"]))
    body.append(f'\t[{x}] = {{ name = {q(items[x]["name"])}, quality = {items[x]["quality"]}, {", ".join(map(source_row, src[:8]))} }},\n')
write("Sources.lua", "-- kind, who or what, where, side (0 both, 1 Alliance, 2 Horde), creature, faction, item, honor, copper or rank, how many or what standing\nns.Sources = {\n" + "".join(body) + "}\n")

# What an enchanter casts needs no more than an enchanter; the rest are items of their own.
body = []
for x, e in sorted(enchanted.items()):
    src = sources(e) if e.get("itemId") else [("craft", "Enchanting", "", 0, 0)]
    src = [r for r in src if r[0] == "craft"] or src
    if not src: problems.append(f"{e['name']} has no source")
    name = re.sub(r"^Enchant .*? - ", "", e["name"])
    kind = "item" if e.get("itemId") else "spell"
    body.append(f'\t[{x}] = {{ {kind} = {x}, effect = {e["effectId"]}, name = {q(name)}, text = {q(enchant_text(e))}, {", ".join(map(source_row, src[:8]))} }},\n')
write("Enchants.lua", "ns.Enchants = {\n" + "".join(body) + "}\n")

# type:armor:weapon:hand:ranged:effect:classes:suffix points|stat=value,...|dps:speed
body = []
for i in sorted(db["items"], key=lambda i: i["id"]):
    if not i.get("type"): continue
    o = i["scalingOptions"]["0"]
    head = [i["type"], i.get("armorType", 0), i.get("weaponType", 0), i.get("handType", 0), i.get("rangedWeaponType", 0), 1 if i.get("itemEffects") else 0,
            sum(1 << c for c in i.get("classAllowlist", [])), o.get("randPropPoints", 0) if i.get("randomSuffixOptions") else 0]
    stats = {int(k): v for k, v in o.get("stats", {}).items()}
    for k, v in (i.get("pseudoStats") or {}).items() if isinstance(i.get("pseudoStats"), dict) else []: stats[100 + int(k)] = v
    speed = i.get("weaponSpeed", 0)
    dps = (o.get("weaponDamageMin", 0) + o.get("weaponDamageMax", 0)) / 2 / speed if speed else 0
    body.append("\t[%d] = \"%s|%s|%s\",\n" % (i["id"], ":".join(str(h or "") for h in head), ",".join(f"{k}={num(v)}" for k, v in sorted(stats.items()) if v), f"{num(dps)}:{num(speed)}" if dps else ""))
suffix = "".join(f'\t[{s["id"]}] = "{",".join(f"{k}={num(v)}" for k, v in enumerate(s["unitStats"]["stats"]) if v)}",\n' for s in db["randomSuffixes"])
write("Items.lua", "ns.Items = {\n" + "".join(body) + "}\n\n-- Shares of an item's suffix points, in ten-thousandths.\nns.Suffixes = {\n" + suffix + "}\n")

commit = subprocess.run(["git", "-C", SIMS, "log", "-1", "--format=%h %cs"], capture_output=True, text=True).stdout.strip()
print(f"wowsims {commit}: {len(SPECS)} specs, {len(rows)} sets, {len(listed)} listed items, {len(body)} scored items")
print("no source:", missing)
print("\n".join(["PROBLEMS:"] + problems) if problems else "no problems")
