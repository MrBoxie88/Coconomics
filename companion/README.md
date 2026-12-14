# Coconomics bot

A Discord bot for your guild that runs on an officer's PC next to WoW. It keeps **Raid-Helper** in Discord and **Coconomics** in game in step, both ways, and posts the **night report** after each raid.

WoW addons can't go online, so the bot is the link: it reads and writes Coconomics' files on your PC, and talks to Raid-Helper and Discord. It only works while your PC and the bot are running.

## What it does

- **Watches your raid channels.** When Raid-Helper posts, edits or deletes an event there, the bot syncs a few seconds later. `/reload` in game and Coconomics has the raid night with everyone's sign-up, role and class, shared with the guild.
- **Posts raid nights from the game.** A raid night you post in Coconomics goes to Raid-Helper in the channel for its size (10-man, 20-man, Onyxia). Moving, renaming or deleting it in game does the same in Discord. WoW saves Coconomics' data when you `/reload` or log out; the bot picks it up within a few seconds.
- **Posts the night report.** When you leave the raid group (or log out) after a raid, Coconomics saves the report: bosses, loot and attendance. The bot posts it to your reports channel. If you add loot later the same night, it edits the post instead of posting again. `/coco report discord` saves it by hand.

Only an **officer's** game turns Raid-Helper events into raid nights and saves reports, so an officer runs the bot.

## Setup (once, about 10 minutes)

1. **Node.js**: install the LTS version from nodejs.org.
2. **Make the bot** at https://discord.com/developers/applications:
   - New Application, name it "Coconomics".
   - **Bot** tab: Reset Token, copy the token. Keep it private: anyone with it can act as your bot.
   - No privileged intents are needed (the bot never reads message text).
3. **Invite it**: **OAuth2** tab › URL Generator › scopes `bot`; permissions **View Channels**, **Send Messages**, **Read Message History**. Open the URL and add it to your server. Make sure it can see your raid channels and the reports channel.
4. **Fill in `config.json`**: copy `config.example.json` to `config.json`. Turn on Discord's Developer Mode (Settings › Advanced) so you can right-click things and Copy ID.
   - **raidHelper.serverId**: right-click your server icon › Copy Server ID.
   - **raidHelper.apiKey**: type `/apikey` to Raid-Helper in a channel of your server and copy the key (the *server* key). Keep it private.
   - **raidHelper.postChannels**: the channel for each raid size: `"10"` Barrow Deeps, `"20"` Hyjal Summit, `"40"` Onyxia's Lair, `"other"` for any other size. The bot watches these channels, and events read from them get that raid size.
   - **raidHelper.leaderId**: your Discord user ID (right-click your name › Copy User ID), shown as the leader of events posted from the game.
   - **raidHelper.templateId**: `wowforever`.
   - **discord.botToken**: the token from step 2.
   - **discord.reportChannelId**: the channel for night reports.
   - **addonsFolder**: your `Interface\AddOns` folder (the default is WoW Forever's usual place).
   - **names**: Raid-Helper shows Discord names. Map anyone whose Discord name isn't their character's, with the surname if they have one: `"Bigdave": "Thorgrim Ironhide"`.
5. **Check it**: double-click **Start Coconomics bot.bat** once (it installs discord.js the first time), close it, then in a terminal in this folder run `node coconomics-bot.js --test`.

## Raid nights

Double-click **Start Coconomics bot.bat** before the raid and leave the window open. It says what it does: "Raid-Helper changed an event: syncing", "Posted Hyjal Summit (20-man) to Discord", "Posted the night report to Discord".

Without a bot token it still syncs Raid-Helper, checking every couple of minutes, but doesn't post reports.

## How sign-ups are matched

| Raid-Helper | Coconomics |
|---|---|
| A class or spec | Coming, with that class |
| Late, Tentative, Bench, Absence | Late, Tentative, Bench, Absent |
| Queued | Bench |
| Tank / Healer roles or specs | Tank / Healer, everything else DPS |

Someone who answers in game *after* signing up in Discord keeps their in-game answer. Answers given in game stay in game: they aren't copied to the Discord event.

Only raid nights **you** posted in game are sent to Discord, so two officers running the bot don't post the same night twice.
