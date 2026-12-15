# Coconomics

## 0.8.4

- Loot plan: search box for items, bosses and players (on a priority list, wishlist or reserve) across every raid; `/coco plan <text>` opens it searching. Smaller, tighter loot cards
- New Roster page: everyone in the guild with their level, rank, spec, item level and missing enchants. Pick someone to see their gear slot by slot (with enchants), their talents tree by tree, and their professions, resistances, attunements, attendance, items won and guild notes. Raiders with Coconomics share their profile when they log in and when their gear or talents change; anyone else in your group can be inspected. `/coco roster`
- Roster character sheet: class crest, race and rank, item level and attendance up top; gear laid out like the character frame (icons with item level, empty slots with their slot picture, names in their quality colour, enchant status) around a 3D model of the character, an item level history chart, and the weapons underneath. The model is the player themselves when they're nearby, and otherwise put together from their race and gear like the dressing room. Talents are read from WoW Forever's talent system and drawn as the talent frame draws them: each tree with its talents in rows and columns, arrows between them, full ranks in gold, some in green, the rest greyed out
- Removed the Sign-ups and Groups pages
- Smaller minimap button
- Ready check: the consumables check shows in a popup (who has no flask or elixirs, who has no food, with "Tell the raid" and "Open raid check") instead of a line in chat. Drag it where you like; it closes by itself when everyone is ready
- The Coconomics bot replaces Coconomics Sync: a Discord bot that runs on an officer's PC (GitHub repo, `companion` folder). It watches your raid channels and syncs as soon as Raid-Helper posts, edits or deletes an event, keeps syncing raid nights both ways, and posts the night report
- Night reports for Discord: saved when an officer leaves the raid group or logs out after a raid (or with `/coco report discord`), then posted by the bot; a later report the same night edits the post

## 0.8.3

- WoW Forever surnames: players are told apart by first name and surname, so two players with the same first name stay separate
- Fixed players showing twice on sign-ups: the game gives your own name without your surname, so your own messages coming back from the server counted as someone else. Coconomics now learns your full name from the server when you log in
- Old raid nights are cleaned up: an answer saved under a bare first name moves to the one player with that first name and a surname
- Add player and `/coco officer add` take a full name with surname
- Raid-Helper, both ways, with the new Coconomics Sync companion app (in the GitHub repo's `companion` folder): Raid-Helper events and sign-ups from Discord become raid nights, and raid nights posted, moved or deleted in Coconomics are posted, edited or deleted in Raid-Helper. `/coco raidhelper` imports again and shows when it last synced. A Discord channel per raid size: nights posted in game go to the 10-man, 20-man or Onyxia channel, and Discord events get the raid size of their channel

## 0.8.2

- Post a raid night from a calendar: pick the raid, day, start time, raid size and roles
- Raid sizes (10, 20 or 40-man) on every raid night, with the usual roles filled in; the night shows "12 of 40 signed"
- Raid buttons for the raids open on WoW Forever: Barrow Deeps (10), Hyjal Summit (20), Onyxia's Lair (40)
- Officers can edit a raid night after posting it (name, day, time, size, roles); answers stay
- Officers can click a name on a raid night to change their role or move them (coming, late, bench...), and add players by name
- The date line on a raid night is no longer cut off by the buttons
- Gear check only checks the Onyxia attunement

## 0.8.1

- Raid check no longer looks for world buffs, which don't work in WoW Forever raids

## 0.8.0

- Only officers can change settings. Raiders see their own options (auto-pass, window) and who the officers are
- The guild master sets the officer rank for the whole guild and can add officers by name (Settings › Officers, or `/coco officer add Name`); other clients ignore officer changes that don't come from the guild master
- Shift-click any item in Coconomics to link it in chat (opens the chat box if it's closed); Ctrl-click tries it on
- Re-award and refund: right-click an award in History (or "Change winner" in the session) to give it to someone else or undo it; points follow through the ledger
- Tier tokens and set progress: tokens show which classes they're for, and every set piece shows how many of the set you already wear
- Automatic weekly decay on your reset day (Settings › Points), `/coco decay`
- Anti-snipe for open DKP auctions: a late top bid puts the clock back (Settings › DKP bidding)
- Auto-invite: invite every sign-up from the Sign-ups page or `/coco invite`; guild members can whisper "inv"
- Roles on sign-ups: tank, healer or DPS, counted against the night's targets ("BWL (2/6/17) @ Fri 19:30"); `signup coming tank` works by whisper
- Boss assignments: a job list per boss, posted to the raid and whispered to each player (`/coco assign`, Raids › Assignments)
- Gear check: missing enchants, resistances and attunements (Raid check › Gear, `/coco gear`)
- Discord export: ready-made posts for standings, tonight's loot and sign-ups (`/coco discord`)
- First-time setup wizard for new guilds (`/coco setup`)
- Settings follow the loot system: rows it doesn't use (DKP or EP/GP values, decay, boss and on-time points, point imports, item prices, anonymous votes) are hidden, and the cards close up

## 0.7.0

First public release.

### Loot
- Loot council, DKP (open, sealed, second price), EP/GP, council + points, and soft reserve
- Every item from a boss in one session, with a popup for raiders
- Officers pick the loot system for the whole guild; pages it doesn't use are hidden
- `/coco testsystem` tries any system on your own client
- Item price overrides, proxy bids in open DKP auctions, auto-pass on items you can't use
- Trade timers: awarded items go into the trade window with their winner

### Points
- Synced points ledger with decay, alts, imports (CSV, officer notes, MonolithDKP, RCLootCouncil) and backups
- Automatic boss-kill points, on-time bonus, attendance and bench

### Planning
- Loot plan: tonight's bosses in kill order with priorities, wishlists, reserves and prices
- That's My BiS and softres.it imports
- Boss loot learned in game and shared across the guild
- Sign-ups, group setups, My stats, raid check, end-of-night report

### Everyone else
- Whisper commands for raiders without the addon
- Update notice when a guildmate runs a newer version (`/coco update`)
