## 1.2.0.62 — 2026-12-23

- Add a Reputations database page with faction, standing and item filters. Browse reputation rewards and their requirements.
- Include reviewed item types and stats in Best in Slot, Journal and database results when the client has not disclosed them.
- Improve raid-gated acquisition checks for Pre-Raid Only and unreleased content.
- Update reputation filters, labels and tour guidance across supported languages.

## 1.2.0.61 — 2026-12-22

- Include reputation-vendor gear in Best in Slot suggestions and add a Reputation source filter. Show faction and standing requirements, including Exalted Alterac Valley rewards such as The Unstoppable Force.
- Keep unreleased raid and world-boss gear out of recommendations, including items gated by recipes, materials or quests. Continue to exclude open-raid requirements when Pre-Raid Only is enabled.
- Hide the unavailable Dire Maul quest The Broken Glaive from quest lists and search, and correct the dungeon quest availability data.
- Improve Dungeon Info reset detection using available instance lock and creature-copy evidence, and preserve progress earned after re-entry.
- Update the filter wording and reputation labels across all enabled languages. New translations remain marked for language review.

## 1.2.0.60 — 2026-12-20

- Identify Dire Maul wings using current rooms and distinctive creatures. Journal previews and stale queue information no longer override the active wing.
- Clear old Dungeon Info progress on a fresh login and honor instance reset messages. Detect previously defeated bosses returning after re-entry and preserve progress made on the new run.
- Keep items with unknown acquisition paths visible in Pre-Raid Only. Exclude confirmed raid and world-boss requirements, including Grovekeeper gear and Master Dragonslayer's Medallion.
- Keep Warbear Helm and its pattern eligible when source records are incomplete. Exclude Quel'Serrar's Onyxia requirement.
- Update the Pre-Raid Only explanation in all enabled languages.

## 1.2.0.59 — 2026-12-20

- Add the optional Pre-Raid Only switch to the Best in Slot filter. It also applies to For You recommendations.
- Keep dungeon, crafted, quest, rare and world sources available while excluding raid-dependent items, including recipes, materials, reputation and quest requirements.
- Exclude world-boss drops and raid quest rewards such as Master Dragonslayer's Medallion. Allow items with a separate supported non-raid acquisition path.
- Hide items whose acquisition paths cannot be established while Pre-Raid Only is on. The switch is off by default.
- Add the filter and its explanation to all enabled language packs. New translations remain marked for language review.

## 1.2.0.58 — 2026-12-19

- Keep Dungeon Info open through combat and loading screens. Close it after a confirmed dungeon exit.
- Track defeated bosses using available encounter, kill, loot and visible-unit signals. Show a checkmark beside defeated bosses.
- Identify shared dungeon wings more reliably, including Blackrock Spire and Dire Maul, and support dungeon groups reported as raids.
- Reduce health-event traffic and keep tracking active when optional events are unavailable.

## 1.2.0.57 — 2026-12-19

- Fill the raid Journal with boss loot for Hyjal Summit, Barrow Deeps and Onyxia's Lair, including shared drops and newly revealed item names.
- Add raid quests, tier-token exchanges and faction-specific Onyxia attunement links. Show raid entrances and the steps and locations for raid quests.
- Give each raid boss its own portrait and selectable 3D model. Fix repeated Hyjal Summit models and add individual models for Blackmaw Hold and Shaper's Terrace.
- Move Open World to the Database tabs and Tier Sets to the main navigation. Update the Tour to show their new locations.
- Add locale coverage for the new raid data and labels. New translations remain marked for language review.

## 1.2.0.56 — 2026-12-19

- Mark Blood and Thunder as the Horde start of Onyxia attunement and Warlord's Command as its first dungeon step. Show the prerequisite and Goretooth's map location.
- Mark Blackhand's Command as Blackwing Lair attunement and keep it in Upper Blackrock Spire. Show availability as unconfirmed until the quest and Quartermaster spawn are verified.
- Show the Quartermaster's location outside Upper Blackrock Spire and explain how to obtain the letter.
- Update quest labels, availability filters, and attunement translations across all enabled languages. New translations still need language review.

