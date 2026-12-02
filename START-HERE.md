# Daily Studio commands (Windows PowerShell)

This repo is **two places in one Universe**: a lobby and a raid. They share `src/shared`. See DESIGN.md for the plan. There is no gameplay yet.

After you clone (once):

```
cd $HOME\Documents
git clone https://github.com/Himo747/zombie-extraction.git
cd zombie-extraction
```

If `rojo` is not on your PATH, copy the Rojo setup you already use for the gas station game, or install [Rokit](https://github.com/rojo-rbx/rokit) and run `rokit install` in this folder (`rokit.toml` pins Rojo 7.7.1).

## Start a session (lobby)

```
cd $HOME\Documents\zombie-extraction
git pull
.\rojo serve
```

That serves `default.project.json` (the lobby). Open the **lobby** place in Roblox Studio, click **Connect** in the Rojo plugin, and press Play.

## Start a session (raid)

```
cd $HOME\Documents\zombie-extraction
git pull
.\rojo serve raid.project.json
```

Open the **raid** place in Studio, Connect, Play.

## Get an update while Rojo is running

Open a second PowerShell window:

```
cd $HOME\Documents\zombie-extraction
git pull
```

Rojo picks it up automatically. If the update changed `default.project.json`, `lobby.project.json`, or `raid.project.json`, press Ctrl+C in the Rojo window and run the same `.\rojo serve` command again.

## Done for the day

1. Stop the game in Studio.
2. Click Disconnect in the Rojo plugin.
3. Press Ctrl+C in the Rojo window.
4. Save the place (Ctrl+S). That saves things you built by hand (maps, lighting, inserted assets).

## Creator Hub (once, when you are ready to actually play teleports)

Create a Universe with two Places (Lobby and Raid), then put the Place IDs in `src/shared/Config.luau`. Enable Studio access to API Services when DataStores go in (M1).
