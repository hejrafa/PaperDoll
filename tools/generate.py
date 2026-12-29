#!/usr/bin/env python3
"""Builds PaperDoll/Data/*.lua from a checkout of github.com/wowsims/forever and wowhead_lists.json.

    python3 tools/generate.py /path/to/wowsims-forever
"""
import collections, functools, json, os, re, subprocess, sys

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
# Alterac Valley's and Warsong Gulch's quartermasters ask for a standing that the game files don't put on the item.
# Vendors: (faction, side). Items: standing and price in copper before any discount (the game's ItemSparse table).
QUARTERMASTERS = {13216: (730, 1), 13217: (730, 1), 13218: (729, 2), 13219: (729, 2), 14753: (890, 1), 14754: (889, 2)}
QUARTERMASTER_FACTIONS = {729: "Frostwolf Clan", 730: "Stormpike Guard", 889: "Warsong Outriders", 890: "Silverwing Sentinels"}
QUARTERMASTER_ITEMS = {
    19309: (8, 500000), 19311: (8, 500000), 19312: (8, 500000), 19315: (8, 500000), 19321: (8, 795297), 19323: (8, 1564900), 19325: (8, 755555), 21563: (8, 755555),
    19595: (8, 87549), 21565: (5, 40000), 22651: (8, 165737), 22672: (8, 166347), 22740: (8, 219678), 22749: (8, 211086),
}
# Pix Xizzix takes a dungeon currency, as players' addons saw it.
UNDERMINE_REAL = (3469, "Tarnished Undermine Real")
def undermine_price(x):
    return 100 if 272393 <= x <= 272405 or x == 272410 else 75 if 272406 <= x <= 272415 else 50 if 272427 <= x <= 272436 else 125 if 272437 <= x <= 272440 else 0
# The second dungeon sets (tier 0.5): their vendors have a quest chain that trades in the first set, a few slots at a time.
DUNGEON_VENDORS = {230317: ("Mokvar, Orgrimmar", 2), 230319: ("Deliana, Ironforge", 1)}
HAND_INS = {6: "An Earnest Proposition", 7: "Just Compensation", 8: "Just Compensation", 3: "Anthion's Parting Words", 9: "Anthion's Parting Words", 10: "Anthion's Parting Words",
            1: "Saving the Best for Last", 5: "Saving the Best for Last"}
BRACERS_FEE = 200000
HAND_IN_PART = {"An Earnest Proposition": 1, "Just Compensation": 2, "Anthion's Parting Words": 3, "Saving the Best for Last": 4}
BIND_ON_EQUIP = 2
def whereabouts(i, drops):
    """Where a piece to hand in comes from, on one line."""
    places = [", ".join(t for t in drops[0][1:3] if t)] if len(drops) == 1 else list(dict.fromkeys(r[2] for r in drops))
    return ", ".join(places + ["Auction House"] * (i.get("bindType") == BIND_ON_EQUIP))
def dungeon_sources(i):
    cls = next(c for c, n in CLASS_ID.items() if [n] == i["classAllowlist"])
    old, = [j for j in db["items"] if SET_CLASS.get(j.get("setId")) == cls and j["phase"] == 1 and j["type"] == i["type"]]
    drops = [s for s in sources(old) if s[0] == "drop"]
    rows = [("quest", HAND_INS[i["type"]], who, side, npc, HAND_IN_PART[HAND_INS[i["type"]]]) for npc, (who, side) in DUNGEON_VENDORS.items()]
    rows.append(("item", old["name"], whereabouts(old, drops), 0, old["id"]))
    return rows + ([("money", "", "", 0, BRACERS_FEE)] if i["type"] == 6 else [])

# Who hands out a quest's reward, and what it takes. Checked by hand, as the quest's name alone says little.
# A quest's last number is its part in the dungeon set chain, or CHAIN for the last of any other.
CHAIN = -1
def book(x, name): return [("item", name, "Any boss, Dire Maul", 0, x)]
TIRION, SHARPBEAK = ("Lord Tirion Fordring, Western Plaguelands", 0, 12126, CHAIN), ("Gryphon Master Talonaxe, The Hinterlands", 1, 5636, CHAIN)
SPIRE = [("quest", "For The Horde!", "Thrall, Orgrimmar", 2, 4949, CHAIN), ("drop", "Warchief Rend Blackhand", "Blackrock Spire", 2, 10429),
         ("quest", "General Drakkisath's Demise", "Marshal Maxwell, Burning Steppes", 1, 9560, CHAIN), ("drop", "General Drakkisath", "Blackrock Spire", 1, 10363)]
