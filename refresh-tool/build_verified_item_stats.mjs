// Rebuild the missing-stat layer from a pinned WoW: Forever item snapshot.
// First run export_item_coverage.lua against the active addon, excluding this
// generated layer. Existing client stats and acquisition rules remain in charge.
import fs from 'node:fs';
import crypto from 'node:crypto';
import path from 'node:path';

const args = Object.fromEntries(process.argv.slice(2).reduce((pairs, arg, i, all) => {
  if (arg.startsWith('--')) pairs.push([arg.slice(2), all[i + 1]]);
  return pairs;
}, []));
for (const key of ['snapshot', 'coverage', 'addon']) {
  if (!args[key] || args[key].startsWith('--')) throw Error('Missing --' + key);
}
const sha = crypto.createHash('sha256').update(fs.readFileSync(args.snapshot)).digest('hex');
const expected = 'd13fcf499b2c9b33bb7910624dc2b025bc403023130954d594e4e43ac97100a9';
if (sha !== expected) throw Error('Snapshot hash changed; review the Forever source before updating the pin.');
const items = JSON.parse(fs.readFileSync(args.snapshot, 'utf8')).items;
const coverage = fs.readFileSync(args.coverage, 'utf8').replace(/^\uFEFF/, '').split(/\r?\n/)
  .filter(Boolean).map(line => line.split('\t'));
const full = new Set(coverage.filter(r => r[0] === 'item' && r[2] === 'full').map(r => +r[1]));
const sources = new Set(coverage.filter(r => r[0] === 'source').map(r => +r[1]));
const classes = new Set(coverage.filter(r => r[0] === 'class').map(r => +r[1]));
const raidGaps = [...new Set(coverage.filter(r => r[0] === 'raidgap').map(r => +r[1]))].sort((a,b) => a-b);
const statNames = ['Strength','Agility','Stamina','Intellect','Healing','SpellDamage',
  'ArcanePower','FirePower','FrostPower','HolyPower','NaturePower','ShadowPower',
  'SpellPenetration','Spirit','AttackPower','RangedAttackPower','FeralAttackPower',
  'HitRating','CritRating','HasteRating','ArmorPenetration','ExpertiseRating','Defense',
  'BlockRating','BlockValue','DodgeRating','ParryRating','Armor','Armor','Health','Mana',
  'MP5','ArcaneResistance','FireResistance','FrostResistance','NatureResistance','ShadowResistance',
  null,'Armor','HP5'];
const locs = {1:'HEAD',2:'NECK',3:'SHOULDER',4:'CLOAK',5:'CHEST',6:'WRIST',7:'HAND',
  8:'WAIST',9:'LEGS',10:'FEET',11:'FINGER',12:'TRINKET'};