## 1.2.0.55 — 2026-12-18

- Recommend dungeons in For You and the Journal by the Forever dungeon browser's suggested levels. Upgrade and quest counts no longer determine the recommendation.
- Show the browser's suggested level ranges on dungeon cards and tooltips, and use the same level ordering in the tour.
- Reduce scoring work when opening the Journal and Best in Slot. Remove the frame-by-frame scoring batches and reuse equipped comparisons and dungeon upgrade counts.
- Use direct gear comparisons for Journal quest rewards and keep their upgrade tooltips and percentages consistent with the Journal.
- Keep scores current when changing equipment, specs, talents, levels, bags, or relevant combat stats. Refresh the display when those scoring inputs change.
- Avoid recalculating gear scores when only the XP bar changes.
- Use collected item stats for bulk rankings and refresh affected results when an individual item's live stats differ.

## 1.2.0.54 — 2026-12-16

- Complete the Blackmaw Reclamation prerequisite chain and add pickup and turn-in locations for its steps.
- Correct Blackmaw Hold quest locations, including both factions' Get to the Roots of It and Blackmaw Magic quests, and the Horde Paladin's The Reliquary of Tyr chain.
- Add Feeding Time! and the repeatable Blackmaw Pouches follow-up to the dungeon Journal.
- Show the Flesh-Eating Lasher's room directions and an Entrance button for quests that start or end inside Blackmaw Hold.
- Show where the Feathered Charm Necklace drops for A Lost Memento and add Unele's turn-in map marker.
- Add the Blackmaw Hold Entrance button to the dungeon header, pointing to Azshara 38.7, 33.2.
- Add Blackmaw quest and location entries to all enabled language packs. New translations still need language review.

## 1.2.0.53 — 2026-12-15

- Show active earlier dungeon-quest chain steps alongside their dungeon endpoint, and keep profession-gated quests out of the Journal for characters who cannot take them.
- Correct dungeon and wing assignments for Egg Freezing, Egg Collection, Hot Fiery Death, Fiery Plate Gauntlets, Unfinished Gordok Business, and related quests; connect the full prerequisite chain leading to Egg Freezing.
- Remove Midsummer festival bonfire quests from dungeon lists and show the correct faction's Flamekeeper pickup location.
- Add or correct quest map pins and directions for Blackhand's Command, the Dire Maul: West Broken Glaive, Blackrock Spire quests, and Blackmaw Hold quests.

## 1.2.0.52 — 2026-12-14

- Keep Dungeon Info behind quest and purchase dialogs, matching the normal tracker window layering.

## 1.2.0.51 — 2026-12-14

- Compare complete two-hand and one-hand/off-hand weapon setups for Best in Slot; add a weapon-type switch and one-to-one comparisons in weapon pickers.
- Show positive and negative stat-weighted comparisons in Gear Planner, restore slot item picking, and remove the confusing overall percentage between What I wear and Best in Slot.
- Improve Forever item-stat parsing for passive health/mana regeneration, ranged attack power, and block value; include Ring of Demonic Potency's health regeneration in comparisons.
- Enforce verified class restrictions for additional Forever items in Best in Slot.
- Correct Shards of the Felvine to Dire Maul: East and Elven Legends to Dire Maul: North.
- Detect Dire Maul wings for Journal auto-open and Dungeon Info tracking, and keep unresolved shared-wing instances from opening an unrelated dungeon page.

## 1.2.0.50 — 2026-12-13

- Audit dungeon quest-start locations and add descriptive in-instance directions for quest givers and objects across multiple dungeons; keep curated directions visible when client data only provides the NPC name.
- Correct The Gordok Ogre Suit so it appears only in Dire Maul: North, where Knot Thimblejack is held captive.
- Show tier-set item names with their known rarity when the item is not yet cached by the client: Tier 0 as Rare and Tiers 1–3 as Epic, while preserving per-item rarity for Tier 0.5.
- Update embedded default gear-stat weights.

## 1.2.0.49 — 2026-12-12

