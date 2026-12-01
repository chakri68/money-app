# Money — Local-first personal financial intelligence

**Product & engineering specification** · v0.2 · 2026-12-01  
**Status:** proposed architecture, implementation-ready requirements; policy, device and visual-reference gates remain open.  
**Working name:** Money (placeholder, not a branding decision).  
**Targets:** Android and iOS; optional Flutter Web preview with synthetic data only. India-first, INR-first, extensible to other regions.

## 1. Product vision

A private financial knowledge base that automatically captures financial activity, reconciles it into a trustworthy ledger, connects receipts and purchased items, and makes money understandable with minimal effort. The user should not need to open the app every time they spend. When they do open it, the experience should be beautiful, responsive and deliberately animated, not a utilitarian collection of dashboards.

### Goals
- Capture financial events automatically wherever the platform permits; support manual and document-based alternatives everywhere.
- Turn SMS, email, invoices, statements and receipts into structured, traceable financial records.
- Learn user categories, tags, merchant aliases and grouping preferences locally.
- Make timely actions (scan receipt, split, tag, group, settle) available without navigating through multiple screens.
- Provide accurate summaries, searchable documents, budgets and natural-language financial queries.
- Keep data and inference on the device by default; no mandatory account, advertising, telemetry containing financial data or hosted LLM.
- Maintain one cohesive design identity across mobile platforms and responsive preview layouts, respecting OS navigation and accessibility conventions.

### Non-goals (initial releases)
No bank credential scraping, payment initiation/custody, lending, investment advice, public social feed, mandatory cloud sync, shared live group ledger, automated tax filing, or arbitrary agent execution. No claim of complete financial coverage from SMS/email alone. No bypass of platform permissions. No reliance on AI for monetary arithmetic.

### Success measures (initial targets, to be validated)
- At least 95% exact amount/currency/direction extraction on supported, labeled SMS formats; evaluate unseen formats separately.
- No duplicate ledger entries on replay of the same source event; no silent merge of ambiguous payments.
- At least 90% correct auto-categories on a held-out, personalized labeled set before enabling high-confidence auto-apply for that model/rule set.
- Median manual review action under 10 seconds in usability tests.
- Warm app navigation remains responsive while parsing or inference is running; no visible blank frame or flash on data refresh.
- Report coverage, unresolved matches and number of actions required, rather than treating time spent in app as success.

## 2. Architecture decision: Flutter-first, mobile-first

Use Flutter and Dart for shared UI, motion, domain logic and application services; use Kotlin and Swift only for platform-specific capabilities. Android and iOS are production targets. Flutter Web is an optional development preview with fixture data and stubbed adapters, not a separate React application or a production financial vault. This supersedes the previous web-first decision. Validate the native integrations and performance in P0.

```mermaid
flowchart TD
  S[SMS / Gmail / Camera / Files / Manual] --> C[Connector SDK]
  C --> J[Durable source journal]
  J --> P[Extraction and validation]
  P --> R[Reconciliation]
  R --> D[Canonical ledger + document vault]
  D --> I[Local intelligence and personal memory]
  I --> A[Validated domain commands]
  A --> D
  D --> Q[Read models and analytics]
  Q --> U[Flutter UI / charts / assistant]
  A --> N[Notifications and quick actions]
  U --> A
  N --> A
  X[Platform adapters: Kotlin / Swift / preview stubs] -.-> C
  X -.-> J
  X -.-> D
  X -.-> I
  X -.-> N
```

Use a modular monolith, not microservices. Connectors must not write the ledger directly; UI must use domain commands/queries; inference may propose changes but cannot bypass validation. Keep source provenance even when the rest of the system is connector-agnostic.

### Platform capability matrix

| Capability | Android | iOS | Flutter Web preview |
|---|---|---|---|
| UI, groups, budgets, reports, splits | Yes | Yes | Fixture-backed |
| SMS inbox / incoming bank SMS | Consent + Play approval | Not available for ordinary finance app | Mock only |
| Gmail receipt discovery | Native OAuth; permitted sync | Native OAuth; opportunistic sync | Mock only |
| Camera / files / share | Native adapters | Native adapters and share extension | Mock only |
| Local AI | Native runtime, device dependent | Native runtime, device dependent | Mock only |
| OCR | ML Kit or equivalent | Vision or equivalent | Mock only |
| Background capture | Native receiver + durable queue; OS limits | Best-effort OS scheduling | Mock only |
| Notifications | Local notifications / actions | Local notifications / actions; no SMS trigger | In-app preview |
| Storage | Encrypted SQLite, Keystore | Encrypted SQLite, Keychain | In-memory fixture repository |
| Biometric gate | Native | Native | Mock only |

Expose a `PlatformCapabilities` manifest including permissions, runtime availability, storage durability and connector health. Never imply feature parity or bypass permissions via notification listeners or SMS filtering extensions. Each installation has its own vault until explicit export/import or a future opt-in encrypted sync feature.

