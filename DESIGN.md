# Zombie Extraction Shooter — Design

A multiplayer PvPvE extraction shooter. Players live in a persistent **lobby** (shops, Tarkov-style stash, quests, loadout), then queue into a **raid** on an apocalyptic-Russia map: loot houses, fight zombies and other players, and extract with what they can carry. Dying in a raid loses the gear you brought and anything you found. The stash you left in the lobby is safe.

This is the design for the first versions, checked against current Roblox docs (cited inline). No gameplay is implemented yet.

## 1. Experience architecture

**One Universe, two Places, one repo.**

| Place | Role | Servers |
| --- | --- | --- |
| **Lobby** | Social hub. Stash, shops, quests, gear-up, queue pad. Always on. | Public servers (standard matchmaking). Soft cap ~30–50. |
| **Raid** | The match. Spawns, loot, zombies, PvP, extracts, raid timer. | **Reserved private servers**, one raid each, max **20** players. |

Why two places: the lobby stays up while a raid runs in isolation (its own streaming, NPC budget, and player cap). Why one repo: item defs, inventory math, and the DataStore schema must stay in lockstep.

**Rojo.** Two project files share `src/shared`:

- `lobby.project.json` (also `default.project.json`) — `src/lobby/{server,client}` + `src/shared`
- `raid.project.json` — `src/raid/{server,client}` + `src/shared`

In Studio, serve the place you are working on (`.\rojo serve` for the lobby, `.\rojo serve raid.project.json` for the raid) and connect the Rojo plugin to that place. After the Universe exists, put the two Place IDs in `Config` (lobby and raid). Until then they are placeholders.

