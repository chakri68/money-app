<p align="center">
  <img src="./assets/readme/hero.svg" width="100%" alt="the money app.: Money, minus the noise. Private personal finance for Android that reads bank SMS on the phone, with on-device AI checked by code and no internet permission.">
</p>

<p align="center">
  <a href="https://github.com/chakri68/money-app/releases/latest"><img src="https://img.shields.io/github/v/release/chakri68/money-app?style=flat-square&label=release&color=DDF58A&labelColor=202A20" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/Android-India%20first-DDF58A?style=flat-square&labelColor=202A20" alt="Android, India first">
  <img src="https://img.shields.io/badge/internet%20permission-none-DDF58A?style=flat-square&labelColor=202A20" alt="No internet permission">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0-DDF58A?style=flat-square&labelColor=202A20" alt="License: GPL-3.0"></a>
</p>

<p align="center">
  <a href="#install"><b>Install</b></a> &nbsp;·&nbsp;
  <a href="#how-it-works"><b>How it works</b></a> &nbsp;·&nbsp;
  <a href="#no-internet-access"><b>No internet</b></a> &nbsp;·&nbsp;
  <a href="#docs"><b>Docs</b></a>
</p>

Local-first personal finance for Android, India first. It reads payment SMS from any bank, card or wallet, checks every reading in code, merges the several messages and statement rows for one payment into a single transaction, and splits bills with friends. Everything stays on the phone: no account, no server, no cloud sync.

- **Automatic capture**: any business-sender SMS with an amount is kept (OTPs dropped), in the background, even when the app is closed.
- **On-device AI reading**: a local model reads each money message; code validates every field before anything is posted ([ADR-003](docs/architecture/adr-003-ai-first-reading.md)). Nothing leaves the phone.
- **Statements**: import bank and card statements (CSV, XLS/XLSX, password-protected included) to fill the gaps SMS leaves.
- **Splitting**: weighted bill splits, people and UPI IDs, group trips, reminders with UPI pay links.
- **Private by default**: encrypted local storage, app lock, encrypted backups.

Email capture (bank alert and merchant receipt emails) is planned, not built yet; see [`docs/TODO.md`](docs/TODO.md).

## How it works

<p align="center">
  <img src="./assets/readme/how-it-works.svg" width="100%" alt="How a payment is read: a bank SMS arrives; the on-device model reads its amount, account, payee and reference and code checks each one against the message; the result is one transaction, with the SMS, statement row and receipt for the same payment merged into it.">
</p>

The local model reads each money message and returns where each field sits in the text. Code then checks every field: it must appear in the message word for word, the amount is parsed by code (never by the model), and the direction must match a debit or credit word in the message. Anything that fails waits in Review instead of being posted. Formats you confirm become rules that read the next message of that shape instantly.

## No internet access

The release APKs **do not have Android's `INTERNET` permission**, so the app cannot send or receive anything over the network: no analytics, no crash reports, no cloud, no model downloads. You can check this yourself with `aapt2 dump permissions money-<version>-capture.apk`.

- The `capture` APK declares `ACCESS_NETWORK_STATE`, added by Android's WorkManager for scheduling background jobs. It only tells the app whether the phone is connected; without `INTERNET` it cannot open a connection.
- A library the app uses (ML Kit text recognition, for receipts) declares `INTERNET` for its logging; the app's manifest removes it, and [`android_manifest_test.dart`](apps/mobile/test/android_manifest_test.dart) checks this.
- Things that look online go through other apps: backups are written to a place you pick (Downloads, Drive, a USB stick) through Android's file picker, and reminders with UPI pay links are shared through your messaging app (the pay page they link to is a static page the recipient's browser opens, not this app).
- Debug and profile builds (for development only) do have `INTERNET`, which Flutter needs for hot reload.

Status: a personal project in active development. HDFC is the bank it has been tested against most.

## Install

Download an APK from [Releases](../../releases). There are two:

