# Forever raid data

Reviewed 2026-12-19. The shipped client snapshot is build 1.60.1.71309. The
current public API documentation reviewed for portraits is for build
1.60.1.71542. Live client behavior has not been tested during this update.

## Loot

The [Method phase-one tables](https://www.method.gg/wow-forever/all-wow-forever-phase-1-raid-loot-hyjal-summit-the-barrow-deeps-and-onyxias-lair)
provide boss and shared-loot item IDs for Hyjal Summit, Barrow Deeps and
Onyxia's Lair. The tables are still being updated as players discover items.
Seven additional Barrow drops are from the
[Forever raid overrides](https://github.com/wowsims/forever/blob/3967bec3d03265f68eedfc55ea9b35b6f0152c00/tools/database/overrides/raid_boss_drops.go)
at commit 3967bec3d03265f68eedfc55ea9b35b6f0152c00. Some newly discovered
items may move to another boss as sources are confirmed. No drop percentages
are inferred from these tables. Onyxia's old reference loot and rates are
replaced by the Forever table.

Run `node refresh-tool/fetch_raid_loot.js` to regenerate the reviewed table
layer. Review the result and the pinned supplementary entries before shipping.
Item statistics and client names come from the existing item data and client
collection. A new `/lf collect` can refresh those facts, but cannot establish
server-side boss drops or quest prerequisites.

## Quests and portraits

The [Forever raid quest guide](https://bytetavern.com/wow-forever-raid-quests/),
[Hyjal bag guide](https://www.method.gg/wow-forever/how-to-get-the-big-bauble-bag-in-wow-forever),
[Forever Onyxia attunement guide](https://www.icy-veins.com/wow-forever/onyxia-attunement)
and [Forever quest records](https://db.icy-veins.com/wow-forever/quests/98970)
were used for the quest links. Onyxia has a faction-specific entry
attunement. The Barrow gemstone quest opens an internal section. No entry
attunement has been established for Hyjal Summit.
The [Method Hyjal quest guide](https://www.method.gg/wow-forever/how-to-get-the-big-bauble-bag-in-wow-forever)
documents Jereman's moving locations. The [Wowhead attunement tracker](https://www.wowhead.com/forever/attunement)
also lists the Barrow quest steps.

Portraits for the three raids, Blackmaw Hold and Shaper's Terrace use the
NPC-to-display mapping in Data/ForeverBossDisplays.lua. The
[Forever AtlasLoot data](https://github.com/HoliestWoW/AtlasLootClassic/blob/4046c925050fb15d8d3ec3a4b9adc902f0e739ad/AtlasLootClassic_DungeonsAndRaids/data.lua)
at commit 4046c925050fb15d8d3ec3a4b9adc902f0e739ad supplies the display IDs.
Impaan and Gortek were cross-checked with [Impaan](https://wowhelm.com/forever/npc/247206/impaan-the-imprisoner)
and [Gortek](https://wowhelm.com/forever/npc/269111/gortek-the-apprentice)
on Wowhelm. Multi-creature encounters show the first listed creature.
For missing models, the client encounter journal and the creature display API
used by OpenMap and Lootified's collector are available as fallbacks. The
fallback clears its model before reading another creature. See the
[Forever model API](https://wowaddons.gg/forever-api/FrameAPICharacterModelBase).
Unavailable models retain the existing emblem. In-game rendering still needs
verification. New localized quest names and
objectives without a verified translation are marked for language review in
Data/ForeverRaidLocale.lua.

Tier 1 quest reward choices use the shipped client ItemSet membership and
equipment slots. The [ForeverChanges item pages](https://foreverchanges.pro/)
provide the newly revealed item names in Data/ForeverTierNames.lua. Regenerate
with `node refresh-tool/fetch_raid_tier_names.js` after reviewing a new build.
Translations for new names require language review.