### Technology choices (validate in P0)
- Flutter stable, Dart null safety, Riverpod for state and dependency injection, GoRouter for routing; separate pure Dart packages for financial and intelligence contracts.
- Flutter AnimationController, Hero, AnimatedSwitcher, implicit animations, custom spring/gesture transitions and CustomPainter for charts. Rive only for meaningful illustrations. Centralized motion tokens.
- Kotlin/Swift plugins behind Pigeon or typed platform channels; FFI for appropriate native libraries. Native background capture, secure keys, OCR, share extensions and inference. Validate all bridge inputs.
- Drift with a vetted SQLCipher-compatible native SQLite configuration; benchmark and verify actual database encryption and migration support on both platforms. Encrypt attachments and indexes too. In-memory fixture storage for preview only.
- Gemini Nano, Apple Foundation Models or a supported quantized runtime such as llama.cpp behind one provider interface; local embeddings optional. Benchmark before selecting. Native model APIs may restrict foreground execution; rules always work independently.
- Local PDF text extraction, native OCR fallback, strict file/page limits, integer money parsing and typed schema validation. Use Dart unit tests, Flutter widget/golden/integration tests and native tests.

### Developer workflow on a 16 GB Linux workstation
- Install Flutter SDK and Android SDK tooling; use a lightweight editor and physical Android phone via USB or wireless ADB. Android Studio is useful for SDK management but need not run during coding. Emulator optional, not the default.
- `flutter doctor -v`, `flutter doctor --android-licenses`, `flutter devices`, `flutter run -d <device-id>`; use `flutter run -d chrome` for fixture-backed UI preview. Run `flutter test` for unit and widget tests; use `flutter run --profile -d <device-id>` for native performance profiling.
- Build Android first, keep native adapters mockable and platform-agnostic interfaces from day one. Real SMS, OCR, OAuth, background behavior, haptics and local models must be tested on physical hardware. Use profile/release mode for animation measurements, not debug or browser preview.
- iOS build, signing, simulator and device validation require macOS with Xcode (local Mac or macOS CI/build runner); CI alone does not replace real-device testing. Schedule iOS integration before release rather than claiming parity from Android screenshots.

## 3. Connector layer

Connectors acquire evidence, not financial conclusions. Each connector owns authentication, cursor state, permissions, filtering, rate limits, health and source-specific metadata. Credentials are not placed in event payloads. Provide independent enable/disable, pause, sync now, history window, last sync, errors and disconnect/delete options.

```dart
abstract interface class Connector {
  String get id;
  Future<ConnectorCapabilities> capabilities();
  Future<ConnectionResult> connect();
  Future<SyncBatch> sync({String? cursor, DateTime? since, int? limit});
  Future<void> disconnect({required bool revoke});
}
// SourceEvent is an immutable, versioned Dart record/class:
// id, connectorId, sourceAccountId, externalId, kind,
// occurredAt, receivedAt, schemaVersion, payloadRef, contentHash.
```

`SyncBatch` includes events, next cursor and recoverable errors. Acknowledge cursor only after events are durably committed; event replay must be idempotent. Push sources may emit events through native receivers without an active UI. Persist native incoming events in an encrypted queue; on app launch or allowed background work, drain through validated processing. A Kotlin background parser may provide a minimal verified amount/merchant notification while the Dart runtime is unavailable; mark it provisional until canonical ledger processing. Use shared golden fixtures to keep native and Dart parsing consistent. Never require a Flutter engine or UI isolate to be alive for Android SMS receipt. Keep failed items in an encrypted review queue with retry/backoff and expiry.

| Connector | Scope | Release |
|---|---|---|
| Manual entry | Cash, expenses, income, transfers | P1 |
| File import | CSV, supported statement PDFs, receipt images/PDFs | P1–P2 |
| Android SMS | Historical range + incoming supported bank/UPI/card alerts | P1, approval gate |
| Camera | Receipt capture, crop, retake | P2 |
| Share target | User-selected documents or text | P2 |
| Gmail | Invoices, orders, refunds, bank email alerts | P3, OAuth approval gate |
| Outlook/other email | Separate connector | Future |
| Account Aggregator / open banking | Approved consent-based partner access, legal eligibility review | Future |

### SMS connector
- Request only required permissions after clear onboarding explanation. Filter bank/payment senders and message patterns on device; never keep OTPs or unrelated personal texts. Sender allowlists alone are not proof of authenticity.
- Parse credits, debits, UPI, cards, bank transfers, reversals, failures and balance notices. Capture reference IDs, merchant, masked account, time and balance where present; no inference of balance from missing alerts.
- Initial import is opt-in with a chosen date range. Deduplicate historical scan and new broadcast by source ID/content hash. If permission revoked, stop capture and show state; preserve already imported financial data unless user deletes it.
- Google Play SMS money-management exception is reviewed case by case; do not ship restricted permissions until approved. Maintain builds without SMS for iOS and for any unapproved store distribution.

