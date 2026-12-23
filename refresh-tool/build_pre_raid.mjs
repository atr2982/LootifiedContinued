// Generate acquisition routes for Lootified from the full ForeverDB release.
import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';
const snapshotDir = process.env.LOOTIFIED_REFRESH_DIR || 'C:/Users/Aaron/Documents/LootifiedContinuedRefreshTool';
const root = process.argv[2] || 'C:/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns/LootifiedContinued';
const db = JSON.parse(zlib.gunzipSync(fs.readFileSync(path.join(snapshotDir, 'pre-raid-foreverdb-release.json.gz'))));
if (db.meta?.schema !== 1) throw Error('Unsupported ForeverDB acquisition schema');
// The same acquisition graph can also identify sources that have not opened.
// Keep this separate from the optional filter, which excludes *all* raids.
const releaseOnly = process.argv.includes('--unreleased');
const pages = JSON.parse(fs.readFileSync(path.join(snapshotDir, 'pre-raid-sources.json')));
const npcPages = JSON.parse(fs.readFileSync(path.join(snapshotDir, 'pre-raid-npcs.json')));
const OPEN = 1, RAID = 2, UNKNOWN = 0;
const routes = new Map(), crafts = new Map(), quests = new Map(), groups = new Map(), world = new Map();
const raidNpcs = new Set([6109,12397,14887,14888,14889,14890,231494,14435]);
const localNpcs = new Map(), localItems = new Map();
const raidName = /^(?:the )?(?:molten core|blackwing lair|onyxia.s lair|zul.?gurub|(?:ruins|temple) of ahn.?qiraj|ahn.?qiraj temple|naxxramas|hyjal summit|(?:the )?barrow deeps|crystal vale|scarlet enclave)$/i;
const closedRaidName = /^(?:molten core|blackwing lair|zul.?gurub|(?:ruins|temple) of ahn.?qiraj|ahn.?qiraj temple|naxxramas|(?:the )?crystal vale|scarlet enclave)$/i;
const worldBossName = /^(?:Azuregos|Lord Kazzak|Emeriss|Lethon|Taerar|Ysondre)$/i;
const raidAreas = new Set(Object.entries(db.dng).filter(([,v]) =>
    (releaseOnly ? closedRaidName : raidName).test(v[0])).map(([id]) => +id));
const raidInstanceIds = new Set([...raidAreas]);
const dungeonInstanceIds = new Set();
const dungeonNames = new Set();
const instanceNames = new Set(Object.values(db.dng).map(d => d[0]));
const outdoorMaps = new Set(Object.entries(db.umap).filter(([,r]) => r[2] === 3 &&
    !raidName.test(r[0]) && !instanceNames.has(r[0])).map(([id]) => +id));
