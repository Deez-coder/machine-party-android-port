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

| Minigame | Brain | What the bot does |
| --- | --- | --- |
| Stairs (escalator_pit) | yes | reads the arrow, presses it after a reading time; sometimes the wrong one |
| Smoke Break | yes | drags up to a target (greedier when better), lets go after its reaction, waits until the smoke is out |
| Green Pea | yes | stabs and eats; freezes after its reaction once the coach's newspaper starts to lower, resumes when it is up |
| Burn & Recycle | yes | looks at the item in front, pulls the right lever after a moment; sometimes the wrong one |
| the other 13 | not yet | stands still |

## Testing

Dev builds only: `--bots=EscalatorPit,SmokeBreak,GreenPea,BurnRecycle --bot-count=3 --bot-level=normal` (test
driver): opens the real local lobby with that playlist, seats an idle keyboard player as player 1, adds bots with
PortBots' own `add_bot()` and runs the game; PortBots logs each bot's result per minigame ("[port] bots: ...").

The keyboard player stays idle, so minigames that end only when every player is done (Green Pea: everyone ate or
was shot) wait for it and the run ends on `--seconds`. Results PortBots logs are read during play, because some
minigames clear their score when the round ends.
