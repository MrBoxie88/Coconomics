# Coconomics Sync

Keeps your guild's **Raid-Helper** events in Discord and Coconomics raid nights in step, both ways.

WoW addons can't go online, so this small program runs on your PC while you play.

- **Discord to game:** every two minutes it asks Raid-Helper for your server's upcoming events and writes them into the Coconomics folder. When you log in or `/reload`, Coconomics turns each event into a raid night with everyone's sign-up, role and class, and shares it with the guild. An event moved, renamed or deleted in Discord changes here too.
- **Game to Discord:** a raid night you post in Coconomics is posted to Raid-Helper, and moving, renaming or deleting it in game does the same in Discord. WoW saves Coconomics' data when you `/reload` or log out, and this picks it up within a few seconds.

Only an **officer's** game client turns the events into raid nights, so an officer runs this.

## Setup (once)

1. Install **Node.js** 18 or newer from nodejs.org (the LTS version).
2. Put this folder anywhere, for example `Documents\Coconomics Sync`.
3. Copy `config.example.json` to `config.json` and fill it in:
   - **serverId**: your Discord server's ID. In Discord: Settings › Advanced › turn on Developer Mode, then right-click your server's icon › Copy Server ID.
   - **apiKey**: in a channel of your Discord server, type `/apikey` to the Raid-Helper bot and copy the key. It's the *server* key, not the one from `/usersettings`. Keep it private: anyone with it can post events as your server.
   - **addonsFolder**: your `Interface\AddOns` folder (the default is WoW Forever's usual place).
   - **postChannels**: the Discord channel for each raid size (right-click the channel › Copy Channel ID). A raid night posted in game goes to the channel for its size: `"10"` for Barrow Deeps, `"20"` for Hyjal Summit, `"40"` for Onyxia's Lair, and `"other"` for any size you don't list. Events read from Discord get the raid size of the channel they're in. Leave them as they are to only bring Discord events into the game.
   - **leaderId**: your Discord user ID (right-click your name › Copy User ID). It's shown as the event's leader.
   - **templateId**: the Raid-Helper template for new events. `wowforever` is WoW Forever's.
   - **channels** (optional): Discord channel IDs to take events from. Empty means every event; if you list any, the raid channels above are always included.
   - **names**: Raid-Helper shows Discord names. If someone's Discord name isn't their character's name, map it here, with the surname if they have one: `"Bigdave": "Thorgrim Ironhide"`.
4. Check it: open a terminal in this folder and run `node coconomics-sync.js --test`.

## Every raid week

Double-click **Start Coconomics Sync.bat** and leave the window open while you play.

- Discord sign-ups: after it says "Synced", `/reload` in game.
- A raid night posted in game: `/reload` once so WoW saves it; the window says "Posted ... to Discord". `/reload` again a bit later and the night is linked to its Discord event.

`node coconomics-sync.js --once` syncs one time and exits.

## How sign-ups are matched

| Raid-Helper | Coconomics |
|---|---|
| A class or spec | Coming, with that class |
| Late, Tentative, Bench, Absence | Late, Tentative, Bench, Absent |
| Queued | Bench |
| Tank / Healer roles or specs | Tank / Healer, everything else DPS |

Someone who answers in game *after* signing up in Discord keeps their in-game answer. Answers given in game stay in game: they aren't copied to the Discord event.

Only raid nights **you** posted in game are sent to Discord, so two officers running this don't post the same night twice.