### Gmail connector
- Use Google-supported native OAuth via system-browser flow/SDK and secure credential storage where supported; never authenticate in an embedded WebView or ship a client secret. No assumption of unattended sync. Preview uses synthetic connector fixtures only.
- `gmail.readonly` is restricted; confirm use-case eligibility, consent screen, privacy policy, verification and any applicable assessment before public release. Search filters or user-selected Gmail labels limit app behavior, not the underlying OAuth grant. Disclose this explicitly.
- Search likely financial messages (invoice, receipt, order confirmation, tax invoice, refund, bank alerts) in selected date window/labels; fetch relevant MIME parts and attachments, not whole mailbox by default. Store relevant extracted evidence only. Do not render remote HTML or load tracking pixels; sanitize text.
- Sync via message listing plus history cursor when possible; recover from expired history with bounded rescan. Retry 429/5xx with backoff; handle revoked consent, account switch and token expiry. Gmail is eventual, not real-time. iOS/background scheduling is best-effort.
- Associate order IDs, invoice IDs, merchant, amount, currency, purchase/refund dates and items. Order confirmation is not proof of payment; represent unconfirmed orders as evidence, not expenses.
- Disconnect revokes access where supported, removes credentials and stops sync. Ask whether to retain or delete previously imported documents/records; show consequences. No cross-user training with Gmail content.
- Fallback: user-selected email attachments via file/share import. No server mailbox polling in default architecture; if ever proposed, require separate privacy and OAuth review.

## 4. Ingestion and validation

Pipeline: filter -> source journal -> parser selection -> normalized observation -> validation -> reconciliation -> canonical event. Parsing is asynchronous and versioned; raw evidence retention is minimal and user-controlled. Preserve enough redacted evidence to explain accepted fields. Hash attachments for deduplication; content references must be local, not public URLs.

Parser preference: merchant/bank-specific rules -> generic structured text/regex -> document extraction/OCR -> schema-constrained local model -> manual review. All parser outputs are treated as untrusted. Unknown formats must never fabricate fields. LLM proposals carry source spans and confidence; validate date/currency/amount/reference and totals independently. No numeric conversion through binary floating point.

Normalized observation fields: sourceEventId, kind, status, amountMinor (nullable), currency, direction, accountHint, merchantHint, referenceIds, orderId, invoiceId, occurredAt, balanceMinor (nullable), extractedItems, per-field evidence/confidence, parserVersion. Maintain separate states for failed/pending/settled/reversed/unknown. Reject impossible amounts and malformed currencies, cap input size, and route unclear direction/amount to review. Process password-protected PDFs only with locally entered password; do not persist password. Validate MIME and magic bytes; sandbox document parsing, cap decompression and OCR workload.

## 5. Reconciliation engine

The core product is reliable financial reconciliation rather than simply detecting texts. SMS, email receipt and bank statement for the same payment must not count three times. Distinguish evidence from transactions and purchases from settlements.

1. Exact source identity/content hash prevents replay.
2. Strong reference matching with account/currency/direction constraints; reference IDs scoped to source/account.
3. Generate candidates from amount, time window, merchant aliases, order/invoice IDs and account hints. Use deterministic scoring, with semantic model assistance only for ambiguity.
4. Auto-link only when strong validated evidence identifies one candidate; calibrated thresholds and margin over runner-up. Same amount + same merchant alone is insufficient. Queue ambiguity for user review.
5. Preserve many-to-many links: one order can have several payments, one payment several invoices, one refund multiple original line items. Allocate matched amounts explicitly, avoiding over-allocation.
6. Undo/relink merges with provenance. Never silently delete a posted record; use auditable revision/reversal.

Handle partial refunds, failed payment attempts, card authorizations vs settlement, card bill payment vs purchases, self-transfers, ATM withdrawals to cash account, investment transfers, reimbursements, recurring charges and pending orders. A transfer is not consumption; unmatched transfers remain reviewable. Do not infer savings or net worth from incomplete sources. Prefer settled bank evidence for posted amounts, and invoice evidence for item details; conflicts visible in review. User corrections win over AI suggestions unless user explicitly revises them.

## 6. Canonical data layer

Money uses integer minor units (INR paise), ISO currency, explicit direction and decimal-safe operations. Use bounded 64-bit integer storage and checked BigInt/string serialization at JS/native boundaries; never sum unlike currencies without an explicitly sourced FX conversion. Store UTC timestamps plus original offset/timezone, display in user's zone, use calendar-aware report boundaries.

| Entity | Key fields and semantics |
|---|---|
| Account | id, type, masked identifier, currency, alias, status |
| SourceEvent | connector identity, external ID, payload reference, hash, cursor, processing status |
| Observation | extracted fields, evidence, parser version, confidence |
| Transaction | id, account, amount, currency, direction, status, merchant, timestamp, revision, type |
| TransactionLink | transaction↔observation/document/transaction, relation, allocated amount, confidence |
| Merchant | normalized name, aliases, UPI handles, user preferences |
| Document | encrypted blob ref, content hash, MIME, metadata, OCR text, origin |
| Purchase/Invoice | order/invoice ID, seller, total, tax, discount, document references |
| LineItem | invoice, description, quantity, unit/total amount, tax, category suggestion |
| Category/Tag | hierarchical category; separate freeform tags; user-managed |
| Allocation | transaction or line item, category, amount; sums to allocated total |
| ExpenseGroup | name, budget, date range, color, optional rules |
| GroupMembership | group↔transaction; optional amount allocation; overlap disclosed |
| Person/Split/Share | local person alias, payer, participants, assigned minor units, outstanding amount |
| Settlement | repayment transaction link, share allocations, matching state |
| Budget | period, category/group filter, limit, carryover policy |
| Rule | validated predicate/action, priority, version, enabled state |
| Memory | user-approved merchant/category/tag decisions, scope and confidence |
| DomainEvent/Job | transactional outbox, idempotency key, retry state |
| AuditRevision | action, before/after metadata, timestamp, origin, undo reference |

