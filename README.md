# Coconomics

**Loot economy for WoW Forever raids.** Loot council, DKP, EP/GP and soft reserves in one addon, with a points ledger that syncs across your officers, raid-night tools, sign-ups and a loot plan for every boss.

Type `/coco` in game to open it.

## Loot systems

Your guild's officers pick one in Settings, and everyone in the guild with Coconomics follows it. Pages a system doesn't use are hidden.

| System | How loot is decided |
|---|---|
| Loot council | Raiders answer (BiS, upgrade, minor, off spec...), the council votes |
| DKP | Open, sealed or second-price auctions, with optional zero-sum |
| EP/GP | Highest priority (EP ÷ GP) among Need wins; GP is priced per item |
| Council + points | The council votes with DKP or priority shown on every row |
| Soft reserve | Raiders reserve items before the raid; reservers roll for them |

## Features

- **Live session**: every item from a boss at once, with answers, votes, bids, rolls, equipped gear and suggested winners
- **Points ledger**: an append-only record of awards, decay and item costs, synced between officers, with forgery protection
- **Raid nights**: automatic boss-kill points, an on-time bonus, attendance and a whisper-to-join bench
- **Groups**: drag-and-drop raid setups that sort the raid for you
- **Sign-ups**: officers post raid nights and the guild answers
- **Loot plan**: tonight's bosses in kill order, with priorities, wishlists, reserves and prices for every item. That's My BiS and softres.it imports. Boss loot is learned in game and shared across the guild
- **My stats**: your points, standing, attendance, items won and wishlist
- **Raid check**: flasks, elixirs, food and world buffs, and who runs which Coconomics version
- **Night report**: bosses, loot, points and attendance as Markdown for Discord
- **Whisper commands** for raiders without the addon
- **Update notice**: tells you when a guildmate runs a newer version

## Whisper commands (no addon needed)

Whisper the loot master:

| Whisper | Does |
|---|---|
| `loot` | Lists the items, numbered |
| `1 need` · `1 minor` · `1 os` · `1 pass` | Answers for item 1 (anything after becomes a note) |
| `1 bid 50` | DKP bid |
| `1 roll` then `/roll 100` | Soft reserve roll |
| `pass all` | Passes on everything |

Whisper any officer: `dkp` (your points), `signup coming` (or late, tentative, bench, absent), `bench`, `help`.

## Slash commands

`/coco` opens the window. Also: `test`, `history`, `settings`, `sync`, `import`, `backup`, `check`, `version`, `update`, `report`, `signups`, `plan`, `me`, `sr [item]`, `wish [item]`, `trade`, `whoami`, `testsystem [system]`, `minimap`.

## Install

Through the CurseForge app, or download the zip from [Releases](https://github.com/MrBoxie88/Coconomics/releases) and put the `Coconomics` folder in `World of Warcraft\_forever_\Interface\AddOns`.

Works with FojjiCore when it's installed (BiS lists, loot tables, attendance), but doesn't need it.

## Releasing (for the author)

1. Change `## Version:` in **both** `Coconomics.toc` and `Coconomics_Camelot.toc`, and add a section to `CHANGELOG.md`.
2. Commit, then tag and push: `git tag v0.7.1 && git push origin main v0.7.1`
3. GitHub Actions builds the zip and makes a release. Once the .toc files have `## X-Curse-Project-ID:` and the repo has a `CF_API_KEY` secret, it uploads to CurseForge too.

## License

MIT. See [LICENSE](LICENSE). The fonts in Media/Fonts are under the SIL Open Font License.
