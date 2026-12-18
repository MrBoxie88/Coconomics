# Zugnomics bot

A Discord bot for your guild that runs on an officer's PC next to WoW. It keeps **Raid-Helper** in Discord and **Zugnomics** in game in step, both ways, and posts the **night report** after each raid.

WoW addons can't go online, so the bot is the link: it reads and writes Zugnomics' files on your PC, and talks to Raid-Helper and Discord. It only works while your PC and the bot are running.

## What it does

- **Watches your raid channels.** When Raid-Helper posts, edits or deletes an event there, the bot syncs a few seconds later. `/reload` in game and Zugnomics has the raid night with everyone's sign-up, role and class, shared with the guild.
- **Posts raid nights from the game.** A raid night you post in Zugnomics goes to Raid-Helper in the channel for its size (10-man, 20-man, Onyxia). Moving, renaming or deleting it in game does the same in Discord. WoW saves Zugnomics' data when you `/reload` or log out; the bot picks it up within a few seconds.
- **Posts the night report.** When you leave the raid group (or log out) after a raid, Zugnomics saves the report: bosses, loot and attendance. The bot posts it to your reports channel. If you add loot later the same night, it edits the post instead of posting again. `/zug report discord` saves it by hand.

Only an **officer's** game turns Raid-Helper events into raid nights and saves reports, so an officer runs the bot.

## Setup (once, about 5 minutes)

You don't edit any files: the bot asks for two things in its window, and the rest is a setup wizard in Discord.

1. **Node.js**: install the LTS version from nodejs.org.
2. **Make the bot** at https://discord.com/developers/applications: New Application, name it "Zugnomics", then **Bot** tab › **Reset Token** and copy the token. Keep it private: anyone with it can act as your bot. No privileged intents are needed.
3. **Start it**: double-click **Start Zugnomics bot.bat**. The first time it installs discord.js, finds your WoW Forever AddOns folder (or asks where it is) and asks for the bot token: paste it and press Enter. It then prints an **invite link**: open it and add the bot to your server.
4. **Set it up in Discord**: the bot posts a **Set up Zugnomics** button in your server (or type `/zugnomics setup`). Only members who can manage the server can use it.
   - **Step 1**: pick the channel where Raid-Helper posts 10-man (Barrow Deeps), 20-man (Hyjal Summit) and 40-man (Onyxia's Lair) raids, and the channel for night reports.
   - **Step 2**: paste the Raid-Helper API key. Get it by typing `/apikey` to Raid-Helper in a channel of your server. The bot checks it with Raid-Helper before saving it.
   - Whoever runs the setup becomes the leader on events posted from the game.
5. **Match names**: Raid-Helper shows Discord names. For anyone whose Discord name isn't their character's: `/zugnomics name member:@Bigdave character:Thorgrim Ironhide` (with the surname if they have one).

`/zugnomics status` shows what the bot is set up to do. Run `/zugnomics setup` again any time to change channels or the key.

Everything is saved in `config.json` and `state.json` in this folder. Keep them private: they hold the bot token and the Raid-Helper key. `config.example.json` shows the settings if you'd rather fill them in by hand, or run without a bot.

## Raid nights

Double-click **Start Zugnomics bot.bat** before the raid and leave the window open. Don't click inside the window: Windows pauses a program while text in its window is selected (press Esc or Enter if it ever looks stuck). The window's title shows when it last checked.

**How often it syncs:**
- A Raid-Helper post, edit or sign-up in one of your raid channels: about 5 seconds later.
- Anything else in Raid-Helper: within 2 minutes (it checks on a timer too).
- A `/reload` or logout in game: about 5 seconds later.
- The game only reads what the bot wrote when you log in or `/reload`. So a change in Discord shows in game at your next `/reload`, and a raid night you post in game needs two: one to save it, one (a few seconds later) to link it to its new Discord event. It says what it does: "Raid-Helper changed an event: syncing", "Posted Hyjal Summit (20-man) to Discord", "Posted the night report to Discord".

Without a bot token it still syncs Raid-Helper, checking every couple of minutes, but doesn't post reports.

## How sign-ups are matched

| Raid-Helper | Zugnomics |
|---|---|
| A class or spec | Coming, with that class |
| Late, Tentative, Bench, Absence | Late, Tentative, Bench, Absent |
| Queued | Bench |
| Tank / Healer roles or specs | Tank / Healer, everything else DPS |

Someone who answers in game *after* signing up in Discord keeps their in-game answer. Answers given in game stay in game: they aren't copied to the Discord event.

Only raid nights **you** posted in game are sent to Discord, so two officers running the bot don't post the same night twice.

## Updating the bot

Stop the bot (close its window), copy the new `zugnomics-bot.js` and `package.json` over the old ones, and start it again. Keep your `config.json` and `state.json`: they hold your setup and what the bot already posted. The window shows the bot's version when it starts, and `/zugnomics status` in Discord does too.

**1.1.0** (with Zugnomics 0.10): raid nights posted in game go to Discord with their invite time and note. Works with older Zugnomics versions as well.
