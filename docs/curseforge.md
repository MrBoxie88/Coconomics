# Coconomics: Loot Economy for WoW Forever

**Loot council, DKP, EP/GP and soft reserves in one addon.** A synced points ledger, raid-night automation, sign-ups and a loot plan for every boss, so your officers can stop juggling spreadsheets and your raiders always know where they stand.

Type **`/coco`** to open it. **`/coco test`** runs a practice loot session by yourself, no raid needed.

---

## Pick your loot system

Your officers choose once, and everyone in the guild with Coconomics follows. Pages your system doesn't use are hidden, so raiders only see what matters.

| System | How loot is decided |
|---|---|
| **Loot council** | Raiders answer (BiS, upgrade, minor, off spec…) and the council votes |
| **DKP** | Open, sealed or second-price auctions, with optional zero-sum |
| **EP/GP** | Highest priority (EP ÷ GP) among Need wins; GP is priced per item |
| **Council + points** | The council votes with DKP or priority shown on every row |
| **Soft reserve** | Raiders reserve before the raid; reservers roll for their items |

## The live session

- **Every item from a boss at once.** Raiders get one popup with all of them and answer each in a click
- **Answers, votes, bids and rolls side by side**, with each player's equipped gear, BiS progress and items won this month
- **A suggested winner** for every item, based on your system's rules
- **Proxy bids:** in open DKP auctions, set your max and Coconomics raises your bid for you
- **Auto-pass** on items you can't use (wrong armor, weapon or class)
- **Trade timers:** awarded items go into the trade window when you open a trade with the winner, with a warning before the 2-hour trade window runs out

## Points that stay in sync

- **One ledger, shared by all officers.** Every award, decay and item cost is recorded and synced, and entries from non-officers are rejected
- **Standings** with class filters, point history and alts linked to mains
- **Decay**, item price overrides and an adjustable GP formula
- **Imports** from CSV, officer notes, MonolithDKP and RCLootCouncil, plus full backups

## Raid night on autopilot

- **Boss-kill points** given automatically, plus an **on-time bonus**
- **Attendance** tracked night by night
- **Bench:** players whisper "bench" to join and get a share of the points
- **Group setups:** drag-and-drop raid groups, then sort the raid with one click
- **Raid check:** flasks, elixirs, food and world buffs on everyone, with an optional reward for coming prepared
- **End-of-night report:** bosses, loot, points and attendance as Markdown, ready for Discord

## Plan ahead

- **Loot plan:** tonight's bosses in kill order. For every item: who has priority, who wishes for it, who reserved it, and what it costs
- **That's My BiS** and **softres.it** imports
- **Learns real drops:** boss loot is recorded the first time it drops and shared with your whole guild
- **Wishlists:** raiders rank the items they want, and the council sees it when they drop
- **Sign-ups:** officers post raid nights; the guild answers Coming, Late, Tentative, Bench or Absent
- **My stats:** each raider's points, standing, attendance, items won, reserves and wishlist

## No addon? No problem

Raiders without Coconomics can still take part by whispering. The loot master posts the items in raid chat, numbered:

| Whisper the loot master | Does |
|---|---|
| `loot` | Lists the items |
| `1 need` · `1 os` · `1 pass` | Answers for item 1 |
| `1 bid 50` | DKP bid |
| `1 roll`, then `/roll 100` | Soft reserve roll |
| `pass all` | Passes on everything |

Whisper any officer `dkp` for your points, `signup coming` for the next raid, or `help` for the list.

## Always up to date

Coconomics tells you when a guildmate runs a newer version, and **`/coco update`** shows where to get it. **`/coco version`** shows who in your raid has the addon and which version.

---

### Slash commands

`/coco` · `test` · `testsystem [system]` · `history` · `plan` · `me` · `signups` · `check` · `report` · `version` · `update` · `sr [item]` · `wish [item]` · `trade` · `import` · `backup` · `settings` · `minimap`

### Good to know

- Built for **WoW Forever**
- Works with **FojjiCore** when it's installed (BiS lists, loot tables, attendance), but doesn't need it
- Bugs and ideas: [GitHub](https://github.com/MrBoxie88/Coconomics/issues)