QUESTS = {
    10418: [("quest", "Did You Lose This?", "Trenton Lighthammer, Tanaris", 0, 7804, CHAIN), ("craft", "Blacksmithing", "Your own profession")],
    12543: [("quest", "The Princess's Surprise", "King Magni Bronzebeard, Ironforge", 1, 2784, CHAIN)],
    12545: [("quest", "The Princess Saved?", "Thrall, Orgrimmar", 2, 4949, CHAIN)],
    13965: SPIRE, 13968: SPIRE,
    15411: [("quest", "In Dreams", *TIRION)], 16058: [("quest", "In Dreams", *TIRION)],
    15805: [("quest", "Kirtonos the Herald", "Eva Sarkhoff, Western Plaguelands", 0, 11216, CHAIN), ("drop", "Kirtonos the Herald", "Scholomance", 0, 10506)],
    15855: [("quest", "Hidden Treasures", "Pamela Redpath, Eastern Plaguelands", 0, 10926, CHAIN)],
    15856: [("quest", "Hidden Treasures", "Pamela Redpath, Eastern Plaguelands", 0, 10926, CHAIN)],
    19024: [("quest", "Arena Grandmaster", "Short John Mithril, Stranglethorn Vale", 0, 14508), ("item", "Arena Master", "Arena Treasure Chest, Stranglethorn Vale", 0, 18706, 12)],
    19120: [("quest", "Job Opening: Guard Captain of Revantusk Village", "Primal Torntusk, The Hinterlands", 2, 14736)],
    270225: [("quest", "Job Opening: Guard Captain of Revantusk Village", "Primal Torntusk, The Hinterlands", 2, 14736)],
    19288: [("quest", "Darkmoon Beast Deck", "Darkmoon Faire", 0, 14847), ("item", "Beasts Deck", "Ace to Eight of Beasts, or Auction House", 0, 19228)],
    19289: [("quest", "Darkmoon Elementals Deck", "Darkmoon Faire", 0, 14847), ("item", "Elementals Deck", "Ace to Eight of Elementals, or Auction House", 0, 19267)],
    19426: [("vendor", "Gelvas Grimegate", "Darkmoon Faire", 0, 14828), ("currency", "Darkmoon Prize Ticket", "", 0, 515, 1200)],
    19491: [("vendor", "Gelvas Grimegate", "Darkmoon Faire", 0, 14828), ("currency", "Darkmoon Prize Ticket", "", 0, 515, 1200)],
    260216: [("quest", "Blackmaw Reclamation", "Gatekeeper Rageroar, Azshara", 0, 236573), ("drop", "Varrox Bleakhoof", "Blackmaw Hold")],
    266153: [("quest", "Healer legendary questline", "Noruu, Mount Hyjal", 0, 0, CHAIN), ("item", "Twisted Bough of the World Tree", "Nythus the Dreambound, Hyjal Summit", 0, 266151)],
    270275: [("quest", "Saving Sharpbeak", *SHARPBEAK)], 270276: [("quest", "Saving Sharpbeak", *SHARPBEAK)],
    275736: [("quest", "Work Well Done", "Ketharas, Mount Hyjal", 0, 256222)],
    276754: [("quest", "The Dying Ancients", "Fraxinus, Mount Hyjal", 0, 248366)],
    276786: [("quest", "The Darkened Glaive", "Maerion Thaelemaches, Mount Hyjal", 0, 0, CHAIN), ("item", "Sonya's Darkened Glaive", "Cache of the Warden, The Barrow Deeps", 0, 269027), ("drop", "Umbrinoth", "The Barrow Deeps")],
}
SEAL_BOOKS = {18465: (18356, "Garona: A Study on Stealth and Treachery"), 18466: (18357, "Codex of Defense"), 18467: (18360, "Harnessing Shadows"),
              18469: (18362, "Holy Bologna: What the Light Won't Tell You"), 18471: (18363, "Frost Shock and You"), 18472: (18359, "The Light and How to Swing It")}
