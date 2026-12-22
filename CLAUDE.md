# Money: notes for coding agents

Read before changing anything:
- `docs/TODO.md`: what to work on, in order. Keep it updated (move finished items to Done with the commit hash).
- `docs/architecture/decisions.md`: decisions so far. Add new ones there.
- `spec.md`: the product spec.
- `docs/architecture/adr-005-shared-foundations.md`: features are thin layers over shared foundations (insights, payee memory, nudges, routes, prefs, jobs, people/UPI, blobs, security); never bypass them. Money figures come from `packages/insights`.
- Scope: the product is for any bank, card or wallet, India first; HDFC is only the first corpus (ADR-004).

## Rules
- **Long or must-not-lose work runs in a background job, never in a screen** (ADR-002). Screens only start/stop jobs and show saved state. Jobs save results as they go and are resumable.
- Money is `int` paise. `packages/domain` and `packages/insights` must not import Flutter.
- The local model reads every money message (ADR-003); code validates every reading, and confirmed formats cross-check it. Never post an LLM reading without validation.
- Never log or commit SMS/email content. `fixtures/raw/` is git-ignored and must stay so.
- Test data is synthetic only: never copy a real message, reference, last-4, UPI ID or name into a test, doc or sample, even "redacted". Real messages go in `fixtures/raw/sms.jsonl`; real values go in `fixtures/raw/private_values.txt`, which `private_values_test.dart` checks every tracked file against (`fixtures/README.md`).
- Flutter: `$HOME/development/flutter/bin`. Material comes from `package:material_ui/material_ui.dart`.
- UI without a phone: `flutter run -d chrome -t lib/main_preview.dart` in `apps/mobile` (sample data only). Screens take a `MoneySnapshot`; content sits on solid `Surface` cards, frosted glass (`Frosted`) only on floating chrome (tab bar, scrolled top bar, sheets) (`lib/app/surfaces.dart`); colours come from `AppColors.of` in `lib/app/theme.dart`, never literals in feature code; spacing and radii come from `Space` and `Radii` there in new code (older screens still have some literal spacing). Screenshots: `?tab=0..3`, `?theme=light`, `?state=empty|unavailable|firstrun`, `?text=2` (large text), `?open=settings|txn|note|unusual|message|split|splitask|person|add|entry|category|filters|filtered|nomatch|itemsplit|itemsplit-reading|itemsplit-mismatch|itemsplit-summary|modelnotes|modelnotes-edit|modelnotes-try|statements|stmtrunning|stmtfailed|stmtresults|stmtresults-unchecked|stmtpassword|stmtpassword-wrong|stmtsheet|stmtmap|stmtconfirm|stmtambiguous|stmtchecks|stmtchecksfailed|stmtoverlap|move|cash|categories` (filters|filtered|nomatch: Activity's filter sheet, filters on, nothing matching; categories: Settings → Categories; stmt*: statement import, F4f), `?tab=3&review=statements` (statement rows in Review), `?tab=3&review=moves` (moves between own accounts, F4h; `?open=move` is a paired transfer's sheet). `?open=note`: the note editor (F5) over the first payment's sheet; sample payments carry notes. `?open=remindgroup`: the sample trip's group reminder (F6); reminders use a sample pay page unless `?paypage=none`. `?update=ready|downloading|downloaded`: the Play in-app update bar above the tab bar at that stage (Update "downloads" in two seconds).
- Run `dart test` in each package and `flutter analyze && flutter test` in `apps/mobile`, and `flutter build web -t lib/main_preview.dart` there, before committing. The preview must never import `lib/capture/` or storage (guarded by `test/preview_imports_test.dart`).
