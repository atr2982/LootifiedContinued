// Refresh the public acquisition snapshots used by build_pre_raid.mjs.
// The reviewed page caches remain in the refresh directory for separate review.
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import zlib from 'node:zlib';

const dir = process.env.LOOTIFIED_REFRESH_DIR || 'C:/Users/Aaron/Documents/LootifiedContinuedRefreshTool';
const get = async url => {
    const response = await fetch(url, { headers: { 'User-Agent': 'Lootified-Refresh' }, signal: AbortSignal.timeout(120000) });
    if (!response.ok) throw Error(`${url}: HTTP ${response.status}`);
    return response;
};
const hash = data => crypto.createHash('sha256').update(data).digest('hex');
const release = await (await get('https://api.github.com/repos/foreverfraddons/forever-db/releases/latest')).json();
const asset = release.assets.find(a => a.name === 'forever.json.gz');
if (!asset?.digest?.startsWith('sha256:')) throw Error('Release has no SHA-256 for forever.json.gz');
const data = Buffer.from(await (await get(asset.browser_download_url)).arrayBuffer());
if (hash(data) !== asset.digest.slice(7)) throw Error('ForeverDB release hash mismatch');
const meta = JSON.parse(zlib.gunzipSync(data)).meta;
if (meta?.schema !== 1) throw Error('Unsupported ForeverDB acquisition schema');
const manifest = (await (await get('https://foreverdb.net/downloads/addon-manifest.json')).json()).data;
const loot = manifest.files.find(f => f.path === 'Data/Loot.lua');
if (!loot?.sha256) throw Error('ForeverDB manifest has no loot table hash');
const lootData = Buffer.from(await (await get('https://foreverdb.net/' + loot.url)).arrayBuffer());
if (hash(lootData) !== loot.sha256) throw Error('ForeverDB loot hash mismatch');
const gear = manifest.files.find(f => f.path === 'Data/GearSources.lua');
if (!gear?.sha256) throw Error('ForeverDB manifest has no gear-source hash');
const gearData = Buffer.from(await (await get('https://foreverdb.net/' + gear.url)).arrayBuffer());
if (hash(gearData) !== gear.sha256) throw Error('ForeverDB gear-source hash mismatch');
fs.writeFileSync(path.join(dir, 'pre-raid-foreverdb-release.json.gz'), data);
fs.writeFileSync(path.join(dir, 'pre-raid-legacy-loot.lua'), lootData);
fs.writeFileSync(path.join(dir, 'pre-raid-gear-sources.lua'), gearData);
console.log({ build: meta.build, hash: meta.hash, releaseSha256: hash(data), lootSha256: hash(lootData), gearSha256: hash(gearData) });
console.log('Review the cached source and NPC evidence and reputation rules before rebuilding.');
