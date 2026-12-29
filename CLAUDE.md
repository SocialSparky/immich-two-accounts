# Unofficial Immich copy with an account switcher (Android)

Based on upstream tag `v4.0.1`. See the changes with `git log v4.0.1..` (fetch the tag from immich-app/immich).

## How the feature works
- Each account has a "slot" with its own database and secure-storage keys.
  The list of accounts is in `immich_accounts.json`.
- Switching accounts restarts the app process.
- Accounts that are not open are backed up by `OtherAccountsBackupService`, each in its own isolate.

## Build (arm64 APK, Flutter 3.47.9)
In `mobile/`:

    flutter pub get
    dart run easy_localization:generate -S ../i18n
    dart run bin/generate_keys.dart
    dart run build_runner build
    flutter test && dart analyze lib test
    flutter build apk --release --target-platform android-arm64

## Signing
The owner keeps `immich-signing-key.zip` outside this repository. Ask for it.
Copy `signing/immich2-key.jks` to `mobile/android/key.jks` and `source signing/signing.env` before building.
Without that key the APK cannot be installed over the owner's app.
**Never commit the key or its passwords. This repository is public.**

## Updating to a newer Immich
Rebase the changes onto the new release tag, then run the tests and try both accounts.
The app supports server major versions equal to its own or one lower.
