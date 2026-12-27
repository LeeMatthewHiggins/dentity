# Dentity on Android

This probe runs the [mixed workload](../mixed.dart) on two local Dentity
revisions inside one Flutter profile APK. It measures CPU simulation time.
The app displays progress between runs and renders no game scene. A fresh
Dart isolate per revision runs all six cases and returns its JSON after the
last verification. Reverse mode switches both revision and case order.

## Build the scratch app

Use a Flutter SDK with Dart 3.12.2 and an Android arm64 build environment.
From the repository root, create a temporary project and extract the
baseline from `7705a9e`. The generator gives that copy the package name
`dentity_pr10` and updates its internal imports. The optimized package points
to this checkout. Both copies use the same current workload and runtime
helpers. Regenerate and rebuild after changes.

```sh
set -e
work=$(mktemp -d)
mkdir "$work/base"
git archive 7705a9e lib pubspec.yaml | tar -x -C "$work/base"
flutter create --platforms=android --org dev.megasprite.bench \
  --project-name dentity_mixed_probe --no-pub --empty "$work/mobile"
dart benchmark/mobile/prepare.dart "$work/base" "$work/mobile"
(cd "$work/mobile" && flutter pub get && \
  flutter build apk --no-pub --profile --target-platform android-arm64)
```

## Capture a pair of runs

Connect an unlocked phone with USB debugging authorized. Set `ADB` to the
path to Android platform tools' adb executable, or put adb on the path.
Set `ANDROID_SERIAL` when targeting a specific device. Install the probe
once, let the device cool between runs and keep the app in the foreground.
The probe requests `FLAG_KEEP_SCREEN_ON` only on its own window while
the comparison runs. It clears that flag on completion or error. It cannot
unlock the phone. A locked or dozing device may throttle background work.
Label such results separately from foreground runs.

```sh
"${ADB:-adb}" install "$work/mobile/build/app/outputs/flutter-apk/app-profile.apk"
dart benchmark/mobile/capture.dart > "$work/android-a.jsonl"
dart benchmark/mobile/capture.dart --reverse > "$work/android-b.jsonl"
echo "$work"
```

The capture command starts a fresh probe process, reads its Flutter log
lines by PID and checks the 12 case summaries before printing. The JSON
adds a `revision` field to the portable benchmark output. Each pair must
agree on visits, tag visits and checksums. No global log clearing or device
setting changes are involved. The scratch application ID is
`dev.megasprite.bench.dentity_mixed_probe`.
