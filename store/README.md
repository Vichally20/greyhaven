# Releasing to the Play Store internal testing track

Everything the Play Console asks for is in this folder: the listing text
(`listing.md`), a privacy policy draft (`privacy-policy.md`), the 512 px icon, the feature
graphic and the phone screenshots.

## 1. Make the upload key (once)

The upload key signs every bundle you send to Play. Keep the file and its passwords
somewhere safe and out of version control (the repo's `.gitignore` already skips
`android/key.properties`, `*.jks` and `*.keystore`). Run this yourself; it asks for the
passwords:

```
keytool -genkey -v -keystore $env:USERPROFILE\grayhaven-upload.jks -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

Then create `android/key.properties`:

```
storePassword=<the keystore password>
keyPassword=<the key password>
keyAlias=upload
storeFile=C:\\Users\\<you>\\grayhaven-upload.jks
```

Without this file, release builds are signed with the debug key: they install and run, but
Play rejects them.

## 2. Set the version

`pubspec.yaml` has `version: 0.1.0+1`. The number after `+` is the version code: raise it
for every upload (Play refuses a code it has seen).

## 3. Build the bundle

```
flutter build appbundle --release
```

The bundle is `build/app/outputs/bundle/release/app-release.aab`.

## 4. In the Play Console

1. Create the app: name "Grayhaven: Heist on Route 9", game, free.
2. Set up the store listing from `listing.md`; upload `icon-512.png`, `feature-graphic.png`
   and the screenshots.
3. Fill in the app content pages: privacy policy URL (host `privacy-policy.md` first), ads
   (none), content rating, target audience, data safety; `listing.md` has the expected answers.
4. Testing › Internal testing: create a release, upload the `.aab`, let Play manage the app
   signing key, add testers by email, and roll out.
5. Testers open the opt-in link from the internal testing page on their phones.

## Profiling on a phone

The plan's target is 60 fps on a 3 GB Android phone with the simulation under 4 ms a frame.
On a real phone (USB debugging on):

```
flutter run --profile --dart-define=GH_PERF=true
```

This shows Flutter's frame graphs at the top and a line at the bottom with fps, the worst
frame and the simulation time per frame. `test/missions/perf_test.dart` checks the
simulation's step time on the machine running the tests.
