<p align="center">
  <img src="./assets/readme/hero.svg" width="100%" alt="the money app.: Money, minus the noise.">
</p>

<p align="center">
  <a href="https://github.com/chakri68/money-app/releases/latest"><img src="https://img.shields.io/github/v/release/chakri68/money-app?style=flat-square&label=release&color=DDF58A&labelColor=202A20" alt="Latest release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0-DDF58A?style=flat-square&labelColor=202A20" alt="License: GPL-3.0"></a>
</p>

<p align="center">
  <a href="#install"><b>Install</b></a> &nbsp;·&nbsp;
  <a href="#how-it-works"><b>How it works</b></a> &nbsp;·&nbsp;
  <a href="#no-internet-access"><b>No internet</b></a> &nbsp;·&nbsp;
  <a href="#docs"><b>Docs</b></a>
</p>

A money app that reads your bank SMS so you don't have to log anything. Any bank, card or wallet; built in India, tested mostly on HDFC. It all runs on your phone: no account, no server, no internet permission.

- Picks up payment SMS in the background, even with the app closed. OTPs get ignored.
- A small model on the phone reads each message, and code double-checks every field before anything counts ([ADR-003](docs/architecture/adr-003-ai-first-reading.md)).
- The SMS, statement row and receipt for one payment end up as one transaction.
- Imports bank and card statements (CSV, XLS/XLSX, password-protected ones too) for whatever SMS missed.
- Splits bills: weighted splits, people and UPI IDs, groups and trips, reminders with UPI pay links.
- Keeps it locked down: encrypted storage, app lock, encrypted backups.

Email capture isn't here yet; it's [on the list](docs/TODO.md). It's a personal project and still moving.

## How it works

<p align="center">
  <img src="./assets/readme/how-it-works.svg" width="100%" alt="How a payment is read: a bank SMS arrives; the on-device model reads its amount, account, payee and reference and code checks each one against the message; the result is one transaction, with the SMS, statement row and receipt for the same payment merged into it.">
</p>

The model points at where each field is in the message. Code checks it's actually there, word for word, parses the amount itself (the model never does maths), and makes sure debit or credit matches the wording. If something's off, it waits in Review instead. Confirm a format once and it becomes a rule, so the next message like it is read instantly.

## No internet access

The release APKs don't have Android's `INTERNET` permission. No analytics, no crash reports, no cloud, no downloads: it can't phone home even if it wanted to. Check for yourself with `aapt2 dump permissions money-<version>-capture.apk`.

The small print:

- `capture` has `ACCESS_NETWORK_STATE`. WorkManager adds it for background jobs; it can tell whether you're online, not go online.
- ML Kit (used for receipts) asks for `INTERNET` for its own logging. The manifest strips it, and [a test](apps/mobile/test/android_manifest_test.dart) keeps it stripped.
- Backups go wherever you point Android's file picker (Downloads, Drive, a USB stick). Pay-link reminders go out through your messaging app; the pay page is a static page the other person's browser opens, not this app.
- Debug and profile builds do have `INTERNET`, because Flutter's hot reload needs it.

## Install

Grab an APK from [Releases](../../releases):

- **`capture`**: the full thing, reads bank SMS. Install it with `adb` ([why](#blocked-by-play-protect)).
- **`core`**: no SMS access; add payments yourself or import statements. Installs like any APK.

They can live side by side. `SHA256SUMS.txt` is there if you want to check the download (`sha256sum -c SHA256SUMS.txt`).

### "Blocked by Play Protect"

Opening `capture` on the phone will probably get you "App blocked to protect your device". That's Google's [enhanced fraud protection](https://blog.google/intl/en-in/products/launching-enhanced-fraud-protection-pilot-in-india/), on in India and a few other countries: apps that ask for SMS access (or notification or accessibility access) get blocked when installed from a browser, chat app or file manager, since fake apps use that access to steal OTPs. It's about the permission, not a malware hit.

Ways around it:

1. **`adb` from a computer.** The easy one; installs from `adb` aren't blocked.
   1. Turn on Developer options (Settings → About phone → tap **Build number** 7 times), then **USB debugging** inside them. Menu names vary a bit by brand.
   2. Get [Platform-Tools](https://developer.android.com/tools/releases/platform-tools) on your computer.
   3. Plug the phone in, allow debugging, and run:
      ```sh
      adb install money-<version>-capture.apk
      ```
   No cable? Android 11+ has **Wireless debugging**: pair with a code, then `adb pair <ip>:<pairing port>` and `adb connect <ip>:<port>`. You can switch debugging off afterwards.
2. **Use `core`** if you don't need automatic SMS capture.
3. **Pause Play Protect for one install.** Not great, but it works without a computer:
   1. Only use the APK from this repo's Releases, and check it against `SHA256SUMS.txt`.
   2. Play Store → your profile picture → **Play Protect** → settings → turn off **Scan apps with Play Protect**.
   3. Install it, then turn Play Protect straight back on.

   Scammers love talking people into turning this off, so only do it for an APK you checked yourself, never because someone asked you to. Play Protect might grumble about the app afterwards; it stays installed unless you remove it.

Updates install over the previous release and keep your data (`adb install -r` for `capture`). If what you have now was signed with a different key (say, a build of your own), Android won't update it: back up (Settings → Backup), uninstall, install the release, and restore from the first screen.

## Docs

[`CHANGELOG.md`](CHANGELOG.md) (what changed in each version), [`spec.md`](spec.md) (the product spec), [`docs/TODO.md`](docs/TODO.md) (work list), [`docs/architecture/decisions.md`](docs/architecture/decisions.md) and the ADRs next to it.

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

Push a tag like `v1.2.0` and [`release-apk.yml`](.github/workflows/release-apk.yml) builds both APKs, signs them with the release key (repo secrets) and puts them on a GitHub Release, with that version's notes from [`CHANGELOG.md`](CHANGELOG.md) (date its section first; [`docs/play.md`](docs/play.md#release-notes)). Locally, release builds use `apps/mobile/android/key.properties` (git-ignored) if it's there, otherwise the debug key.

## Rules
- Money is `int` minor units (paise). No `double` anywhere near amounts.
- `packages/domain` and `packages/insights` must not import Flutter.
- Long or must-not-lose work runs in a background job, never in a screen ([ADR-002](docs/architecture/adr-002-background-work.md)).
- Never commit SMS, email or statement content; nothing from `fixtures/raw/`.

## License

[GPL-3.0](LICENSE). Use it, change it, share it; if you ship a modified version, share its source too. Copyright (C) 2026 chakri68.

<p align="center">
  <a href="https://thingsintheory.com">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="./assets/readme/studio-dark.svg">
      <img src="./assets/readme/studio-light.svg" width="220" alt="Made with care by things in theory">
    </picture>
  </a>
</p>