LOREKEEPERS = {18465: 14383, 18466: 14383}
QUESTS.update({x: [("quest", name, "Library, Dire Maul", 0, LOREKEEPERS.get(x, 0)), *book(of, name)] for x, (of, name) in SEAL_BOOKS.items()})
# Vendors of the new factions: who, where, side, npc and what they charge, where it has been seen.
FACTION_VENDORS = {2799: ("Bryanna Embreeze", "The Barrens", 1, 263569), 2819: ("Nelanna Keeneye", "Winterspring", 0, 266861)}
FACTION_PRICES = {271948: 111634, 271955: 158959, 271957: 223147, 272099: 102974, 272105: 157161, 272107: 220641, 275981: 200000, 275982: 200000, 275983: 200000,
                  20044: 88386, 20051: 136513, 20056: 185045}

def refine(i, rows):
    """What a player still has to know: who sells it, what for, and whether it can be bought from others."""
    x = i["id"]
    if x in QUESTS: return QUESTS[x]
    rows = list(rows)
    for r in rows:
        if r[0] == "rep" and r[4] in FACTION_VENDORS and not any(v[0] == "vendor" for v in rows): rows.append(("vendor", *FACTION_VENDORS[r[4]]))
    if x in FACTION_PRICES and not any(r[0] == "money" for r in rows): rows.append(("money", "", "", 0, FACTION_PRICES[x]))
    made, sold = any(r[0] == "craft" for r in rows), i.get("bindType") == BIND_ON_EQUIP
    if made and not sold: rows = [(*r[:2], "Your own profession", *r[3:]) if r[0] == "craft" else r for r in rows]
    drops = [r for r in rows if r[0] == "drop"]
    if len(drops) > 3:
        # More than there is room for: the places will do.
        rows = [r for r in rows if r[0] != "drop"] + [("drop", "Several enemies", zone, 0, 0) for zone in dict.fromkeys(r[2] for r in drops)]
    if sold and (made or drops): rows.append(("auction", "Auction House", "", 0, 0))
    return rows

def q(s): return json.dumps(s, ensure_ascii=False)
def sources(i):
    out = []
    if any(s.get("soldBy", {}).get("npcId") in DUNGEON_VENDORS for s in i.get("sources", [])): return dungeon_sources(i)
    def add(kind, title, place="", side=0, npc=0, count=0):
        row = (kind, title or "", place or "", side or 0, npc or 0, count or 0)
        if row[:4] not in [r[:4] for r in out]: out.append(row)
    standing, price = QUARTERMASTER_ITEMS.get(i.get("id"), (0, 0))
    for s in i.get("sources", []):
        faction, side = QUARTERMASTERS.get(s.get("soldBy", {}).get("npcId"), (0, 0))
        if faction and standing: add("rep", QUARTERMASTER_FACTIONS[faction], REP[standing], side, faction, standing)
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
    gold = price or pvp["gold"].get(str(i.get("id")))
    if gold: add("money", "", "", 0, gold)
    if any(r[4] == 227853 for r in out):
        cost = undermine_price(i["id"])
        if cost: add("currency", UNDERMINE_REAL[1], "", 0, UNDERMINE_REAL[0], cost)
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
        out[epic] = [("item", items[rare]["name"], ", ".join(out[rare][0][1:3]), 0, rare), ("rank", "", "", 0, rank), ("item", name, ", ".join(out[rare][0][1:3]), 0, seal), ("honor", "", "", 0, honor)]
    return out
PVP_PAIRS = pvp_pairs()
PVP_SOURCES = pvp_sources()
for x, who, where, npc in ((274444, "Brave Stonehide", "Orgrimmar", 12793), (274445, "Master Sergeant Biggins", "Stormwind City", 12781)):
    PVP_SOURCES[x] = [("vendor", who, where, 0, npc), ("rank", "", "", 0, 2), ("honor", "", "", 0, 5250), ("money", "", "", 0, 15000)]

# Sources wowsims has none for, from the items' Wowhead pages.
EXTRA_SOURCES = {
    18706: [("drop", "Arena Treasure Chest", "Stranglethorn Vale", 0, 0)],
}

# A source as a Lua table, without the empty fields at its end.
def source_row(r):
    r = list(r)
    while len(r) > 4 and not r[-1]: r.pop()
    return "{ " + ", ".join(q(f) if isinstance(f, str) else str(f) for f in r) + " }"

# --- the two sides ----------------------------------------------------------
SIDES = {}
def side_of(i):
    if i["id"] not in SIDES: SIDES[i["id"]] = find_side(i)
    return SIDES[i["id"]]
