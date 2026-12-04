# Input (Phase 4)

How players control the game on a phone: touch, controllers, or both, for 1-4 players on one device. The game's own
input code is used unchanged: local co-op gives every connected controller (joypad) its own player through the
`multiplayer_input` addon (`<device><action>` actions). So touch becomes **virtual controllers** inside Godot, and the
game cannot tell them from real ones.

## What the game uses (from its scripts and input map)

| Control | Godot joypad input | Used by |
| --- | --- | --- |
| Move | left stick (axes 0/1) or d-pad (buttons 11-14) | almost every minigame, menus |
| South button (`action_1`, confirm, join, ready) | button 0 | every minigame except Escalator Pit, menus |
| East button (`action_2`, unready) | button 1 | Burn Recycle, Duck Hunt, Green Pea, Knife at the Office, Manufacture Gun, Scavenger Chairs, Shape Cutter |
| North button (`action_4`) | button 3 | Manufacture Gun |
| West button (`action_3`) | button 2 | joining only |
| LT / RT | axes 4/5 | Forklift Certified, Duck Hunt; playlist order in the lobby |
| LB / RB | buttons 9/10 | Duck Hunt; playlist add/remove in the lobby |
| Start (pause, leave) | button 6 | everywhere |
| Back (lobby controls toggle) | button 4 | lobby |

The game's prompts draw the face buttons by position (a diamond of four dots, one filled) and the others as LT, RT,
LB, RB, a stick and a d-pad. The touch controls use the same symbols, so a prompt always matches a button on screen.

## Design

1. **Touch pads are Godot joypads.** A Java view over the game (built from the user's touch controls kit: its look,
   touch rules, layout editor and `controls.ini`) presses buttons and moves axes on virtual joypads through
   `GodotLib.joyconnectionchanged / joybutton / joyaxis`, as the Buckshot port's TouchPad does. Device ids 14
   (touch player 1) and 15 (touch player 2); real controllers count up from 0.
2. **Touch modes** (`touch_players` in controls.ini, a launcher setting: "Touch controls: 2 players / 1 player /
   Off (controllers only)"; until the launcher exists the default is 1 on phones and 2 on tablets, smallest width
   600 dp; user feedback: sharing one phone is cramped, a tablet is fine):
   - `1`: one touch player, the kit's full layout (stick left, face buttons right, shoulders/triggers top, Start).
     Other players join with controllers.
   - `2`: shared device, two players: the screen is split down the middle, each half is one controller with
     the same layout (a floating stick on its left part, its buttons on its right part, Start at its top). (Local
     play needs at least 2 players; one phone alone can be 2 touch players, or 1 touch player plus bots since 1.1.0,
     docs/BOTS.md.)
   - `0`: touch off (controllers only).
3. **Only the buttons the moment needs.** A Godot autoload (`PortInput`) tells the Java view which controls the
   current screen uses (per minigame from the table above; menus: move, south, east, Start). In 2-player mode that
   keeps each half to a stick and 1-3 buttons.
4. **Controllers.** Real controllers work through Godot as on PC. The touch controls step aside while a controller
   is used (`touch = auto`) and come back at the next touch.
5. **Haptics.** The game vibrates players' controllers (`start_joy_vibration`). For touch players, `PortInput` reads
   the vibration Godot holds for the virtual pad each frame and forwards it to the phone's vibrator (`haptics` in
   controls.ini, default on).
6. **Focus.** The game ignores all input while `GameManager.game_focused` is false, and only sets it when the window
   reports focus (risk on Android, found in the audit). `PortCompat` sets it from Android's application focus /
   resume notifications.
7. **Android Back** pauses the game (Start on touch player 1) instead of quitting.

## Files

- `src/input/port_input.gd` (autoload `PortInput`): screen context to the Java view, vibration forwarding, Back,
  focus fix.
- `android/java/port/touch/TouchPad.java` (the view, two virtual joypads), `TouchRenderer.java` (the kit's look plus
  the game's prompt symbols), `Ini.java` (from the touch controls kit, GPL-3.0-or-later, SMO Android Port).
- Engine patch 0015: GodotApp attaches the view, announces the touch players' joypads and reports real controller
  input to it; the template build compiles `android/java`; `VIBRATE` permission.
- `controls.ini`: `touch = auto|on|off`, `touch_players = 0|1|2`, `touch_opacity`, `touch_scale`, `haptics = on|off`,
  `debug_snapshot = on` (developer: the view draws itself to `<files>/touch_<controls>.png` on each change).

## Status (2026-12-02)

Phone, bench runs (no touches sent; the project never sends taps over adb): the view attaches, both touch players are
announced, PortInput sends each screen's control set (main menu: move, south, east, Start; Duck Hunt adds LT, RT, LB,
RB) and the view shows exactly those (snapshots checked). User tried 2-player touch by hand: "feels pretty good"; sharing one
phone is awkward (hence the 1-player default on phones). 1-player layout checked on the phone (snapshot). Not yet
checked: haptics, controllers hiding the controls with one touch player. Later: the layout editor from the kit,
letting taps reach the game's menus.