| APK | What it does | How to install |
|---|---|---|
| **`capture`** | The full app: reads bank SMS in the background | From a computer with `adb`, or see [below](#blocked-by-play-protect) |
| **`core`** | No SMS access: add payments by hand or from statements | Open the downloaded APK on the phone |

Both can be installed side by side. Check a download against `SHA256SUMS.txt` (`sha256sum -c SHA256SUMS.txt`).

### "Blocked by Play Protect"

If you open the `capture` APK on your phone, Google Play Protect will likely refuse it ("App blocked to protect your device"). This is Google's [enhanced fraud protection](https://blog.google/intl/en-in/products/launching-enhanced-fraud-protection-pilot-in-india/), on in India and a growing list of other countries: it blocks any app that asks for SMS access (or notification or accessibility access) when it is installed from a browser, a messaging app or a file manager, because fake apps use that access to steal OTPs. It is not a malware finding; the app is blocked for the permission it asks for.

Ways to install it:

1. **With `adb` from a computer (recommended).** Installs from `adb` are not blocked.
   1. On the phone (menu names vary a little by brand): Settings → About phone → tap **Build number** 7 times to turn on Developer options, then Settings → System → Developer options → turn on **USB debugging**.
   2. On the computer: install [Android SDK Platform-Tools](https://developer.android.com/tools/releases/platform-tools) (it includes `adb`).
   3. Connect the phone by USB, accept the "Allow USB debugging?" prompt on the phone, and run:
      ```sh
      adb install money-<version>-capture.apk
      ```
   No cable? On Android 11 or later use Developer options → **Wireless debugging** → *Pair device with pairing code*, then `adb pair <ip>:<pairing port>` and `adb connect <ip>:<port>` before `adb install`. You can turn USB debugging off again afterwards; the app stays installed.
2. **Use `core` instead**, if you do not need automatic SMS capture. It installs from the phone like any APK.
3. **Pause Play Protect for this one install (not recommended).** If you cannot use a computer:
   1. Download the APK **only from this repo's Releases page** and check it against `SHA256SUMS.txt` (for example with a checksum app).
   2. Open the **Play Store** app → your profile picture → **Play Protect** → the settings icon (top right) → turn off **Scan apps with Play Protect**.
   3. Install the APK.
   4. **Turn Play Protect back on right away** (same switch).

   Play Protect protects the whole phone, and Google [warns](https://developers.google.com/android/play-protect/warning-dev-guidance) that scammers talk people into turning it off. Only do this for an APK you checked yourself, never because someone asked you to on a call or in a message. Once it is back on, Play Protect may show a warning about this app; the app stays unless you choose to remove it.

**Updating:** releases are signed with the same key, so a newer APK installs over the old one (with `adb install -r` for `capture`) and your data stays. If you installed a build signed with a different key (for example one you built yourself), Android refuses the update: make a backup (Settings → Backup), uninstall, install the release, and restore from the first setup screen.

## Docs

[`spec.md`](spec.md) (the product spec), [`docs/TODO.md`](docs/TODO.md) (work list), [`docs/architecture/decisions.md`](docs/architecture/decisions.md) and the ADRs next to it.

## Layout
```
apps/mobile/              Flutter app (Android first); Kotlin capture adapters in android/
packages/domain/          Pure Dart: paise arithmetic, allocation, ledger invariants
packages/ingestion/       SMS/statement parsers and the model's prompt, producing untrusted observations
packages/reconciliation/  Observations into a ledger where each real payment is one transaction
packages/insights/        Every money figure the app shows (periods, budgets, settlement, ...)
packages/statements/      Bank, card and wallet statements read into checked rows
packages/storage/         The ledger in Drift (SQLite)
fixtures/                 Synthetic parser corpus (raw/ is git-ignored, see fixtures/README.md)
docs/                     Architecture notes, ADRs, design references
```

## Setup
```sh
export PATH="$HOME/development/flutter/bin:$PATH"   # add to ~/.bashrc
flutter doctor -v
flutter pub get                                       # resolves the whole workspace
```

## Everyday commands
```sh
(cd packages/domain && dart test)                     # each package: dart test
(cd apps/mobile && flutter analyze && flutter test)   # app checks
(cd apps/mobile && flutter run --flavor capture -d <device-id>)  # on a USB/wireless-ADB phone
(cd apps/mobile && flutter run -d chrome -t lib/main_preview.dart)  # UI preview, sample data only
```

## Releasing

Push a tag like `v1.2.0`; [`release-apk.yml`](.github/workflows/release-apk.yml) builds both flavors signed with the release key (repository secrets) and attaches them to a GitHub Release. Locally, release builds are signed from `apps/mobile/android/key.properties` (git-ignored) if present, else with the debug key.

## Rules
- Money is `int` minor units (paise). No `double` anywhere near amounts.
- `packages/domain` and `packages/insights` must not import Flutter.
- Long or must-not-lose work runs in a background job, never in a screen ([ADR-002](docs/architecture/adr-002-background-work.md)).
- Never commit SMS, email or statement content; nothing from `fixtures/raw/`.

## License

Copyright (C) 2026 chakri68. Licensed under the [GNU General Public License v3.0](LICENSE): you may use, study, change and share it; if you distribute a modified version, its source must be available under the same license.