def find_side(i):
    for side, x in INSIGNIA.items():
        if i["id"] == x: return side
    if i.get("factionRestriction"): return i["factionRestriction"]
    sides = {(lambda v: v.get("faction") or v.get("factionId") or 0)(*s.values()) for s in i.get("sources", []) if s != {"pvp": {}}}
    return sides.pop() if len(sides) == 1 else 0
INSIGNIA = {1: 274445, 2: 274444}
def likeness(i): return tuple(i.get(k) for k in ("type", "armorType", "weaponType", "handType", "quality")) + (json.dumps(i["scalingOptions"]["0"].get("stats"), sort_keys=True),)
@functools.lru_cache(None)
def by_likeness():
    out = collections.defaultdict(list)
    for j in db["items"]: out[likeness(j)].append(j)
    return out
def counterpart(i):
    """The other side's item with the same slot, type and stats."""
    if i["id"] in INSIGNIA.values(): return INSIGNIA[1] + INSIGNIA[2] - i["id"]
    found = [j["id"] for j in by_likeness()[likeness(i)] if j["id"] != i["id"] and side_of(j) == 3 - side_of(i)]
    return found[0] if len(found) == 1 else None

# --- PvP lists --------------------------------------------------------------
# No one simulates PvP, so these are the addon's own picks: the best by stats of the gear with a known source,
# with the spec's weights changed for fighting players.
SCORE_LUA = open(os.path.join(HERE, "..", "Code", "Score.lua")).read()
def lua_classes(name):
    """The addon's own table of what each class can carry: {class: {type: value}}."""
    body = re.search(r"local %s = \{\n(.*?)\n\}" % name, SCORE_LUA, re.S).group(1)
    out = {}
    for cls, row in re.findall(r"(\w+) = \{ ([^}]*) \}", body):
        parts = [p.strip() for p in row.split(",")]
        out[cls] = {int(re.match(r"\[(\d+)\]", p).group(1)) if p[0] == "[" else n + 1: int(p.split("=")[-1]) if p[-1].isdigit() else 1 for n, p in enumerate(parts)}
    return out
WEAPONS, RANGED = lua_classes("WEAPONS"), lua_classes("RANGED")
DAGGER, HELD, SHIELD, MAIN_ONLY, OFF_ONLY, TWO_HAND = 2, 5, 7, 1, 3, 4

def pvp_weights(w):
    w = dict(w)
    st = lambda *names: max(w.get(STAT[n], 0) for n in names)
    damage = w.get(STAT["SpellDamage"], 0) + max((w.get(STAT[n], 0) for n in ("ArcaneDamage", "FireDamage", "FrostDamage", "HolyDamage", "NatureDamage", "ShadowDamage")), default=0)
    # Staying alive is worth as much as the main stat. An item has room for about twice as much healing as stamina.
    main = max(st("Strength", "Agility"), min(damage, 1.0), 1.5 * w.get(STAT["HealingPower"], 0))
    w[STAT["Stamina"]] = max(w.get(STAT["Stamina"], 0), main)
    # Players are of the same level, not three above: it takes about half the hit, and avoiding crits matters little.
    for name in ("HitRating", "ExpertiseRating", "DefenseRating"):
        if STAT[name] in w: w[STAT[name]] *= .5
    # Fights are short.
    for name in ("MP5", "Spirit"):
        if STAT[name] in w: w[STAT[name]] *= .7
    for name in ("Armor", "BonusArmor"): w[STAT[name]] = max(w.get(STAT[name], 0), .02 * main)
    return w

# All the battlegrounds are forests and players are humanoids, so what an item gives there and against them always counts.
FOREST, HUMANOID = 1, 6
def pvp_score(i, w, kind):
    o = i["scalingOptions"]["0"]
    total = sum(v * w.get(int(k), 0) for k, v in o.get("stats", {}).items())
    for area in o.get("areaStats", []):
        if area["areaType"] == FOREST: total += sum(v * w.get(k, 0) for k, v in enumerate(area["unitStats"].get("stats", [])))
    for mob in o.get("mobTypeStats", []):
        if HUMANOID in mob["mobTypes"]: total += sum(v * w.get(k, 0) for k, v in enumerate(mob["unitStats"].get("stats", [])))
    speed = i.get("weaponSpeed", 0)
    if kind and speed:
        dps, (a, b, c) = (o.get("weaponDamageMin", 0) + o.get("weaponDamageMax", 0)) / 2 / speed, kind
        total += dps * w.get(a, 0) + dps * speed * w.get(b, 0) + (1 / speed if a == 102 else speed) * w.get(c, 0)
    return total