- Add a compact Dungeon Info reset button for the active run, and let the Journal preview clear a saved run after leaving the dungeon.
- Start the four-hour stale-run timer when leaving the dungeon and stop active tracking during world transitions.
- Prevent Best in Slot ranking timeouts by reusing each slot's hit context during a ranking pass.

## 1.2.0.48 — 2026-12-08

- Exclude target-specific Undead and Demon bonuses from general Best in Slot scoring when they provide no useful general combat stats; retain Bonecrusher's unconditional stats.
- Show below-level earlier quests as level-gated instead of counting them as missing prerequisites.

## 1.2.0.47 — 2026-12-08

- Refresh collected client and ForeverDB item, quest, NPC, and dungeon data for Forever build 1.60.1.71309.
- Remove Rocknot's Ale from dungeon quest listings because it is an interactive trigger, not a player quest; add the missing KILL ON SIGHT prerequisites to Grark Lorkrub.
- Rebuild Best in Slot results when revisiting the page or when character level, spec, gear, filters, or scoring context changes, keeping the dressing-room display current.

## 1.2.0.46 — 2026-12-07

- Improve dungeon quest locations with descriptive in-instance hints, including the Grim Guzzler tavern, Alcaz Prison areas, and quest objects across multiple dungeons; add the missing map marker for Three Kings of Flame.
- Correct BRD quest and boss data, including Rocknot's Ale's level and tavern location, the Spectral Chalice's 230 Mining requirement, and Fragment of the Firelands' independent quest start.
- Keep profession-ineligible quests visible in the dungeon Journal while excluding them from the dungeon-card completion count; keep the Journal quest-tab badge at the full faction and class quest count.
- Add a scrollable Dungeon Info boss list that displays up to ten bosses at a time and omits Ring of Law encounters that do not track reliably.
- Refresh BRD boss loot and encounter records, including Theldren and additional Forever drops; remove outdated beta availability notes from Zul'Farrak, Maraudon, and Blackrock Depths.

## 1.2.0.45 — 2026-12-06

- Improve Dungeon Info boss tracking with NPC IDs and encounter aliases across dungeons, including multi-NPC encounters such as Sunken Temple's Balcony Minibosses and Ogom the Wretched.
- Clarify that Tier 1+ set pieces without verified sources are awaiting raid release and source verification.

## 1.2.0.44 — 2026-12-05

- Reset saved Dungeon Info runs after four hours without activity so stale boss clears are not restored after an automatic instance reset.
- Correct Shaper's Terrace boss loot assignments and add the verified Ancient Mattock trash drop.
- Add the three missing choice rewards for The Dark Crystal.

## 1.2.0.43 — 2026-12-04

- Clarify that tier-set items without a verified source are awaiting raid release and source confirmation.

## 1.2.0.42 — 2026-12-04

- Fix Dungeon Info's skin-change listener so it uses Lootified's internal message bus instead of trying to register a nonexistent game event, preventing the `SKIN_CHANGED` Lua error.

## 1.2.0.41 — 2026-12-04

- Keep Dungeon Info run totals per dungeon when leaving and returning, and clear them when Forever reports that dungeon reset or a previously defeated boss is encountered again.
- Count the player's death directly from Forever's death event so leaving for the graveyard does not lose the death count.

## 1.2.0.40 — 2026-12-04

- Add all ten verified Alcaz Prison trash drops to the Journal loot list, including its staff, Enchantresses' Spire.

## 1.2.0.39 — 2026-12-04

- Audit dungeon quest chains across all classes; add missing class-quest steps and dungeon endpoints with class, faction, and race restrictions. This includes the full class quest chains leading into Sunken Temple.
- Add the Paladin Test of Righteousness quest to Blackfathom Deeps and retain its related dungeon steps in the chain.
- Remove Coin of Ancestry event quests from dungeon quest lists.
- Correct quest completion status to use Forever's readiness APIs, with explicit quest-log/objective state as the fallback.

## 1.2.0.38 — 2026-12-02

- Show dungeon time as a live elapsed `HH:MM:SS` timer that updates once per second, continues counting while the panel is hidden, and retains elapsed time across reloads.

## 1.2.0.37 — 2026-12-02