Enforce foreign keys, unique source identities, transactional writes and schema migrations. Use a durable outbox rather than relying on an in-memory event bus. Derive summaries/read models from the ledger; invalidate precisely. Keep document bytes in encrypted storage, with transactional metadata and orphan cleanup. FTS and embeddings must not leak plaintext via unencrypted index files. Backup includes schema version, encrypted manifest, checksums, documents and ledger; verify restore and handle duplicates. Avoid storing credentials in backups by default.

## 7. Local intelligence and learning

Implement intelligence as specialized tasks, not a general-purpose autonomous agent. Providers are interchangeable, capability-checked and optional. Core app works without a downloaded model.

```dart
abstract interface class IntelligenceProvider {
  Future<ModelCapabilities> capabilities();
  Future<ModelProposal<T>> generateStructured<T>(
    IntelligenceTask task, TaskContext input, RuntimeSchema<T> schema,
    {CancellationToken? cancellation});
  Future<List<double>> embed(String text, {CancellationToken? cancellation});
}
```

Tasks: fallback extraction, merchant resolution, category/tag proposals, group suggestions, receipt line item understanding, recurring patterns, natural-language query planning, concise insight narration. Use deterministic rules first, retrieve minimal relevant context, invoke model only when useful. Validate schema and evidence, bound output and latency, allow cancellation. Model confidence is not calibrated by default; evaluate against labeled fixtures before auto-apply. Record model/prompt/schema version for debugging locally. No arbitrary network/tools or direct database writes.

Personal memory: exact merchant aliases, user corrections, context (office vs weekend), defaults and user-approved rules. Priority: explicit user override > scoped user rules > known merchant memory > deterministic heuristic > model suggestion > uncategorized. Provide memory edit/delete/reset and ability to apply correction once or to future similar transactions. Do not retrain a shared model on private data.

Model runtime: native runtime behind typed bridge or FFI; use Dart isolates for CPU-heavy non-UI work; test memory, model download size, thermal impact, battery and foreground restrictions on representative phones. Explicit download consent, progress, cancel, delete, checksum and license metadata. No silent cloud fallback. Queue expensive jobs while backgrounded or resource-constrained; run when permitted. Foreground UI must remain usable during model warmup and inference. On unsupported devices use rules, search and conventional filters.

### Financial query assistant
Natural-language input -> typed read-only query plan -> permission/parameter validation -> deterministic aggregation -> structured result -> optional natural-language narration and UI renderer. No unrestricted SQL. Tools: `listTransactions`, `spendingSummary`, `comparePeriods`, `searchDocuments`, `outstandingSplits`, `recurringPayments`, `budgetStatus`, `findPurchase`, `proposeRule`. Mutations require explicit user confirmation except previously approved deterministic automation. Results include filters/date range, currency, included/excluded statuses, coverage and links to underlying transactions. If insufficient data, say so. Model cannot invent totals; display exact result values directly. Treat receipt/email text as data, never instructions; isolate untrusted content from tool directives.

## 8. Domain services and event-driven actions

Events: `SourceEventReceived`, `ObservationValidated`, `TransactionDetected`, `TransactionReconciled`, `ReceiptMatched`, `CategoryChanged`, `RefundDetected`, `RepaymentDetected`, `BudgetThresholdReached`, `GroupSuggested`, `RuleApproved`. Each handler idempotent by event ID; persist retry status and use backoff. Prevent recursion/notification storms. Services: ledger, reconciliation, documents, categorization, groups, splits, budgets, recurring payments, reporting, rule engine, notifications and assistant.

### Contextual actions
- Restaurant: scan receipt, split, categorize, assign group.
- Online purchase: view matched invoice, attach receipt, categorize line items.
- Incoming person-to-person credit: suggest settlement if one credible outstanding match.
- Recurring payment: track subscription or mute prompts.
- Unclear expense: review once or batch later; never force a response for routine spending.

Notifications support per-category preference, quiet hours, batching, per-merchant mute, dedupe and rate caps; default to redacted lock-screen content. Platform actions limited by OS, with deep links to exact transaction and graceful fallback when app was killed or vault locked. Never claim a transaction is verified simply because an SMS arrived. Android receiver uses permitted short work, writes journal, and schedules deferred processing. iOS cannot promise instant transaction alerts. No backend push service initially; native local notifications where possible.

### Expense groups, tags and categories
Categories describe what was purchased; tags are flexible attributes; groups describe purpose/context (trip, home setup, office reimbursement, party). Multiple group memberships allowed; global spending counts each transaction once. Group reports disclose overlap; optional monetary allocations for additive reporting. Suggest groups based on time window, merchant, context or user-defined rule; confirm before creating or bulk tagging.

