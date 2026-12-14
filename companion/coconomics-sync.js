#!/usr/bin/env node
// Coconomics Sync: brings Raid-Helper events and sign-ups from your Discord into Coconomics.
//
// WoW addons can't go online, so this small program runs on your PC next to the game. Every
// couple of minutes it asks Raid-Helper for your server's upcoming events, then writes them to
//   <AddOns>/Coconomics/Sync/RaidHelper.lua
// Coconomics reads that file whenever you log in or /reload, and an officer's client turns each
// event into a raid night with everyone's sign-up.
//
// Needs Node.js 18 or newer. No packages to install.
//   node coconomics-sync.js            keep syncing (Ctrl+C to stop)
//   node coconomics-sync.js --once     sync once and exit
//   node coconomics-sync.js --test     check the settings and the Raid-Helper key, write nothing

'use strict';
const fs = require('fs');
const path = require('path');

const API = 'https://raid-helper.xyz/api/v4';
const HERE = __dirname;
const CONFIG_FILE = path.join(HERE, 'config.json');

function log(...a) { console.log(new Date().toLocaleTimeString(), ...a); }
function fail(msg) { console.error('\n  ' + msg + '\n'); process.exit(1); }

// ---------------------------------------------------------------- settings
function loadConfig() {
  if (!fs.existsSync(CONFIG_FILE)) {
    fail('No config.json yet. Copy config.example.json to config.json and fill it in (see README.md).');
  }
  let c;
  try { c = JSON.parse(fs.readFileSync(CONFIG_FILE, 'utf8')); }
  catch (e) { fail('config.json is not valid JSON: ' + e.message); }
  const rh = c.raidHelper || {};
  const key = process.env.RAIDHELPER_API_KEY || rh.apiKey;
  if (!rh.serverId || /^\D/.test(String(rh.serverId))) fail('config.json: raidHelper.serverId must be your Discord server ID (a long number).');
  if (!key || key.startsWith('PASTE')) fail('config.json: raidHelper.apiKey is empty. In your Discord, type /apikey to the Raid-Helper bot and paste the key.');
  const addons = c.addonsFolder;
  if (!addons) fail('config.json: addonsFolder is empty.');
  const coco = path.join(addons, 'Coconomics');
  if (!fs.existsSync(path.join(coco, 'Coconomics.toc'))) fail(`config.json: no Coconomics in ${addons}. Point addonsFolder at your Interface\\AddOns folder.`);
  return {
    serverId: String(rh.serverId),
    apiKey: key,
    channels: Array.isArray(rh.channels) ? rh.channels.map(String) : [],
    daysAhead: Number(c.daysAhead) || 14,
    every: Math.max(60, Number(c.everySeconds) || 120),
    names: c.names || {},
    out: path.join(coco, 'Sync', 'RaidHelper.lua'),
  };
}

// ---------------------------------------------------------------- Raid-Helper
async function get(url, headers = {}) {
  let res;
  try { res = await fetch(url, { headers, signal: AbortSignal.timeout(20000) }); }
  catch (e) { throw new Error('Raid-Helper could not be reached (' + (e.name === 'TimeoutError' ? 'timed out' : e.message) + ')'); }
  const text = await res.text();
  if (res.status === 401 || res.status === 403) throw new Error('Raid-Helper refused the API key. Run /apikey in your Discord server (not in a DM) and copy the key again.');
  if (res.status === 404) throw new Error('Raid-Helper doesn\'t know that server. Check raidHelper.serverId, and that /apikey came from the same server.');
  if (!res.ok) throw new Error(`Raid-Helper returned HTTP ${res.status}: ${text.slice(0, 200)}`);
  try { return JSON.parse(text); } catch { throw new Error('Raid-Helper sent something that isn\'t JSON'); }
}

async function listEvents(cfg) {
  const now = Math.floor(Date.now() / 1000);
  const out = [];
  for (let page = 1; page <= 10; page++) {
    const body = await get(`${API}/servers/${cfg.serverId}/events`, {
      Authorization: cfg.apiKey,
      IncludeSignUps: 'true',
      StartTimeFilter: String(now - 12 * 3600),
      EndTimeFilter: String(now + cfg.daysAhead * 86400),
      Page: String(page),
    });
    const posted = Array.isArray(body) ? body : (body.postedEvents || body.events || []);
    out.push(...posted);
    if (page >= Number(body.pages || 1)) break;
  }
  return out;
}