- Remove Splitrock the Elder from Maraudon's dungeon quest list; it is a Lunar Festival quest rather than a standard dungeon quest.
- Add the Alcaz Prison entrance marker and map markers for its quest locations. Keep prerequisite-only chain steps out of the dungeon quest list while retaining them in quest-chain details.
- Improve quest-chain rows: remove connector lines, use smooth closed hollow markers for unaccepted quests, and align the marker, quest name, level, and dungeon badge with the Journal's left-side rows.

## 1.2.0.36 — 2026-12-02

- Add Tier Sets to the Database for all classes and tiers, with complete set-piece lists, item names, rarity colors, equipment slots, and acquisition details. Quest and map links lead to the relevant quest information.
- Add Quests as a Database navigation tab so quest links open in a clearly labeled, directly browsable view.
- Add a Dungeon Info panel that opens on dungeon entry and tracks elapsed time, group deaths, XP, gold, and boss defeats. It can be reopened from the Journal, dragged by its header, and remembers its position per character; its background and divider follow Lootified's active look.
- Prevent stale custom item-tooltip lines from remaining when no comparison details are available.
- Update the tour and enabled locale packs for the new Database and Dungeon Info features.

## 1.2.0.35 — 2026-12-01

- Remove the level 7 Mulgore quest Rite of Vision from Maraudon's quest list so it no longer appears as a completed dungeon quest or inflates Maraudon's quest count.
- Show the full Shen'dralas prerequisite chain leading to Maraudon's Rot and Regret, with map locations for the pylon and verified quest givers.
- Add verified quest-giver map locations for Maraudon quests and identify quest items collected inside Maraudon in the Journal.

## 1.2.0.34 — 2026-12-01

- Rename the Gear Planner button to “Clear All” and update its translations across enabled locale packs.

## 1.2.0.33 — 2026-12-01

- Add Gear Planner as a third Best in Slot view. It starts empty, shows only the player's manually selected items, and keeps those choices saved independently of level, spec, and scoring changes.
- Route alternate item selections from What I wear and Best in Slot into Gear Planner without changing the generated Best in Slot list; allow clearing one slot or the full planner.
- Update the tour to explain Gear Planner and translate its new interface text across all enabled locale packs.

## 1.2.0.32 — 2026-11-27

- Remove the separate group-loot upgrade panel and its automatic roll-time scoring; item upgrade details remain on the normal item tooltip when hovered.
- Cache per-item comparisons against the current character state and improve compatible-slot and paired-weapon replacement results.
- Improve item-stat parsing for weapon damage, speed, weapon-specific skill bonuses, and client values that are unavailable during combat.
- Keep Best in Slot, For You, and Journal results aligned as their data refreshes; add the missing Zum'rah's Head quest map action and correct verified quest locations and chain details.
- Update the enabled locale packs for the revised quest names and locations.

## 1.2.0.31 — 2026-11-25

- Prevent item-level parsing from timing out during Best in Slot rankings by caching baked levels and avoiding duplicate lookups.

## 1.2.0.30 — 2026-11-25

- Remove beta and Classic loot-status notes from dungeon Journal hover cards.

## 1.2.0.29 — 2026-11-25

- Avoid calculating a loot-roll upgrade verdict twice when a group-loot prompt appears, reducing synchronous scoring work on the popup.

## 1.2.0.28 — 2026-11-25

- Use one consistent percent-based gear scorer across Best in Slot, For You, Journal, item lists, and tooltips, with correct replacement-slot and paired-weapon comparisons.
- Keep Best in Slot items and the character preview synchronized with the selected spec, equipped set, armor filters, loot sources, and drop-chance filter.
- Fix upgrade results and counts across Journal and For You, and stop background item-data events and mouseovers from repeatedly rebuilding or reordering those pages.
- Apply class and equipment eligibility consistently so suggestions do not include gear the character cannot use.
- Add `/lf levels` to capture the live dungeon-finder ranges, and correct dungeon level ranges from the captured Forever client data.
- Refresh the packaged Forever item, quest, NPC, and dungeon data from client build 1.60.1.71139 and the ForeverDB 1.60.1.71091 snapshot; update enabled locale packs for new strings.
- Remove the unused external Best in Slot feed from the addon and refresh utilities.