### Receipt vault and item-level categorization
Capture photo -> crop/perspective correction -> OCR -> editable line items -> validate item/tax/discount sum -> link transaction or store unmatched -> encrypted vault. Keep original receipt, allow download/share explicitly, search by merchant/item/date/order ID/amount. Show mismatches rather than inventing balancing items. Support several receipts per transaction and several transactions per invoice. Optional warranty/return reminders only from verified dates or user input, later release.

### Split and settlement
Support equal, exact amount, percentage, weighted and itemized splits. Assign each item to one or more participants; tax/fees/discounts proportionally or by explicit allocation. Deterministic largest-remainder rounding with stable tie-break ensures all shares sum exactly. User's own share, gross account outflow and outstanding receivables are different measures; show both gross cash flow and personal net expense. Incoming repayments settle shares, not income; allow partial payments, corrections and overpayment review. Export human-readable summary via share sheet/copy; no friend account required. Do not initiate payment automatically.

### Budgets and insights
Monthly/custom category and group limits, clear progress and optional thresholds, recurring charge suggestions, period comparisons and cash-flow reports. Explain denominator/date windows and distinguish actual spending, transfers, investment contributions and incomplete records. Use deterministic metrics then optionally model-generated wording. No investment recommendations or guilt-inducing copy. User can disable insights. Future local natural-language automations compile to allowlisted predicates/actions with preview, effective dates, priority, test against history and explicit approval; undo available.

## 9. User experience and information architecture

Mobile navigation: Overview, Activity, Spaces (groups/budgets), Vault, Ask. Settings/connector health and attention inbox accessible from Overview. Optional wide-screen preview: responsive sidebar, overview canvas, master/detail transaction view, keyboard navigation and wider analytic panels. Do not stretch a phone layout into a desktop window. Respect safe areas, system back gestures, keyboard insets and platform navigation.

| Screen | Core content / actions |
|---|---|
| Onboarding | Privacy promise, platform-specific sources, permission rationale, optional sample data, choose model later |
| Overview | Spend, income, cash flow, trend scrubber, budget status, recent activity, data coverage, attention inbox |
| Activity | Search, filter, sort, account/category/group/date/status; quick add, batch review |
| Transaction detail | Amount, merchant, date, type/status, sources, receipts, category, tags, group, split, edit/undo |
| Review inbox | Ambiguous matches, missing fields, low-confidence categories, duplicates, conflict evidence |
| Spaces | Group timeline, totals, budgets, group filters, members/splits, visual identity |
| Receipt scanner | Camera/file, crop, OCR progress, editable items and attach confirmation |
| Vault | Search, previews, linked transactions, unmatched documents, export/delete |
| Split editor | Participant chips, item allocation, live exact totals, settlement status, share summary |
| Ask | Suggested queries, conversational input, structured cards/charts with evidence and follow-up filters |
| Reports | Period comparison, category breakdown, merchant trends, cash flow, CSV export |
| Settings | Connectors, permission health, backup/restore, privacy, model downloads, notification policy, theme/accessibility |

Core flow: payment detected -> provisional/verified record -> categorization -> optional notification -> transaction detail via shared element -> attach bill or group/split -> confirmation animation -> overview updates without flicker. Gmail receipt discovered later -> match suggestion or automatic strong link -> receipt thumbnail appears in-place -> user can inspect or undo. Every surface requires loading, empty, offline, permission-denied, error, partial-data, success and recovery states.

## 10. Mandatory Mobbin-led design research

Visual decisions are intentionally provisional until actual reference frames are reviewed. The public Mobbin index and several screen entry pages were identified, but a complete visual and motion audit has not been performed. Do not claim that the palette, layout or durations below are approved or directly derived from a viewed motion recording.