// ---------------------------------------------------------------- mapping
// Raid-Helper puts the attendance answers where the class would go
const STATUS_CLASSES = { absence: 'absent', absent: 'absent', late: 'late', tentative: 'tentative', bench: 'bench' };
const CLASSES = ['warrior', 'paladin', 'hunter', 'rogue', 'priest', 'shaman', 'mage', 'warlock', 'druid', 'deathknight'];

function roleOf(s) {
  const r = `${s.roleName || ''} ${s.specName || ''}`.toLowerCase();
  if (/tank|protection|guardian|blood/.test(r)) return 'tank';
  if (/heal|holy|restoration|discipline/.test(r)) return 'healer';
  return 'dps';
}
function classOf(s) {
  const c = String(s.className || '').toLowerCase().replace(/[^a-z]/g, '');
  return CLASSES.includes(c) ? c.toUpperCase() : null;
}
function statusOf(s) {
  const c = String(s.className || '').toLowerCase().trim();
  if (STATUS_CLASSES[c]) return STATUS_CLASSES[c];
  if (String(s.status || '').toLowerCase() === 'queued') return 'bench';
  return 'coming';
}

function lua(v) {
  if (v === null || v === undefined) return 'nil';
  if (typeof v === 'number') return Number.isFinite(v) ? String(Math.floor(v)) : 'nil';
  if (typeof v === 'boolean') return v ? 'true' : 'false';
  // a Lua string with nothing that could end it early or break the file
  return '"' + String(v).replace(/[\\"]/g, '\\$&').replace(/[\r\n\t\0]/g, ' ').replace(/[\x00-\x1f]/g, '').slice(0, 120) + '"';
}

function toLua(cfg, events) {
  const now = Math.floor(Date.now() / 1000);
  const lines = [
    '-- Written by Coconomics Sync from Raid-Helper. Don\'t edit: it\'s replaced every sync.',
    `CoconomicsRaidHelper = { at = ${now}, server = ${lua(cfg.serverId)}, events = {`,
  ];
  let people = 0;
  for (const e of events) {
    const start = Number(e.startTime);
    if (!e.id || !Number.isFinite(start)) continue;
    if (cfg.channels.length && !cfg.channels.includes(String(e.channelId))) continue;
    lines.push(`  { id = ${lua(String(e.id))}, title = ${lua(e.title || 'Raid')}, t = ${lua(start)}, signups = {`);
    const seen = new Set();
    for (const s of e.signUps || []) {
      const discord = String(s.name || '').trim();
      if (!discord) continue;
      // the Discord name, or the character it's mapped to in config.json
      const name = String(cfg.names[discord] || cfg.names[discord.toLowerCase()] || discord).trim();
      if (seen.has(name.toLowerCase())) continue;
      seen.add(name.toLowerCase());
      const at = Number(s.entryTime || s.timestamp || 0);
      lines.push(`    { n = ${lua(name)}, s = ${lua(statusOf(s))}, r = ${lua(roleOf(s))}, c = ${lua(classOf(s))}, at = ${lua(at || null)} },`);
      people++;
    }
    lines.push('  } },');
  }
  lines.push('} }', '');
  return { text: lines.join('\n'), people };
}

// ---------------------------------------------------------------- run
let lastText = null;
async function syncOnce(cfg, { dryRun = false } = {}) {
  const events = await listEvents(cfg);
  const { text, people } = toLua(cfg, events);
  const kept = (text.match(/^  \{ id =/gm) || []).length;
  if (dryRun) { log(`OK: Raid-Helper answered with ${kept} upcoming event(s) and ${people} sign-up(s). Nothing written (--test).`); return; }
  if (text.replace(/at = \d+/, '') === (lastText || '').replace(/at = \d+/, '')) { log(`No changes (${kept} event(s), ${people} sign-up(s)).`); return; }
  fs.mkdirSync(path.dirname(cfg.out), { recursive: true });
  const tmp = cfg.out + '.tmp';
  fs.writeFileSync(tmp, text, 'utf8');
  fs.renameSync(tmp, cfg.out);
  lastText = text;
  log(`Synced ${kept} event(s), ${people} sign-up(s). /reload in game to see them.`);
}

(async () => {
  const cfg = loadConfig();
  const args = process.argv.slice(2);
  if (args.includes('--test')) { await syncOnce(cfg, { dryRun: true }).catch((e) => fail(e.message)); return; }
  if (args.includes('--once')) { await syncOnce(cfg).catch((e) => fail(e.message)); return; }
  log(`Coconomics Sync: Raid-Helper server ${cfg.serverId}, every ${cfg.every} s. Ctrl+C to stop.`);
  const tick = () => syncOnce(cfg).catch((e) => log('Sync failed: ' + e.message));
  await tick();
  setInterval(tick, cfg.every * 1000);
})();