## 1.2.0.27 — 2026-11-23

- Refresh dungeon Journal upgrade badges and item rows when Forever item data finishes loading, and clear stale comparison results when Lootified closes.

## 1.2.0.26 — 2026-11-23

- Prevent tooltips from marking gear as an upgrade when the character's class cannot equip that item type.

## 1.2.0.25 — 2026-11-23

- Translate the newly added Krol'dok quest names, objectives, and giver locations in Russian.
- Translate quest-giver names from locale dictionaries even when Forever quest records have no NPC ID.

## 1.2.0.24 — 2026-11-22

- Gate Onyxia's Lair, Barrow Deeps, and Hyjal Summit gear from active Best in Slot and upgrade recommendations until their announced December 9 opening, using the in-game calendar and refreshing cached results when availability changes.
- Exclude Naxxramas-only tier and Atiesh quest rewards, plus Naxxramas placeholder items, while keeping future/reference data available for browsing.
- Keep dungeon access independent from loot-data confidence labels so currently available dungeons remain eligible.
## 1.2.0.23 — 2026-11-21

- Keep item upgrade percentages consistent across tooltips, Best in Slot, Journal, Open World, and item pickers by comparing each item with the gear it replaces.
- Show every positive weighted upgrade, including small gains, and format sub-0.1% results clearly.

## 1.2.0.22 — 2026-11-21

- Make Lootified's percent-based gear scoring standalone with embedded stat scales and upgrade evaluation.
- Use consistent percent-based upgrade results in item tooltips, Best in Slot, Open World, and Journal views, including when the best item is already equipped.
- Keep dungeon quest lists focused on actual dungeon quests while preserving their prerequisite chains; audit all current dungeon mappings and correct missing quest records, faction assignments, and misclassified dungeon quests.
- Correct dungeon quest placements and data, including Blackrock Depths, Dire Maul West, Scholomance, Blackmaw Hold, Wailing Caverns, and Zul'Farrak.

## 1.2.0.21 — 2026-11-21

- Use selected-spec scoring and upgrade verdicts for Lootified's gear comparisons, and remove the obsolete stat-priority page and controls.
- Keep above-level item comparisons available while respecting class and Feral gear eligibility; exclude caster-effect items from Cat and Bear recommendations and show only relics that benefit the selected Feral spec.
- Include eligible equipped gear in Best in Slot rankings so the currently worn best item is correctly identified.
- Remove healer damage pseudo-specs from Lootified.
- Exclude ForeverDB items marked speculative from obtainable gear lists when no verified source is recorded.
## 1.2.0.20 — 2026-11-20

- Fixed dungeon quest-chain missing counts so available or in-progress earlier quests are not counted as missing.
- Restored the Krol'dok Stronghold prerequisite steps in quest chains, including the shared Horde chain for Eye of Mugg, Tome of Twilight, and A Token of Vengeance.
- Added verified Riverglades map buttons for Krol'dok quest givers and turn-ins, including Da'grosh, Krom'rosh, Tran'gul, Kreza Darkthorn, Crag'rog, and Clugfist.

## 1.2.0.19 — 2026-11-20

- Show Open World drops as indented item rows beneath collapsible mob and rare rows. Rows start collapsed, show the drop count and a larger chevron, and keep the map action visible.
- Fix Open World upgrade filtering so known mob drops are compared directly against equipped gear, regardless of character level or the generic loot-list drop-chance threshold.
- Show percent-based tooltip comparisons for gear above the character's level while retaining armor-training and class usability restrictions.
- Enable the packaged German, Spanish, French, Korean, Portuguese, Russian, and Chinese translations. Korean and Chinese choices appear only in matching game-client locales.

## 1.2.0.18 — 2026-11-17

