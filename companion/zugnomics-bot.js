#!/usr/bin/env node
// Zugnomics bot: a Discord bot on the officer's PC that keeps Raid-Helper (Discord) and
// Zugnomics (in game) in step, both ways, and posts the night report.
//
// WoW addons can't go online, so this small program runs on your PC next to the game.
//  - Discord to game: it asks Raid-Helper for your server's upcoming events and sign-ups and
//    writes them to <AddOns>/Zugnomics/Sync/RaidHelper.lua. Zugnomics reads that file when you
//    log in or /reload, and an officer's client turns each event into a raid night.
//  - Game to Discord: raid nights you post, edit or delete in Zugnomics are saved in WoW's
//    SavedVariables when you /reload or log out. This reads them and posts, edits or deletes
//    the Raid-Helper event to match.
//
//  - The bot watches your raid channels: when Raid-Helper posts, edits or deletes an event, it
//    syncs straight away. Without a bot token it still works, checking every couple of minutes.
//  - Night reports: Zugnomics saves the report when an officer leaves the raid (or with
//    /zug report discord); the bot posts it to your reports channel, and updates it if it changes.
//
// Needs Node.js 18 or newer, and `npm install` once in this folder.
//   node zugnomics-bot.js            run (Ctrl+C to stop)
//   node zugnomics-bot.js --once     sync once and exit
//   node zugnomics-bot.js --test     check the settings, the Raid-Helper key and the bot token

'use strict';
const VERSION = '1.1.0';   // works with Zugnomics 0.10 and newer (and older versions too)
const fs = require('fs');
const path = require('path');

const API = 'https://raid-helper.xyz/api/v4';
const HERE = __dirname;
const CONFIG_FILE = path.join(HERE, 'config.json');
const STATE_FILE = path.join(HERE, 'state.json');

function log(...a) { console.log(new Date().toLocaleTimeString(), ...a); }
function fail(msg) { console.error('\n  ' + msg + '\n'); process.exit(1); }

// ---------------------------------------------------------------- settings
// config.json is written for you: the bot token and the AddOns folder are asked for in this
// window the first time, and everything else is set up in Discord with /zugnomics setup.
function readRaw() {
  if (!fs.existsSync(CONFIG_FILE)) return {};
  try { return JSON.parse(fs.readFileSync(CONFIG_FILE, 'utf8')); }
  catch (e) { fail('config.json is not valid JSON: ' + e.message + '. Fix it, or delete it to start the setup again.'); }
}
function writeRaw(c) {
  const tmp = CONFIG_FILE + '.tmp';
  fs.writeFileSync(tmp, JSON.stringify(c, null, 2));
  fs.renameSync(tmp, CONFIG_FILE);
}
const isId = (v) => (v && /^\d{5,}$/.test(String(v).trim()) ? String(v).trim() : null);
const real = (v) => (v && !String(v).startsWith('PASTE') ? String(v) : null);

// the usual places WoW Forever is installed
const ADDON_GUESSES = [];
for (const drive of ['C', 'D', 'E', 'F']) {
  for (const base of ['Program Files (x86)', 'Program Files', 'Games', '']) {
    ADDON_GUESSES.push(path.join(`${drive}:\\`, base, 'World of Warcraft', '_forever_', 'Interface', 'AddOns'));
  }
}
function hasZugnomics(dir) { return !!dir && fs.existsSync(path.join(dir, 'Zugnomics', 'Zugnomics.toc')); }
function findAddons() { return ADDON_GUESSES.find(hasZugnomics) || null; }