def horde_sources(i):
    rows = PVP_SOURCES.get(i["id"]) or [r for r in sources(i) if r[0] != "pvp"]
    return [r for r in rows if r[3] in (0, 2)]

def pvp_list(cls, name, style, w):
    """In slot order, as the Horde wears it; twins give the other side's."""
    def usable(i):
        kind, allow = i.get("type"), i.get("classAllowlist")
        if not kind or i["phase"] > 1 or i["quality"] < 2 or i.get("reqLvl", 0) > 60 or i.get("randomSuffixOptions") or allow and CLASS_ID[cls] not in allow: return False
        if kind == 13:
            allowed = WEAPONS[cls].get(i.get("weaponType", 0))
            if not allowed or i.get("handType") == TWO_HAND and allowed < 2: return False
        elif kind == 14:
            if i.get("rangedWeaponType", 0) not in RANGED[cls]: return False
        elif i.get("armorType", 0) > ARMOR[cls]: return False
        if side_of(i) == 1 or not horde_sources(i): return False
        return side_of(i) != 2 or counterpart(i) is not None
    pool = collections.defaultdict(list)
    for i in db["items"]:
        if usable(i): pool[i["type"]].append(i)
    picks, used = [], collections.Counter()
    def fits(i):
        c = i.get("limitCategory")
        return i["id"] not in picks and i["name"] not in {items[x]["name"] for x in picks} and (not c or used[c] < i.get("limitQuantity", 1))
    def best(kind, weapon=None, test=lambda i: True):
        found = max((i for i in pool[kind] if test(i) and fits(i)), key=lambda i: (pvp_score(i, w, weapon), i["id"]), default=None)
        return (pvp_score(found, w, weapon), found) if found else (0, None)
    def take(i):
        if i:
            picks.append(i["id"])
            if i.get("limitCategory"): used[i["limitCategory"]] += 1
    for kind in (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 11): take(best(kind)[1])
    picks.append(INSIGNIA[2])
    take(best(12)[1])
    MAIN, OFF = (100, 140, 143), (101, 141, 144)
    held = lambda i: i.get("weaponType") in (HELD, SHIELD)
    dual = style in ("dual", "dagger") or cls == "HUNTER"
    two = best(13, MAIN, lambda i: i.get("handType") == TWO_HAND)
    one = best(13, MAIN, lambda i: i.get("handType") not in (OFF_ONLY, TWO_HAND) and not held(i) and (style != "dagger" or i.get("weaponType") == DAGGER))
    first = one[1] and one[1]["id"]
    off = best(13, OFF, lambda i: i["id"] != first and i.get("handType") != TWO_HAND and (
        i.get("weaponType") == SHIELD if style == "shield" else (not held(i) and i.get("handType") != MAIN_ONLY and (style != "dagger" or i.get("weaponType") == DAGGER)) if dual else held(i)))
    if style == "2h" or style == "" and two[0] > one[0] + off[0]: take(two[1])
    else: take(one[1]); take(off[1])
    take(best(14, (102, 142, 145))[1])
    return picks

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
    fight = pvp_weights(w)
    versus = pvp_list(cls, name, style, fight)
    listed |= set(versus)
    specs.append(f'\t{{ class = "{cls}", tree = {tree}, name = "{name}", style = "{style}",\n\t\traid = {{ {", ".join(map(str, raid))} }},\n\t\tpreraid = {{ {", ".join(map(str, pre))} }},\n'
                 f'\t\tenchants = {{ {", ".join("{ %d, %d }" % (slot, enchant_key(e)) for slot, e in worn)} }},\n'
                 f'\t\tweights = {{ {", ".join(f"[{k}] = {num(v)}" for k, v in sorted(w.items()))} }},\n'
                 f'\t\tpvp = {{ {", ".join(map(str, versus))} }},\n\t\tpvpWeights = {{ {", ".join(f"[{k}] = {num(v)}" for k, v in sorted(fight.items()))} }} }},\n')
