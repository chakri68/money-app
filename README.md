# Money

Local-first personal finance for Android: automatic capture (HDFC SMS + email), exact reconciliation, weighted bill splitting. See [`spec.md`](spec.md); the original v0.2 spec is in `docs/architecture/`. Work list: [`docs/TODO.md`](docs/TODO.md). Decisions: [`docs/architecture/decisions.md`](docs/architecture/decisions.md).

## Layout
```
apps/mobile/        Flutter app (Android first); Kotlin capture adapters in android/
packages/domain/    Pure Dart: paise arithmetic, largest-remainder allocation, bill splitting
fixtures/           Parser corpus (raw/ is git-ignored, see fixtures/README.md)
docs/               Architecture notes, ADRs, design references
```

## Setup
```sh
export PATH="$HOME/development/flutter/bin:$PATH"   # add to ~/.bashrc
flutter doctor -v
flutter pub get                                       # resolves the whole workspace
```

## Everyday commands
```sh
(cd packages/domain && dart test)                     # domain tests
(cd apps/mobile && flutter test)                      # widget tests
(cd apps/mobile && flutter run -d <device-id>)        # on a USB/wireless-ADB phone
(cd apps/mobile && flutter run --profile -d <id>)     # performance checks
```

## Rules
- Money is `int` minor units (paise). No `double` anywhere near amounts.
- `packages/domain` must not import Flutter.
- Long or must-not-lose work runs in a background job, never in a screen ([ADR-002](docs/architecture/adr-002-background-work.md)).
- Never commit anything from `fixtures/raw/`.
