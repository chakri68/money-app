# ADR-005: Features are thin layers over shared foundations

**Status:** accepted (2026-12-03). Plan: `docs/superpowers/plans/2026-12-03-everyday-features.md`.

## Context

The owner asked for fifteen everyday features (budgets, digest, subscriptions,
card bills, split reminders, auto-settle, groups, app lock, backup, unusual
charge alerts, Ask, receipt photos and more) and that "the tech side of things
aren't messy: make them reusable and clean". Built one by one, each would grow
its own sums, notification code, deep links, settings and tables, and the
same figure (this month's spend) would be computed in several places that
drift apart.

## Decision

A few foundations come first; every feature is a thin layer over them.
Features depend on foundations, never on each other.

| # | Foundation | Owner module | What it owns |
|---|---|---|---|
| F1 | **Insights** | `packages/insights` (pure Dart) | Every money computation over posted payments: `Period` (day/week/month/quarter/year/custom, local midnight, like for like), `SpendQuery` → `evaluate` (measures, group-by, filters, exclusions, amount bounds), `monthToDate` (the Overview's figures), budget state, recurrences, anomaly reasons, digests, split balances (`balancesOf`, `netBalances`) and settlement transfers |
| F2 | **Payee memory** | `packages/storage` + `lib/app/payee_memory.dart` | One profile per (direction, payee key) of what the user chose: category, a confirmed usual amount, display name, asked-about-category, "this is fine" reasons; first/last seen, count and median from insights (`payeeFacts`) |
| F3 | **Nudges** | `lib/app/nudges/` + Kotlin `Notifier` | The only path to a notification: dedupe, rate limit, quiet hours, per-kind toggles, lock-screen redaction |
| F4 | **Routes** | `lib/app/routes.dart` | The only way to open a screen from outside (widget, tile, shortcut, notification, share) |
| F5 | **Prefs** | `lib/app/prefs.dart` | Typed, versioned settings with defaults, readable by headless jobs |
| F6 | **Jobs** | the existing job runner (ADR-002) | `insights`, `digest`, `reminders` job kinds: idempotent, keyed by period, emit Nudges |
| F7 | **People & UPI** | `packages/domain` (`UpiLink`) + storage `people` | People with phone and VPA; exact `upi://pay` links |
| F8 | **Blobs** | `packages/storage` | Encrypted, content-addressed files referenced from rows |
| F9 | **Security** | `lib/app/security/` + Kotlin tile | App lock, privacy mode, backup format |

Rules:

- **Use, never bypass.** A screen, job or feature that needs a total, a
  series, a comparison, a budget figure, a recurrence or an anomaly asks
  insights; it does not sum payments itself. Notifications only through F3,
  screens opened from outside only through F4, settings only through F5,
  payee facts only through F2. A reviewer rejects a feature that bypasses a
  foundation or duplicates its code.
- **Insights is pure.** No Flutter, no storage, no IO, no clock: callers pass
  `now` and a list of `Payment` values (built by the app's loader from what
  it shows, so on-screen lists and figures agree). Times are converted to
  local at the boundary (`Payment`, `Period`), so UTC values from storage
  are safe. Money is `int` paise;
  results are deterministic and independent of input order (ties broken by
  key or id). Periods are built from local date fields, never by adding
  hours, so no zone offset or DST rule is assumed.
- **Insights gives reasons and figures, not words or decisions.** Anomalies
  are reasons; whether to notify is F3's and the feature's call. Digests are
  typed figures; the wording lives in the app.
- **One owner per foundation**: changes to a foundation's API go through its
  module and its tests; features adapt.

## Consequences

- The Overview's figures (spent this month, vs last month, income, left/over,
  daily bars, category bar) come from insights since T1, proven equal to the
  old code by a golden test on synthetic ledgers
  (`apps/mobile/test/insights_golden_test.dart`).
- Later features (budgets, digest, subscriptions, bills, alerts, Ask, groups)
  add little computation of their own; Ask's model only picks a query, and
  insights computes the answer (ADR-003 spirit: the model never produces
  numbers).
- Foundations cost time up front (Phase 0) before any new feature is visible.
