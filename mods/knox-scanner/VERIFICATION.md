# Release verification

## 0.4.1 host coverage

Published [Workshop item 3842315081](https://steamcommunity.com/sharedfiles/filedetails/?id=3842315081) from commit `5a2d684`. Steam returned the expected owner, app, visibility, title, description, preview and gallery order. The three gallery image files and all 14 downloaded runtime files matched the release.

Two Build 42.22.2 clients used the downloaded mod on a disposable dedicated server with every personal control off. Each client produced all 30 supported event kinds in two rounds, including a fresh reconnect. The host wrote 120 rows. It credited character actions in 104 rows and left the 16 weather, power, helicopter and day-marker rows anonymous. Neither client wrote a personal journal. Three consecutive host writes took 2 ms at p95 against a 6 ms budget.

The host test exercised 14 observations via game state and callbacks and routed representative reports for the other 16 kinds. A separate multiplayer run exercised actual item pickups, drops, eating, crafting, driving and reconnect with the server journal switched off. A loopback HTTP receiver accepted all 120 host rows in order from the companion. The radio parsed every row and credited each character with two `Café @everyone` pickups. The Unicode assertion also checked the bytes in the host file independently of Lua source decoding.

The 45-zombie scan has a 0.0675 ms p95 budget. Three source runs measured 0.082, 0.066 and 0.068 ms. Two Steam-download runs measured 0.070 and 0.030 ms. The runtime and budget were identical across those runs. The full qualifying source report predates the fixture-only Unicode assertion. The final source and downloaded host receipts cover that assertion.

[Source qualification](../../docs/evidence/knox-scanner-0.4.1/qualification.json) · [Final source host receipt](../../docs/evidence/knox-scanner-0.4.1/final-source-host.json) · [Steam host receipt](../../docs/evidence/knox-scanner-0.4.1/downloaded-host.json) · [Steam gameplay receipt](../../docs/evidence/knox-scanner-0.4.1/downloaded-gameplay.json) · [Performance history](../../docs/evidence/knox-scanner-0.4.1/performance-history.json) · [Downloaded performance](../../docs/evidence/knox-scanner-0.4.1/performance.json)

## 0.4.0 shared multiplayer journal

Published commit `4964397` to [Workshop item 3842315081](https://steamcommunity.com/sharedfiles/filedetails/?id=3842315081). The public title, description, owner, visibility and preview matched the release. All three saved gallery images matched their public CDN copies. The Steam download identified itself as 0.4.0 and all 14 files matched `workshop/runtime-sha256.json`.

Before publication, two Build 42 clients produced four reports in the host journal across a reconnect, with named and anonymous reports and no personal journal on either client. Three consecutive host appends took 1 ms at p95. Two clients then ran the Steam download in personal-journal mode. The checks confirmed three credited butter pickups, a quarter of a fresh apple eaten, ten rags crafted from a sheet, driver ignition, and death isolation after a reconnect. The 45-zombie scan took 0.014 ms at p95 against a 0.0675 ms budget.

[Downloaded runtime receipt](../../docs/evidence/knox-scanner-0.4.0/steam-download.json) · [Measured performance](../../docs/evidence/knox-scanner-0.4.0/performance.json)

## 0.3.0 daily crew reports

Workshop item 3842315081 now reports mapped farm visits, confirmed loot pickups, inspected animal carcasses, observed hutch openings and a shared day marker. Build 42.22.2 counts each world day from 07:00 in-game. A hutch report confirms an open door. A carcass report names what the player examined. Neither records an escape, a killer or a wound.

The sublet suite passed 19 tests. Two clients on a disposable server used the multiplayer pickup menu to take separately named rolls of duct tape placed by the server. Each client wrote its own item name after the destination inventory contained the matching item ID. Both clients emitted an anonymous day marker when the fixture set the previous day one day behind the game clock, then completed the reconnect, death and performance scenarios. Farm visits and the animal reports have portable coverage. The test did not simulate a whole day of farm activity.

All nine files in the Steam download matched the source. The downloaded game clients passed the pickup, day marker, death and reconnect checks. The first post-publication run measured a 0.096 ms p95 scan for 45 zombies, above its 0.0675 ms budget. The repeat used the same download and budgets and measured 0.020 ms. The public listing text, title, owner, visibility and preview matched the source.

[Source qualification](../../docs/evidence/knox-scanner-0.3.0/qualification.json) · [Downloaded runtime](../../docs/evidence/knox-scanner-0.3.0/steam-download.json) · [Downloaded performance](../../docs/evidence/knox-scanner-0.3.0/performance.json)

## 0.2.0 automatic crew log

Published on December 8, 2026 to the existing Workshop item 3842315081. All nine files downloaded from Steam matched the source. Public listing copy, ownership, visibility and the existing gallery were checked against Steam.

Seventeen portable tests cover report formatting, optional character names, vehicle transitions, weapon breakage, the five-kill threshold, skill levels, and successful versus cancelled and unchanged renames. Two Build 42.22.2 clients ran the installed Workshop runtime, wrote named bag renames and injury recoveries, and completed the existing reconnect, death and performance checks. The rename probe called the vanilla UI completion handler with a real item. Trips, fight bursts, breakage, and skill milestones have portable coverage. The first downloaded run measured a 2.125 ms line-write p95 against the 2 ms budget. The full repeat kept the same release and budgets. The downloaded client measured a 0.125 ms line-write p95. The multiplayer test used a disposable server.

[Published qualification](../../docs/evidence/knox-scanner-0.2.0/qualification.json) · [Measured performance](../../docs/evidence/knox-scanner-0.2.0/performance.json)

## 0.1.0 first release

Published 2026-11-19 as [Workshop item 3842315081](https://steamcommunity.com/sharedfiles/filedetails/?id=3842315081). Build 42.22.2, revision 3d39148846. No dependencies.

Final qualification used `check.py mods/knox-scanner --published`, so its multiplayer gate hashed and staged the actual Steam download. Each run exited 0 with cleanup true. The full report is [qualification.json](../../docs/evidence/knox-scanner-0.1.0/qualification.json). Performance data is in [performance.json](../../docs/evidence/knox-scanner-0.1.0/performance.json).

- Portable (receipt 20261119T073155-8fbdb366ccaa): 14 tests pass on sublet. They cover the silent first poll, each event kind, the exact JSON line, the tick boxes and master switch, the note switch, cooldowns, the local-player death rule and quoted text. With the line write disabled, 7 of the first 11 failed.
- Static (receipt 20261119T073158-921b8dd31c87): the game's Kahlua compiler and API check pass on SERGBOOK.local. A renamed translation file and a missing method both fail as negative controls.
- Native and persistence (receipt 20261119T073204-ea72ca63eee4): a headless dedicated server that lists the mod loads the shared file, has no client options, writes no feed file and saves no mod data. The same holds after a full save and process restart.
- Multiplayer (downloaded runtime, receipt 20261119T073309-446bc374c442): two real clients on a loopback dedicated server. Each sees 14 translated tick boxes, the unbound key, the mod panel icon and three posters. The real `EveryOneMinute` hook records a silent baseline and then writes a kill milestone with its note. Each client then writes and reads back town, bitten, hurt, power, helicopter, days, request and horde lines from its own feed file. The horde is 45 real zombies spawned by the server. A tick box, the master switch and the note switch each silence their part. Beth restarts and reconnects: her feed file survives and her fresh baseline is silent. Alice dies for real and gets one death line. Beth's feed gets nothing from that death. The server counted zero mod network messages. All three client processes stayed hidden.
- Performance (receipt 20261119T073600-f26345640c96, Alice's client): switched-off poll 0.0005 ms (budget 0.005). Quiet poll 0.0055 ms (budget 0.05). Zombie scan 0.028 ms for 45 real zombies (budget 0.0015 ms per zombie). Line write 0.125 ms (budget 2). 20,000 polls retained 88.59 KiB of whole-JVM heap (budget 16,384). All are p95 of 31 batch means from a 1 ms clock. The slow-callback negative control fails the poll budget. The mod polls once per game minute and has no per-frame hook.
- Package: runtime-only ZIP SHA-256 44c73ee7c473d9bd8826a1d7ead3db197e1b34e56a414aeac2b10071f85dc861. Native Workshop validation and the hash-bound visual review pass.

Public Steam metadata reports result 1, app 108600, creator 76561198033173095, visibility 0 and banned 0. The title, the 4,750-character description and the preview bytes match the source exactly. The gallery is illustration, horde capture and options capture, and every public image byte matches. The Steam download matches all files in workshop/runtime-sha256.json.

Findings during development:

- The game's `getFileWriter` returns nil for any extension except ini, cfg, txt, log and json. The first native run crashed on `KnoxScanner.jsonl`. The portable fixture had accepted it. The feed is now `KnoxScanner.txt` and the fixture refuses other extensions.
- The first zombie scan read x and y for each zombie and took 0.134 ms for 90 zombies, over its 0.1 ms budget. One `DistToSquared` call per zombie took 0.036 ms for the same 90. The budget is now stated per zombie.
- The first performance probe ran its "quiet" polls beside the horde and wrote two stray horde lines. The quiet part now runs before any zombie exists, and both parts assert the real feed is untouched.
- Two test races were fixed. A client could see the other client's horde before its own quiet checks ended, so the server now waits for both. The real minute hook could write the horde line before the direct test poll, so the check counts lines across both.
- `addZombiesInOutfit` refuses to spawn in the shared zero-zombie fixture world and logs a warning per zombie. The fixture switches the sandbox option for the spawn and uses `createZombie`.
- The shell wrapper that routes Codex through the gateway has no image tool. The plain binary generated both illustrations.

Not verified: a landmark or storm line in a native run, a character walking across a town border, the helicopter schedule and storm start on a client of a live server, a real Discord webhook (the Discord message endpoint accepted the same line with its extra fields), the shipped shell and PowerShell scripts, Windows, and arbitrary mod lists.
