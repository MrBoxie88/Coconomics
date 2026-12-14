# Coconomics Sync

Brings your guild's **Raid-Helper** events and sign-ups from Discord into Coconomics.

WoW addons can't go online, so this small program runs on your PC while you play. Every two minutes it asks Raid-Helper for your server's upcoming events and writes them into the Coconomics folder. When you log in or `/reload`, Coconomics turns each event into a raid night with everyone's sign-up, role and class, and shares it with the guild.

Only an **officer's** game client turns the events into raid nights, so an officer runs this.

## Setup (once)

1. Install **Node.js** 18 or newer from nodejs.org (the LTS version).
2. Put this folder anywhere, for example `Documents\Coconomics Sync`.
3. Copy `config.example.json` to `config.json` and fill it in:
   - **serverId**: your Discord server's ID. In Discord: Settings › Advanced › turn on Developer Mode, then right-click your server's icon › Copy Server ID.
   - **apiKey**: in a channel of your Discord server, type `/apikey` to the Raid-Helper bot and copy the key. It's the *server* key, not the one from `/usersettings`. Keep it private: anyone with it can post events as your server.
   - **addonsFolder**: your `Interface\AddOns` folder (the default is WoW Forever's usual place).
   - **channels** (optional): Discord channel IDs to take events from, for example only `#raids`. Empty means every event.
   - **names**: Raid-Helper shows Discord names. If someone's Discord name isn't their character's name, map it here, with the surname if they have one: `"Bigdave": "Thorgrim Ironhide"`.
4. Check it: open a terminal in this folder and run `node coconomics-sync.js --test`.

## Every raid week

Double-click **Start Coconomics Sync.bat** and leave the window open while you play. After it says "Synced", `/reload` in game.

`node coconomics-sync.js --once` syncs one time and exits.

## How sign-ups are matched

| Raid-Helper | Coconomics |
|---|---|
| A class or spec | Coming, with that class |
| Late, Tentative, Bench, Absence | Late, Tentative, Bench, Absent |
| Queued | Bench |
| Tank / Healer roles or specs | Tank / Healer, everything else DPS |

Someone who answers in game *after* signing up in Discord keeps their in-game answer.