- Fixed class-locked quest rewards appearing in Best in Slot for classes that cannot obtain them, including when an empty slot triggers the fallback item search. Items with another recorded source remain eligible.
- Correctly read class restrictions from ForeverDB quest categories for all nine classes, and carry the restriction to matching same-title faction quest variants when their reward overlaps.
- Separate dungeon quests that are unavailable because of class or faction, so players can see why those quests do not apply to their character.
- Refreshed collected item and quest data from Forever client build 1.60.1.70959, updated the packaged ForeverDB catalog snapshot, and refreshed dungeon notable-loot picks.

## 1.2.0.17 — 2026-11-17

- Fixed the Open World and dungeon quest views failing when they checked quests added by the late-loaded ForeverDB catalog. Quest IDs and reverse indexes are now built again after all data sources load, and invalid IDs are kept out of the Forever completion API.
- Added and corrected quest-chain, faction, prerequisite, and quest-location data for the newly available dungeons, including the missing chain steps needed to track quests across instance pages.

## 1.2.0.16 — 2026-11-16

- Removed runtime date lookups from packaged data files; refresh tools now write the date when generating data so Forever's addon sandbox does not abort data loading.
- Updated the data refresh generators to keep future ForeverDB refreshes compatible with the Forever addon sandbox.

## 1.2.0.15 — 2026-11-16

- Dungeon cards now count only quests your character can still do, hiding the quest badge when all eligible quests are complete.
- Corrected Hall of Thanes' Important Heirlooms quest to be available to both factions, so Horde characters can track it too.

## 1.2.0.14 — 2026-11-16

- Updated item, quest, NPC, and dungeon catalog data for Forever client build 1.60.1.70938.
- Refreshed the ForeverDB item catalog and dungeon details; retained reviewed guide data when its source was unavailable.
- Fixed data version reporting so the current client collection is not replaced by an older curated override.

## 1.2.0.13

- Match dungeon and boss upgrade counts and loot-row badges to the live item percent comparison.
- Include useful drops from higher-level dungeons while continuing to apply class, armor, source, ownership, and profession filters.

## 1.2.0.12

- Show dungeon and raid upgrade counts on cards at every level, using the same upgrade rows counted inside the instance.
- Show the total number of quests for the character on each card, including quests that are not currently open.

## 1.2.0.11

- Added verified quest giver and turn-in details for quests in Drowned City, Krol'dok Stronghold, Alcaz Prison, Blackmaw Hold, Shaper's Terrace, City of Dalaran, and Excavation Site. Giver names now appear with their locations, and missing location rows stay hidden.
- Added boss, rare, trash, and loot information for newly opened dungeons, plus the newly available dungeon items.
- Updated the Hyjal Summit opening date shown in the dungeon journal.

## 1.2.0.10 — 2026-11-15

- Fixed startup errors in Forever by using the client-supported date function for Lootified data timestamps.

# Lootified

## 1.2.0.9 — 2026-11-14

- Fixed dungeon overview upgrade counts so they match eligible item rows in each dungeon.
- Show upgrade percentages consistently for scorable loot, including low positive upgrades.
- Make Best in Slot armor and source filters apply immediately to recommendations and prevent excluded armor types from appearing as upgrades.
- Set ordered default stat priorities for every class spec, using the author's configured Druid order and researched starting orders for the other specs.
## 1.2.0.8 — 2026-11-14

- Fixed filtered-out armor appearing as a `0.0%` Journal upgrade when legacy saved scoring data was present.
- Made Percent scoring the only active upgrade source across Journal, Best in Slot, For You, tooltips, and next-upgrade lists.
- Kept future-item percentage previews in the Database view separate from current filtered upgrade recommendations.

## 1.2.0.7 — 2026-11-13

- Added percent upgrade and downgrade ratings throughout the database item view, including future-level items and class-usable but untrained weapons.
- Added percent ratings for every scorable item instead of hiding the value because of the item's required level.
- Corrected Forever class weapon eligibility so class-usable weapons are not incorrectly marked as unusable.
- Removed retired quest tooltip lines, wishlist controls, custom set controls, and simulator wording from the active interface.
- Kept database navigation, item details, mob details, places, and main-view navigation working after the UI cleanup.
- Added the latest Forever-specific quest and data corrections, including City of Dalaran quest giver details.
