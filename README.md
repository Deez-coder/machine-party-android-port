# Party Port

> [!WARNING]
> **This GitHub repository is the only official source of Party Port.** Only download the app from this repository's
> [Releases](https://github.com/Deez-coder/machine-party-android-port/releases) page. I can't confirm that a copy from
> anywhere else is safe, or that it is up to date.

a android port of machine party,supports local play with touch controls or controllers, and online multiplayer with friends.

- **You need to own the game.** The app contains no part of Machine Party: no game files, art, audio, music, scripts or
  other content. You copy the game file from your own Steam installation to your phone, and the app converts it there.
- **Buy the game:** [Machine Party on Steam](https://store.steampowered.com/app/4108000/).
- **Not affiliated** with Mike Klubnika, GDeavid, Oro Interactive or Valve. Machine Party is their work and trademark.
- Nothing converted on your phone is ever uploaded or shared by the app. Never share or publish converted game data.
- The app never connects to Steam or the game's own online services.

## How it works

1. Install the Party Port app (the launcher APK; the only file I publish).
2. On your PC, in Steam: right-click Machine Party > Manage > Browse local files, open the `Machine Party_Windows`
   folder and copy `Machine Party.pck` to your phone.
3. Open Party Port and pick that file. The app checks that it is a supported version and converts it for the phone
   (textures, settings, Android fixes) in its own folder. This happens once and takes a few seconds on a fast phone.
4. Press Play.

Supported game version: Machine Party **v2.1.2** (Steam build 24734326, Windows); other versions are refused at setup.
Phones: Android 7.0 or newer, 64-bit (arm64), with Vulkan. About 1.5 GB of free space.

## Features

**The full game**
- Every minigame and mode as on PC. The game's rules, scoring and timing are never changed.
- should run smoothly on most phones, with graphics presets for weaker ones.
- Saves and achievements are kept on the phone, apart from the PC game's.

**Bots** (new in 1.1.0)
- Add computer players in the local lobby ("+ BOT" / "- BOT"), up to 3, with an Easy / Normal / Hard level.
- They play every minigame, each with its own random personality, and only know what a player could see.
- Achievements and statistics are paused while a bot is in the game.

**Controls**
- On-screen controls that show only the buttons the current minigame uses, with the game's own button symbols.
  A d-pad above the stick for moves that need one press at a time.
- One or two touch players on one device (two on a split screen, best on tablets).
- Bluetooth and USB controllers work as on the PC: each controller is one player, up to 4.
- Opacity, size and vibration can be set in the launcher.

**Online multiplayer**
- The game's own multiplayer works without Steam. Host a game and share the short room code (like `7K3Q-M9XD-2PHT`);
  the others type or paste it in. On the same Wi-Fi, games are also found automatically.
- Players connect directly to each other (peer-to-peer, encrypted). There's no game server and no account.
- Text chat and voice chat (tap the mic button; Android asks for the microphone the first time).
- Short connection drops reconnect on their own; a player's seat is held for 20 seconds.
- Note: as in any peer-to-peer game, players in a game can see each other's internet address. Some mobile networks
  block direct connections; Wi-Fi on both sides helps then.

**Launcher**
- Setup from your own game file, with progress shown, and quick updates when the app is updated.
- Graphics, controls and multiplayer settings, all explained on screen.
- A performance overlay (frame rate, frame time, ping, temperature and more, each line switchable).
- Export logs: one zip with the game's logs, your settings and your phone's model, to send with a problem report.

## Lower-end phones

The defaults keep the PC look as far as a phone allows. On a mid-range or older phone, open the launcher's
**Graphics** page and try the **Low** preset, or lower the 3D resolution and the frame rate limit. Turn on the
**Performance overlay** to see the frame rate while you try settings.

## Made with AI

I built this project with heavy use of AI. Most of the code, the engine patches, the testing tools and the
documentation were written by Claude, an AI model by Anthropic (in Claude Code). I directed the work, made the
decisions and tested everything on real phones.

## Credits

- **Me (Deez-coder)**: the project, direction, design decisions, testing.
- **Claude** (Anthropic): code, engine patches, tools, documentation.
- **Mr Frosty** (Discord: `meow2222222222222`): the voice chat mic icon (first made for my Buckshot Roulette port).
- **The testers** who played it with me and sent their logs.
- **Machine Party** is the work of Mike Klubnika, GDeavid and Oro Interactive. Party Port only makes your own copy run
  on Android. Please [buy the game](https://store.steampowered.com/app/4108000/).

**Discord**
- [Deez-coder's server](https://discord.gg/b9GN2Ypktw): my server, the home of all my ports.

## License

My project's own code (everything in this repository) is licensed under the **GNU General Public License v3.0 or
later**, see [LICENSE](LICENSE). The license covers only this project's code. It does not cover, and grants no rights
to, Machine Party or any of its content.

The app is built on the [Godot Engine](https://godotengine.org) 4.6.3 (MIT license) with patches in `engine/patches/`,
uses [webrtc-native](https://github.com/godotengine/webrtc-native) (MIT, with its libraries under their own open
licenses) for online play, and its launcher look and touch controls come from my own UI kits (GPL-3.0-or-later).
What was reused from where is listed in [REUSE.md](REUSE.md).

## For developers

Start with [docs/PROGRESS.md](docs/PROGRESS.md) (state, decisions, measurements), [CHANGELOG.md](CHANGELOG.md) (every
change to how the game behaves, and why) and [docs/MULTIPLAYER_NOTES.md](docs/MULTIPLAYER_NOTES.md). Engine build notes:
[engine/README.md](engine/README.md); the WebRTC library: `native/build_webrtc.bat`. Before every commit run
`python tools/audit_repo.py`, which fails if anything that looks like game content would enter the repository; CI runs
it on every file and every commit.