# One side's gear in a list: the other side's item with the same slot, type and stats.
twins = {}
for x in sorted(listed):
    i, side = items[x], side_of(items[x])
    if not side: continue
    other = counterpart(i)
    if not other: problems.append(f"{i['name']} is for one side only, without a counterpart"); continue
    pair = (x, other) if side == 1 else (other, x)
    twins[pair[0]] = pair[1]
listed |= set(twins) | set(twins.values())

# Where an item's stats go up, and by how much.
AREAS = {1: "in forests", 2: "in the mountains", 3: "in the snow", 4: "in deserts", 5: "in swamps", 6: "in wastelands", 7: "in haunted places", 8: "in caves",
         9: "near volcanoes", 10: "in cities", 11: "by day", 12: "at night", 13: "in water", 14: "in spring", 15: "in summer", 16: "in autumn", 17: "in winter"}
CREATURES = {1: "beasts", 2: "demons", 3: "dragonkin", 4: "elementals", 5: "giants", 6: "humanoids", 7: "mechanicals", 8: "undead"}
places, versus_rows = [], []
def bonus_row(x, name, unit): return f'\t[{x}] = {{ name = "{name}", stats = {{ {", ".join(f"[{k}] = {num(v)}" for k, v in enumerate(unit["stats"]) if v)} }} }},\n'
for i in sorted(db["items"], key=lambda i: i["id"]):
    o = i["scalingOptions"]["0"]
    areas, mobs = o.get("areaStats", []), o.get("mobTypeStats", [])
    if not i.get("type"): continue
    if len(areas) > 1 or any(m["unitStats"] != mobs[0]["unitStats"] for m in mobs): problems.append(f"{i['name']} has more than one bonus of a kind")
    if areas and areas[0]["unitStats"].get("stats"): places.append(bonus_row(i["id"], AREAS[areas[0]["areaType"]], areas[0]["unitStats"]))
    if mobs and mobs[0]["unitStats"].get("stats"): versus_rows.append(bonus_row(i["id"], "against " + " and ".join(CREATURES[t] for t in sorted(t for m in mobs for t in m["mobTypes"])), mobs[0]["unitStats"]))

write("Specs.lua", "-- Alliance item = its Horde counterpart\nns.Twins = {" + "".join(f" [{a}] = {h}," for a, h in sorted(twins.items())) + " }\n\n" + "ns.Specs = {\n" + "".join(specs) + "}\n\n-- Stats an item only gives in some places, on top of its own.\nns.Places = {\n" + "".join(places) + "}\n\n-- The same against some creatures.\nns.Creatures = {\n" + "".join(versus_rows) + "}\n")

WEAPON = 13
sets = collections.defaultdict(list)
for i in db["items"]:
    if i.get("setId") and i["phase"] == 1 and i["quality"] >= 3: sets[i["setId"]].append(i)
rows = []
for sid, pieces in sorted(sets.items()):
    # Two weapons to wield together are a set too.
    weapons = len(pieces) > 1 and all(p.get("type") == WEAPON for p in pieces)
    if len({p.get("type") for p in pieces}) < 2 and not weapons: continue
    allow = {c for p in pieces for c in p.get("classAllowlist", [])}
    armor = max((p.get("armorType", 0) for p in pieces if p.get("type") != 4), default=0)
    if not armor and not weapons: continue
    classes = [c for c in CLASS_ID if (CLASS_ID[c] in allow if allow else weapons or ARMOR[c] == armor)]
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
    kind = "weapons = true, " if weapons else ""
    tier = f"pvp = {pieces[0]['quality']}, " if pieces[0]["name"].startswith("Premier ") else ""
    top = max(items[e]["scalingOptions"]["0"]["ilvl"] for e in epic) if epic else ilvl
    rows.append(((-top, shown, bool(epic)), f'\t{{ id = {sid}, name = {q(n)}, level = {level}, ilvl = {ilvl}, side = {side}, {kind}{tier}classes = {{ {", ".join(c + " = true" for c in classes)} }},\n\t\titems = {{ {", ".join(str(p["id"]) for p in pieces)} }} }},\n'))
rows.sort(key=lambda r: r[0])
write("Sets.lua", "ns.Sets = {\n" + "".join(r for _, r in rows) + "}\n\n-- Rare PvP piece = the epic one it turns into\nns.PvPUpgrades = {" + "".join(f" [{r}] = {e}," for e, r in sorted(PVP_PAIRS.items())) + " }\n")

