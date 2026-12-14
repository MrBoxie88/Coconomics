#!/usr/bin/env node
// Coconomics bot: a Discord bot on the officer's PC that keeps Raid-Helper (Discord) and
// Coconomics (in game) in step, both ways, and posts the night report.
//
// WoW addons can't go online, so this small program runs on your PC next to the game.
//  - Discord to game: it asks Raid-Helper for your server's upcoming events and sign-ups and
//    writes them to <AddOns>/Coconomics/Sync/RaidHelper.lua. Coconomics reads that file when you
//    log in or /reload, and an officer's client turns each event into a raid night.
//  - Game to Discord: raid nights you post, edit or delete in Coconomics are saved in WoW's
//    SavedVariables when you /reload or log out. This reads them and posts, edits or deletes
//    the Raid-Helper event to match.
//
//  - The bot watches your raid channels: when Raid-Helper posts, edits or deletes an event, it
//    syncs straight away. Without a bot token it still works, checking every couple of minutes.
//  - Night reports: Coconomics saves the report when an officer leaves the raid (or with
//    /coco report discord); the bot posts it to your reports channel, and updates it if it changes.
//
// Needs Node.js 18 or newer, and `npm install` once in this folder.
//   node coconomics-bot.js            run (Ctrl+C to stop)
//   node coconomics-bot.js --once     sync once and exit
//   node coconomics-bot.js --test     check the settings, the Raid-Helper key and the bot token

'use strict';
const fs = require('fs');
const path = require('path');

const API = 'https://raid-helper.xyz/api/v4';
const HERE = __dirname;
const CONFIG_FILE = path.join(HERE, 'config.json');
const STATE_FILE = path.join(HERE, 'state.json');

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
  // WTF sits next to Interface: <_forever_>\Interface\AddOns -> <_forever_>\WTF
  const wtf = c.wtfFolder || path.join(addons, '..', '..', 'WTF');
  const id = (v) => (v && /^\d{5,}$/.test(String(v).trim()) ? String(v).trim() : null);
  // a channel per raid size ("10", "20", "40"), and "other" for the rest
  const posts = {};
  for (const [k, v] of Object.entries(rh.postChannels || {})) if (id(v)) posts[String(k).toLowerCase()] = id(v);
  if (id(rh.postChannelId) && !posts.other) posts.other = id(rh.postChannelId);   // the old single setting
  return {
    serverId: String(rh.serverId),
    posts,
    leaderId: rh.leaderId && !String(rh.leaderId).startsWith('PASTE') ? String(rh.leaderId) : null,
    templateId: String(rh.templateId || 'wowforever'),
    wtf,
    apiKey: key,
    // events are read from these channels (the raid channels too); empty = every channel
    channels: Array.isArray(rh.channels) && rh.channels.length ? [...new Set([...rh.channels.map(String), ...Object.values(posts)])] : [],
    // which raid size each channel is for, so Discord events get the right size in game
    sizeOf: Object.fromEntries(Object.entries(posts).filter(([k]) => /^\d+$/.test(k)).map(([k, v]) => [v, Number(k)])),
    daysAhead: Number(c.daysAhead) || 14,
    every: Math.max(60, Number(c.everySeconds) || 120),
    names: c.names || {},
    botToken: process.env.DISCORD_BOT_TOKEN || (c.discord && c.discord.botToken && !String(c.discord.botToken).startsWith('PASTE') ? String(c.discord.botToken) : null),
    reportChannel: c.discord && /^\d{5,}$/.test(String(c.discord.reportChannelId || '')) ? String(c.discord.reportChannelId) : null,
    raidHelperBotId: String((c.discord && c.discord.raidHelperBotId) || '579155972115660803'),
    out: path.join(coco, 'Sync', 'RaidHelper.lua'),
  };
}

