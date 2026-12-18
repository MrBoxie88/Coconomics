# Zugnomics: Loot Economy for WoW Forever

**Loot council, DKP, EP/GP and soft reserve in one addon, plus raid tools that cover the whole night: sign-ups, ready check, gear check and the end-of-night report.**

Built by the guild **Zug** for WoW Forever. Officers pick the guild's loot system once, and Zugnomics hides the pages and settings that system doesn't use.

---

## 🏆 Loot systems

- **Loot Council**: votes, notes, upgrade info and each candidate's loot history, side by side. You can put several items up for vote at once.
- **DKP**: bids with anti-snipe, proxy bids, weekly decay and item price overrides.
- **EP/GP**: automatic EP for attendance and boss kills, GP per item, plus decay.
- **Council + points**: council decides, and points break ties.
- **Soft reserve**: includes **SR+**, and you can import from softres.it.
- Re-award or refund an item, tier token support, auto-pass and trade timers.

## 📋 Loot plan

- Wishlists and loot priority lists, with **BiS import** from That's My BiS and FojjiCore.
- See what's coming off each boss and who has it reserved for tonight.
- Search and filter every raid's loot.

## 📅 Raid nights

- **Sign-up calendar**: right-click a day to post a raid. Each day is colored by your answer, and you can sign up even after the raid fills (in case someone doesn't show).
- Edit a raid's time, size and role makeup after posting it. There can be several raids on the same day.
- **Raid check** popup: gear, enchants and consumables for everyone in the group.
- Boss assignments, auto-invite, role composition and a bench with an on-time bonus.
- **Boss kills recorded automatically**. The Tonight bar fills up boss by boss, and the end-of-night report is one click away.
- Copy loot and reports for Discord.

## 👥 Roster

- Every guild member's gear in a character sheet, plus talents and a 3D model.
- Raid record: attendance, loot received, attunements and notes.
- Raiders listed first, then the rest of the guild.

## 🔨 Professions *(new in 0.12.0)*

- Search **"Who can make…"** across the whole guild.
- Filter by profession and see how many crafters each one has.
- Hover to see the item and its materials. Click to whisper the first crafter who's online.
- Each player's professions, skill and full recipe list are on their Roster panel.
- Recipes are saved when you open a profession window, or automatically with FojjiCore Professions installed.

## 🤖 Discord (optional)

- The **Zugnomics bot** links Raid-Helper sign-ups and the addon both ways. Discord setup is done through a wizard when the bot joins your server.

## ⚙️ Built for guilds

- **First-time setup wizard**: pick a loot system, name your officers, set up Discord.
- **Only officers and the GM can change settings.** The GM can add officers by name.
- **Whisper commands** for players who don't run the addon.
- **Version check** lets everyone know when an update is out.
- Handles WoW Forever surnames correctly throughout.

---

## 💬 Commands

Every command works with `/zug` or `/zugnomics`.

### Everyone
- `/zug` : open or close Zugnomics
- `/zug plan [search]` : open the Loot plan, or search it
- `/zug sr [item]` : soft-reserve an item (shift-click it in)
- `/zug wish [item]` : add an item to your wishlist
- `/zug me` : your stats
- `/zug signups` : the next raid's sign-up
- `/zug signups remind` : turn the login reminder for unanswered raids on or off
- `/zug roster` : open the Roster
- `/zug history` : loot history
- `/zug popup` : bring back the loot vote popup
- `/zug trade` : items you still need to trade, with time left
- `/zug version` : your version and everyone's in the group
- `/zug update` : download links for the newest version
- `/zug minimap` : show or hide the minimap button
- `/zug setup` : the setup wizard

### Officers and raid leaders
- `/zug add [item] [item]…` : start a loot session with these items
- `/zug end` : end the live session
- `/zug check` : raid check for consumables and buffs
- `/zug gear` : raid check for gear and enchants
- `/zug assign [boss]` : boss assignments
- `/zug bench` : bench and on-time bonus
- `/zug invite` / `/zug invite bench` : invite everyone signed up for the next raid (and the bench)
- `/zug kill <boss>` : save a boss kill the addon missed
- `/zug report` : end-of-night report (`/zug report 24` covers the last 24 hours)
- `/zug report discord` : send the report to the Discord bot
- `/zug discord [loot | signups]` : copy standings, tonight's loot or sign-ups for Discord
- `/zug raidhelper` : Raid-Helper sync status and import
- `/zug decay` / `/zug decay now` : weekly decay status, or run it now
- `/zug sync <name>` : pull loot history from an officer
- `/zug import` / `/zug backup` : import from a CSV, or back up and restore your data
- `/zug settings` : open Settings
- `/zug officer` : list who counts as an officer in Zugnomics
- `/zug officer add <Name>` / `/zug officer remove <Name>` : guild master only

### Testing and troubleshooting
- `/zug test` : run a practice loot session
- `/zug testsystem council | dkp | epgp | hybrid | sr | off` : try a loot system on your own client only (nothing is sent to the guild)
- `/zug whoami` : your rank, officer status and the guild's loot system
- `/zug comm` : check addon messages between players
- `/zug dump` : debug output for bug reports

### Whisper commands (no addon needed)
Whisper these to whoever runs loot, or to an officer. A `!` in front is optional.
- `help` : get the list of commands back
- `loot` : list the items up for loot
- `need`, `os`, `greed`, `pass` : answer for the only item up
- `1 need`, `2 os`… : answer for item 1, item 2 and so on (you can add a note after)
- `pass all` : pass on everything
- `bid 50 on 1` : DKP bid on item 1
- `dkp` : check your points
- `signup coming tank` : sign up for the raid, with an optional role
- `bench` : join the bench
- `sr [item]` / `sr` / `sr clear` : soft-reserve an item, see your reserves, or remove them
- `inv` : ask for an invite

Which answer words work depends on the guild's loot system. Whisper `help` to get the right words for the current session.

---

### Supported raids
- Barrow Deeps (10)
- Hyjal Summit (20)
- Onyxia's Lair (40)

More raids will be added as they release.

### Feedback
Found a bug or have an idea? Open an issue on [GitHub](https://github.com/MrBoxie88/coconomics).

*Formerly **Coconomics**. Works alongside players still on older versions.*