body, missing = [], []
# What a quest asks for has a page of its own, where it is gear.
listed |= {r[4] for rows in QUESTS.values() for r in rows if r[0] == "item" and r[4] in items}
# The runners-up: good gear on no list, to choose from under an item's other options. Only what says properly where it is from.
RUNNER_UP_ILVL = 58
runners_up = {i["id"] for i in db["items"] if i["phase"] == 1 and i["quality"] >= 3 and i.get("type") and i["id"] not in listed
              and i["scalingOptions"]["0"]["ilvl"] >= RUNNER_UP_ILVL and any(k != "pvp" for s in i.get("sources", []) for k in s)}
for x in sorted(listed | runners_up):
    known = len(problems)
    src = PVP_SOURCES.get(x) or sources(items[x])
    if items[x]["name"].startswith("Premier ") and x not in PVP_SOURCES: problems.append(f"{items[x]['name']} has no PvP vendor")
    src = [(*r, "", 0, 0, 0)[:6] if len(r) == 2 else (*r, 0, 0, 0)[:6] for r in refine(items[x], src or EXTRA_SOURCES.get(x, []))]
    for side in (1, 2):
        if sum(r[3] in (0, side) for r in src) > 4: problems.append(f"{items[x]['name']} has more sources than fit")
    if src and src[0][0] in ("quest", "vendor", "drop") and not src[0][2] and src[0][1] != "World Drop": problems.append(f"{items[x]['name']} does not say where")
    if any(r[0] == "rep" for r in src) and not (any(r[0] == "vendor" for r in src) and any(r[0] == "money" for r in src)): problems.append(f"{items[x]['name']} lacks a vendor or price for its reputation")
    if any(r[0] == "vendor" and r[4] in QUARTERMASTERS for r in src) and not any(r[0] == "rep" for r in src): problems.append(f"{items[x]['name']} lacks the standing its vendor asks for")
    if any(r[0] == "vendor" for r in src) and len(src) == sum(r[0] == "vendor" for r in src): problems.append(f"{items[x]['name']} has a vendor but no price")
    if x in runners_up and (len(problems) > known or not src):
        del problems[known:]
        runners_up.discard(x)
        continue
    if not src: missing.append((x, items[x]["name"]))
    body.append(f'\t[{x}] = {{ name = {q(items[x]["name"])}, quality = {items[x]["quality"]}, {f"side = {side_of(items[x])}, " if side_of(items[x]) else ""}{", ".join(map(source_row, src[:8]))} }},\n')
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

# What wearing several pieces of a set gives, where it is plain stats: read from the bonus' own text.
def rating(name): return float(re.search(rf"\b{name}RatingPer{name}Percent\s*=\s*([\d.]+)", ratings_go).group(1))
ratings_go = "".join(open(os.path.join(f"{SIMS}/sim/core", f)).read() for f in sorted(os.listdir(f"{SIMS}/sim/core")) if f.endswith(".go"))
HIT, CRIT, HASTE = rating("Hit"), rating("Crit"), rating("Haste")
SCHOOLS = {"Arcane": 32, "Fire": 33, "Frost": 34, "Nature": 35, "Shadow": 36}
def both(v): return {14: v, 15: v}
BONUS_TEXTS = [
    (r"\+([\d.]+) (Strength|Agility|Stamina|Intellect|Spirit)\.", lambda v, s: {{"Strength": 0, "Agility": 1, "Stamina": 2, "Intellect": 3, "Spirit": 13}[s]: v}),
    (r"Increases Spirit by ([\d.]+)\.", lambda v: {13: v}),
    (r"\+([\d.]+) Attack Power\.", both),
    (r"\+([\d.]+) Armor\.", lambda v: {28: v}),
    (r"\+([\d.]+) All Resistances\.", lambda v: {k: v for k in SCHOOLS.values()}),
    (r"\+([\d.]+) (Arcane|Fire|Frost|Nature|Shadow) Resistance\.", lambda v, s: {SCHOOLS[s]: v}),
    (r"Increase[sd] Defense (?:by |\+)([\d.]+)\.", lambda v: {22: v}),
    (r"Restores ([\d.]+) mana per 5 sec\.", lambda v: {31: v}),
    (r"Increases damage and healing done by magical spells and effects by up to ([\d.]+)\.", lambda v: {4: v, 5: v}),
    (r"Increases healing done by up to ([\d.]+) and damage done by up to ([\d.]+) for all magical spells and effects\.", lambda h, d: {4: h, 5: d}),
    (r"Improves your chance to hit by ([\d.]+)%\.", lambda v: {17: v * HIT}),
    (r"Improves your chance to get a critical strike(?: with (?:melee attacks|spells))? by ([\d.]+)%\.", lambda v: {18: v * CRIT}),
    (r"Increases your attack speed and casting speed by ([\d.]+)%\.", lambda v: {19: v * HASTE}),
]
tooltips = json.load(open(f"{SIMS}/assets/database/tooltips.json"))
def bonus_stats(spell):
    text = tooltips["spells"].get(str(spell), {}).get("d")
    if not text or len(text) != 1 or not isinstance(text[0], str): return None
    for pattern, give in BONUS_TEXTS:
        m = re.fullmatch(pattern, text[0])
        if m: return give(*(float(g) if re.fullmatch(r"[\d.]+", g) else g for g in m.groups())), "spells" if "with spells" in text[0] else "melee" if "with melee" in text[0] else None
