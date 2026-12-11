# Knox Scanner

Knox Scanner gives a Build 42.22 multiplayer host one journal of the crew’s gameplay. The mod reports each player’s own observations to the server, which appends them to `Zomboid/Lua/KnoxScannerServer.txt`. One relay on the host can post the journal to Discord for Knox Country Radio. Players join normally after the host enables the mod.

## Multiplayer setup

Append Workshop item `3842315081` to `WorkshopItems` and `KnoxScanner` to `Mods` in the server configuration. Preserve existing entries. Restart the host with the updated Workshop item. The **Server Journal** sandbox option starts on.

Create a webhook in the destination Discord channel’s integration settings. Download the relay for the host’s operating system.

- macOS or Linux: [host-relay.py](https://raw.githubusercontent.com/fbserg/zomboid-mods/main/mods/knox-scanner/companion/host-relay.py). Run `python3 host-relay.py`. If your server uses a custom game cache, add `--cachedir PATH`.
- Windows: [to-discord.ps1](https://raw.githubusercontent.com/fbserg/zomboid-mods/main/mods/knox-scanner/companion/to-discord.ps1). Run `powershell -NoProfile -ExecutionPolicy Bypass -File .\to-discord.ps1 -ServerJournal`. For a custom game cache, add `-CacheDir PATH`.

Paste the webhook at the hidden prompt and leave the relay running. It resumes from its last acknowledged event after a restart.

With **Server Journal** on, the host collects every supported event from every connected modded client and credits player actions by character name. Weather, power, the helicopter and daybreak have no actor. Each player controls their own on-screen notes.

## Events

In personal-journal mode, Options, Mods, Knox Scanner controls the master switch, event categories and optional character names.

| Kind | Fires when |
|---|---|
| `death` | Your character dies |
| `bitten` | A new zombie bite |
| `hurt` | Health drops below half. Fires again after a recovery to 70 |
| `town` | You reach a different town |
| `landmark` | You walk into a police station, gun store, prison, fire station, pharmacy, hospital, clinic, Spiffo's, army storeroom, church, bank or school |
| `helicopter` | The helicopter event starts |
| `power` | The power grid shuts off while you play |
| `storm` | A thunderstorm, tropical storm or blizzard starts |
| `horde` | 40 or more zombies within 20 tiles, at most once per 6 game hours |
| `kills` | Every 100 zombie kills |
| `days` | Every 7th day survived |
| `trip` | A poll sees you board or exit a vehicle. Records the model, driver/passenger on entry, and origin on exit. |
| `fight` | Five or more new kills between consecutive game-minute samples. At a hundred-kill boundary the milestone takes precedence. |
| `breakage` | Equipment seen usable in the primary hand reaches zero condition. |
| `recovery` | Health reaches 70 after a reading below 50. |
| `label` | Rename a bag, map or food using the usual inventory menu. Records the old and new names once the change succeeds. |
| `skill` | Reach level five or ten in a skill. |
| `stash` | Items reach an outside container or the ground. Records the destination and item names. With names enabled, a renamed destination bag includes its type and custom label. |
| `meal` | A completed food action changes the food’s remaining hunger value. Reports the portion of a full item and its observed condition. |
| `craft` | Handcrafting yields inventory items. In MP, records new output IDs and selected ingredients the player consumed or depleted. |
| `fence` | A fence or high-wall climb ends one tile over or on the original tile. |
| `fall` | A local fall ends on a lower floor, or the player enters the fall-down state. |
| `injury` | The game reports fall, vehicle or weapon impact damage. |
| `engine` | A driver uses the start-engine action. Records the vehicle and fuel gauge when available. At the next poll, records a running engine if the same player is still at the wheel. |
| `clothing` | Clothing enters or leaves a worn slot. Names each garment that changed. |
| `farm` | You cross onto an area the map marks Farm or FarmLand. |
| `loot` | A transfer from an external container or a floor pickup puts an item in your inventory or bag. |
| `animal` | You inspect an animal carcass in the world, or the hutch door is open after your open-door action. The report cannot identify a killer, wound or escaped animal. |
| `daybreak` | The shared world-age day advances while you play. This anonymous marker can trigger a recap. |
| `request` | You press the "Request a broadcast" key. Unbound by default |

"Show a note" puts a short note above your character each time a line is written.

A line looks like this:

```json
{"username":"Knox Scanner","content":"\ud83d\udce1 horde | Muldraugh | day 12, 14:00 | A horde of about 45 zombies is closing in on a survivor.","kind":"horde","place":"Muldraugh","day":12,"hour":14,"text":"A horde of about 45 zombies is closing in on a survivor."}
```

`username` and `content` make the line a ready Discord webhook message. `kind`, `place`, `day`, `hour` and `text` are for every other tool. Personal events include the in-game minute and, in the host journal or when enabled in a personal journal, the survivor’s character name in both the text and a `character` field. Loot reports give the exact count followed by the quoted item name, including custom labels. Named multiplayer trip and ignition lines append the game’s vehicle ID, for example `[vehicle 43]`. The JSON record also includes `vehicle_id`. The ID applies within the current server session. World events remain anonymous. Vehicle changes and equipment damage between samples can go unseen.

## Single player and personal journals

Single player writes to `Zomboid/Lua/KnoxScanner.txt`. A multiplayer host can select the same personal-journal mode by turning off **Server Journal**. To forward a personal journal, run one of these scripts on that player’s computer and paste the webhook URL at the private prompt.

- macOS and Linux: `companion/to-discord.sh`
- Windows: `companion\to-discord.ps1`

The mod cannot post by itself, because game Lua has no network access.

## Other tools

- A Discord bot that reads the channel can keep a death counter, a leaderboard or a running story.
- OBS scripts or Streamer.bot can follow the file and fire an alert on a bite or a death.
- The same command can call a Home Assistant webhook instead of Discord.
- Appending the lines to a spreadsheet gives a timeline of each character.
- A language model and a voice can narrate the run from the lines.

## Add and remove

The runtime is `KnoxScanner/`. It has no dependencies and adds no world items. Removal leaves the text journal and the companion’s saved delivery position on disk.

## Limits

- Town borders are hand-drawn rectangles. Outside them the place reads "the countryside".
- The first game minute of a character records a baseline and reports nothing.
- Landmark and storm lines have logic tests only. No native run produced one.
- The helicopter check reads the game clock's helicopter schedule. Nobody has confirmed that a client on a live server receives that schedule.
- Every player's game reports the same helicopter, storm and blackout. A consumer should drop repeats.
- A Discord webhook was not available during development. The Discord message endpoint accepted the same line with its extra fields.

## Verification

Release qualification: `python3 tools/pz-test/check.py mods/knox-scanner` from the repository root. Results and limits are in [VERIFICATION.md](VERIFICATION.md). Decisions are in [DECISIONS.md](DECISIONS.md).

[Subscribe on Steam Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=3842315081). Source and bugs: [fbserg/zomboid-mods](https://github.com/fbserg/zomboid-mods).

## Artwork and release

[Release playbook](../../docs/releasing.md). Generated illustrations and their exact prompts are in [workshop/art](workshop/art/PROMPTS.md). Gameplay images are native captures from two connected clients in a disposable scene.
