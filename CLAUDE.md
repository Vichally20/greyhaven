# Grayhaven

A Flutter + Flame (Android) port of the web game `tools/reference/grayhaven_web.html`.
The design and tech plan is the Claude Doc "Grayhaven design and tech plan". The work
list is the "Build breakdown" table in the Claude Doc "Future features"
(https://claude.ai/artifact/CFFh5d7N63oecX4n4GqJeh), one row per feature, with a
Status dropdown per row.

## Phase 2: keep going until it is done

Work through the phase 2 rows of the Build breakdown table in table order:

1. Cover
2. Suppression (needs Cover)
3. Wounds and armour
4. Sound and darkness
5. Destructible cars (needs Cover)
6. Criminal skill tiers
7. Radio panel
8. Checkpoints

When one feature is implemented and tested successfully, move straight on to the next
one without waiting to be asked. Stop only when every phase 2 row is Done.

A feature counts as successfully finished when all of these hold:

- `flutter analyze` reports no issues.
- The feature has its own tests, and they pass.
- The full test suite passes, including the bot win counts and the perf test.
- An APK builds, and the feature has been checked on the emulator where it can be seen.
- Its row in the Build breakdown is set to Done, with its "What to build" and
  "Code it touches" cells updated to match what was built.
- The project memory notes say what was done and what comes next.

Stop and ask instead of moving on when:

- Tests fail and the fix is not clear, or fixing them would change how an earlier
  feature plays.
- The row leaves a design choice open that changes how the game plays.
- Something needs the user: unlocking the emulator, a download, a keystore or password.

After each feature, give a short report (what was built, what was tested, anything not
seen on the emulator), then carry on with the next one.

Mission ratings (S to D, phase 1) and Sound and darkness (phase 2 row 4) were skipped
at the user's request. Do not build them unless asked; the phase 2 loop counts them as
done.

## Standing rules

- No downloads without the user's permission.
- Never enter the user's PIN or passwords. The user unlocks the emulator and creates
  the keystore themselves.
- Version 1 has no story mode.

## Building and testing here

- `flutter test` cannot run on this PC (no C++ compiler for flutter_soloud). Run the
  tests as a pure-Dart package instead: copy `lib/sim`, `test/sim`, `test/missions`,
  `test/input`, `assets/maps` and `lib/game/input/control_layout.dart`, swap
  `flutter_test` for `package:test`, then `dart test`. So tests can only import pure-Dart
  code: put them in `test/missions` (sim) or `test/input`.
- Gradle fails in Claude's own shells: build in the Terminal panel with
  `flutter build apk --debug --target-platform android-x64`.
- adb runs with the sandbox off. The device is emulator-5554; the app id is
  `com.dauntless.greyhaven`.
- The sim (`lib/sim`) is pure Dart at a fixed 60 Hz; views only read it.
