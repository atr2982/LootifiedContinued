# Forever item stat fallback

The addon uses a reviewed fallback for 440 items with an existing Lootified acquisition source and missing numeric stats. It preserves the collected item records when they already contain stats. The client remains the first source for item type information.

Four already-statted items also have verified slot information from the Forever Wowhead item tooltips for [Old Blanchy's Blanket](https://www.wowhead.com/forever/item=2165), [Old Leather Belt](https://www.wowhead.com/forever/item=2173), [Testament of Hope](https://www.wowhead.com/forever/item=13315), and [Old Leather Jacket](https://www.wowhead.com/forever/item=280505).

The stat snapshot is [wowsims/forever at commit 123a7bd](https://github.com/wowsims/forever/tree/123a7bdcd8990d1a6efb1190a5f0d0cbaf906f7d), based on Forever build 1.60.1.71619 as documented by [Forever XP](https://forever-xp.com/items/12757/). The database SHA-256 is `d13fcf499b2c9b33bb7910624dc2b025bc403023130954d594e4e43ac97100a9`. The generator maps the source's item and stat enums from its [protocol definitions](https://github.com/wowsims/forever/blob/123a7bdcd8990d1a6efb1190a5f0d0cbaf906f7d/proto/common.proto). The MIT license is in `Data/Licenses/WowsimsForever/LICENSE`.

The acquisition export also identifies 71 items with known raid-only requirements missing from the existing pre-raid exclusion index. Known alternate routes are preserved. The Forever vendor for [Valiant's Waistguard](https://www.wowhead.com/forever/item=272403/valiants-waistguard) and the dungeon source for [Plans: Lionheart Helm](https://warcrafthub.com/forever/item/12717-plans-lionheart-helm) are recorded in the export. Other unresolved sources remain subject to the existing acquisition rules.

The refresh-tool working directory contains `export_item_coverage.lua` and `build_verified_item_stats.mjs`. Export the installed addon without its generated fallback, then run the generator with the pinned snapshot, the export and the installed addon path. Review source changes before updating the pin. Unsupported or statless records are left unresolved. Review-pending names in non-English locales are marked in their locale files.