function loadConfig() {
  const c = readRaw();
  const rh = c.raidHelper || {};
  const dc = c.discord || {};
  const addons = c.addonsFolder;
  const coco = addons ? path.join(addons, 'Zugnomics') : null;
  // a channel per raid size ("10", "20", "40"), and "other" for the rest
  const posts = {};
  for (const [k, v] of Object.entries(rh.postChannels || {})) if (isId(v)) posts[String(k).toLowerCase()] = isId(v);
  if (isId(rh.postChannelId) && !posts.other) posts.other = isId(rh.postChannelId);   // the old single setting
  const cfg = {
    serverId: isId(rh.serverId),
    posts,
    leaderId: isId(rh.leaderId),
    templateId: String(rh.templateId || 'wowforever'),
    wtf: c.wtfFolder || (addons ? path.join(addons, '..', '..', 'WTF') : null),   // <_forever_>\WTF
    apiKey: process.env.RAIDHELPER_API_KEY || real(rh.apiKey),
    // events are read from these channels (the raid channels too); empty = every channel
    channels: Array.isArray(rh.channels) && rh.channels.length ? [...new Set([...rh.channels.map(String), ...Object.values(posts)])] : [],
    // which raid size each channel is for, so Discord events get the right size in game
    sizeOf: Object.fromEntries(Object.entries(posts).filter(([k]) => /^\d+$/.test(k)).map(([k, v]) => [v, Number(k)])),
    daysAhead: Number(c.daysAhead) || 14,
    every: Math.max(60, Number(c.everySeconds) || 120),
    names: c.names || {},
    botToken: process.env.DISCORD_BOT_TOKEN || real(dc.botToken),
    reportChannel: isId(dc.reportChannelId),
    raidHelperBotId: String(dc.raidHelperBotId || '579155972115660803'),
    addons,
    out: coco ? path.join(coco, 'Sync', 'RaidHelper.lua') : null,
  };
  // what's still missing before Raid-Helper can be synced
  cfg.missing = [];
  if (!hasZugnomics(addons)) cfg.missing.push('the AddOns folder');
  if (!cfg.serverId) cfg.missing.push('the Discord server');
  if (!cfg.apiKey) cfg.missing.push('the Raid-Helper API key');
  cfg.ready = cfg.missing.length === 0;
  return cfg;
}

