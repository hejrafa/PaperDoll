# Paper Doll

Your best gear, where to get it, and whether what just dropped is an upgrade. For World of Warcraft: Forever.

- **A tab in the character window** with the best in slot gear for PvE and PvP, best enchants and armor sets for your spec, and a checkmark on what you have.
- **My Set**: star any item to build your own set for each spec. Every item lists other options for its slot, so you can pick what you can really get.
- **How to get it**: click an item for its boss, vendor, quest or profession, and what PvP gear costs. What you're short of is red.
- **Tooltips** say whether an item is an upgrade for you, for PvE and for PvP, and where an item is only the best in some places.

## PvP lists

Nobody simulates PvP, so the PvP lists are this addon's own picks by stats, not a simulation. They start from each spec's PvE weights, then count stamina as much as the main stat, hit, expertise and defense half, and the bonuses items have in forests, which all battlegrounds are, and against humanoids, which all players are. One trinket is always the Greater Insignia. The lists leave out set bonuses and special effects. The upgrade check and the order of the other options do count set bonuses, where they are plain stats. The rules are in `pvp_weights` in `tools/generate.py`.

## Development

- `Code/` - spec and ownership (`Core`), item scoring (`Score`), the tooltip line and the panel
- `Data/` - generated, don't edit by hand
- `tools/generate.py` - builds `Data/` from a checkout of [wowsims/forever](https://github.com/wowsims/forever)
- `tools/wowhead_lists.json`, `tools/wowhead_pvp.json` - what comes from Wowhead: healer and feral druid lists, and PvP vendors, prices and ranks
- `tools/test.lua` - runs the addon against a stand-in for the game client

```bash
python3 tools/generate.py /path/to/wowsims-forever
```

```bash
lua tools/test.lua
```

The test needs Lua 5.3 or newer and runs from this folder.

## Credits

Item data, most gear lists and stat weights come from [wowsims](https://github.com/wowsims/forever), under the MIT license in `LICENSE-wowsims`. Healer and feral druid lists and PvP prices come from [Wowhead](https://www.wowhead.com/forever).
