# 21

A personal-calendar and game-progress Flutter application. Core records, media settings and history are local; no cloud account or AI service is required for baseline functionality.

## Development

Use Flutter 3.50.4 / Dart 3.14.4. From `app/`:

```sh
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
node test/journal_sql.mjs
```

Verified software gate: 257/257 Flutter tests on Windows, Flutter analysis without issues, Node SQL check passed. SQLite schema 26, portable backup format 18. Tests use synthetic fixtures/temporary databases. Native iPhone installation, notifications, audio, Files and other device behavior are not yet verified.

## iOS build

On macOS with compatible Xcode, use `flutter build ios --release --no-codesign`. The GitHub Actions workflow uses standard macos-15, the tested Flutter version and unsigned packaging; it does not sign, publish an App Store release or demonstrate device acceptance.

## Artwork

The three Ayana Otonashi PNG assets are locally redrawn, unofficial fan artwork for this personal non-commercial project, not official visual-novel assets. See [asset notice](assets/characters/ayana/NOTICE.txt). No endorsement or rights to the original character are claimed. No original editable art sources or third-party audio are bundled.
