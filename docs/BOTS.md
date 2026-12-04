# Bots (computer players)

Computer players for local games, so one person can play alone or fill empty seats. Code: `src/bots/`
(autoload `PortBots`). Local play only for now.

## Where the idea came from

The user had a PC mod that adds bots ("MachineParty AIBots" v1.0.3, made for game v1.0.6). It was looked at, not
used: it replaces 61 of the game's own scripts with edited copies (a bypass in every minigame so players without a
connected controller can act, host authority for bots online, a bot panel in the local lobby) and adds 15 AI scripts.
Shipping it would mean shipping modified game code, its lobby script is from the older game version (it lacks
v2.1.2's rejoin, loading screen and arcade handling), and it has no AI for Shape Cutter and Scavenger Chairs.

What Party Port took from it is the idea only: bots as local players with their own device, pressing that device's
actions, with one AI per minigame and three levels. None of its code is used.

## How ours works (no game script is changed)

- **Joining.** "+ BOT" in the local lobby calls the lobby's own `rejoin()` with a virtual device (40-43), a name
  ("BOT 1".."BOT 3") and no look, so the lobby gives it the seat's suit colour; PortBots then picks a random hat from
  the lobby's own list and sets it ready. When the game starts the lobby builds the bot's `PlayerPresence` like any
  player's; `set_local()` marks its controller as connected, which is the check every minigame makes (the PC mod's
  bypass was needed only because its bots skipped this). After a game the lobby rejoins every player, bots included.
- **Input.** `MultiplayerInput` gives every device its own copies of the game's actions ("40action_1", "40left"...).
  A bot sends `InputEventAction` events for those, so the action state changes as for a pad and scripts that read
  input in `_unhandled_input` (Green Pea) receive them too. Joypad events were not used: they would switch the game's
  button prompts to controller symbols for a keyboard player.
- **Brains.** `src/bots/brains/<minigame>.gd`, one per minigame, extend `src/bots/brain.gd`. A brain only reads the
  game's state (what a person can see: the arrow, the bar, the coach's newspaper, the item on the belt) and presses.
  Levels (`brain.gd` LEVEL): reaction time Easy 0.45-0.75 s, Normal 0.28-0.45 s, Hard 0.17-0.28 s; mistakes 14 / 6 /
  2 % of decisions; at most 3.5 / 5.5 / 8 presses a second. A minigame without a brain: bots stand still.
- **Between minigames** bots press "ready" on the briefing screen (a toggle: only while it shows them not ready).
- **Achievements and statistics** don't change while a bot is in the game (`steam_stub.gd` asks
  `PortBots.blocks_achievements()`): a bot's play (the stairs' 50 in a row, Smoke Break's cigarette count) must never
  unlock anything for the person.
