# The Money App

Local-first personal finance for Android, India first. It reads payment SMS from any bank, card or wallet, checks every reading in code, merges the several messages and statement rows for one payment into a single transaction, and splits bills with friends. Everything stays on the phone: no account, no server, no cloud sync.

- **Automatic capture**: any business-sender SMS with an amount is kept (OTPs dropped), in the background, even when the app is closed.
- **On-device AI reading**: a local model reads each money message; code validates every field before anything is posted ([ADR-003](docs/architecture/adr-003-ai-first-reading.md)). Nothing leaves the phone.
- **Statements**: import bank and card statements (CSV, XLS/XLSX, password-protected included) to fill the gaps SMS leaves.
- **Splitting**: weighted bill splits, people and UPI IDs, group trips, reminders with UPI pay links.
- **Private by default**: encrypted local storage, app lock, encrypted backups.

Email capture (bank alert and merchant receipt emails) is planned, not built yet; see [`docs/TODO.md`](docs/TODO.md).

Status: a personal project in active development. HDFC is the bank it has been tested against most.

## Install

Download an APK from [Releases](../../releases):

- **`capture`**: the full app, with background SMS capture. Play Protect may block it when it is installed from a browser; `adb install money-<version>-capture.apk` works.
- **`core`**: no SMS permission, installs anywhere; add payments by hand or from statements.

Both can be installed side by side. Check the download against `SHA256SUMS.txt`.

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