**Teleporting a raid party (current API).** Do **not** use `TeleportService:ReserveServer`, `ReserveServerAsync`, `TeleportToPrivateServer`, or `TeleportOptions.ShouldReserveServer` / `ReservedServerAccessCode` — those are deprecated and should not be used for new work ([announcement](https://devforum.roblox.com/t/teleports-to-private-vip-servers-are-now-allowed/4963250), [TeleportOptions](https://create.roblox.com/docs/reference/engine/classes/TeleportOptions)).

From a **server** script only ([TeleportAsync is server-only](https://create.roblox.com/docs/reference/engine/classes/TeleportService)):

```lua
local options = Instance.new("TeleportOptions")
options.ReservedServerId = HttpService:GenerateGUID(false) -- first use creates the reserved server
options:SetTeleportData({ RaidId = raidId }) -- hint only; never items, cash, or loadout
TeleportService:TeleportAsync(Config.PlaceIds.Raid, players, options)
```

Reusing the same `ReservedServerId` GUID sends later arrivals to that same reserved server ([Teleport between places](https://create.roblox.com/docs/projects/teleport)). `TeleportAsync` returns a `TeleportAsyncResult` whose `PrivateServerId` matches the GUID.

**Passing loadout data safely.** Official docs: *“Don't pass secure data using [SetTeleportData]; the data is visible to the client and unencrypted.”* Teleport data is a hint (`RaidId` only). The lobby writes a **RaidSession** (see §2) to a DataStore (or a short-lived MemoryStore hash map) **before** the teleport. The raid server loads that record by `userId + raidId` and **ignores** client-supplied item lists from `Player:GetJoinData().TeleportData`.

Returning to the lobby is the same pattern in reverse: commit the raid result first, then `TeleportAsync` to the lobby Place ID (public server). A client-initiated `TeleportService:Teleport` is not recommended for new work.

## 2. Persistent stash and inventory

**Grid inventory (Tarkov-like).** Every item def has `W` × `H` in cells, a `StackMax` (ammo, meds, cash stacks), and optional inner grids (backpacks, rigs, containers). The stash is a large grid (start around 10×28; bigger stash upgrades later). A carried backpack is a smaller grid whose contents count toward extract weight. Items can be rotated 90°. All move/rotate/split/merge requests are **server-validated** (bounds, overlap, ownership, stack rules). Pure grid math lives in `src/shared` and is unit-tested under lune.

**Item instance IDs.** Every non-stack, and every stack instance, has a unique `InstId` (GUID). An `InstId` exists in **at most one** place at a time: stash, shop escrow, or a RaidSession. That is the core duplication guard.

**DataStore schema (sketch).** One profile per `userId`, session-locked with `UpdateAsync` (or ProfileStore's `StartSessionAsync`). Transforms must **not yield**. Versioned for migrations.

```
Profile v1
  Cash: number
  Stash: { W, H, Cells: { InstId, DefId, X, Y, R, Count, Rolled? } }
  Quests: { [questId]: { State, Step, Flags } }
  Stats: { Raids, Extracts, Kills, ... }
  Settings: { ... }
  SchemaVersion: 1
  Raid: nil | { RaidId, StartedAt }
```

**Session locking across teleports.** A lobby server and a raid server must never both hold a live write session on the same profile.

1. In the lobby, the player confirms a loadout. The lobby **removes** those `InstId`s from the stash, writes a `RaidSession` record `{ RaidId, UserId, Loadout, StashRevision }`, sets `Profile.Raid`, saves, and **releases** the profile session.
2. Teleport with `{ RaidId }` only.
3. The raid server **acquires** the profile (or at least the RaidSession). If `RaidId` does not match, or the session is missing, the player is sent back to the lobby with no items granted. It does not trust teleport data.
4. **Extract:** merge extracted items + leftover loadout into the stash (fit what fits; overflow goes to a “message” inbox so nothing is duplicated or silently deleted), clear `Profile.Raid`, delete the RaidSession, save, release, teleport to lobby.
5. **Death / MIA:** stash is unchanged (already stripped of the brought gear), clear `Profile.Raid`, delete the RaidSession, save, teleport to lobby.
6. **Disconnect mid-raid:** start a short reconnect window (same `ReservedServerId`). If they do not return before the raid ends, treat as death.

**Crash / double-grant protection.** If the lobby already wrote `Profile.Raid` but the teleport failed, the player still has a RaidSession and an empty hole in the stash — a “recover loadout” path on the next lobby join puts the items back and clears the raid flag, but **only** if no raid server has acquired that `RaidId`. A generation / `StashRevision` counter makes a late write from a dying lobby session a no-op.

## 3. Shops and currency

One account currency for now, **"Rubles" (`Cash`)**, stored only on the profile (never inferred from the client). The lobby shop is a vendor NPC + `ScreenGui` catalog. Buys and sells are server-side: price from the item def, `UpdateAsync` debit/credit, items enter or leave the stash with new or retired `InstId`s. Sold raid loot is how you get rich. Stock can be unlimited in M1; limited vendor inventories are a later knob.

No Robux shop is designed until Luke decides (see open questions). If one is added, use `MarketplaceService:BindReceiptHandler`, idempotent on `PurchaseId`, and never grant from `PromptProductPurchaseFinished`.

## 4. Quests, including the tutorial

Quest defs are data: `{ Id, Title, Steps: { { Kind, Target, Text } }, Rewards }`. Progress is on the profile. Quest givers are tagged lobby parts with a `ProximityPrompt`. The server validates step completion (entered zone, opened stash, bought X, equipped a loadout, stood on the queue pad, extracted once, etc.). The client only displays the current step.

**Tutorial quest** (`Tutorial_Welcome`) starts on the first join and walks the player through the loop:

| Step | Where | What they learn |
| --- | --- | --- |
| 1. Wake up | Lobby spawn | This is the safe hub; raids are elsewhere; death in a raid loses brought gear, not the stash. |
| 2. Stash | Stash booth | Grid inventory: move, rotate, stack. The stash stays here. |
| 3. Shop | Vendor | Buy/sell for rubles. Prices are server-authoritative. |
| 4. Quest board | Quest giver | Optional jobs, rewards, how to track a quest. |
| 5. Gear up | Loadout bench | Equip backpack, armor, clothes, primary, secondary, ammo, meds for the next run. |
| 6. Queue | Queue pad | Walk in; someone presses Start; 2-minute countdown; up to 20 players. |
| 7. Raid | Raid | Spread spawns, grey Russia, loot in houses, other players are a threat, zombies are a threat. |
| 8. Loot | A marked house container | Search containers; everything you pick up is at risk until you extract. |
| 9. Extract | An extract zone | Survive the extract timer; you keep what you leave with. (The tutorial raid can be a guided, lower-threat instance or the first public raid — decide in M1.) |

Rewards: a small starter kit (weak pistol, a stack of ammo, a bandage, a little cash) delivered to the stash on completion, so a failed first raid is not a brick wall.

## 5. Loadout slots

At the gear-up bench the player builds a **raid loadout** from the stash. Slots, all optional except that an empty-handed run is allowed but foolish:

| Slot | Accepts |
| --- | --- |
| Backpack | Pack defs; its inner grid holds loot and loose ammo/meds |
| Armor | Armor vests / plates (damage reduction, movement penalty later) |
| Clothing | Visual + light protection (coats, helmets can be a sub-slot later) |
| Primary | Long guns |
| Secondary | Pistols / melee |
| Ammo | Boxes/stacks compatible with equipped guns, also placeable in the pack |
| Meds | Bandages, kits, painkillers |

The server checks: item is in the stash, def matches the slot, gun/ammo caliber compatibility, pack capacity. Confirming the loadout is what starts the §2 raid lock (items leave the stash). Unequipping before Start puts them back.

## 6. Queue pad

A physical lobby volume (tagged parts). Standing in it is “in queue.”

- The **2-minute countdown starts only when a player already in the pad presses Start** (ProximityPrompt or UI). Not on the first walk-in.
- **Max 20.** Further players cannot join that party; they can start a new pad party (M2 can be one pad; later, multiple concurrent parties).
- **Join** is allowed until the countdown hits 0, if there is a free slot.
- **Leave** (walk out, disconnect) removes them. If the starter leaves and the pad is empty, cancel the timer. If others remain, the timer keeps running.
- At 0, with at least one player still on the pad: freeze joins, write RaidSessions, teleport the party to a new reserved raid server.
- Failures (teleport error, session write error): refund the loadout into the stash and notify; do not start a half-written raid.

## 7. Raid

A fairly large greybox (M2) that later reads as a slice of apocalyptic Russia (M6): a village / small-town block, spread far enough that **20 players do not all land in the same courtyard**.

- **Spawns:** at least 20 points, pre-authored, minimum spacing enforced in data (and unit-tested). Assign shuffled, uniquely. Teams/squads, if added later, spawn in clusters with the same spacing *between* clusters.
- **Raid timer:** a visible global clock (length is an open question; start with something like 25–35 minutes). When it hits 0, open extracts close; anyone still in the raid is MIA (death rules).
- **Extracts:** 2–4 static zones, maybe one that is “always open” and one that is conditional later. Enter, stay for a short channel (e.g. 8–10 s, cancelled by damage or leaving the volume), then commit and teleport back.
- **Death:** the player’s loadout and carried loot drop as a lootable bag (or despawn on a timer). They spectate briefly, then return to the lobby with the stash they left behind.
- **Streaming:** `Workspace.StreamingEnabled` with a generous radius so houses and extracts don’t pop in mid-fight.

## 8. Loot

Most loot lives **in houses and other containers**, not sprinkled on the open ground.

- Containers are tagged (`ZE_Loot`), have a container type (`Cabinet`, `Safe`, `Body`, `Crate`, `WeaponBox`), and a seed. The **server rolls** the loot table on first open (or on raid start) and remembers it for that raid. Clients never “I found an AK.”
- Tables: `{ DefId, Weight, Min, Max, Rarity }` with rarities Common / Uncommon / Rare / Epic. Money, weapons, ammo, armor, meds, junk valuables (sellable). Safer rooms and locked containers have better tables.
- Searching takes a short channeled time. Items go into the player’s pack/pockets if they fit; otherwise “no space.”
- World drops (player bags, maybe weapon pickups) use the same `InstId` rules.

## 9. Zombies

**Server-authoritative, lightweight, pooled.**

- The server owns position, target, and damage. Clients render and predict locally; they do not award hits.
- Pool of rigs (or simple hulled models) recycled from `ServerStorage`. A **budget**: e.g. cap active zombies (around 40–60 to start), spawn in rings around players and around loot buildings, despawn far away, sleep when no one is near.
- AI is cheap: sight/hearing cones, chase, attack cooldown, wander. No navmesh gymnastics in M4; use `PathfindingService` only when needed and never every frame.
- Damage to players is applied on the server. Zombies do not loot; they are a pressure system so camping a house has a cost.

## 10. Guns

**Hitscan, server-validated, with lag compensation.** The client fires immediately for feel (muzzle, recoil camera) and sends `{ ShotId, Origin, Direction, ClientTime, WeaponInstId }`. The server:

- Checks the weapon is in the loadout, mag has a round, fire rate / burst, and origin is near the character (with a lag-adjusted tolerance).
- Rewinds other characters (and zombie hulls) along a short position history to `ClientTime` (clamped) and raycasts that snapshot.
- Applies damage from the ammo def (head / body / limb multipliers, armor reduction). Rejects impossible shots. Rate-limits the remote.

Recoil and spread are defined on the weapon def and simulated the same way on client (for the crosshair) and server (for the actual ray). Reloading and chamber state are server-side. **Ammo types and attachments** (sights, mags, suppressors) are data-ready but scheduled after the core gun loop works. Input uses the **Input Action System** (`InputContext` / `InputAction` / `InputBinding`), not `ContextActionService`.

## 11. Art direction

**Apocalyptic Russia, mostly grey.** Overcast, cold, tired — not neon, not military-shooter gloss.

- Architecture: panel-block **khrushchyovka**, brick *stalinka* courtyard shells, wooden **dachas**, sheds, a shop kiosk, birch and bare trees, rusted playgrounds, icy lots, telephone poles, Lada-like wrecks. Decals: faded Cyrillic signs, peeling paint, Soviet-era posters. Palette: concrete grey, dirty snow, rust, olive, dark wood, a little institutional green and red for signs.
- Lighting: `Lighting.LightingStyle = Soft` (do not set deprecated `Lighting.Technology`). Heavy **Atmosphere** (haze, low contrast sky), **desaturated ColorCorrection**, muted bloom, no golden sunset. Daylight is flat and dim; interiors are darker and use modest warm fixtures.
- Audio: wind, distant dogs, wood creaks, sparse gunfire echo — future work, and use the modern `AudioPlayer` / `Wire` / `AudioEmitter` graph, not discouraged `Sound` objects, for new audio.
- **Assets:** prefer official / verified Creator Store kits (trees, furniture, guns as *meshes only*). **Vet every inserted model** for hidden scripts (`require` with asset IDs, `getfenv`, disabled or hidden Scripts). Build the greybox first (M2), art pass last (M6).

## 12. Anti-exploit basics

- All remotes: type-check, finite numbers, rate limits, distance / volume checks, “do you own this `InstId`?”
- Never trust the client for loot, hits, cash, quest completion, extract success, or shop prices.
- Teleport data is not a source of truth (§1–2).
- Movement: server sanity on speed and extracts (must remain in the zone).
- One profile session at a time; `InstId` uniqueness; stash revision.
- Hook `BindToClose` and player removing so a lobby or raid shutdown still commits or safely rolls back a mid-flight raid lock.

## 13. Milestone plan

| Milestone | Ships |
| --- | --- |
| **M1** | Lobby greybox: spawn, stash UI (grid), shop stub, quest giver, gear-up bench, tutorial quest skeleton (steps 1–5 completable). Profile load/save + session lock. No raid yet. |
| **M2** | Queue pad (Start + 2-minute timer, max 20, join/leave). `TeleportAsync` to a reserved raid server with `ReservedServerId`. Raid greybox: spread spawns, a few house shells, one extract, a raid timer, return-to-lobby. RaidSession handoff (no loot economy yet). |
| **M3** | Guns: one primary + one pistol, hitscan + lag compensation, recoil, mags, HUD ammo. PvP damage. Input Action System bindings. |
| **M4** | Zombies (pooled, budgeted AI) + loot containers and tables in houses. Searching, pack capacity. Player death bags. |
| **M5** | Full extract and death persistence: stash merge, MIA-on-timeout, reconnect window, teleport-fail recovery, duplication tests. Tutorial steps 6–9 close the loop. |
| **M6** | Art pass: grey Russia kit, atmosphere and color grade, houses dressed, audio pass, animation polish. Balance pass on loot and zombie density. |

## 14. Open questions (only Luke can answer)

These are deliberately not decided in this doc:

1. **Permadeath of brought gear only, or an insurance mechanic?** (e.g. pay to have some slot returned if nobody looted your body.)
2. **Raid length** and whether extracts stay open the whole time.
3. **Solo only, or squads?** If squads: size, friendly fire, shared vs personal extracts.
4. **Robux shop?** (cosmetics only is the safe default if yes). Gamepass vs developer products.
5. Experience **name**, and whether the tutorial is a safe private raid or the first public one.
6. **First-person, third-person, or both?** This drives camera, gun models, and mobile/gamepad feel.
7. Target **platforms** (PC / console / mobile). Gunplay on touch needs a different HUD if mobile matters in v1.

## Sources

- [Teleport between places](https://create.roblox.com/docs/projects/teleport)
- [TeleportService](https://create.roblox.com/docs/reference/engine/classes/TeleportService) / [TeleportOptions](https://create.roblox.com/docs/reference/engine/classes/TeleportOptions)
- [Data stores](https://create.roblox.com/docs/cloud-services/data-stores) — `UpdateAsync`, session locking, no yielding in transforms
- [Memory stores](https://create.roblox.com/docs/cloud-services/memory-stores) — optional short-lived RaidSession / matchmaking
- [Input Action System](https://create.roblox.com/docs/input/input-action-system)
- [LightingStyle](https://create.roblox.com/docs/lighting) — use instead of deprecated `Lighting.Technology`

## Decisions from Luke (Dec 2, 2026)
- Death: an insurance option lets you get some brought-in gear back, as long as no one looted your body.
- Squads are supported.
- Raids last 30 minutes.
- Camera is first-person.
- PC only at launch.
- Robux shop sells cosmetics only.
