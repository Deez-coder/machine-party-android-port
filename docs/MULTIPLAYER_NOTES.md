# Network multiplayer (next phase after the launcher): plan

User's call (2026-12-02): add real multiplayer instead of keeping the online buttons disabled. Hard rule: **never Steam,
Steam matchmaking or any official service**; games are played directly between devices (port to port): on the same
Wi-Fi with discovery, or by typing the host's address. No relay server of ours either, for now.

## What the game already has (read from the local recovered scripts; not in this repository)

- `NetworkManager` (autoload) picks a `MultiplayerBackend`. Two exist: `steam_backend.gd` (Steam lobbies) and
  `enet_backend.gd` (`EnetBackend`, ENet on port 25565, server IP fixed to 127.0.0.1; used by the developers in the
  editor). Outside the editor `_ready` forces the Steam backend and creates it at once.
- The ENet backend already does the whole join handshake: version check (`Globals.game_version`), player data
  (name, cosmetics), reconnect by name, "session ended" refusal, the 4-player limit, join queue while a game runs.
- Entry points: main menu Host (-> lobby scene, `NetworkManager.start_host`), Join (reads an 18-digit Steam lobby id
  from the clipboard, -> lobby scene, `start_client(name, lobby_id)`), the Steam lobby browser.
- The online game is the same minigames over Godot's high-level multiplayer (RPCs, MultiplayerSpawner, authority per
  player), so nothing in the minigames needs to change.

## Plan

1. **Backend**: our `src/net/lan_backend.gd` extends the game's `EnetBackend` (its class is global): host listens on
   25565, client connects to a chosen address instead of 127.0.0.1. NetworkManager uses it instead of the Steam
   backend (how: set `active_backend_type = Enet` before its first `create_backend`, then give the created backend
   node our script, or hook `set_active_backend`; to be tried, preferring no game-script edits).
2. **Discovery**: the host broadcasts a small UDP beacon on the local network every second (port 25566: app id, host
   name, players, game version, port); the Join screen lists hosts it hears. Android needs a Wi-Fi multicast lock to
   receive broadcasts (Java side, `CHANGE_WIFI_MULTICAST_STATE`) and the `INTERNET` permission.
3. **UI**: Join opens our dialog (hosts found + "enter address") instead of reading the clipboard; Host shows the
   phone's local address. Players' names: from a launcher setting (nickname).
4. **Rules**: only players running Party Port with the same game version and the same app protocol can join
   (beacon/app id + `game_version`). Nothing goes to the internet unless the player types an outside address.
5. **Checks**: two PC instances on one machine, then PC + phone, then two phones; every minigame once with 2-4
   players; host leaving, client leaving and rejoining mid-game.

Open questions for later: PC <-> phone play (needs a desktop build of the port), voice chat (the game's VOIP buses
are online-only; keep off at first).