set_bonuses, set_rows, silent = set(), [], 0
for sid in sorted({i["setId"] for i in db["items"] if i.get("setId")}):
    given = []
    for count, spell in tooltips["sets"].get(str(sid), {}).get("b", []):
        found = bonus_stats(spell)
        if not found: silent += 1; continue
        stats, kind = found
        given.append(f'{{ count = {count}, {f"""kind = "{kind}", """ if kind else ""}stats = {{ {", ".join(f"[{k}] = {num(v)}" for k, v in sorted(stats.items()))} }} }}')
    if given:
        set_bonuses.add(sid)
        set_rows.append(f"\t[{sid}] = {{ {', '.join(given)} }},\n")
if 41 not in set_bonuses: problems.append("Dal'Rend's Arms has lost its bonus")

# type:armor:weapon:hand:ranged:effect:classes:suffix points:set|stat=value,...|dps:speed
body = []
for i in sorted(db["items"], key=lambda i: i["id"]):
    if not i.get("type"): continue
    o = i["scalingOptions"]["0"]
    head = [i["type"], i.get("armorType", 0), i.get("weaponType", 0), i.get("handType", 0), i.get("rangedWeaponType", 0), 1 if i.get("itemEffects") else 0,
            sum(1 << c for c in i.get("classAllowlist", [])), o.get("randPropPoints", 0) if i.get("randomSuffixOptions") else 0, i["setId"] if i.get("setId") in set_bonuses else 0]
    stats = {int(k): v for k, v in o.get("stats", {}).items()}
    for k, v in (i.get("pseudoStats") or {}).items() if isinstance(i.get("pseudoStats"), dict) else []: stats[100 + int(k)] = v
    speed = i.get("weaponSpeed", 0)
    dps = (o.get("weaponDamageMin", 0) + o.get("weaponDamageMax", 0)) / 2 / speed if speed else 0
    body.append("\t[%d] = \"%s|%s|%s\",\n" % (i["id"], ":".join(str(h or "") for h in head), ",".join(f"{k}={num(v)}" for k, v in sorted(stats.items()) if v), f"{num(dps)}:{num(speed)}" if dps else ""))
suffix = "".join(f'\t[{s["id"]}] = "{",".join(f"{k}={num(v)}" for k, v in enumerate(s["unitStats"]["stats"]) if v)}",\n' for s in db["randomSuffixes"])
set_bonus_text = "\n-- What several pieces of a set give together, where it is plain stats.\nns.SetBonuses = {\n" + "".join(set_rows) + "}\n"
write("Items.lua", "ns.Items = {\n" + "".join(body) + "}\n\n-- Shares of an item's suffix points, in ten-thousandths.\nns.Suffixes = {\n" + suffix + "}\n" + set_bonus_text)

commit = subprocess.run(["git", "-C", SIMS, "log", "-1", "--format=%h %cs"], capture_output=True, text=True).stdout.strip()
print(f"wowsims {commit}: {len(SPECS)} specs, {len(rows)} sets, {len(listed)} listed items, {len(runners_up)} runners-up, {len(body)} scored items, {len(set_rows)} sets with bonuses ({silent} bonuses not plain stats)")
print("no source:", missing)
print("\n".join(["PROBLEMS:"] + problems) if problems else "no problems")