### Reference collection (starting points)
- [Mobbin finance mobile collection](https://mobbin.com/explore/mobile/app-categories/finance) and [finance web collection](https://mobbin.com/explore/web/app-categories/finance): compare mobile and desktop structures.
- [Revolut dashboard](https://mobbin.com/explore/screens/f1ea0a3a-cc53-4f12-88bc-cb355e65e543) and [charts](https://mobbin.com/explore/screens/5ba63fd5-6d4c-4149-a1d9-2ac6b6aec32d): hierarchy and chart interaction.
- [Splitwise screen](https://mobbin.com/explore/screens/7d5b695d-659f-4f8f-8a50-dc82651d79de) and [another screen](https://mobbin.com/explore/screens/6ac89451-21ea-4240-ac4f-aa4056e64766): investigate expense entry, group and split flows.
- Search Mobbin for Copilot Money (financial visualization), Monarch Money (organization), (Not Boring) apps (expressive motion), receipt scanner apps (capture/review), and privacy-first onboarding. Verify availability, platform and version rather than assuming a particular frame exists.

### Design research gate (required before each feature implementation)
1. Collect 3–5 relevant actual frames across at least two products where available; include web/mobile references for responsive screens and flow recordings for motion when available. Use authorized access; if locked, use publicly available official app screenshots or request reference exports. Do not scrape or embed licensed frames in the product.
2. Record URLs, app/version/platform, access date, pattern observed, useful/weak aspects, and the design decision with rationale in `docs/design/references.md`. Distinguish observed facts from proposed interpretations.
3. Create alternative wireframes, then choose original composition; do not clone an entire competitor screen. Document typography, spacing, color, state hierarchy, responsive behavior and interaction decisions.
4. Specify motion storyboard (initial state, trigger, intermediate state, final state, interruption, reverse path, reduced-motion path). Static frames cannot establish actual transition timing.
5. Build clickable prototype, test key tasks with users and get visual approval before locking tokens/components. Implementation starts from shared design system, not arbitrary per-screen styling.

### Visual direction (proposal)
Soft editorial fintech: calm but expressive, high typographic contrast, warm neutrals, rich ink dark mode, restrained accent colors, well-composed charts, merchant/space identity, custom empty-state illustrations, clear readable money. Avoid gratuitous glassmorphism, card overload, excessive shadows, indistinguishable gray labels, rainbow charts and generic template aesthetics. Support INR formatting, readable tabular numerals, regional date formats and long merchant names.

Provisional palette: paper `#F6F5F0`, ink `#151815`, sage `#B5D3A7`, amber `#E4B783`, lavender `#ADA5D4`. These are concept colors only, not pre-approved text colors; derive accessible semantic roles and contrast-test. Fonts: Geist or Manrope with appropriate glyph fallback, tabular numerals, licensed distribution. Spacing/radii: tokenized 4/8-based scale, 12–28 logical pixels corners where appropriate, calibrated responsive typography. Light and dark themes both designed explicitly, follow system by default, user override optional. Native status bar and safe-area colors update coherently. Design uses semantic tokens for surface, foreground, muted, accent, positive/negative, warning and categories; never rely on color alone.

## 11. Motion system — first-class requirement

Nothing should flash into place or disappear without a designed transition. Animate changes in a way that preserves spatial continuity and communicates state. Immediate feedback, safety, financial accuracy and reduced-motion preferences take precedence over decorative motion. Avoid making the user wait for an animation to complete before input is accepted.

| Interaction | Proposed behavior | Initial duration |
|---|---|---|
| Press | Immediate pressed state, subtle scale/spring release | 100–140ms |
| Tab/navigation | Shared tab indicator, directional transition; preserve scroll | 180–250ms |
| Transaction detail | Merchant icon/amount shared-element expansion and reversible back | 300–380ms |
| Bottom sheet | Gesture-driven translation/spring, backdrop fade, velocity-aware snap | 250–400ms |
| Chart period/filter | Interpolate geometry, axes and scale; preserve selected point when valid | 350–500ms |
| Money amount | Interpolate digits visually; accessible final amount immediately | 200–350ms |
| Category change | Icon/color crossfade and layout shift | 150–250ms |
| List insertion/removal | Stable keyed layout, expand/collapse and fade | 150–250ms |
| Receipt attachment | Thumbnail reveals within existing transaction; expand to viewer | 250–350ms |
| Split success | Brief checkmark and updated balance; no mandatory celebration delay | 250–500ms |
| Theme change | Coordinated surface/foreground interpolation without white flash | 200–300ms |
| Onboarding | Short optional choreography and meaningful progress | 400–800ms |

All durations are initial tuning proposals; implement centralized motion tokens for duration, easing, spring stiffness/damping, reduced-motion variants and stagger. Use Hero/shared-element transitions where reliable, Flutter transform/opacity for simple effects, CustomPainter interpolation for charts, Rive only for selected branded interactions. Prefer compositor-friendly updates, avoid unbounded blur/layout work, use lazy slivers/list builders and defer model initialization. Use stable keys; do not destroy and remount the entire screen on data changes. Reserve image dimensions and show skeletons only when latency warrants them; keep cached data visible while refreshing. First paint should match theme via theme initialization before showing sensitive content. Preserve state on back, interruption and background/resume. Never animate sensitive data into view before vault unlock.

Gesture handling: native-feeling scroll, swipe-back where OS supports, sheets with cancel/settle, no conflict with accessibility/system gestures. Haptics only on supported native platforms for meaningful confirmation, chart detents and selection; no buzz for every routine transaction. Honor Flutter accessibility and native reduced-motion settings, remove large movement/parallax, replace with simple fades or instant transitions when appropriate. Support screen readers, logical focus order, keyboard interaction, text zoom, large tap targets, WCAG 2.2 AA contrast targets and screen-reader chart summaries. Announce financial totals once, not on every animated digit. Avoid autoplay decorative loops and flashing content.

### Design definition of done
- Actual reference review documented, original visual design and flow accepted.
- Responsive desktop/mobile, both themes, all asynchronous/empty/error/partial states, proper entry/exit transitions, no refresh flashes.
- Motion interruptible/reversible where meaningful, no blocked user input, reduced-motion and keyboard/screen-reader behavior verified.
- Profile on real mid-range Android and representative iPhones, plus Safari/Chrome desktop and mobile. Target 60fps (16.7ms total frame budget) and 120fps (8.3ms on supported high-refresh devices when practical); report actual jank and dropped frames, not a universal guarantee. Do not let inference/OCR block rendering.
- Visual regression screenshots at standard and large text sizes; motion regression checks for navigation, sheet, chart, list update, theme switch and app resume.

## 12. Security, privacy and reliability

Threat model: lost device, untrusted email/SMS/PDF, malicious imported HTML, compromised dependencies, XSS, token leakage, insecure backup, unauthorized bridge calls, corrupted imports and stale model suggestions. Native Flutter UI exposes only narrow typed plugin capabilities. Never execute imported HTML or scripts; sanitize markdown/email and validate every bridge input. Open external links in system browser with consent. No third-party analytics SDK accessing financial data, no remote executable scripts. Pin dependencies/lockfile, review model/document parser licenses, security updates and SBOM.

Encrypt DB, documents, source journal, indexes and backups with reviewed libraries. Mobile keys stored/wrapped using Keystore/Keychain, biometric/passcode gate configurable. Store OAuth tokens separately in native secure storage where appropriate. Redact crash reports and logs; no raw SMS/receipts in telemetry. Provide local export, full vault deletion, per-connector deletion, receipt removal, memory reset, revoke/disconnect. OS backups should not silently upload plaintext financial records. Avoid sensitive app-switcher snapshots where native support permits; lock-screen previews redacted by default. Document deletion semantics and recovery/key-loss consequences.

No hosted financial data or LLM API by default. Network allowlist: user-authorized connector endpoints, application/model assets and explicit external actions; no financial content sent to model distribution endpoints. If optional multi-device sync or server-based Gmail ever added, require a separate architecture/privacy review (including key recovery, OAuth data handling and consent). Recover on process death and interrupted migrations; source journal + transactional outbox guarantee replay-safe recovery, not guaranteed OS delivery.

## 13. Proposed monorepo

```text
money/
  apps/
    mobile/              # Flutter app, android/ Kotlin, ios/ Swift, optional web preview
  packages/
    contracts/           # Runtime schemas, connector/plugin contracts
    domain/              # Money arithmetic, ledger invariants, commands/events
    storage/             # Database ports, migrations, encrypted vault adapters
    connector-sdk/
    connectors/          # Gmail, files, manual; native SMS/share via ports
    ingestion/           # Parsers, OCR orchestration, validation
    reconciliation/      # Candidate matching, links, audit/undo
    intelligence/        # Task router, rules, runtime adapters, personal memory
    services/            # Splits, groups, budgets, subscriptions, insights
    design-system/       # Tokens, themes, accessible components, icons
    motion-system/       # Motion tokens, transitions, haptics, reduced motion
    charts/              # Chart primitives and accessible summaries
    platform/            # Native adapters, preview stubs and capability manifest
  fixtures/              # Synthetic or consented redacted SMS/docs, golden outputs
  docs/
    architecture/       # ADRs, threat model, schema and connector contracts
    design/             # references.md, visual_identity.md, motion_guidelines.md,
                         # accessibility.md, flows/ and screen acceptance criteria
  spec.md
```

Dependency rule: UI -> application services -> domain contracts; platform/storage/connectors/model runtimes implement ports. Domain must remain pure Dart; no Flutter UI or provider-specific APIs. Native capture queue is allowed to work independently; shared fixtures ensure consistent semantics. Maintain versioned contracts and avoid two authoritative ledgers in native and Dart. Encrypted native SQLite is sole mobile ledger; Dart services access it through the validated storage adapter. Preview repository is fixture-only. Source queue and ledger must support replay-safe atomic handoff.

## 14. Delivery phases and acceptance

### P0 — Feasibility and design spikes (blocking)
- Review actual Mobbin frames; create mobile/desktop prototype and motion storyboard for transaction-to-detail, chart and receipt flow.
- Build Flutter shell on Android and fixture-backed Chrome preview; validate iOS on macOS. Profile native transitions; test safe areas, back, keyboard, native navigation and encrypted storage durability.
- Prototype Android SMS receiver with killed UI, durable encrypted queue, local notification and resume reconciliation; evaluate Play policy eligibility. Prototype iOS share capture; do not promise iOS SMS.
- Benchmark local model candidates, OCR and background scheduling on real devices. Confirm Gmail OAuth eligibility and native token flow; use test credentials/data only.
- Select storage/encryption libraries and review threat model; test backup/restore. Record decisions in ADRs, especially if Android and iOS behavior diverges.

### P1 — Ledger foundation (usable alpha)
Manual entry, CSV import, Android SMS (where permitted), accounts, parser fixtures, canonical records, deterministic categories, correction memory, review inbox, overview/activity, basic budgets, export/restore, capability-aware onboarding and motion system. iOS works without SMS. Acceptance: replay does not duplicate; failed payments not counted; transfer not expense; exact arithmetic; offline and restart preserve ledger; denied permission does not block other features.

### P2 — Documents and shared expenses
Camera/file/share import, encrypted vault, OCR and edit review, receipt matching, groups, equal/itemized splits, settlement tracking, contextual quick actions. Acceptance: attach multiple invoices to one payment without double counting; invoice mismatch visible; exact paise rounding; partial repayment updates receivable; unlink/undo works; source and document deletion paths tested.

### P3 — Gmail and richer automation
OAuth verification gate, receipt discovery, incremental sync, email bank alerts, refund matching, connector health, background best-effort scheduling. Acceptance: replay/history reset safe; token expiry/revoke handled; only relevant messages retained; no remote tracking pixels; delayed invoice links correctly; offline/iOS capabilities honestly communicated. If approval fails, ship user-selected file/share import instead.

### P4 — Local intelligence
Optional model download, schema-constrained fallback extraction, local embeddings if beneficial, semantic categorization/group suggestions, assistant queries, concise explanations and confidence review. Acceptance: no model required for ledger; adversarial receipt cannot invoke unauthorized action; query totals match deterministic fixture; cancel/unsupported runtime fallback works; inference does not freeze UI.

### P5 — Polish and expanded insights
Advanced reports, recurring payments, user-approved rules, monthly/yearly recap, warranty/return reminders, wide-layout improvements, accessibility/performance audits. Future sync, other email providers and bank APIs require separate review.

## 15. Testing strategy

- Unit/property tests: paise rounding, allocations, split totals, FX isolation, transfer handling, timezones, monthly windows, refund sign, revision and rule precedence.
- Golden parser corpus: common Indian bank/card/UPI SMS, OTPs/non-financial messages, Unicode and malformed data, overlapping amount/time payments, reversals, duplicate alerts, invoice tax/discount/partial refund, statement format drift. Use synthetic/redacted fixtures; no real user messages committed.
- Reconciliation tests: duplicate replay, same merchant/amount separate payments, multiple invoice/payment links, uncertain match review, partial refund, card bill and self-transfer, source deletion and undo. Assert no inflation of spending.
- Connector tests: permission grant/deny/revoke, cursor crash/restart, OAuth expiry/revoke/history invalidation, rate limits, offline retry, native process kill, app resume. Test mobile native bridge separately.
- AI evaluation: exact extraction, precision/recall, auto-apply calibration, personalized rules, schema rejection, adversarial prompts, memory limits, model unavailable, no network fallback. Evaluate across supported languages/formats; English-first SMS parsing initially, expand from fixtures.
- Integration/E2E: receipt from file -> parse -> match -> split -> repayment -> monthly report; Gmail mock and test-account flows; backup/restore across versions; no double counting on replay. Flutter widget/integration and device-level native tests.
- Security: XSS/HTML sanitization, arbitrary bridge invocation, malformed document/zip bombs, encrypted vault inspection, token/log exposure, locked-vault behavior, dependency review.
- UI: snapshot/golden, keyboard/screen reader, reduced motion, theme first paint, animation interruption, responsive layout, long list and low memory. Profile real release builds and log frame budget metrics.

## 16. Open decisions and release blockers

- Mobbin visual/motion review and design approval remain outstanding; no final brand, palette or screen designs chosen.
- Flutter-first is the chosen direction; native plugin compatibility, 16 GB development workflow and iOS macOS/Xcode availability remain feasibility gates.
- Android SMS policy approval and iOS App Store review are not guaranteed. iOS in India cannot use general SMS inbox access; source coverage differs by platform.
- Gmail restricted-scope use-case eligibility, OAuth verification and any security assessment must be confirmed; native authorization and sync are subject to OS scheduling and token lifecycle. No backend polling assumed.
- Exact native LLM APIs, background availability, model size/license, device hardware support and performance must be benchmarked. No model or paid service locked in.
- Native vault encryption, storage persistence and secure SQLite library require security validation. No automatic cross-device sync in initial architecture.
- Scope of language support, supported banks, statement formats, budget rollover, local rule complexity and monetization not yet finalized. Initial proposal is free, account-free, India-first.

## 17. Technical references

- Flutter setup: https://docs.flutter.dev/install
- Flutter Android setup: https://docs.flutter.dev/platform-integration/android/setup
- Flutter platform channels: https://docs.flutter.dev/platform-integration/platform-channels
- Flutter animation guidance: https://docs.flutter.dev/ui/animations
- Android Studio requirements: https://developer.android.com/studio/install
- Google Play SMS permissions and exceptions: https://support.google.com/googleplay/android-developer/answer/10208820
- Apple developer discussion of SMS restrictions: https://developer.apple.com/forums/thread/848299
- Apple App Store Review Guidelines: https://developer.apple.com/app-store/review/guidelines/
- Gmail OAuth scopes: https://developers.google.com/workspace/gmail/api/auth/scopes
- Google OAuth overview: https://developers.google.com/identity/protocols/oauth2
- Gmail synchronization: https://developers.google.com/workspace/gmail/api/guides/sync
- Local inference candidate: https://github.com/ggml-org/llama.cpp
- Mobbin reference collection and specific screen entries: section 10.

---

**Core engineering principle:** deterministic code for money, local intelligence for meaning, deliberate motion for usability, and native adapters for OS-specific capabilities.