// asked in this window, once
let rl = null;
const lines = [];
const waiting = [];
function ask(question) {
  if (!rl) {
    rl = require('readline').createInterface({ input: process.stdin, output: process.stdout });
    rl.on('line', (l) => (waiting.length ? waiting.shift()(l.trim()) : lines.push(l.trim())));
  }
  process.stdout.write(question);
  return new Promise((res) => (lines.length ? res(lines.shift()) : waiting.push(res)));
}
async function firstRun() {
  const c = readRaw();
  let changed = false;
  if (!hasZugnomics(c.addonsFolder)) {
    const found = findAddons();
    if (found) { c.addonsFolder = found; changed = true; log(`Found Zugnomics in ${found}`); }
    else {
      console.log('\n  Where is your WoW Forever AddOns folder? (the one with the Zugnomics folder in it)');
      for (;;) {
        const a = (await ask('  AddOns folder: ')).replace(/^"|"$/g, '');
        if (hasZugnomics(a)) { c.addonsFolder = a; changed = true; break; }
        console.log('  No Zugnomics folder there. Try again, for example  C:\\Program Files (x86)\\World of Warcraft\\_forever_\\Interface\\AddOns');
      }
    }
  }
  if (!process.env.DISCORD_BOT_TOKEN && !real((c.discord || {}).botToken)) {
    console.log('\n  First time: paste your Discord bot token (Developer Portal › your app › Bot › Reset Token).');
    console.log('  Or just press Enter to run without a bot: Raid-Helper sync only, set up in config.json.\n');
    const t = await ask('  Bot token: ');
    if (t) { c.discord = { ...(c.discord || {}), botToken: t }; changed = true; }
  }
  if (rl) { rl.close(); rl = null; }
  if (changed) { writeRaw(c); log('Saved to config.json.'); }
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
    '-- Written by the Zugnomics bot from Raid-Helper. Don\'t edit: it\'s replaced every sync.',
    `ZugnomicsRaidHelper = { at = ${now}, server = ${lua(cfg.serverId)}, events = {`,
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

// the newest Zugnomics.lua under WTF\Account\<account>\SavedVariables
function savedVariablesFile(cfg) {
  const acc = path.join(cfg.wtf, 'Account');
  let best = null;
  let dirs = [];
  try { dirs = fs.readdirSync(acc); } catch { return null; }
  for (const d of dirs) {
    const f = path.join(acc, d, 'SavedVariables', 'Zugnomics.lua');
    try {
      const st = fs.statSync(f);
      if (!best || st.mtimeMs > best.mtime) best = { file: f, mtime: st.mtimeMs };
    } catch { /* not this account */ }
  }
  return best;
}

// Zugnomics saves its to-do list for Discord as one string: ZugnomicsDB.rhOutbox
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
// night reports Zugnomics saved: [{ id, t, text }]
function readReports(file) {
  const raw = readSavedString(file, 'reportOutbox');
  if (!raw) return [];
  const out = [];
  const re = /@@(?:ZUG|COCO)_REPORT (\S+) (\d+)@@\n([\s\S]*?)(?=\n@@(?:ZUG|COCO)_REPORT |$)/g;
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
        // Zugnomics 0.10 adds the invite time (minutes before the start) and the raid's note
        const [, eid, t, size, title, roles, inv, note] = row;
        if (state.created[eid] || state.failed[eid] >= 3) continue;
        const channel = cfg.posts[String(size)] || cfg.posts.other;
        if (!channel) { if (!state.failed['__noChannel' + size]) { log(`A ${size}-man raid night was posted in game, but config.json has no channel for ${size}-man raids (raidHelper.postChannels), so it can't go to Discord.`); state.failed['__noChannel' + size] = 1; } continue; }
        if (Number(t) < Date.now() / 1000) continue;
        const body = {
          templateId: cfg.templateId,
          date: String(t),
          time: String(t),
          title: title || 'Raid',
          description: [
            `Posted from Zugnomics · ${size}-man · ${roles.replace(/\//g, ' / ')} (tanks / healers / DPS)`,
            Number(inv) > 0 ? `Invites ${Number(inv)} minutes before the start.` : '',
            note ? note.slice(0, 200) : '',
          ].filter(Boolean).join('\n'),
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
    log(sv ? `Found Zugnomics' saved data: ${sv.file}` : `No Zugnomics saved data under ${cfg.wtf} yet (log in once, then /reload).`);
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
const PERMISSIONS = 1024 + 2048 + 16384 + 65536;   // view channels, send messages, embed links, read message history

function inviteUrl(appId) {
  return `https://discord.com/oauth2/authorize?client_id=${appId}&scope=bot+applications.commands&permissions=${PERMISSIONS}`;
}

async function startBot(getCfg, onSetup, tick) {
  let D;
  try { D = require('discord.js'); }
  catch { fail('The bot needs discord.js: double-click "Start Zugnomics bot.bat", or run  npm install  in this folder.'); }
  const { Client, GatewayIntentBits, Partials, Events, ActionRowBuilder, ButtonBuilder, ButtonStyle, ChannelSelectMenuBuilder,
    ChannelType, ModalBuilder, TextInputBuilder, TextInputStyle, SlashCommandBuilder, PermissionFlagsBits, MessageFlags } = D;
  const EPHEMERAL = { flags: MessageFlags.Ephemeral };
  const client = new Client({ intents: [GatewayIntentBits.Guilds, GatewayIntentBits.GuildMessages], partials: [Partials.Message, Partials.Channel] });

  // ----- slash commands: /zugnomics setup | name | status
  const command = new SlashCommandBuilder()
    .setName('zugnomics').setDescription('Zugnomics: sync Raid-Helper with the game')
    .setDefaultMemberPermissions(PermissionFlagsBits.ManageGuild)
    .addSubcommand((c) => c.setName('setup').setDescription('Set up the bot: raid channels, reports channel, Raid-Helper key'))
    .addSubcommand((c) => c.setName('status').setDescription('What the bot is set up to do, and the last sync'))
    .addSubcommand((c) => c.setName('name').setDescription('Match a Discord member to their character, for Raid-Helper sign-ups')
      .addUserOption((o) => o.setName('member').setDescription('The Discord member').setRequired(true))
      .addStringOption((o) => o.setName('character').setDescription('Their character, with surname if they have one ("Thorgrim Ironhide")').setRequired(true).setMaxLength(40)));
  async function register(guild) {
    try { await guild.commands.set([command.toJSON()]); }
    catch (e) { log(`Couldn't add /zugnomics to ${guild.name}: ${e.message}. Invite the bot again with the link above (it needs "applications.commands").`); }
  }

  // ----- the setup wizard
  const pending = new Map();   // user id -> choices so far
  function setupScreen(userId) {
    const cfg = getCfg();
    const p = pending.get(userId) || { ch10: cfg.posts['10'], ch20: cfg.posts['20'], ch40: cfg.posts['40'], report: cfg.reportChannel };
    pending.set(userId, p);
    const pick = (id, label, value) => {
      const menu = new ChannelSelectMenuBuilder().setCustomId(id).setPlaceholder(label).setChannelTypes(ChannelType.GuildText).setMinValues(0).setMaxValues(1);
      if (value) menu.setDefaultChannels(value);
      return new ActionRowBuilder().addComponents(menu);
    };
    return {
      content: '**Zugnomics setup · 1 of 2**\nPick the channel where Raid-Helper posts each raid. Raid nights posted in game go to the channel for their size, and the bot syncs when Raid-Helper changes an event there. Then pick where night reports go.',
      components: [
        pick('zug:ch10', '10-man raids (Barrow Deeps)', p.ch10),
        pick('zug:ch20', '20-man raids (Hyjal Summit)', p.ch20),
        pick('zug:ch40', '40-man raids (Onyxia\'s Lair)', p.ch40),
        pick('zug:report', 'Night reports', p.report),
        new ActionRowBuilder().addComponents(new ButtonBuilder().setCustomId('zug:next').setLabel('Next: Raid-Helper key').setStyle(ButtonStyle.Primary)),
      ],
      ...EPHEMERAL,
    };
  }
  function keyModal() {
    const cfg = getCfg();
    return new ModalBuilder().setCustomId('zug:key').setTitle('Zugnomics setup · 2 of 2').addComponents(
      new ActionRowBuilder().addComponents(new TextInputBuilder().setCustomId('key').setLabel('Raid-Helper API key (from /apikey)')
        .setStyle(TextInputStyle.Short).setRequired(!cfg.apiKey).setPlaceholder(cfg.apiKey ? 'Leave empty to keep the key you saved' : 'Paste the key Raid-Helper gave you').setMaxLength(200)),
      new ActionRowBuilder().addComponents(new TextInputBuilder().setCustomId('template').setLabel('Raid-Helper template for new events')
        .setStyle(TextInputStyle.Short).setRequired(false).setValue(cfg.templateId || 'wowforever').setMaxLength(40)),
    );
  }
  function summary(cfg) {
    const ch = (id) => (id ? `<#${id}>` : '_not set_');
    return [
      `10-man: ${ch(cfg.posts['10'])} · 20-man: ${ch(cfg.posts['20'])} · Onyxia: ${ch(cfg.posts['40'])}`,
      `Night reports: ${ch(cfg.reportChannel)}`,
      `Raid-Helper key: ${cfg.apiKey ? 'saved' : '_missing_'} · template \`${cfg.templateId}\` · leader <@${cfg.leaderId || '0'}>`,
      `Names matched: ${Object.keys(cfg.names).filter((k) => k !== 'DiscordName').length}`,
      `AddOns folder: \`${cfg.addons || 'not found'}\``,
    ].join('\n');
  }
  const canManage = (i) => i.memberPermissions && i.memberPermissions.has(PermissionFlagsBits.ManageGuild);

  client.on(Events.InteractionCreate, async (i) => {
    try {
      const isSetup = (i.isChatInputCommand() && i.commandName === 'zugnomics') || (i.customId || '').startsWith('zug:');
      if (!isSetup) return;
      if (!canManage(i)) return i.reply({ content: 'Only members who can manage the server can set up Zugnomics.', ...EPHEMERAL });
      if (i.isChatInputCommand()) {
        const sub = i.options.getSubcommand();
        if (sub === 'setup') return i.reply(setupScreen(i.user.id));
        if (sub === 'status') {
          const cfg = getCfg();
          const st = loadState();
          return i.reply({ content: `**Zugnomics bot ${VERSION}**\n${summary(cfg)}\n${cfg.ready ? 'Syncing with Raid-Helper.' : 'Not syncing yet: missing ' + cfg.missing.join(', ') + '. Run `/zugnomics setup`.'}\nRaid nights posted from the game: ${Object.keys(st.created).length}`, ...EPHEMERAL });
        }
        if (sub === 'name') {
          const user = i.options.getUser('member');
          const member = await i.guild.members.fetch(user.id).catch(() => null);
          const character = i.options.getString('character').trim().replace(/\s+/g, ' ');
          const c = readRaw();
          c.names = c.names || {};
          delete c.names.DiscordName;
          // Raid-Helper shows the server nickname, the display name or the username
          for (const k of new Set([member && member.nickname, member && member.displayName, user.globalName, user.username].filter(Boolean))) c.names[k] = character;
          writeRaw(c);
          onSetup();
          return i.reply({ content: `${user} signs up as **${character}** in Zugnomics from now on.`, ...EPHEMERAL });
        }
      }
      if (i.isButton() && i.customId === 'zug:setup') return i.reply(setupScreen(i.user.id));
      if (i.isChannelSelectMenu()) {
        const p = pending.get(i.user.id) || {};
        p[i.customId.slice(5)] = i.values[0] || null;
        pending.set(i.user.id, p);
        return i.deferUpdate();
      }
      if (i.isButton() && i.customId === 'zug:next') return i.showModal(keyModal());
      if (i.isModalSubmit() && i.customId === 'zug:key') {
        await i.deferReply(EPHEMERAL);
        const c = readRaw();
        const p = pending.get(i.user.id) || {};
        const key = i.fields.getTextInputValue('key').trim() || real((c.raidHelper || {}).apiKey);
        const template = i.fields.getTextInputValue('template').trim() || 'wowforever';
        // check the key against this server before saving anything
        try { await listEvents({ ...getCfg(), serverId: i.guildId, apiKey: key, channels: [] }); }
        catch (e) {
          return i.editReply({ content: `Raid-Helper didn't accept that: ${e.message}\nRun \`/zugnomics setup\` again.` });
        }
        c.raidHelper = {
          ...(c.raidHelper || {}),
          serverId: i.guildId,
          apiKey: key,
          templateId: template,
          leaderId: i.user.id,
          postChannels: { ...((c.raidHelper || {}).postChannels || {}), 10: p.ch10 || '', 20: p.ch20 || '', 40: p.ch40 || '' },
        };
        delete c.raidHelper.postChannelId;
        c.discord = { ...(c.discord || {}), reportChannelId: p.report || '' };
        writeRaw(c);
        pending.delete(i.user.id);
        const cfg = onSetup();
        log(`Set up in Discord by ${i.user.tag}.`);
        return i.editReply({ content: `**Zugnomics is set up.**\n${summary(cfg)}\n\n${cfg.ready ? 'Syncing now. Use `/zugnomics name` to match members whose Discord name isn\'t their character\'s.' : 'Still missing: ' + cfg.missing.join(', ') + '.'}` });
      }
    } catch (e) {
      log('Setup error: ' + e.message);
      try { if (!i.replied && !i.deferred) await i.reply({ content: 'Something went wrong: ' + e.message, ...EPHEMERAL }); } catch { /* gone */ }
    }
  });

  // ----- the first time the bot is in a server that isn't set up: post a setup button
  async function offerSetup(guild) {
    const cfg = getCfg();
    if (cfg.ready && cfg.serverId === guild.id) return;
    const st = loadState();
    st.prompted = st.prompted || {};
    if (st.prompted[guild.id]) return;
    const me = guild.members.me;
    const channel = [guild.systemChannel, ...guild.channels.cache.filter((c) => c.type === ChannelType.GuildText).sort((a, b) => a.rawPosition - b.rawPosition).values()]
      .find((c) => c && me && c.permissionsFor(me).has(PermissionFlagsBits.SendMessages | PermissionFlagsBits.ViewChannel));
    if (!channel) { log(`Can't post the setup button in ${guild.name}: no channel I can write in. Use /zugnomics setup.`); return; }
    await channel.send({
      content: '**Zugnomics is here.** It keeps Raid-Helper and the Zugnomics addon in sync and posts night reports.\nSomeone who can manage the server: press the button, or type `/zugnomics setup`.',
      components: [new ActionRowBuilder().addComponents(new ButtonBuilder().setCustomId('zug:setup').setLabel('Set up Zugnomics').setStyle(ButtonStyle.Success))],
    });
    st.prompted[guild.id] = Date.now();
    saveState(st);
  }

  // ----- Raid-Helper posted, edited or deleted an event: sync a few seconds later (it edits in bursts)
  let timer = null;
  const poke = (msg, why) => {
    const cfg = getCfg();
    if (!cfg.ready || msg.guildId !== cfg.serverId) return;
    const watched = new Set([...Object.values(cfg.posts), ...cfg.channels]);
    const inChannel = watched.size ? watched.has(String(msg.channelId)) : true;
    const byRH = msg.author ? String(msg.author.id) === cfg.raidHelperBotId : inChannel && watched.size > 0;
    if (!inChannel || !byRH) return;
    clearTimeout(timer);
    timer = setTimeout(() => { log(`Raid-Helper ${why} an event: syncing.`); tick(); }, 4000);
  };
  client.on(Events.MessageCreate, (m) => poke(m, 'posted'));
  client.on(Events.MessageUpdate, (_, m) => poke(m, 'changed'));
  client.on(Events.MessageDelete, (m) => poke(m, 'deleted'));
  client.on(Events.GuildCreate, async (g) => { log(`Added to ${g.name}.`); await register(g); await offerSetup(g); });
  client.once(Events.ClientReady, async (c) => {
    log(`Discord bot online as ${c.user.tag}.`);
    if (c.guilds.cache.size === 0) log(`It isn't in a server yet. Invite it with this link:\n\n    ${inviteUrl(c.application.id)}\n`);
    for (const g of c.guilds.cache.values()) { await register(g); await offerSetup(g); }
  });
  try { await client.login(getCfg().botToken); }
  catch (e) { fail('Discord refused the bot token: ' + e.message + '. Copy it again (Developer Portal › Bot › Reset Token), paste it into config.json under discord.botToken, or delete that line to be asked again.'); }
  return client;
}

(async () => {
  const args = process.argv.slice(2);
  const test = args.includes('--test');
  const once = args.includes('--once');
  if (!test && !once) await firstRun();
  let cfg = loadConfig();
  const getCfg = () => cfg;

  if (test || once) {
    if (!cfg.ready) fail('Not set up yet: missing ' + cfg.missing.join(', ') + '. Start the bot and run /zugnomics setup in Discord.');
    if (once) { await syncOnce(cfg).catch((e) => fail(e.message)); return; }
    await syncOnce(cfg, { dryRun: true }).catch((e) => fail(e.message));
    if (!cfg.botToken) { log('No Discord bot token: it checks Raid-Helper every couple of minutes instead of watching, and won\'t post reports.'); return; }
    const client = await startBot(getCfg, () => cfg, () => {});
    await new Promise((r) => setTimeout(r, 4000));
    if (cfg.reportChannel) {
      try { const ch = await client.channels.fetch(cfg.reportChannel); log(`Night reports go to #${ch.name}.`); }
      catch { log('The bot can\'t see the reports channel: check its access, or pick another in /zugnomics setup.'); }
    } else log('No reports channel: night reports won\'t be posted.');
    client.destroy();
    return;
  }

  let client = null;
  let busy = false;
  let again = false;
  const tick = async () => {
    if (!cfg.ready) return;
    if (busy) { again = true; return; }
    busy = true;
    try {
      await syncOnce(cfg);
      if (client) await postReports(cfg, loadState(), client);
      // the window's title shows it's alive, without filling the window with lines
      process.title = `Zugnomics bot · checked ${new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' })}`;
    } catch (e) { log('Sync failed: ' + e.message); process.title = 'Zugnomics bot · sync failed, see window'; }
    busy = false;
    if (again) { again = false; tick(); }
  };
  // setup in Discord saved new settings: use them, and sync now
  const onSetup = () => { cfg = loadConfig(); setTimeout(tick, 500); return cfg; };

  if (cfg.botToken) client = await startBot(getCfg, onSetup, tick);
  else if (!cfg.ready) fail('Without a bot token, fill in config.json by hand (see config.example.json): missing ' + cfg.missing.join(', ') + '.');
  log(`Zugnomics bot ${VERSION}`);
  log(cfg.ready
    ? `Raid-Helper server ${cfg.serverId}, both ways${client ? ', watching Discord' : ''}, checking every ${cfg.every} s. Ctrl+C to stop.`
    : 'Waiting for setup: run /zugnomics setup in your Discord server. Ctrl+C to stop.');
  await tick();
  // Raid-Helper is checked every couple of minutes too, in case a change in Discord was missed
  setInterval(tick, cfg.every * 1000);
  // a /reload or logout saves Zugnomics' data: sync right away instead of waiting
  let seenMtime = 0;
  setInterval(() => {
    if (!cfg.ready) return;
    const sv = savedVariablesFile(cfg);
    if (sv && sv.mtime !== seenMtime) {
      const first = seenMtime === 0;
      seenMtime = sv.mtime;
      if (!first) { log('The game saved (a /reload or logout): syncing.'); setTimeout(tick, 2000); }
    }
  }, 5000);
})();