function gear(x) {
  if (locs[x.type]) {
    if ([1,3,5,6,7,8,9,10].includes(x.type)) {
      if (![1,2,3,4].includes(x.armorType)) return null;
      return ['INVTYPE_' + locs[x.type], 4, x.armorType];
    }
    return ['INVTYPE_' + locs[x.type], 4, x.type === 4 ? 1 : 0];
  }
  if (x.type === 13) {
    if (x.weaponType === 5) return ['INVTYPE_HOLDABLE',4,0];
    if (x.weaponType === 7) return ['INVTYPE_SHIELD',4,6];
    const sub = {1: x.handType === 4 ? 1 : 0, 2:15, 3:13,
      4: x.handType === 4 ? 5 : 4, 6:6, 8:10, 9: x.handType === 4 ? 8 : 7}[x.weaponType];
    const loc = {1:'WEAPONMAINHAND',2:'WEAPON',3:'WEAPONOFFHAND',4:'2HWEAPON'}[x.handType];
    return sub != null && loc ? ['INVTYPE_' + loc,2,sub] : null;
  }
  if (x.type === 14) {
    const sub = {1:2,2:18,3:3,4:16,5:19,6:8,7:7,8:9,9:10}[x.rangedWeaponType];
    if (sub == null) return null;
    if (x.rangedWeaponType >= 6) return ['INVTYPE_RELIC',4,sub];
    return ['INVTYPE_' + (x.rangedWeaponType === 4 ? 'THROWN' : x.rangedWeaponType === 1 ? 'RANGED' : 'RANGEDRIGHT'),2,sub];
  }
  return null;
}
const quote = s => '"' + String(s).replace(/\\/g,'\\\\').replace(/"/g,'\\"').replace(/\r/g,'\\r').replace(/\n/g,'\\n') + '"';
const records = [];
let noSource = 0, noStats = 0, unsupported = 0;
for (const x of items.sort((a,b) => a.id-b.id)) {
  if (full.has(x.id)) continue;
  if (!sources.has(x.id)) { noSource++; continue; }
  const g = gear(x), opt = x.scalingOptions?.['0'];
  if (!g || !opt || Object.keys(x.scalingOptions).length !== 1 || /[|\r\n]/.test(x.name)) { unsupported++; continue; }
  const stats = {};
  let valid = true;
  for (const [key,value] of Object.entries(opt.stats || {})) {
    if (!Number.isFinite(value) || !statNames[+key]) { valid = false; break; }
    if (value) stats[statNames[+key]] = (stats[statNames[+key]] || 0) + value;
  }
  if (!valid) { unsupported++; continue; }
  if (stats.Healing && stats.Healing === stats.SpellDamage) {
    stats.SpellPowerAll = stats.Healing; delete stats.Healing; delete stats.SpellDamage;
  }
  if (opt.hp5 && stats.HP5 == null) stats.HP5 = opt.hp5;
  let weapon;
  if (opt.weaponDamageMin && opt.weaponDamageMax && x.weaponSpeed) {
    if (!Number.isInteger(opt.weaponDamageMin) || !Number.isInteger(opt.weaponDamageMax)) { unsupported++; continue; }
    const average = (opt.weaponDamageMin + opt.weaponDamageMax) / 2;
    stats.WeaponSpeed = x.weaponSpeed; stats.WeaponHitDamage = average;
    stats.DPS = +((average / x.weaponSpeed).toFixed(4));
    weapon = [opt.weaponDamageMin,opt.weaponDamageMax,x.weaponSpeed.toFixed(2)].join('|');
  }
  if (!Object.keys(stats).length || !Object.values(stats).some(Boolean)) { noStats++; continue; }
  const statText = Object.entries(stats).sort(([a],[b]) => a.localeCompare(b,'en'))
    .map(([k,v]) => k + '=' + v).join(',');
  const record = [x.name,x.quality,opt.ilvl || 0,x.reqLvl || 0,x.bindType || 0,x.setId || 0,statText].join('|');
  const mask = (x.classAllowlist || []).reduce((n,id) => n + 2 ** (id-1),0);
  records.push({id:x.id,name:x.name,loc:g[0],classID:g[1],subclassID:g[2],icon:x.icon,record,weapon,mask});
}
const nl = '\r\n';
const lines = [
  '-- Generated by build_verified_item_stats.mjs. Reviewed Forever-only stat fallback.',
  '-- wowsims/forever 123a7bdcd8990d1a6efb1190a5f0d0cbaf906f7d; db.json SHA256 ' + sha,
  '-- Only existing Lootified acquisition sources are included. Client and collected data take precedence.',
  'local _, LJ = ...', 'LJ.Data = LJ.Data or {}', 'local info = {}', 'LJ.Data.VerifiedItemInfo = info',
  'local items = LJ.Data.ItemStats.items', 'local weapons = LJ.Data.ItemStats.weapons',
  'local classes = LJ.Data.ItemClasses',
  'local function add(id, loc, classID, subclassID, icon, record, weapon, mask)',
  '    info[id] = { equipLoc = loc, classID = classID, subclassID = subclassID, icon = icon, name = record:match("^([^|]+)") }',
  '    local prior = items[id]',
  '    local prefix, stats = prior and prior:match("^(.*|)([^|]*)$")',
  '    if not prior or stats == "" or stats == "-" then',
  '        items[id] = prefix and (prefix .. record:match("([^|]*)$")) or record',
  '        if weapon and not weapons[id] then weapons[id] = weapon end',
  '    end',
  '    if mask and mask > 0 and not classes[id] then classes[id] = mask end',
  'end',
];
// Lua only returns multiple values from a direct function call, not through 'and'.
lines[lines.indexOf('    local prefix, stats = prior and prior:match("^(.*|)([^|]*)$")')] =
  '    local prefix, stats\n    if prior then prefix, stats = prior:match("^(.*|)([^|]*)$") end';
for (const r of records) {
  const icon = r.icon && /^[a-z0-9_]+$/i.test(r.icon) ? quote('Interface\\Icons\\' + r.icon) : 'nil';
  lines.push('add(' + [r.id,quote(r.loc),r.classID,r.subclassID,icon,quote(r.record),
    r.weapon ? quote(r.weapon) : 'nil',r.mask].join(', ') + ')');
}
// The Forever tooltip exposes the equip slot for these already-statted items.
// Most other catalog records without item types are recipes whose tooltip
// describes the crafted product, so they must not be treated as equipment.
const typeOnly = [
  [2165,'INVTYPE_CLOAK',1,"Old Blanchy's Blanket"], [2173,'INVTYPE_WAIST',2,'Old Leather Belt'],
  [13315,'INVTYPE_HOLDABLE',0,'Testament of Hope'], [280505,'INVTYPE_CHEST',2,'Old Leather Jacket'],
];
for (const [id,loc,sub] of typeOnly) {
  if (!full.has(id) || !sources.has(id)) throw Error('Review item type for ' + id);
  lines.push('info[' + id + '] = { equipLoc = ' + quote(loc) +
    ', classID = 4, subclassID = ' + sub + ', name = items[' + id + ']:match("^([^|]+)") }');
}
// These items have only recorded raid drops and no recorded alternative route.
// The existing dependency index already covers the other known raid-only drops.
lines.push('LJ.Data.VerifiedRaidGatedItems = {');
for (const id of raidGaps) lines.push('    [' + id + '] = true,');
lines.push('}');
fs.writeFileSync(path.join(args.addon,'Data','VerifiedItemInfo.lua'), lines.join(nl) + nl);
if (args.locales === 'true') {
  for (const lang of ['enUS','deDE','esES','esMX','frFR','koKR','ptBR','ruRU','zhCN','zhTW']) {
    const file = path.join(args.addon,'Data','Locale_' + lang + '.lua');
    let text = fs.readFileSync(file,'utf8');
    const newline = text.includes('\r\n') ? '\r\n' : '\n';
    // Item tables are followed by the instance table, including the one-line English table.
    const match = text.match(/^        item = \{([\s\S]*?)^        instance = /m);
    let start, end, body;
    if (match) { start = match.index; end = start + match[0].length - '        instance = '.length; body = match[1]; }
    else throw Error('Cannot locate item table in ' + lang);
    const existing = new Set([...body.matchAll(/\[(\d+)\]\s*=/g)].map(m => +m[1]));
    const extra = [...records, ...typeOnly.map(([id, , , name]) => ({id, name}))]
      .filter(r => !existing.has(r.id));
    if (extra.some(r => !r.name)) throw Error('Missing localized item name in ' + lang);
    if (!extra.length) continue;
    const firstClose = body.lastIndexOf('}');
    if (firstClose < 0) throw Error('Unclosed item table in ' + lang);
    let head = body.slice(0, firstClose).trimEnd();
    if (!head.includes('\n')) head = head.trimEnd() + (head.trim() && !head.trimEnd().endsWith(',') ? ',' : '');
    head += newline;
    const additions = extra.map(r => '            [' + r.id + '] = ' + quote(r.name) + ',' +
      (lang === 'enUS' ? '' : ' -- language-review')).join(newline);
    const replacement = '        item = {' + head + additions + newline + '        },' + newline;
    text = text.slice(0,start) + replacement + text.slice(end);
    fs.writeFileSync(file,text);
  }
}
console.log(JSON.stringify({records:records.length, raidGaps:raidGaps.length, noSource, noStats, unsupported,
  restoredBlank:records.filter(r=>coverage.some(c=>c[0]==='item' && +c[1]===r.id)).length,
  restricted:records.filter(r=>r.mask && !classes.has(r.id)).length},null,2));
