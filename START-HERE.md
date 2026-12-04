# Daily Studio commands (Windows PowerShell)

This repo is **two places in one Universe**: a lobby and a raid. They share `src/shared`. See DESIGN.md for the plan.

Repo: https://github.com/Himo747/Outlive-the-Horde (public).

After you clone (once):

```
cd $HOME\Documents
git clone https://github.com/Himo747/Outlive-the-Horde.git
cd Outlive-the-Horde
```

If `rojo` is not on your PATH, copy the Rojo setup you already use for the gas station game, or install [Rokit](https://github.com/rojo-rbx/rokit) and run `rokit install` in this folder (`rokit.toml` pins Rojo 7.7.1).

## Start a session (lobby) — this is the usual way to play in Studio

```
cd $HOME\Documents\Outlive-the-Horde
git pull
.\rojo serve
```

That serves `default.project.json` (the lobby). Open a blank or lobby place in Roblox Studio, click **Connect** in the Rojo plugin, and press Play.

The camera is locked first-person. That pins the cursor to the center of the screen so you can look around. **Hold Left Alt** to free the cursor (or just open a menu — stash, vendor, bench, quests, party invite, loot window, or the in-raid inventory). Release Alt / close the menu to look around again. World prompts (E / ProximityPrompts) still work either way.

In a raid: **Left Shift** hold to sprint (stamina bar at the bottom; it must refill past a threshold to start again). **Tab** or **I** opens your gear and backpack (free cursor; move items, Drop, Use meds). Shots have tracers, muzzle flash, impact effects, and 3D gun sounds; other players hear/see your shots too.

**You do not need to publish a Universe to test the loop in Studio.** `Config.PlaceIds` are still `0`. The lobby runs an **in-place raid**: after the countdown the character is moved to a grey Russian town about 2800 studs away (fenced so you can't walk back), and extract/death drops you back on the courtyard spawn. Profiles, insurance, loot, and quests all commit in this same Play session.

Studio-only shortcuts:

- Queue countdown is **8 seconds** (live will be 120). See `Config.Queue.StudioCountdownSeconds`.
- If API Services are off (typical for an unpublished place), profiles are **in-memory**. The cash HUD shows "not saved". Stopping Play wipes the stash; enable API Services and publish if you want DataStores.

## Start a session (raid place, optional)

```
cd $HOME\Documents\Outlive-the-Horde
git pull
.\rojo serve raid.project.json
```

Open a **separate** Studio place, Connect, Play. This is a **sandbox raid**: you spawn in the town with a practice Makarov so you can shoot, loot, and fight zombies (the sandbox is the only place a free gun is handed out — a real raid gives you exactly what you equipped, so nothing equipped means you go in **UNARMED**). Extract/death **do not** write a lobby profile. Use the lobby in-place path above to test stash commits.

## Get an update while Rojo is running

Open a second PowerShell window:

```
cd $HOME\Documents\Outlive-the-Horde
git pull
```

Rojo picks it up automatically. If the update changed `default.project.json`, `lobby.project.json`, or `raid.project.json`, press Ctrl+C in the Rojo window and run the same `.\rojo serve` command again.

## Building pack (lobby + raid)

Your buildings live in your Studio place under `ReplicatedStorage.Assets` (any subfolder is fine; `ServerStorage.Assets` works too). Rojo doesn't manage that folder (`$ignoreUnknownInstances`), so nothing is wiped by `rojo serve`. The server finds Models by name (case and spacing don't matter):

- **`Lobby Building 1`**, **`Lobby Building 2`**, **`Lobby Building 3`** replace the generated courtyard blocks. Building 3 (the L) goes in the **north-west corner** with its inside corner ~20 studs from the stations and its two arms along the north and west edges; the server finds the L's notch with a grid of downward rays and turns it to fit. Building 1 goes on the **east** side and Building 2 on the **south** side, ~20 studs out from the stash/queue pad (`Config.Buildings.LobbyStationGap`), with their front facade toward the courtyard. The lot shrinks to wrap them (plus `LobbyLotMargin`) and gets an invisible wall at its edge. The front facade is the side with the most door-named parts, then ray-detected doorways, then windows/balconies/yard clutter, then the longest side; Output prints each building's chosen front and why. A missing building falls back to the old generated block on that side, with a warning.
- Every Model with **`(interior)`** in its name replaces the generated raid houses. They are laid along both sides of the cross roads with the **door side facing the road** (a part or model named Door/Entrance marks the door; otherwise the model's front, -Z / LookVector, is used). They never overlap each other, the roads, the extract pads, or player/zombie spawns; any that don't fit are left out and listed in Output. Each distinct model gets a spot first, then leftover frontage is filled with repeats at a different spot (up to `Config.Buildings.RaidMax`, default 18). The layout is fixed per raid id. Trees are placed **after** buildings and keep clear of them and the roads.
- **Crates:** after placing a raid building the server raycasts a grid inside it to find floor under a roof (multi-storey works) and measures the interior floor area. Crates (Crate / Cabinet / Weapon box / Safe, same loot tables as before) go against walls, never in doorways and never clipping walls or each other — about one per 120 square studs, 1 to 8 per building, with some randomness. The loot "inside the house" check uses the building's bounding box.
- Parts are anchored, so zombie pathfinding treats the walls as obstacles. (Doors: see the Doors bullet below.)
- **Level with the ground:** every building is placed by the bottom of its real geometry (invisible helper parts ignored; yaw only, never tilted). A foundation that hangs below the door threshold (up to `FoundationMax` studs) is sunk so the threshold sits on the ground. A 5x5 grid of rays under the footprint finds the ground (median; if it is uneven Terrain, the terrain is filled up to the high point).
- **Doors:** the server probes a copy of each model with horizontal rays for ground-level doorways (a 2.5-8 wide, 5.5-11 tall gap with a lintel). Door-named parts/models (Door, Entrance Door, ...) at ground level become hinged doors in place; any other doorway gets a new wooden door panel. All use the existing door system (E to open/close, creak, zombies bash closed doors).
- Studio overrides (number/string attributes on the Model in Assets): `ZE_Front` = `"+X"`, `"-X"`, `"+Z"` or `"-Z"` if a building faces the wrong way; `ZE_Yaw` = 0/90/180/270 on Lobby Building 3 if the L lands the wrong way round.
- Tip: give each Model an upright pivot (PrimaryPart or WorldPivot) — a tilted pivot places the building tilted (Output warns).

Output to look for: `[ZE] Buildings (lobby): lobby 1=yes 2=yes 3=yes; N interior model(s): …`, a `Buildings: <name> WxHxD studs, front … (reason) [per-side scores], N doorway(s)` line per measured model, one `Lobby Building i at (x, z) yaw … doors …` per lobby building, and in the raid one line per building (`ground …, doors D (P from the pack, C cut into doorways), interior ~A sq studs …, C crate(s), front …`) plus `[ZE] Buildings: raid placed N (U of M models), K crates; skipped (no room): …`.

## Place the buildings yourself (Workspace.Layout)

Buildings from `Assets` are normally cloned when the game starts, so edit mode shows nothing. To put them exactly where you want, drop copies into two folders that Rojo never wipes (`Workspace` is `$ignoreUnknownInstances`), and use the guides Rojo draws for you.

**Guides:** `Workspace > Layout > Guides` (synced by Rojo, deleted when you press Play, so they never reach players). Thin, non-colliding, semi-transparent parts, locked so you don't drag them by accident (select with the Explorer). In the lobby place (the usual setup) there are two folders:
- **Lobby** (around the origin, lot top at y = 1.5): grey lot (270 x 270 default; it shrinks/grows to wrap your buildings at runtime), white lot edge, blue **stations area** outline plus one blue pad per station (player spawn, stash, vendor, gear bench, queue pad, NPCs), yellow line = the keep-out ring that auto-placed lobby buildings stay outside of.
- **Raid (in-place, +2800 Z)**: the raid map as it appears in Studio in-place mode, centred at Z = 2800 (ground top at y = 0.75): grey ground, white outline of the fenced bounds, dark **roads**, green **extract pads** (inner box) with a green outline for the clearance margin, cyan discs = player spawns, red discs = zombie spawns.
In the raid-only place (`raid.project.json`) the same raid guides are at the origin (folder **Raid**).

**To place:**
1. `.\rojo serve`, connect, and look at `Workspace > Layout`. You'll see empty folders **Lobby** and **Raid**, plus **Guides**.
2. Copy a Model from `ReplicatedStorage.Assets` (Ctrl+C) and paste it into `Workspace > Layout > Lobby` (or `Raid`). A paste or drag into the folder is fine; you may also use sub-folders. Move and rotate it with the normal Studio tools to sit on the guides. Raid positions are real world coordinates, so place raid buildings around Z = 2800 (the guides show where).
3. **Lobby:** name the copies `Lobby Building 1`, `Lobby Building 2`, `Lobby Building 3` (a trailing copy number like `Lobby Building 2 2` is fine; names are matched like in Assets). Any slot you don't place is still auto-placed; if all 3 are in the folder, nothing is auto-placed. Extra Models in `Layout.Lobby` are kept too.
4. **Raid:** any Model in `Layout.Raid` is used. Keep their original names (`... (interior)`) if you want auto-fill to know which model types you already placed.
5. Press Play. Output prints one `Layout.Lobby '...' in place ...` or `Layout.Raid '...' in place ...` line per building (position, yaw, doors, interior area, crates).

**What the game does with them:** each building is used exactly where you put it. It is not re-cloned and not moved. The same processing as auto-placed buildings runs on it: hinged doors (door-named parts converted, other doorways cut), crate/interior scan and fresh crates every raid (raid only), the inside-the-house loot check, trees keep clear of it, and zombies path around it. Rotate them any angle; walls at 45 degrees will measure less precisely than multiples of 90.

**Optional attribute** on a building Model: `ZE_SnapToGround` = true (boolean) drops it vertically onto the ground at start (default false: it stays at the height you set). Position and rotation are never changed.

**Raid auto-fill:** `Config.Buildings.RaidAutoFill` in `src/shared/Config.luau`, default `true`. On = the `(interior)` models you haven't placed are auto-placed around yours along the roads (they avoid your buildings), up to `RaidMax` in total. Off = only your placed buildings are used (no auto buildings). Change the value, save, and Rojo syncs it.

**Warnings** (Output, orange text, building is left where it is): overlaps a road, an extract pad, a player or zombie spawn, another hand-placed building, the lobby stations area, or sticks out of the fenced raid map. Fix by nudging it.

**If the guides ever look wrong** after you change `Config`/`RaidLayout`: run `lune run tools/gen-guides` (also run by `./check.sh`) and commit the regenerated `assets/guides/*.model.json`. If you move a lobby station in `MapBuilder.luau`, update `LayoutGuides.LobbyStations` to match.

**Restart Rojo once** after pulling this update (project files changed): Ctrl+C, then `.\rojo serve` again. After that, nothing wipes your Layout folders.

Ground: the raid map is dark green Grass; the lobby courtyard is grey concrete. Tweak `Config.Ground.GrassColor` (RGB, default 38, 58, 30); `LobbyGrass = true` paints the lobby lot grass too, `Snow = true` brings back the white dusting. Roads stay asphalt.

## Tree pack (foliage)

The greybox no longer places placeholder trees or bushes. When you drop a tree pack in the folder below, the server scatters clones **in the raid town only** (the lobby courtyard stays clear). A single tree Model in the Trees folder is enough — every planted tree is a clone of that one, with mid-biased random scale (`Config.Foliage.ScaleMin`–`ScaleMax`, default 0.6–1.8), a random yaw, and a slight lean (`TiltMax`, default 3°). Placement uses Poisson-disk spacing, a raycast onto the ground, and a keep-out around roads, buildings, extracts, and spawns. The layout is deterministic for a given raid id. If the folder is missing or has no Models, nothing is placed and the Output window prints one `[ZE] No foliage pack found` hint.

Pack meshes are not used for collision (their leaf/crown hitboxes are often a huge box, and `CollisionFidelity` cannot be changed at runtime). Every visual part is set `CanCollide`/`CanQuery`/`CanTouch` false, so you can walk and shoot through leaves — except the `TrunkCollider` part, which the strip pass must never disable. Each **tree** gets an invisible anchored Default-group **block** at the trunk after the model is scaled, tilted, and pivoted (so a 1.8× tree gets a larger collider than a 0.6× one). Radius is `max(bboxX, bboxZ) * Config.Foliage.TrunkFraction` (default 0.12), clamped 1–8 studs. The collider is centred on the model's bounding-box (or a named Trunk/Log/Stem part if one exists), starts 2 studs below the ground hit, and rises to `min(bbox height, 40)` studs above ground. That barrier blocks walking, zombie pathfinding, and bullets; bushes have no collision. Models taller than 8 studs are always treated as trees, even if they were in the Bushes folder. The server also walks Workspace and puts the same barrier on pack trees that were hand-placed or inserted by the kit (it will not touch ZE_ models, characters, or greybox houses). After a raid starts, the Output window should show `[ZE] Foliage: placed N trees, M colliders, K bushes; workspace trees processed W` and always `[ZE] Foliage collider sizes: min/avg/max radius A / B / C` — if M is 0, the pack isn't being seen. In the in-place raid, an orange 'COLLIDER TEST' pillar sits just off the town square; you should bump into it. To tweak one species, select the pack Model and set number attributes **`ZE_TrunkRadius`**, **`ZE_TrunkOffsetX`**, and/or **`ZE_TrunkOffsetZ`** (studs at the model's scale 1; the placer multiplies them by the random scale and rotates the offsets with the tree). Or change `Config.Foliage.TrunkFraction` / `TrunkRadiusMin` / `TrunkRadiusMax` for every tree. To see the barriers in Studio, set `Config.Foliage.DebugColliders = true` (they render at 50% transparency) and start a raid. Output will also print one line per tree: radius, centre offset from the pivot, and bottom/top Y.

### Preferred: insert the pack in Studio (survives `rojo serve`)

1. In the Explorer, under **ReplicatedStorage**, you should already see an `Assets` folder with a `Foliage` child (Rojo creates this). If you prefer to keep the pack only in the saved place, you can also create `ServerStorage.Assets.Foliage` by hand — ServerStorage is **not** in the Rojo project at all, so Rojo will never touch it.
2. Make two subfolders under `Foliage`: **Trees** and **Bushes**.
3. Insert your pack and move each tree/bush **Model** into the matching subfolder (one Model per plant).
4. Save the place (Ctrl+S).

Rojo will not delete these. Official Rojo 7 rule: `$ignoreUnknownInstances` defaults to **true** on project nodes that have no `$path` (so unknown children of `ReplicatedStorage` are kept), and this repo also sets `$ignoreUnknownInstances: true` on `ReplicatedStorage.Assets.Foliage` even though that folder *is* mapped from disk (`assets/foliage`). A `rojo serve` therefore leaves Studio-inserted models in that folder alone. They live in the **saved place**, not in git — a brand-new blank place will start with an empty Foliage folder until you insert the pack again or use the `.rbxm` option below.

### Alternative: export `.rbxm` into the repo (survives a fresh place + git pull)

This is the option that Rojo *does* sync, and the one to use if you want the pack on another machine or in a new blank place without re-inserting it.

1. In Studio, right-click each tree/bush Model → **Save to File** as a `.rbxm`.
2. Put the files here (names can be anything):

```
assets/foliage/Trees/Birch.rbxm
assets/foliage/Bushes/Shrub.rbxm
```

3. `git add` / commit them if you want them in the repo, then `.\\rojo serve`. Rojo maps `assets/foliage` onto `ReplicatedStorage.Assets.Foliage`.

Do **not** drop the files under `src/` — only paths listed in `default.project.json` / `raid.project.json` are synced.

### What each model needs

- It must be a **Model** (not an ungrouped MeshPart, and not a loose Folder of parts). The placer uses `Model:ScaleTo` and `Model:PivotTo`.
- A **PrimaryPart** at the trunk base is recommended so the pivot is obvious. If it's missing, the placer still plants the model by the bottom of its bounding box, so a slightly off-centre pivot is fine.
- Anchor the parts. Clones are also anchored, visual parts are made non-collidable, and `ModelStreamingMode` is set to Atomic so a tree streams in as one piece. Hidden scripts on the pack are stripped from clones. Optional: set `ZE_ScaleMin` / `ZE_ScaleMax` on a Model to override the global scale range for that species, and `ZE_TrunkRadius`, `ZE_TrunkOffsetX`, and `ZE_TrunkOffsetZ` (numbers, studs at scale 1) if that species' collider feels too fat, too thin, or off-centre.

## Done for the day

1. Stop the game in Studio.
2. Click Disconnect in the Rojo plugin.
3. Press Ctrl+C in the Rojo window.
4. Save the place (Ctrl+S). That saves things you built by hand (maps, lighting, inserted assets). The greybox maps are built at runtime, so a blank place is fine.

---

## How to test (lobby Play Solo)

Camera is locked first-person. All of this is server-checked; the UI only sends requests.

### M1 — lobby

1. You spawn in a grey panel-block courtyard (overcast light). The cash HUD should show **5000 ₽** and a tutorial quest.
2. **Talk** to the quartermaster (mannequin labeled QUARTERMASTER). Quest advances.
3. **Open the stash** (metal cage). Drag items, press **R** to rotate a held item. Esc closes.
4. **Buy** something from the VENDOR (even bread). Right-click a stash item at the vendor to sell.
5. **Gear-up bench**: right-click stash items to equip (backpack, clothing, Makarov, ammo, meds). Confirm loadout — a backpack is required. Optionally click **Insure loadout** (premium is charged when the raid actually starts, if you can afford it).
6. **Party** (multi-client / local server): type a name in the party box and Invite; the other player Accepts. Max 4. Session-only, not saved.
7. Walk onto the **yellow queue pad**. The quest should advance. The HUD shows `QUEUE n/20 · press Start on the pad`.

### M2 — queue + raid

1. Stand on the pad and use the proximity prompt **Start raid countdown**. The 2-minute countdown (8s in Studio) starts only then, not when you walk in. Leave the pad to drop out; if the pad empties, the countdown cancels. Max 20. Squadmates not on the pad stay behind and get a toast.
2. When it hits 0 you are moved to the **raid town** (your `(interior)` buildings along the roads, dark green grass, two green EXTRACT pads — **Rusted Tram Depot** (west) and **Kolkhoz Grain Silo** (east) — and a 30:00 timer). Spawns are spread around the edge.
3. Walk into a green extract and **stand still for 8 seconds** (taking damage resets the hold). You return to the courtyard. Equipped loadout (and any loot, see M4) is committed back. Death (or the 30-minute timeout) drops a body bag; uninsured brought gear is lost; insured gear returns **after the raid ends** if nobody looted those items off the bag.
4. Tutorial steps Raid and Extract complete on this path (Loot completes when you search a container).

### M3 — guns (raid only)

1. Equip the **Makarov** and **9x18 ammo** at the bench (and a backpack), then enter a raid. (Go in with nothing equipped and the HUD shows **UNARMED** — no free pistol; 1/2 do nothing.) The vendor also sells an **SKS** and an **AKM** if you have the roubles.
2. **Left click** fire, **right click** hold ADS (tighter spread, FOV tightens, viewmodel pulls in). You should see a tracer and muzzle flash and hear a gunshot (pitch varies per shot; sounds roll off with distance). **R** reloads — the viewmodel tilts, the mag drops out and seats, and ammo updates when the reload finishes. An empty mag is a longer reload than a tactical one; sprinting or switching weapons cancels it. Empty click is a dry-fire (press R; it no longer auto-reloads). **1** / **2** switch primary / secondary. Ammo HUD is bottom-right (`7/24`).
3. **Left Shift** hold to sprint (first-person stays on, FOV kicks out slightly). You can't fire or ADS while sprinting. A stamina bar sits at the bottom-center; after it empties you must wait for it to refill past the tick before sprinting again. A heavy pack (4+ carry items) sprints slower.
4. **I** or **G** opens your equipped slots and backpack grid (Tab is also bound, but Roblox's player list often eats Tab — the player list is disabled in a raid). A hint is on the bottom-right of the HUD. Use a bandage / AI-2 to heal over a few seconds; Drop tosses an item onto the ground as a searchable pile. **F3** toggles a debug overlay (which client modules started, zombie AI/distance). If something is still broken, screenshot the overlay and the Output window (`[ZE]` lines).
5. The square in town has three red **TARGET** dummies — shoot them until they say DOWN. Hits show a damage number (HEAD if a headshot) plus a blood or spark burst on the surface. A flak vest reduces incoming player damage.
6. PvP is **on in the raid**, **off in the lobby**. Squadmates are not damaged (`FriendlyFire` is false). Shots are validated on the server (mag, rate, origin near your head, lag compensation on other players). Other players see your tracer and hear your gun (you predict yours locally so it feels instant).

### M4 — loot and zombies

1. Houses have a **crate**, a **cabinet**, and (in panel flats / the shop) a **safe**. Hold **Search**. The server rolls the table on first open. Click **Take** to move an item into your pack (school bag is a 4×5 grid; no bag is 2×2 pockets). "No room in your pack" if it won't fit.
2. **Extract** with loot: those items appear in the lobby stash (or Mail if the stash is full — reopen the stash to flush mail).
3. **Zombies** (green-grey figures) wander the streets, groan, chase when they see you or hear a shot, path around houses if they lose line of sight, and melee on a cooldown. Shoot them; they go down. A `ZE_AI` attribute on each zombie shows `wander` / `chase` / `path` / `attack` / `sleep` if one looks stuck. They only attack players who are in the raid.
4. A dead player's **body bag** can be searched the same way. Taking an **insured** item off a bag means that item will not come back to them.

---

## Creator Hub (only when you want real teleports)

Until Place IDs are set, Studio always uses the in-place fallback (or the raid sandbox if you serve `raid.project.json`).

When you are ready to teleport between real places:

1. Create a **Universe** with two Places (Lobby and Raid).
2. Put the Place IDs in `src/shared/Config.luau` (`PlaceIds.Lobby` and `PlaceIds.Raid`).
3. Enable **Studio access to API Services** so DataStores persist profiles (`ZE_ProfileV1`) and raid sessions (`ZE_RaidSessionV1`).
4. Publish both places. The lobby will `TeleportAsync` the pad party to a reserved raid server (`TeleportOptions.ReservedServerId` = a new GUID). Teleport data is only a `RaidId` hint; loadouts live in the RaidSession store.
5. Live countdown is 120 seconds. If a teleport fails, loadouts are returned.

You do **not** need this to develop or to walk the full M1–M4 loop in Studio.

## Checks (optional, same as the gas station repo)

From the repo folder, if you have the toolchain: `./check.sh` (stylua, luau-lsp strict, selene, both places build, lune unit tests).