- **Lobby buttons** (`src/bots/lobby_buttons.gd`): "+ BOT", "- BOT", "BOTS: <LEVEL>" at the top left; mouse, touch
  (through PortChat's routing) and keys B / N. A person must be player 1. multiplayer.ini `bot_level` keeps the level.

## Minigames

All 15 minigames the game puts in local playlists have a brain. (Shape Cutter and Scavenger Chairs exist in the game's
files but are not in its playlist list, so they have none.)

| Minigame | What the bot does |
| --- | --- |
| Stairs (escalator_pit) | reads the arrow, presses it after a reading time; sometimes the wrong one |
| Smoke Break | drags up to a target (greedier when bolder), lets go after its reaction, waits until the smoke is out |
| Green Pea | stabs and eats; freezes after its reaction once the coach's newspaper starts to lower |
| Burn & Recycle | looks at the item in front, pulls the right lever after a moment; sometimes the wrong one |
| Chisel Gauntlet | reads the shape, steers the highlight with the d-pad the way the game moves it, chisels, submits; a slip knocks off a wrong piece and it usually starts over with RESET |
| Disco Dodge | watches the screens, walks to a nearby tile with the shown symbol each time it changes, shoves people in reach |
| DVD Roomba | looks where each roomba is heading, picks the direction that keeps it clear, prefers the middle of the room |
| Junk Platform | picks junk off its own platform, turns to another player and throws it; stays on its platform |
| Spine Breaker | carrier: chases someone and throws when close and facing; others keep away from the carrier |
| Collar Race | walks to the finish on its own line; when the collar warns about an unseen mine it may stop and ping, then walks around mines that pinged; pings less with the harvester close |
| Train Race | runs for a free green nook when they open, stays in, shoves; steps back out when they close |
| Manufacture Gun | reads its bench for the next part, fetches it (last steps straight at it; skips a part it can't reach within 6 s), puts it in at its own bench only (the game ignores presses near someone else's); sometimes grabs a lookalike, and when refused walks away from every bench before dropping it (the game only drops with no bench in reach); takes the gun and shoots from 4-11 m, facing the target (the gun's hit zone is a 6 m sphere centred ~8 m ahead of the barrel, so point-blank misses) |
| Forklift | drives fork first to a crate, lifts it, drives the fork into its own area and lowers it there, then backs away (never lifts a crate already in its own area); bold bots take crates from other areas; backs up when stuck |
| Knife at the Office | searches furniture (walks to the free floor next to it; skips pieces it can't reach, or can't get into reach of within 10 s). In the dark it knows only what a person would: someone close by in the light around each player, someone in its flashlight beam, someone carrying a lit flashlight, running footsteps nearby, never through walls. Hunter: flashlight on, chases what it sees, goes to where it last saw or heard someone and checks the hiding spots there, else sweeps the office. Survivor: light off when a hunter is about, hides out of the hunter's line of sight and holds still, runs when it comes close |
| Duck Hunt | hunter: only aims at ducks it can see, scopes in (the laser shows only when scoped), fires once the laser has rested on a duck for a moment, scans the ducks' route when it sees none; duck: each takes its own way across (one to three waypoints spread to the sides), zig-zags, ducks or swerves when it notices the scope on it and sometimes changes its way then |

## Bots that play like people

Every bot gets a personality when it joins, kept for the session (`PortBots._make_persona`): reaction speed, button
pace, how steady its rhythm is, focus, nerve (risk taking: greedier smoke drags, fuller forks, more shoves, stealing
crates) and how often it slips. On top of the level's numbers, `brain.gd` shapes the timing like a person's:
reactions are mostly quick with an occasional slow one, the press rhythm drifts and has short hesitations and
bursts, attention lapses now and then (slower, more mistakes), each bot notices "go" at its own moment, presses vary
in length, and the stick turns over a short time and sways a little instead of snapping. Bots shove and throw at
whoever is in reach, bots and people alike; they don't single out the person.

## Finding the way

Knife at the Office, Manufacture Gun and Duck Hunt have walls, furniture and fences, and the game has no navigation
mesh. `src/bots/nav_grid.gd` samples the floor once per minigame with the physics engine into an AStarGrid2D shared
by all bots (0.5 m cells; the floor height under each cell by a ray; room checked with the players' own body
capsule, read from the player scene; players ignored). `brain.gd` `nav_to()` asks it for a route, heads for the
furthest route point it can reach in a straight line (a capsule sweep, so bots cut corners like people) and re-plans
every 1.5 s or when the target moves. With no route it walks straight only when the goal is within 4 m, so it
doesn't walk into the wall in between; `nav_ok()` tells the brain to pick another goal.

Zones (finish lines, search zones of furniture, delivery areas) are aimed at by `nav_into()`: the reachable floor
cell nearest any spot of the zone (box zones are sampled across, other shapes in rings around their middle), then
straight in. An area's own origin can be metres from its shape, so its middle is `area_center()`.

**Stuck.** Only time spent actually walking a route counts (waiting, hiding or standing in a nook starts the clock
afresh), the bot must stay on one spot (being shoved or moving sideways isn't stuck) and a player in the way isn't
a wall. After 5 s the spot ahead is marked blocked on the map (`block()`) and the route re-planned; stuck again near
the same place marks a wider spot each time. The test runner (`.work/net/run_bots_each.sh`, one process per
minigame) ends a run that takes too long and reports it as "TIMED OUT".

## Bots' screens aren't drawn

Split-screen minigames (Knife at the Office, Chisel Gauntlet, Duck Hunt) give each local player a view, which is a
whole extra render of the scene. A bot needs none (brains read the game's state; aiming checks are physics), so
`src/bots/bot_views.gd` treats bots like online players: their views are hidden and their viewports stop rendering,
and the people's views are laid out with the minigame's own layout for that many people (one person: full screen).
In Duck Hunt the ducks share one view, which is hidden only when every duck is a bot. multiplayer.ini
`show_bot_screens = true` turns this off.

## Testing

Dev builds only: `--bots=EscalatorPit,SmokeBreak,GreenPea,BurnRecycle --bot-count=3 --bot-level=normal` (test
driver): opens the real local lobby with that playlist, seats an idle keyboard player as player 1, adds bots with
PortBots' own `add_bot()` and runs the game; PortBots logs each bot's result per minigame ("[port] bots: ...").
`--all-bots` plays with four bots and no keyboard player (every minigame can finish), `--bot-debug` makes brains log
what they see and decide ("[port] bot N ...").

The keyboard player stays idle, so minigames that end only when every player is done (Green Pea: everyone ate or
was shot) wait for it and the run ends on `--seconds`. Results PortBots logs are read during play, because some
minigames clear their score when the round ends.

## Status

Released in 1.1.0 (2026-12-05) and played on the user's phone. Full PC loop (`.work/net/run_bots_each.sh`, four
bots, one process per minigame): all 15 minigames finish. Weakest: Disco Dodge and DVD Roomba (bots survive only
7-30 s).
