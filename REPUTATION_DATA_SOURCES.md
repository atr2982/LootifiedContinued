# Reputation browser data

The Database browser indexes item standing requirements, reputation-gated recipes and their crafted results, and rewards from quests with an explicit minimum reputation. A crafted result's reputation applies to learning its recipe. The finished item may have other acquisition routes. Quest rewards marked unavailable in the ForeverDB snapshot are excluded.

The index uses the ForeverDB snapshot dated 2026-12-20, hash `42adeb6163fae92f`, and the existing reviewed reputation vendor gear table. ForeverDB standings in `repitem` are zero-based. The client reaction and standing labels are one-based. The browser reads live character standing through `C_Reputation.GetFactionDataByID` as documented in the [Forever API](https://wowaddons.gg/forever-api/C_Reputation).

The [Forever Guardians of Hyjal guide](https://www.wowhead.com/forever/guide/reputation/guardians-of-hyjal-quests-quartermaster-rewards) and [Aisarra's vendor listing](https://www.foreverwiki.net/w/Aisarra_Nightmeadow/) identify the specialization patterns. Friendly patterns are indexed at Friendly. Patterns with an unspecified higher standing are shown as Above Friendly. Their exact standing remains unverified.

Run `node refresh-tool/build_reputation_items.mjs` from the installed addon after refreshing the reviewed snapshot. The generator reads `pre-raid-foreverdb-release.json.gz` and `pre-raid-sources.json` from the maintained refresh-tool directory. Review vendor and specialization changes before regenerating. Requirements in the source data do not establish that every vendor or quest is currently available.

Run `refresh-tool/test_reputation_items.lua` and `refresh-tool/test_reputation_gear.lua` with the installed addon directory as the first argument to check the index and existing gear filters.
