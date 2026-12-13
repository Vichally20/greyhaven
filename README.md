# Grayhaven

Top-down police game for Android, built with Flutter + Flame. This is the version 1 port of the
web game in `tools/reference/grayhaven_web.html`, which stays the reference for every rule and number.

## Run it

```
flutter pub get
flutter test          # simulation tests + the main menu widget test
flutter run           # on a phone or emulator, landscape
```

Needs Flutter 3.41 or newer (Flame 1.38). Developed on Flutter 3.47.9. On Windows, `flutter test`
needs Visual Studio Build Tools with "Desktop development with C++", because flutter_soloud
compiles native code for the host.

The game opens on the main menu, with the car chase playing by itself behind it (the web game's
demo mode). Play campaign starts the standoff and each end screen offers the next scene; Select
scene lists all six with a thumbnail, best time and difficulty (Easy, Mid, Hard); Loadout picks
the firearm and what you start holding; How to play lists the controls. Move with the left stick
(or WASD), aim and fire with the right stick (or the mouse), and switch weapons with the weapon
button, Q or 1/2/3.

## Tools

| Command | What it does |
| --- | --- |
| `node tools/export_maps/export_maps.js` | Runs the web game's map builders and writes `assets/maps/*.json` and the weapon art in `assets/weapons/*.svg` (drawn with flutter_svg), plus `test/missions/chase_reference.json` (city blocks and car physics recorded from the web code, for the parity tests). |
| `python tools/audio/make_sfx.py` | Renders the web game's sound recipes and encodes `assets/audio/sfx/*.ogg` (needs numpy and ffmpeg). |
| `tools/sprites/` | Builds the sprite atlases in `assets/sprites/`. |
| `python tools/icon/make_icon.py` | Draws the app icon (adaptive, themed and legacy), the launch-screen badge and `store/icon-512.png` (needs Pillow and numpy). `make_feature.py` builds `store/feature-graphic.png` from the first store screenshot. |

## Layout

| Folder | What lives there |
| --- | --- |
| `lib/sim/` | All game rules, pure Dart. Must not import Flutter or Flame (`test/architecture_test.dart` checks). |
| `lib/game/` | Flame: the game class, camera, sprite drawing, mission views, HUD, input. |
| `lib/ui/` | Flutter widgets: menus and overlays. |
| `lib/services/` | Saves (shared_preferences) and audio (flutter_soloud). |
| `assets/sprites/` | Sprite atlases built by `tools/sprites/`. |
| `assets/maps/` | Map data exported from the web game. |
| `assets/audio/sfx/` | Sound effects rendered by `tools/audio/make_sfx.py`. |
| `assets/weapons/` | Weapon art for the loadout and the HUD, exported from the web game. |
| `tools/` | Build scripts and the web game reference. Not shipped in the app. |
| `store/` | Play Store listing, privacy policy draft, graphics and the release steps (`store/README.md`). |

## Milestones

See the design and tech plan. Milestone 0 (setup) adds the packages, landscape full screen, the
fixed 60 Hz simulation step, the sprite atlases and a development launcher with a setup check.
The engine core milestone adds the nav grid and A*, movement and collision, weapons and the
rules of force, difficulty, the follow camera, twin sticks, character and bullet drawing, sound,
the basic HUD, and pause and end screens. Missions then arrive one at a time, starting with the
bank heist (`lib/sim/missions/bank.dart`, `test/missions/bank_test.dart`), the standoff
(`lib/sim/missions/standoff.dart`, `test/missions/standoff_test.dart`) and the car chase
(`lib/sim/missions/chase.dart` with the city grid and car physics in `lib/sim/vehicles/`;
`test/missions/chase_test.dart` and `test/missions/chase_physics_test.dart`), then the subway
(`lib/sim/missions/subway.dart`, `test/missions/subway_test.dart`; the talk dialog, ID card and
wanted bulletin are Flutter overlays in `lib/ui/overlays/subway_overlays.dart`, with the ID
photos drawn by `face_painter.dart`), then the raid and Ash Bay docks, which share one engine
(`lib/sim/missions/raid.dart`; `test/missions/raid_test.dart` and `test/missions/docks_test.dart`,
with the shared SWAT bot in `test/missions/raid_bot.dart`; floors and the yard come from
`assets/maps/raid.json` and `assets/maps/docks.json`; squad and door buttons are in
`lib/ui/overlays/raid_overlays.dart`). The menus milestone replaces the development launcher with
the main menu (`lib/ui/menu/`: scene select, loadout, how to play; shared pieces in
`lib/ui/widgets/menu_kit.dart`), scene thumbnails drawn from the maps
(`lib/game/views/scene_thumbs.dart`), and the pause and end panels in
`lib/ui/overlays/mission_overlays.dart`. Story mode is not in version 1. The polish and store
milestone adds the app icon and a dark launch screen, release signing from
`android/key.properties`, 48 dp touch targets, a louder sound mix with a cap on overlapping
copies of one sound (`lib/services/audio_service.dart`), the simulation timing test
(`test/missions/perf_test.dart`), an on-phone timing readout (`--dart-define=GH_PERF=true`) and
the `store/` folder.

In the chase, drive with the left stick (or WASD, Space for the handbrake), hold BRAKE to
stop, and tap GET OUT (or E) once nearly stopped. On foot the sticks work as in the other
missions; CAR (or E) gets back in.

In the subway, walk up to someone and tap Talk (or press T), then pick what to say (or 1/2/3).
"Let's see some ID" brings up their card next to the wanted bulletin: Arrest or Let them go.
Bulletin (or B) shows the bulletin again; Escape closes the card, the bulletin or the talk.

In the raid and on the docks, Follow (F) and Hold (H) order Bravo team. By a closed door,
Breach (B) stacks the team and flashes the room, Kick (K) is loud and stuns whoever is close,
and Open (E) is quiet. In the stairwell, Up (E) and Down (Z) change floors. Stand by a downed
officer to revive them before they bleed out. On the docks, Kovač runs for the launch once the
shooting goes on too long; stop him before he reaches it.
# greyhaven