// ---------------------------------------------------------------- Raid-Helper
async function get(url, headers = {}, method = 'GET', body = undefined) {
  let res;
  try { res = await fetch(url, { method, headers, body, signal: AbortSignal.timeout(20000) }); }
  catch (e) { throw new Error('Raid-Helper could not be reached (' + (e.name === 'TimeoutError' ? 'timed out' : e.message) + ')'); }
  const text = await res.text();
  if (res.status === 401 || res.status === 403) throw new Error('Raid-Helper refused the API key. Run /apikey in your Discord server (not in a DM) and copy the key again.');
  if (res.status === 404) throw new Error('Raid-Helper doesn\'t know that server. Check raidHelper.serverId, and that /apikey came from the same server.');
  if (!res.ok) throw new Error(`Raid-Helper returned HTTP ${res.status}: ${text.slice(0, 200)}`);
  if (!text) return {};
  try { return JSON.parse(text); } catch { throw new Error('Raid-Helper sent something that isn\'t JSON'); }
}
function send(cfg, method, url, body) {
  return get(url, { Authorization: cfg.apiKey, 'Content-Type': 'application/json' }, method, body ? JSON.stringify(body) : undefined);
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

function toLua(cfg, events, state) {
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
    lines.push(`  { id = ${lua(String(e.id))}, title = ${lua(e.title || 'Raid')}, t = ${lua(start)}, sz = ${lua(cfg.sizeOf[String(e.channelId)] || null)}, signups = {`);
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
  lines.push('}, created = {');
  for (const [eid, rhid] of Object.entries(state.created)) lines.push(`  [${lua(eid)}] = ${lua(rhid)},`);
  lines.push('}, gone = {');
  for (const rhid of state.gone) lines.push(`  ${lua(rhid)},`);
  lines.push('} }', '');
  return { text: lines.join('\n'), people };
}

// ---------------------------------------------------------------- game to Discord
function loadState() {
  try {
    const s = JSON.parse(fs.readFileSync(STATE_FILE, 'utf8'));
    return { created: s.created || {}, seen: s.seen || {}, gone: s.gone || [], failed: s.failed || {}, reports: s.reports || {} };
  } catch { return { created: {}, seen: {}, gone: [], failed: {}, reports: {} }; }
}
function saveState(state) { fs.writeFileSync(STATE_FILE, JSON.stringify(state, null, 2)); }

// the newest Coconomics.lua under WTF\Account\<account>\SavedVariables
function savedVariablesFile(cfg) {
  const acc = path.join(cfg.wtf, 'Account');
  let best = null;
  let dirs = [];
  try { dirs = fs.readdirSync(acc); } catch { return null; }
  for (const d of dirs) {
    const f = path.join(acc, d, 'SavedVariables', 'Coconomics.lua');
    try {
      const st = fs.statSync(f);
      if (!best || st.mtimeMs > best.mtime) best = { file: f, mtime: st.mtimeMs };
    } catch { /* not this account */ }
  }
  return best;
}

// Coconomics saves its to-do list for Discord as one string: CoconomicsDB.rhOutbox
function readSavedString(file, key) {
  const text = fs.readFileSync(file, 'utf8');
  const m = text.match(new RegExp('\\["' + key + '"\\]\\s*=\\s*"((?:[^"\\\\]|\\\\[\\s\\S])*)"'));
  if (!m) return null;
  return m[1].replace(/\\(\d{1,3}|[\s\S])/g, (_, c) => {
    if (/^\d+$/.test(c)) return String.fromCharCode(Number(c));
    return { n: '\n', t: '\t', r: '\r', '\\': '\\', '"': '"', '\n': '\n' }[c] ?? c;
  });
}
function readOutbox(file) {
  const raw = readSavedString(file, 'rhOutbox');
  return raw ? raw.split('\n').filter(Boolean).map((l) => l.split('\t')) : [];
}
// night reports Coconomics saved: [{ id, t, text }]
function readReports(file) {
  const raw = readSavedString(file, 'reportOutbox');
  if (!raw) return [];
  const out = [];
  const re = /@@COCO_REPORT (\S+) (\d+)@@\n([\s\S]*?)(?=\n@@COCO_REPORT |$)/g;
  let m;
  while ((m = re.exec(raw))) out.push({ id: m[1], t: Number(m[2]), text: m[3] });
  return out;
}

async function pushChanges(cfg, state, events) {
  const sv = savedVariablesFile(cfg);
  if (!sv) return 0;
  const byId = new Map(events.map((e) => [String(e.id), e]));
  let done = 0;
  for (const row of readOutbox(sv.file)) {
    const [kind] = row;
    try {
      if (kind === 'N') {
        // a raid night posted in game: put it on Discord once
        const [, eid, t, size, title, roles] = row;
        if (state.created[eid] || state.failed[eid] >= 3) continue;
        const channel = cfg.posts[String(size)] || cfg.posts.other;
        if (!channel) { if (!state.failed['__noChannel' + size]) { log(`A ${size}-man raid night was posted in game, but config.json has no channel for ${size}-man raids (raidHelper.postChannels), so it can't go to Discord.`); state.failed['__noChannel' + size] = 1; } continue; }
        if (Number(t) < Date.now() / 1000) continue;
        const body = {
          templateId: cfg.templateId,
          date: String(t),
          time: String(t),
          title: title || 'Raid',
          description: `Posted from Coconomics · ${size}-man · ${roles.replace(/\//g, ' / ')} (tanks / healers / DPS)`,
        };
        if (cfg.leaderId) body.leaderId = cfg.leaderId;
        const res = await send(cfg, 'POST', `${API}/servers/${cfg.serverId}/channels/${channel}/event`, body);
        const id = res?.event?.id ?? res?.id;
        if (!id) throw new Error('Raid-Helper didn\'t return the new event');
        state.created[eid] = String(id);
        log(`Posted "${title}" (${size}-man) to Discord.`);
        done++;
      } else if (kind === 'E') {
        // a night that's on Discord was moved or renamed in game
        const [, rhid, t, title] = row;
        const ev = byId.get(rhid);
        if (!ev || state.failed['E' + rhid] >= 3) continue;
        if (Number(ev.startTime) === Number(t) && (ev.title || '') === title) continue;
        await send(cfg, 'PATCH', `${API}/events/${encodeURIComponent(rhid)}`, { title, date: String(t), time: String(t) });
        log(`Updated "${title}" on Discord.`);
        done++;
      } else if (kind === 'D') {
        const [, rhid] = row;
        if (!byId.has(rhid) || state.failed['D' + rhid] >= 3) continue;
        await send(cfg, 'DELETE', `${API}/events/${encodeURIComponent(rhid)}`);
        state.gone = state.gone.filter((x) => x !== rhid);
        delete state.seen[rhid];
        byId.delete(rhid);
        log(`Deleted an event on Discord (${rhid}).`);
        done++;
      }
    } catch (e) {
      const key = kind === 'N' ? row[1] : kind + row[1];
      state.failed[key] = (state.failed[key] || 0) + 1;
      log(`Couldn't ${kind === 'N' ? 'post' : kind === 'E' ? 'update' : 'delete'} on Discord: ${e.message}${state.failed[key] >= 3 ? ' (giving up on this one)' : ''}`);
    }
  }
  return done;
}

// events that were there last time and aren't now (and haven't started): deleted in Discord
function trackGone(cfg, state, events) {
  const now = Date.now() / 1000;
  const ids = new Set(events.map((e) => String(e.id)));
  for (const [rhid, start] of Object.entries(state.seen)) {
    if (!ids.has(rhid) && start > now && !state.gone.includes(rhid)) state.gone.push(rhid);
    if (start < now - 86400) delete state.seen[rhid];
  }
  for (const e of events) state.seen[String(e.id)] = Number(e.startTime);
  state.gone = state.gone.filter((rhid) => !ids.has(rhid)).slice(-50);
}

// ---------------------------------------------------------------- run
let lastText = null;
async function syncOnce(cfg, { dryRun = false } = {}) {
  const state = loadState();
  let events = await listEvents(cfg);
  if (dryRun) {
    const sv = savedVariablesFile(cfg);
    log(`OK: Raid-Helper answered with ${events.length} upcoming event(s).`);
    log(sv ? `Found Coconomics' saved data: ${sv.file}` : `No Coconomics saved data under ${cfg.wtf} yet (log in once, then /reload).`);
    const where = Object.entries(cfg.posts).map(([k, v]) => `${/^\d+$/.test(k) ? k + '-man' : 'other raids'} -> ${v}`);
    log(where.length ? `Raid nights posted in game go to: ${where.join(', ')} (template ${cfg.templateId}).` : 'No postChannels set: raid nights posted in game won\'t go to Discord.');
    log('Nothing written (--test).');
    return;
  }
  if (await pushChanges(cfg, state, events) > 0) events = await listEvents(cfg);   // read back what we changed
  trackGone(cfg, state, events);
  saveState(state);
  const { text, people } = toLua(cfg, events, state);
  const kept = (text.match(/^  \{ id =/gm) || []).length;
  if (text.replace(/at = \d+/, '') === (lastText || '').replace(/at = \d+/, '')) return;
  fs.mkdirSync(path.dirname(cfg.out), { recursive: true });
  const tmp = cfg.out + '.tmp';
  fs.writeFileSync(tmp, text, 'utf8');
  fs.renameSync(tmp, cfg.out);
  lastText = text;
  log(`Synced ${kept} event(s), ${people} sign-up(s). /reload in game to see them.`);
}

// ---------------------------------------------------------------- night reports
// Discord shows headings and bold but not Markdown tables: tables become fixed-width blocks
function forDiscord(md) {
  const lines = md.split('\n');
  const out = [];
  for (let i = 0; i < lines.length; i++) {
    if (!lines[i].startsWith('|')) { out.push(lines[i]); continue; }
    const rows = [];
    while (i < lines.length && lines[i].startsWith('|')) {
      if (!/^\|[\s:|-]+\|$/.test(lines[i])) rows.push(lines[i].replace(/^\||\|$/g, '').split('|').map((c) => c.trim()));
      i++;
    }
    i--;
    const w = [];
    for (const r of rows) r.forEach((c, k) => { w[k] = Math.min(28, Math.max(w[k] || 0, c.length)); });
    out.push('```');
    for (const r of rows) out.push(r.map((c, k) => (c.length > w[k] ? c.slice(0, w[k] - 1) + '…' : c.padEnd(w[k]))).join('  ').trimEnd());
    out.push('```');
  }
  return out.join('\n').replace(/^# /m, '## ');
}
// Discord messages hold 2000 characters: split at lines, never inside a code block
function chunks(text) {
  const parts = [];
  let cur = '';
  let open = false;
  for (const line of text.split('\n')) {
    const add = (cur ? '\n' : '') + line;
    if ((cur + add).length > 1900) {
      parts.push(open ? cur + '\n```' : cur);
      cur = open ? '```\n' + line : line;
    } else cur += add;
    if (line.startsWith('```')) open = !open;
  }
  if (cur.trim()) parts.push(cur);
  return parts;
}

async function postReports(cfg, state, client) {
  if (!client || !cfg.reportChannel) return;
  const sv = savedVariablesFile(cfg);
  if (!sv) return;
  let channel;
  for (const r of readReports(sv.file)) {
    const had = state.reports[r.id];
    if (had && had.t >= r.t) continue;
    if (r.t < Date.now() / 1000 - 3 * 86400) continue;
    try {
      channel = channel || await client.channels.fetch(cfg.reportChannel);
      const parts = chunks(forDiscord(r.text));
      const ids = [];
      // a newer report for the same night replaces the old messages (or is posted again if
      // someone deleted them)
      let edited = false;
      if (had && had.messages && had.messages.length === parts.length) {
        try {
          for (let k = 0; k < parts.length; k++) {
            const m = await channel.messages.fetch(had.messages[k]);
            await m.edit({ content: parts[k], allowedMentions: { parse: [] } });
            ids.push(m.id);
          }
          edited = true;
          log('Updated the night report on Discord.');
        } catch { ids.length = 0; }
      }
      if (!edited) {
        for (const mid of (had && had.messages) || []) { try { await (await channel.messages.fetch(mid)).delete(); } catch { /* already gone */ } }
        for (const part of parts) ids.push((await channel.send({ content: part, allowedMentions: { parse: [] } })).id);
        log('Posted the night report to Discord.');
      }
      state.reports[r.id] = { t: r.t, messages: ids };
      saveState(state);
    } catch (e) {
      log('Couldn\'t post the night report: ' + (e.code === 50001 || e.code === 50013 ? 'the bot can\'t write in the reports channel (check its permissions there)' : e.message));
      return;
    }
  }
}

// ---------------------------------------------------------------- the Discord bot
async function startBot(cfg, tick) {
  let discord;
  try { discord = require('discord.js'); }
  catch { fail('The bot needs discord.js: open a terminal in this folder and run  npm install'); }
  const { Client, GatewayIntentBits, Partials, Events } = discord;
  const client = new Client({ intents: [GatewayIntentBits.Guilds, GatewayIntentBits.GuildMessages], partials: [Partials.Message, Partials.Channel] });
  const watched = new Set([...Object.values(cfg.posts), ...cfg.channels]);
  let timer = null;
  // Raid-Helper posted, edited or deleted an event: sync a few seconds later (it edits in bursts)
  const poke = (msg, why) => {
    const inChannel = watched.size ? watched.has(String(msg.channelId)) : true;
    const byRH = msg.author ? String(msg.author.id) === cfg.raidHelperBotId : inChannel && watched.size > 0;
    if (!inChannel || !byRH || msg.guildId !== cfg.serverId) return;
    clearTimeout(timer);
    timer = setTimeout(() => { log(`Raid-Helper ${why} an event: syncing.`); tick(); }, 4000);
  };
  client.on(Events.MessageCreate, (m) => poke(m, 'posted'));
  client.on(Events.MessageUpdate, (_, m) => poke(m, 'changed'));
  client.on(Events.MessageDelete, (m) => poke(m, 'deleted'));
  client.once(Events.ClientReady, (c) => {
    const g = c.guilds.cache.get(cfg.serverId);
    log(`Discord bot online as ${c.user.tag}${g ? ` in ${g.name}` : ''}.`);
    if (!g) log('The bot isn\'t in your Discord server yet: invite it (see README.md, step 3).');
  });
  try { await client.login(cfg.botToken); }
  catch (e) { fail('Discord refused the bot token: ' + e.message + '. Copy it again from the Developer Portal (Bot › Reset Token).'); }
  return client;
}

(async () => {
  const cfg = loadConfig();
  const args = process.argv.slice(2);
  if (args.includes('--test')) {
    await syncOnce(cfg, { dryRun: true }).catch((e) => fail(e.message));
    if (cfg.botToken) {
      const client = await startBot(cfg, () => {});
      await new Promise((r) => setTimeout(r, 4000));
      if (cfg.reportChannel) {
        try { const ch = await client.channels.fetch(cfg.reportChannel); log(`Night reports go to #${ch.name}.`); }
        catch { log('The bot can\'t see the reports channel: check discord.reportChannelId and the bot\'s access to it.'); }
      } else log('No discord.reportChannelId: night reports won\'t be posted.');
      client.destroy();
    } else log('No Discord bot token: it will check Raid-Helper every couple of minutes instead of watching, and won\'t post reports.');
    return;
  }
  if (args.includes('--once')) { await syncOnce(cfg).catch((e) => fail(e.message)); return; }

  let client = null;
  let busy = false;
  let again = false;
  const tick = async () => {
    if (busy) { again = true; return; }
    busy = true;
    try {
      await syncOnce(cfg);
      if (client) await postReports(cfg, loadState(), client);
    } catch (e) { log('Sync failed: ' + e.message); }
    busy = false;
    if (again) { again = false; tick(); }
  };
  if (cfg.botToken) client = await startBot(cfg, tick);
  log(`Coconomics bot: Raid-Helper server ${cfg.serverId}, both ways${client ? ', watching Discord' : `, every ${cfg.every} s`}. Ctrl+C to stop.`);
  await tick();
  // with the bot watching Discord, a slow safety check is enough
  setInterval(tick, (client ? Math.max(cfg.every, 600) : cfg.every) * 1000);
  // a /reload or logout saves Coconomics' data: sync right away instead of waiting
  let seenMtime = savedVariablesFile(cfg)?.mtime || 0;
  setInterval(() => {
    const sv = savedVariablesFile(cfg);
    if (sv && sv.mtime !== seenMtime) { seenMtime = sv.mtime; setTimeout(tick, 2000); }
  }, 5000);
})();