if (releaseOnly) {
    // Wowhead's Forever NPC pages place these Majordomo adds in Molten Core.
    // Their NPC pages have no dungeon ID in the ForeverDB snapshot.
    for (const id of [11661,11663,11664]) raidNpcs.add(id);
    for (const [id, data] of Object.entries(db.dng))
        if (raidName.test(data[0]) && !raidAreas.has(+id)) dungeonInstanceIds.add(+id);
    // Forever has multiple NPC IDs for some world bosses.
    for (const [id, npc] of Object.entries(db.npc))
        if (worldBossName.test(npc[0])) raidNpcs.add(+id);
}
const nums = s => [...String(s || '').matchAll(/\d+/g)].map(m => +m[0]);
function add(map,id,route) {
    if (!id) return;
    const a = map.get(id) || [];
    if (!a.some(r => r.join(',') === route.join(','))) a.push(route);
    map.set(id,a);
}
function npcMark(id,gate) {
    if (!id) return;
    if (gate === RAID) raidNpcs.add(id);
    else if (!localNpcs.has(id)) localNpcs.set(id,gate);
}
// The installed instance catalogue includes custom Forever raids and dungeons.
const instances = fs.readFileSync(path.join(root,'Data/Instances.lua'),'utf8');
for (const block of instances.split(/(?=    \{\r?\n        key = ")/).slice(1)) {
    const isRaid = /kind = "raid"/.test(block);
    const name = /\bname = "([^"]+)"/.exec(block)?.[1];
    const gate = isRaid && (!releaseOnly || closedRaidName.test(name || '')) ? RAID : OPEN;
    if (gate === OPEN && name) dungeonNames.add(name.toLowerCase());
    const ids = /\binstanceIDs = \{([^}]*)\}/.exec(block);
    if (ids) for (const id of nums(ids[1])) (gate === RAID ? raidInstanceIds : dungeonInstanceIds).add(id);
    for (const m of block.matchAll(/npc(?:IDs)? = (?:\{([^}]*)\}|(\d+))/g))
        for (const id of nums(m[1] || m[2])) npcMark(id,gate);
    for (const m of block.matchAll(/trash = \{([^}]*)\}/g))
        for (const id of nums(m[1])) add(localItems,id,[gate]);
    for (const m of block.matchAll(/\b(?:npc|npcIDs) = (\d+|\{[^}]*\})[^{}\r\n]*?(?:loot = \{([^}]*)\})/g))
        for (const id of nums(m[2])) add(localItems,id,[gate]);
}
for (const [id, data] of Object.entries(db.dng)) {
    if (!raidAreas.has(+id) && dungeonNames.has(data[0].toLowerCase())) dungeonInstanceIds.add(+id);
}
// Reviewed raid tables are independent of the older instance catalogue.
const raidItems = new Set();
const raidData = fs.readFileSync(path.join(root,'Data/ForeverRaidData.lua'),'utf8').split('local items =')[0];
for (const m of raidData.matchAll(/(?:\["[^"]+"\]|trash)\s*=\s*\{([\d,\s]*)\}/g))
    for (const id of nums(m[1])) {
        if (releaseOnly) add(localItems,id,[OPEN]);
        else raidItems.add(id);
    }
for (const [id,rs] of localItems) if (rs.some(r => r[0] === RAID)) raidItems.add(id);
let gate = UNKNOWN;
for (const line of legacyLoot().split('\n')) {
    const inst = /\{ id = (\d+), name = "([^"]+)", kind = "(raid|dungeon)"/.exec(line);
    if (inst) {
        gate = inst[3] === 'raid' && (!releaseOnly || closedRaidName.test(inst[2])) ? RAID : OPEN;
        (gate === RAID ? raidInstanceIds : dungeonInstanceIds).add(+inst[1]);
    }
    const npc = /\{ npc = (\d+), name = /.exec(line);
    if (npc && gate) npcMark(+npc[1],gate);
    const loot = /\bloot = "([^"]*)"/.exec(line);
    if (loot && gate) for (const row of loot[1].split(';')) {
        const [rawId,,source] = row.split(':');
        const id = +rawId;
        // The source marker distinguishes Forever observations from legacy
        // loot. Legacy rows cannot prove a non-raid acquisition route.
        if (id && (gate === RAID || source === 'f')) add(localItems,id,[gate]);
        if (id && gate === RAID) raidItems.add(id);
    }
}
function legacyLoot() {
    return fs.readFileSync(path.join(snapshotDir,'pre-raid-legacy-loot.lua'),'utf8');
}
function location(key) {
    if (!key) return UNKNOWN;
    const type = key[0], id = +key.slice(1);
    if (key === 'o164869') return OPEN; // Spectral Chalice, Blackrock Depths.
    if (key === 'c9023') return OPEN; // Marshal Windsor, Blackrock Depths.
    if (type === 'c' && raidNpcs.has(id)) return RAID;
    const recordedInstance = type === 'c' ? npcPages[id]?.dungeon : 0;
    if (raidInstanceIds.has(recordedInstance)) return RAID;
    // Some ForeverDB NPC pages name the raid while their dungeon ID is zero.
    // Their map can be the surrounding outdoor zone, including for raid trash.
    if (releaseOnly && type === 'c') {
        const pageLocation = npcPages[id]?.text?.match(/ in (.+?) [.] /)?.[1]
            ?.replace(/&#x27;|&#39;/gi, "'").replace(/&amp;/g, '&');
        if (pageLocation && closedRaidName.test(pageLocation)) return RAID;
    }
    const inside = db.ind[key] || [];
    if (inside.some(a => raidAreas.has(+a))) return RAID;
    if (type === 'c' && localNpcs.has(id)) return localNpcs.get(id);
    if (inside.some(a => dungeonInstanceIds.has(+a))) return OPEN;
    if (recordedInstance && dungeonInstanceIds.has(recordedInstance) && npcPages[id]?.seen &&
        !/Not seen in WoW Forever/i.test(npcPages[id].text || '')) return OPEN;
    const positions = db.spz[key] || {};
    // A zone spawn is evidence of an outdoor route. Boss-ranked NPCs require
    // explicit instance/world-boss classification, even when outdoors.
    if (type === 'c' && db.npc[id]?.[4] === 3) return UNKNOWN;
    if (type === 'c' && db.rarenpc[id]?.lv?.[1] >= 63) return UNKNOWN;
    if (type === 'c' && db.npc[id]?.[3] >= 63 && [2,4].includes(db.npc[id]?.[4])) return UNKNOWN;
    for (const map of Object.keys(positions)) {
        if (outdoorMaps.has(+map)) return OPEN;
    }
    if (type === 'c' && !recordedInstance && npcPages[id]?.seen && outdoorMaps.has(+npcPages[id]?.map) &&
        !/Not seen in WoW Forever/i.test(npcPages[id].text || '')) {
        const name = db.umap[npcPages[id].map]?.[0];
        if (name && !raidName.test(name)) return OPEN;
    }
    return UNKNOWN;
}
const repRule = (id,standing) => {
    const name = db.rfac[id];
    if (releaseOnly && ['Guardians of Hyjal','The Watchers'].includes(name)) return OPEN;
    if (['Guardians of Hyjal','The Watchers','Zandalar Tribe','Brood of Nozdormu'].includes(name)) return RAID;
    if (name === 'Hydraxian Waterlords') return standing <= 6 ? OPEN : RAID;
    // Forever has non-raid sources to Friendly. Higher standings depend on
    // changing availability of Silithithus turn-ins; leave them unresolved.
    if (name === 'Cenarion Circle') return standing <= 5 ? OPEN : UNKNOWN;
    if (['Thorium Brotherhood','Argent Dawn','Timbermaw Hold'].includes(name)) return OPEN;
    return UNKNOWN;
};
const itemGates = new Map();
for (const [id,item] of Object.entries(db.item)) {
    if (item[12] > 0 && item[13] != null) itemGates.set(+id,repRule(item[12],item[13] + 1));
}
for (const [fac,standings] of Object.entries(db.repitem))
    for (const [standing,items] of Object.entries(standings))
        for (const id of items) itemGates.set(id,repRule(+fac,+standing + 1));
function gated(id,route) {
    const r = [...route], g = itemGates.get(id);
    if (g === RAID || (g === UNKNOWN && r[0] !== RAID)) r[0] = g;
    add(routes,id,r);
}
for (const [id,rs] of localItems) for (const r of rs) {
    // A legacy dungeon row alone cannot establish an alternative to a raid drop.
    // Recorded non-raid drops are added from the source-specific table below.
    if (releaseOnly || r[0] === RAID || !raidItems.has(id)) gated(id,r);
}
// Exclude vendor rows that ForeverDB also exposes as zero-rate drops.
for (const [id,rows] of Object.entries(db.drop)) for (const [npc] of rows) {
    if ((db.vend[id] || []).includes(npc)) continue;
    // Source tables can contain historical drops. Require a Forever recording
    // or an item page that explicitly marks this NPC's drop as seen in Forever.
    const seenOnPage = pages[id]?.sources?.some(s => /seen in WoW Forever/i.test(s.text || '')
        && s.links.some(([kind,source]) => kind === 'npc' && source === npc));
    if (location('c'+npc) !== RAID && !db.seen['c'+npc]?.[id] && !seenOnPage) continue;
    const g = location('c'+npc);
    gated(+id,[g]);
    if (g === OPEN && !db.ind['c'+npc] && !localNpcs.has(npc)) add(world,+id,[npc]);
}
for (const [id,rows] of Object.entries(db.odrop)) for (const [obj] of rows) {
    const node = db.gnode[obj];
    if (raidItems.has(+id) && !db.seen['o'+obj]?.[id]) continue;
    const g = node && Object.keys(node.z || {}).some(m => outdoorMaps.has(+m))
        ? OPEN : location('o'+obj);
    gated(+id,[g]);
}
for (const [obj,node] of Object.entries({...db.gnode,...db.treasure})) {
    const g = Object.keys(node.z || {}).some(m => outdoorMaps.has(+m)) ? OPEN : location('o'+obj);
    for (const id of node.i || []) {
        if (!raidItems.has(id) || db.seen['o'+obj]?.[id]) gated(id,[g]);
    }
}
for (const [id,rows] of Object.entries(db.skin)) for (const [npc] of rows) {
    if (!raidItems.has(+id) || db.seen['c'+npc]?.[id]) gated(+id,[location('c'+npc)]);
}
for (const [id,rows] of Object.entries(db.idrop))
    for (const [container] of rows) if (container !== +id &&
        (!raidItems.has(+id) || db.seen['i'+container]?.[id])) gated(+id,[OPEN,container]);
for (const [id,npcs] of Object.entries(db.vend)) {
    const row = pages[id];
    for (const npc of npcs) {
        const v = row?.vendors?.find(v => /seen in WoW Forever/i.test(v.text || '')
            && v.links.some(x => x[0] === 'npc' && x[1] === npc));
        const cost = v ? v.links.filter(x => x[0] === 'item').map(x => x[1]) : [];
        // Vendor prices alone do not rule out an additional currency. Use
        // reviewed vendor rows or an observed positive coin price.
        const price = db.vp[npc]?.[id];
        let g = v ? location('c'+npc) : price?.[0] > 0 && price[3] == null ? location('c'+npc) : UNKNOWN;
        if (npc === 264797) g = releaseOnly ? OPEN : RAID;
        if (v) {
            const priceText = (v.text.split(':').pop() || '').replace(/\s*\(seen in WoW Forever\)\s*$/,'').trim();
            const coin = /^(?:\d+[gsc]\s*)+$/i.test(priceText);
            if (!coin && !cost.length) {
                if (/^\d[\d,]*\s*×?\s*Tarnished Undermine Real$/i.test(priceText)) cost.push(226404);
                else g = UNKNOWN;
            }
            if (cost.length && priceText.split(/\s+\+\s+/).length > cost.length + (coin ? 1 : 0) + 1)
                g = UNKNOWN;
        }
        if (g !== UNKNOWN) gated(+id,[g,...cost]);
    }
}
// A recipe can be learned through a pattern or a trainer. Each is an
// alternative; every reagent is mandatory within that recipe.
for (const [spell,r] of Object.entries(db.recipe)) {
    if (!r.m) continue;
    const deps = Object.keys(r.re || {}).map(Number);
    const patterns = (r.i || []).filter(Boolean);
    for (const p of patterns) add(crafts,r.m,[OPEN,p,...deps]);
    for (const n of r.t || []) add(crafts,r.m,[location('c'+n),...deps]);
    if (!patterns.length && !(r.t || []).length) add(crafts,r.m,[UNKNOWN,...deps]);
}
// Some profession unlocks are quests rather than trainer-taught recipes.
if (crafts.has(11371)) crafts.set(11371,crafts.get(11371).map(r => [OPEN,-4083,...r.slice(1)]));
// The item is created by combining the Eye with the crafted hammer.
// Forever's recipe table does not represent this item-use transformation.
if (releaseOnly) add(crafts,17182,[OPEN,17204,17193]);
// These weapons are formed from quest items, rather than a profession recipe.
// Both the priest's Eye of Divinity and the hunter's Ancient Leaf come from MC.
for (const id of [18608,18609]) add(crafts,id,[OPEN,18646,18659]);
for (const id of [18713,18715]) add(crafts,id,[OPEN,18703,18707,18724]);
// Aisarra's patterns require Guardians of Hyjal progression and specialization.
// The essence comes from raid drops. Those raids are live, so the material and
// reputation are available when building the release index.
routes.set(274030,[[releaseOnly ? OPEN : RAID]]);
for (const id of (releaseOnly ? [17010,17011,17012,17203,18562,19002,19003,18703,18646] :
    [17010,17011,17012,17203,18562,15410,19002,19003,18422,18703,18646]))
    routes.set(id,[[RAID]]);
// Dark Iron Deposit is present outside raids; Blood of the Mountain is mined
// from it. This is also the Thorium Brotherhood non-raid reputation route.
for (const id of [11370,11382]) routes.set(id,[[OPEN]]);
// A Forever guide reports rare plans from Stratholme and Blackrock Spire trash.
routes.set(12717,[[OPEN]]);
// Disenchant results depend on the source item. Do not assume a raid item's
// generic disenchant table proves a non-raid source for custom materials.
for (const [id,lootId] of Object.entries(db.idis)) {
    const observed = db.dis[id];
    const results = observed ? observed.r : db.dloot[lootId];
    for (const r of results || []) if (r[0] !== +id && +r[0] !== 274030)
        gated(+r[0],[OPEN,+id]);
}
// Item-started quests must acquire the starter. quest sourceItem is often
// supplied on acceptance and must not be counted as an independent drop.
const starters = new Map();
for (const [item,q] of Object.entries(db.start)) {
    const a = starters.get(q) || []; a.push(+item); starters.set(q,a);
}
// The final Quel'Serrar quest requires Onyxia's breath and corpse even
// though its quest giver and turn-in are in Dire Maul.
const knownRaidQuests = new Set(releaseOnly ? [7622,7632,7633,7634,7635,7636,7781,7782,7783,7784] :
    [7490,7491,7509,7622,7632,7633,7634,7635,7636,7781,7782,7783,7784,93314,99600,99602,96265,96266,97267]);
const provided = new Map([[4183,11366],[4184,11367],[4186,11368],[6501,16662]]);
function sourceGate(s) {
    if (s?.[0] === 'c' || s?.[0] === 'o') return location(s);
    return UNKNOWN;
}
for (const [key,q] of Object.entries(db.qx)) {
    const id = +key;
    const pre = [];
    // qx[2] is preQuestSingle (any). Questie ignores preQuestGroup
    // when preQuestSingle is present. A group requires each entry;
    // positive entries may be satisfied by an exclusive sibling.
    if (q[2]?.length) pre.push(q[2].map(x => -Math.abs(x)));
    else for (const p of q[3] || []) {
        const alternatives = [Math.abs(p)];
        if (p > 0) for (const x of db.qx[p]?.[4] || []) if (x > 0) alternatives.push(x);
        pre.push([...new Set(alternatives)].map(x => -x));
    }
    groups.set(id,pre);
    let g = knownRaidQuests.has(id) ? RAID : UNKNOWN;
    const givers = db.qg[id] || [], enders = db.qe[id] || [];
    if (g !== RAID) {
        const startItems = starters.get(id) || [];
        if (startItems.length) g = OPEN;
        else if (givers.length) g = Math.min(...givers.map(sourceGate).filter(x => x > 0)) || UNKNOWN;
        if (!Number.isFinite(g)) g = UNKNOWN;
        // Aisarra's profession quests require Guardians of Hyjal progress.
        if (givers.includes('c264797') && !releaseOnly) g = RAID;
        // A turn-in in a raid is a mandatory gate.
        if (enders.length && enders.every(s => sourceGate(s) === RAID)) g = RAID;
    }
    const deps = [];
    for (const item of [...(q[9] || []), ...(q[20] || [])])
        if (item !== q[17] && item !== provided.get(id)) deps.push(item);
    for (const [type,ids] of [['c',q[7]],['o',q[8]]]) for (const target of ids || []) {
        const s = sourceGate(type+Math.abs(target));
        if (s === RAID) g = RAID;
        else if (s === UNKNOWN && g !== RAID) g = UNKNOWN;
    }
    for (const target of q[22] || []) {
        const s = sourceGate(target);
        if (s === RAID) g = RAID;
        else if (s === UNKNOWN && g !== RAID) g = UNKNOWN;
    }
    if (enders.length && g !== RAID) {
        const ends = enders.map(sourceGate);
        if (!ends.includes(OPEN)) g = ends.every(x => x === RAID) ? RAID : UNKNOWN;
    }
    if (q[18]?.length >= 2) {
        const [fac,points] = q[18];
        const standing = points >= 42000 ? 8 : points >= 21000 ? 7 : points >= 9000 ? 6 : points >= 3000 ? 5 : 4;
        const rg = repRule(fac,standing);
        if (rg === RAID || (rg === UNKNOWN && g !== RAID)) g = rg;
    }
    if (g !== RAID && (/[un]/.test(db.qflag[id] || '') || db.qgone[id] || db.nyi['q'+id] || db.qnoclient[id])) g = UNKNOWN;
    const required = [...new Set(deps)];
    // Multiple items can start the same quest. Any one is sufficient.
    const startItems = starters.get(id) || [];
    quests.set(id,startItems.length ? startItems.map(item => [g,item,...required]) : [[g,...required]]);
}
for (const id of knownRaidQuests) quests.set(id,[[RAID]]);
for (const [item,qids] of Object.entries(db.rew))
    for (const q of qids) gated(+item,[OPEN,-q]);
// A random world drop has an independent route only when the installed
// WorldDrops catalogue explicitly records a random world source.
const drops = fs.readFileSync(path.join(root,'Data/WorldDrops.lua'),'utf8');
for (const m of drops.matchAll(/^\s*\[(\d+)\] = "[^"\r\n]*?\|\d+\|\d+\|([^|"]*)(\|[^"]*)?"/gm)) {
    const id = +m[1];
    // For the release index, a recorded world-drop category and the installed
    // random-drop entry establish a separate route even when a raid also drops it.
    if (m[3] && db.world[id] && !itemGates.has(id) && (releaseOnly || !raidItems.has(id))) {
        add(world,id,[0]); gated(id,[OPEN]);
    }
}
// Restrict all routes to items known to be unimplemented in Forever.
for (const key of Object.keys(db.nyi || {})) if (/^i\d+$/.test(key)) {
    const id = +key.slice(1); routes.delete(id); crafts.delete(id); world.delete(id);
}
function luaMap(name,map) {
    const lines = ['LJ.Data.'+name+' = {'];
    for (const [id,a] of [...map].sort((a,b)=>a[0]-b[0]))
        lines.push('    ['+id+'] = {'+a.map(r=>'{'+r.join(',')+'}').join(',')+'},');
    lines.push('}'); return lines.join('\n');
}
// Resolve only proven raid requirements. Missing records, unknown routes and
// cycles remain visible. Every alternative must require a raid before an item
// or quest is excluded. A reputation requirement applies to every item route.
const excludedItems = new Set(), excludedQuests = new Set(), excludedCrafts = new Set();
function raidRequired(route) {
    return route[0] === RAID || route.slice(1).some(id =>
        id < 0 ? excludedQuests.has(-id) : excludedItems.has(id));
}
const allRaid = rs => releaseOnly
    ? rs.some(raidRequired) && !rs.some(r => r[0] === OPEN && !raidRequired(r))
    : rs.length > 0 && rs.every(raidRequired);
const itemRoutes = new Map();
for (const id of new Set([...raidItems, ...routes.keys(), ...crafts.keys()])) {
    const rs = [...(routes.get(id) || []), ...(crafts.get(id) || [])];
    if (raidItems.has(id)) rs.push([RAID]);
    itemRoutes.set(id,rs);
}
let changed = true;
while (changed) {
    changed = false;
    for (const [id,rs] of quests) {
        if (excludedQuests.has(id)) continue;
        if (allRaid(rs) || (groups.get(id) || []).some(group =>
            group.length && group.every(q => excludedQuests.has(Math.abs(q))))) {
            excludedQuests.add(id); changed = true;
        }
    }
    for (const [id,rs] of crafts) {
        if (excludedCrafts.has(id)) continue;
        if (itemGates.get(id) === RAID || allRaid(rs)) {
            excludedCrafts.add(id); changed = true;
        }
    }
    for (const [id,rs] of itemRoutes) {
        if (excludedItems.has(id)) continue;
        if (itemGates.get(id) === RAID || allRaid(rs)) {
            excludedItems.add(id); changed = true;
        }
    }
}
function flags(name, set) {
    return 'LJ.Data.'+name+' = {\n'+[...set].sort((a,b)=>a-b).map(id=>'    ['+id+'] = true,').join('\n')+'\n}';
}
// Keep only known raid sources out of the installed WorldDrops catalog.
const excludedWorld = new Map();
for (const m of drops.matchAll(/^\s*\[(\d+)\] = "[^"\r\n]*?\|\d+\|\d+\|([^|"]*)(\|[^"]*)?"/gm)) {
    const id = +m[1];
    const ids = [...m[2].matchAll(/(\d+):[\d.]+/g)].map(x => +x[1])
        .filter(n => location('c'+n) === RAID);
    if (ids.length) excludedWorld.set(id, [...new Set(ids)]);
}
function worldFlags(map) {
    return 'LJ.Data.PreRaidExcludedWorld = {\n'+[...map].sort((a,b)=>a[0]-b[0])
        .map(([id,ids])=>'    ['+id+'] = {'+ids.map(n=>'['+n+']=true').join(',')+'},').join('\n')+'\n}';
}
const prefix = releaseOnly ? 'Unavailable' : 'PreRaidExcluded';
const output = '-- Data: ForeverDB.net (https://foreverdb.net), GPL-3.0.\n' +
    '-- Generated by refresh-tool/build_pre_raid.mjs. See PRE_RAID_SOURCES.md.\n' +
    '-- Snapshot '+db.meta.build+' / '+db.meta.hash+'; schema '+db.meta.schema+'.\n' +
    'local _, LJ = ...\nLJ.Data = LJ.Data or {}\n' +
    [flags(prefix+'Items',excludedItems),flags(prefix+'Crafts',excludedCrafts),
     flags(prefix+'Quests',excludedQuests),worldFlags(excludedWorld).replace('PreRaidExcludedWorld',prefix+'World')].join('\n')+'\n';
fs.writeFileSync(path.join(root,releaseOnly ? 'Data/UnavailableSources.lua' : 'Data/PreRaidDependencies.lua'),output);
console.log({excludedItems:excludedItems.size,excludedCrafts:excludedCrafts.size,
    excludedQuests:excludedQuests.size,world:excludedWorld.size,build:db.meta.build,hash:db.meta.hash});
if (process.env.PRE_RAID_TRACE) for (const id of nums(process.env.PRE_RAID_TRACE)) {
    console.log(id, db.quest[id]?.[0], quests.get(id), groups.get(id), excludedQuests.has(id));
}
