# Money — trimmed spec (personal, Android-first)

**v0.4 · 2026-12-02** · supersedes the scope (not the principles) of `spec-flutter.md` v0.2.
Principles kept: deterministic code for money, integer paise, source journal → observation → reconciliation → ledger, no hosted backend, no AI arithmetic, provenance + undo for every change.

## 1. Decisions

| Question | Decision | Consequence |
|---|---|---|
| Product scope | **For any bank, card or wallet; India first.** The owner's HDFC accounts are the first test corpus, not the scope | Bank knowledge is data (institution registry), India specifics sit in one region pack; see `docs/architecture/adr-004-multi-institution-ledger.md` |
| Audience | Personal tool; signed APK on GitHub Releases for anyone who wants it | No Play Store review; no Gmail OAuth verification; distribution friction instead (see §2) |
| Platform | Android only. iOS deferred, no Mac needed | Drop iOS adapters, Swift, share extension, Apple models from scope. Keep platform interfaces so iOS stays possible |
| Primary goal | **Automatic capture + accuracy** | Everything in P0–P1 serves this |
| Secondary goal | **Splits with weighted tax/fee allocation, applied automatically by rules** | One allocation engine shared by splits and category allocation (§5) |
| Tertiary | Receipts / document vault | Minimal: attach image/PDF to transaction in P2; OCR later |
| Flutter Web preview | Dropped | Use widget tests + device. Saves a whole fixture-adapter layer |
| Local LLM | **P1, for unknown formats and merchant names** (§4). Natural-language Ask stays P4 | LLM proposes, code validates, user confirms once per format, confirmation compiles to a deterministic rule. **Gemma 4 E2B via LiteRT-LM (GPU)**, optional ~2.6 GB download; see `docs/architecture/adr-001-local-llm.md` (llama.cpp + Qwen evaluated and rejected) |
| Gmail OAuth | Dropped | Replaced by IMAP + Gmail app password (§3). **Promoted to P1**: HDFC alert emails close the small-UPI SMS gap, and merchant receipt emails (Zomato, Swiggy, Uber, Rapido, Amazon) carry itemized bills for splits |

## 2. Distribution reality (must verify in P0)

1. **Play Protect enhanced fraud protection (India).** Since the Oct 2024 pilot, Play Protect blocks installs of apps that *declare* `RECEIVE_SMS`, `READ_SMS`, notification-listener or accessibility permissions when installed from a browser, messaging app or file manager. A GitHub APK downloaded in Chrome is exactly that path. Current status of the pilot is unconfirmed — **test on your own phone first.**
   - Mitigations: install via `adb install` (not an "internet sideloading source"); install via an app-store client such as Obtainium/F-Droid (verify whether it is exempt); users temporarily disabling Play Protect (document, don't encourage).
   - **Build two flavors:** `core` (no SMS / no notification permissions: manual, statement import, splits) installs anywhere; `capture` (SMS; later optional notification listener) is for users who can install it. Same codebase, Gradle product flavors, separate manifests.
2. **Android developer verification.** Enforcement starts Sept 2026 in BR/ID/SG/TH; global (incl. India) "2027 and beyond". Register early. The free limited-distribution account is capped at ~20 devices — fine for personal + friends; full verification needed beyond that. `adb` installs remain allowed.
3. **Android 13+ restricted settings** block sideloaded apps from enabling notification access until the user taps "Allow restricted settings" in App info. Onboarding must walk through this.
4. Release hygiene: reproducible signed builds from CI, published SHA-256, changelog, no network permission in `core` beyond optional backup.

## 3. Capture & coverage

SMS alone is incomplete in India: UPI Lite payments send no bank SMS, and some banks skip SMS for small UPI amounts (e.g. HDFC: debits < ₹100). Coverage is therefore a first-class, measured property, not an assumption.

| Source | Phase | Role |
|---|---|---|
| Manual quick entry | P1 | Cash, corrections. Home-screen widget + quick-settings tile, ≤2 taps |
| Android SMS: history import + live receiver | P1 (`capture`) | Primary real-time source. **Capture rule B:** keep any message from a business sender (DLT header such as `AX-HDFCBK`, or any alphanumeric non-phone sender) whose body has an amount (`Rs`/`INR`/`₹` + digit); OTPs are rejected first. The institution registry only labels the sender, it never drops a message |
| Statement import: CSV, XLS, password-protected PDF (bank + credit card) | P1 | **Ground truth.** Monthly reconciliation closes SMS gaps |
| Notification listener: Gmail + GPay/Paytm (`capture`, opt-in) | **P2** | **Trigger and hint, not source of truth.** A Gmail notification from an allowlisted sender (HDFC alerts, merchants) wakes the IMAP connector to fetch that one message immediately → near-real-time email capture without polling. If the snippet contains a parseable amount, create a *provisional* observation that the full email later confirms. GPay/Paytm notifications only exist for incoming money → settlement hints. Limits: snippet is truncated (no items), Gmail doesn't notify for Updates/Promotions categories by default (where alerts and receipts often land), notifications can be grouped/missed and have no history. Filter by package + sender in Kotlin; drop everything else unstored. Extra cost on top of SMS is only the restricted-settings toggle (Play Protect already reacts to SMS). |
| Share-to-app (text, PDF, image) | P2 | Anything else |
| Email via IMAP + Gmail app password | **P1** (HDFC alerts) · **P2** (merchant receipts) | Second primary source. HDFC alert emails cover UPI amounts that get no SMS. Merchant receipt emails give items, taxes and fees. Discloses that an app password grants full mailbox access; password in Keystore. Server-side filtering with Gmail's `X-GM-RAW` IMAP extension (`from:(…) newer_than:…`), fetch only matching messages, HTML → sanitized text, never load remote content. Sync: periodic WorkManager (≥15 min) + IMAP IDLE while app is open. |

### Coverage meter
Per account and month: `statement rows matched / statement rows`, SMS-only items not on statement, unmatched statement rows. Shown on Overview. A **"Close the month"** flow imports the statement, auto-links, and puts the rest into a batch review. This is the accuracy loop.

## 4. Accuracy engine

**Parsing**
- **Format clustering first.** Every message gets a *template signature* (amounts → `{AMT}`, digits → `#`, UPI IDs → `{VPA}`, whitespace normalized). Messages sharing a signature share a format. ~700 HDFC SMS should collapse to tens of formats, so expensive work happens per format, not per message.
- **Known format → template rule.** Rules are data (signature + field spans), versioned, stored locally; deterministic, instant, background-safe. Golden fixtures (synthetic/redacted) keep them honest.
- **Unknown format → LLM proposal** for one representative message. The model returns *spans*, never values. Validation, all in code:
  - every field must be a verbatim substring of the message, else dropped;
  - amount parsed from its span by `Money.parse` (no model arithmetic);
  - direction must be an enum value backed by a debit/credit keyword in the message;
  - if the generic parser's single unambiguous amount disagrees → review.
  The proposal shows immediately, marked *AI-read*, with one-tap ✓ / fix.
- **Confirmation compiles a rule.** ✓ or a correction turns the spans into a template rule for that signature; all past messages in the cluster are re-parsed and future ones skip the model. User effort ≈ one tap per format.
- **Merchant naming:** model suggests a display name for raw payees (`zomato.payu@…` → Zomato); confirmed names go to alias memory.
- **No model available** (not downloaded, unsupported device, Gemini Nano in background): generic parser amount + review item, as today. Live SMS of an unknown format in the background gets a provisional notification; the model runs when allowed.
- Recognize and never ingest OTPs. Separate states: pending / settled / failed / reversed / unknown. Card mandate pre-debit notices and UPI AutoPay notices → **upcoming** items, not transactions.
- "Teach this format" (manual highlight of spans) remains the fallback when the model is absent or wrong; it produces the same kind of rule.

**Reconciliation** (unchanged from v0.2 §5, keep all of it; the current first cut is [ADR-004](docs/architecture/adr-004-multi-institution-ledger.md): reference match first, then a single candidate in a time window, excluding a transaction that already has evidence from the same source kind; several candidates go to review): source identity → reference match (UPI RRN, card auth code, IMPS/NEFT ref) scoped by account → scored candidates (amount, time window, merchant alias, account hint) → auto-link only with a unique strong match and margin → otherwise review. Many-to-many links with explicit allocated amounts. Revision/undo, never silent delete.

Explicitly handled in P1: duplicate SMS, SMS ↔ notification ↔ statement triple for one payment, failed + retried UPI, reversals, card bill payment vs card purchases, self-transfers between own accounts, ATM → cash account, refunds.

**Learning**: merchant alias memory (VPA → merchant, `PAYTM*XYZ` → name), user corrections apply "this once" or "future similar". Priority as v0.2 §7.

**Targets**: ≥95% exact amount/direction/account on corpus; 0 duplicates on replay; coverage ≥98% of statement rows after month close.

## 5. Allocation engine (splits + tax/fee weighting)

One pure-Dart engine used for (a) splitting between people and (b) allocating one transaction across categories/line items.

**Input model**
```
Bill
  lines[]: { description, amountMinor, taxRateBp?, participants[] with weights, category? }
  adjustments[]: { kind: tax|serviceCharge|deliveryFee|packaging|tip|discount|roundOff|other,
                   amountMinor (signed), basis: proportional|equal|toPerson|byTaxRate }
  total (from ledger transaction or receipt)
```

**Rules**
- Line → participant shares by weight (equal = all weights 1; percentage, shares, exact amounts are weight forms).
- **Tax by rate:** per-line GST (`CGST+SGST` or `IGST`, and mixed rates on one bill) is attributed to the lines it applies to, then follows those lines' participants. If the bill only shows tax totals, allocate proportional to taxable line amounts.
- Service charge, delivery, packaging: proportional to pre-tax subtotal by default; per-adjustment override (equal, or assign to one person).
- Discounts: proportional unless flagged as item-specific. Round-off: proportional, last via largest remainder.
- **Exactness:** every allocation uses largest-remainder rounding in paise with a stable tie-break (participant order, then id). Invariant: Σ shares == total, asserted in tests and at runtime. If line items + adjustments ≠ transaction total, show the mismatch; never invent a balancing line.
- Property tests: random bills, weights and rates → sums exact, no negative shares unless a discount exceeds a line, deterministic output.

**Automatic splits**
- Split rules: predicate (merchant / category / account / group / amount range / weekday) → split template (participants + weights + adjustment policy). E.g. "Rent → 50/50 with roommate", "Netflix → ¼ each", "anything in group *Goa trip* → equal among trip members".
- Applied when a transaction is reconciled; marked *auto-split*, one-tap undo, editable. Rule preview runs against history before saving.
- Without a receipt, an auto-split uses the total with the template's weights. With entered/scanned items, recompute itemized.

**Settlement**
- Person = local alias + known UPI VPAs + phone (optional). Incoming credit from a known VPA matching one outstanding receivable → suggest settlement (auto-apply only on exact amount + single candidate). Partial and over-payment supported. When several open parts of that person have exactly the credit's amount, the oldest of the equal parts is the one candidate settled, and the notice names it (one-tap Undo; decisions.md "Auto-settle").
- "Request" shares a text summary + `upi://pay?pa=…&am=…&tn=…` link via share sheet. App never initiates payment.
- Reports separate gross outflow, personal share (net expense) and receivables.

## 6. Architecture simplifications vs v0.2

- **Single parser, in Dart.** Kotlin `BroadcastReceiver`/listener only appends raw events to an encrypted native queue and enqueues WorkManager work. Processing runs Dart in a headless engine (WorkManager callback). The notification is posted after canonical processing, so no "provisional" duplicate parser. Validate in P0 that latency is acceptable (target < 10 s from SMS to notification).
- Native queue: small SQLCipher (or Keystore-wrapped AES file) DB owned by Kotlin; Dart drains it in a transaction and acks by id. Idempotent on content hash.
- Storage: Drift + SQLCipher; key wrapped by Android Keystore; optional biometric gate.
- Packages: `domain` (money, allocation, ledger invariants), `ingestion` (region pack, institution registry, parsers + corpus), `reconciliation` (matching, pure Dart), `storage` (Drift ledger), `app`. Others (connectors SDK, intelligence, charts, motion) start as folders inside `app` and split out only when needed.
- Backup: encrypted, passphrase-held export file; optional upload to the user's own Google Drive app-data folder (`drive.appdata`, non-restricted). This is the only answer to "phone lost".
- Design: one design-system pass (Mobbin references → tokens, components, motion tokens) before P1 UI, not a research gate per feature. Motion and accessibility requirements from v0.2 §11 stay.

## 7. UX (Android)

Tabs: **Overview · Activity · Splits · Review** (Settings from Overview). Vault/Ask come later.

- **Overview:** this month's spend vs last, upcoming charges (mandates, AutoPay, card due dates), coverage meter, receivables/payables, recent activity.
- **Activity:** search + filter chips; swipe to categorize/split; batch review.
- **Review:** ambiguous matches, unknown formats ("teach this format"), low-confidence categories. Designed to be cleared in one sitting; never nags per transaction.
- **Splits:** people balances, groups/trips, split rules, settle/request.
- **Notifications:** daily digest by default; instant only for chosen categories, large amounts, auto-splits and settlements. Redacted on lock screen.
- **First run:** pick SMS history range → import → see 6 months immediately ("first 60 seconds"). `core` flavor: import one statement instead.
- **Privacy mode:** blur amounts toggle (quick-settings tile).

## 8. Phases

### P0 — Feasibility spikes (1–2 weeks)
- Install a `capture`-flavor APK from a Chrome download on your phone; record Play Protect behavior. Repeat via `adb` and via Obtainium. Decide distribution guidance.
- SMS receiver with app killed → native queue → WorkManager headless Dart → notification. Measure latency, survive reboot, Doze, OEM battery killers (Xiaomi/Samsung/OnePlus).
- Drift + SQLCipher on device: open/migrate/benchmark 50k transactions; verify file is encrypted.
- Parse 3 of your own bank PDFs (password-protected) locally.
- IMAP spike: log in with a Gmail app password, run an `X-GM-RAW` search for HDFC alert + merchant senders, fetch and sanitize 20 messages. Evaluate the Dart IMAP library (`enough_mail` or alternative) for maintenance status; fall back to Kotlin (Jakarta Mail/Angus) behind a channel if needed.
- Notification spike: log what a Gmail notification for an HDFC alert and a Zomato receipt actually contains (title, text, bigText, sender), and check which Gmail category tab they land in.
- Export ~10 `.eml` each: HDFC alerts, Zomato, Swiggy, Uber, Rapido, Amazon (redacted) into the corpus.
- Build 30-case SMS fixture corpus from your banks (redacted).
- Register as Android developer (limited distribution account).
- **LLM spike:** llama.cpp built with the NDK, run on the Pixel 8 against synthetic HDFC-style SMS with JSON-schema-constrained output. Measure per-message latency, tokens/s, peak RAM, model size for Qwen2.5 0.5B and 1.5B (Q4). Pick the smallest model whose span proposals pass validation on the fixture set. Check whether Gemini Nano Prompt API is available on the device.

### P1 — Capture + accuracy alpha
SMS history + live, statement import (CSV/XLS/PDF), manual + widget, accounts, format clustering + template rules + LLM span proposals + confirm-to-rule, optional model download (consent, progress, checksum, delete), corpus, reconciliation, transfers/refunds/failed, categories + correction memory, review inbox, coverage meter + month close, overview/activity, encrypted backup/restore, motion system basics.
**Acceptance:** an LLM proposal with a non-verbatim or disagreeing field never becomes a parsed observation; one confirmation per format re-parses its whole cluster; everything works with no model installed; replay → no duplicates; SMS + statement for the same payment counted once; failed/reversed not counted; self-transfer not expense; 0 rounding drift; ≥98% statement coverage after month close on your real data; kill/restart/reboot loses nothing.

### P2 — Splits + merchant receipts
Allocation engine (§5), itemized manual entry, GST/service-charge weighting, split rules + auto-apply, people + VPA memory, settlement matching, UPI request link, groups/trips. Merchant receipt email parsers (Zomato, Swiggy, Uber, Rapido, Amazon) → line items, taxes, fees, discounts, tip → linked to the payment and pre-filled into the split editor. Gmail/GPay notification listener as IMAP trigger + provisional hint. Share-to-app, attach receipt image/PDF to transaction.
**Acceptance (added):** a Gmail notification for an HDFC alert produces a confirmed transaction within ~1 min via targeted IMAP fetch; with the listener disabled, periodic IMAP still captures everything; a Zomato order email (items @5% GST, delivery fee, platform fee, packaging, coupon, tip) matches its UPI payment and splits exactly; Amazon order confirmation without a matching debit stays *evidence*, not spend; a refund email links to the original order.
**Acceptance:** property tests on allocation; a restaurant bill with mixed GST rates + service charge + discount splits exactly; auto-split undo; partial repayment updates receivable.

### P3 — Receipts + extra signals
Receipt OCR (ML Kit) for paper bills → editable items → allocation engine, document search, more merchant parsers, Google Takeout Google Pay import.

### P4 — Ask and richer intelligence
Natural-language Ask (typed read-only query plans over deterministic aggregation), semantic categorization/group suggestions, local embeddings if useful. Never required.

## 9. First corpus (owner's accounts)

The product is for any bank (§1). The owner's accounts are all HDFC Bank, so the first corpus and the first formats are HDFC's; other banks are added from their real messages, not guessed.

| Account | Typical payment paths | Evidence available |
|---|---|---|
| HDFC savings + Acme debit card (Visa) | GPay UPI (most spend), Paytm UPI (fallback), card swipes/online | HDFC SMS, HDFC email InstaAlerts, NetBanking statement (XLS/CSV) |
| HDFC ACME credit card — RuPay | **UPI on credit card via GPay**, card | HDFC card SMS, card statement (PDF via PayZapp/email) |
| HDFC ACME credit card — Visa | Card online/POS | HDFC card SMS, card statement |
| GPay / Paytm (apps, not accounts) | Initiators of UPI payments | No notification for outgoing payments (confirmed by owner). Google Takeout Google Pay export as optional backfill (verify) |
| Merchants: Zomato, Swiggy, Uber, Rapido, Amazon | Paid via the above | Receipt/order emails with items, taxes, fees |

Consequences:
- **Accounts are disambiguated by masked last-4 digits** (savings a/c, debit card, two ACME cards) and by SMS template. Both ACME cards are separate liability accounts.
- **Small-UPI gap → closed by HDFC email alerts** (confirmed by owner), so IMAP is P1. Still check in P0 whether the no-SMS rule also applies to RuPay-credit-card UPI.
- **Multiple evidence for one payment is the normal case:** HDFC SMS + HDFC alert email + statement row (shared UPI RRN), plus a merchant receipt email for food/rides/shopping. The SMS↔email↔statement triple must collapse to one transaction; the merchant email attaches as purchase detail. Reconciliation tests start with this.
- **Merchant matching:** UPI to Zomato/Swiggy/Uber etc. often shows an aggregator VPA or payee name, not the brand. Match receipt ↔ payment on amount + time window (receipt timestamps can lag) + merchant alias memory; ambiguous (two same-amount orders) → review.
- **Card bill payment** (savings → ACME) is a liability payment, not spend. Must be recognized from day one, or every month double counts.
- Account statement: prefer NetBanking XLS/CSV over PDF for P1; ACME statements are PDF → password-protected PDF parser needed in P1.
- P0 corpus: ~30–50 of your own HDFC SMS + the `.eml` set above (savings UPI debit/credit, debit card POS/online, ACME RuPay UPI, ACME Visa, card bill payment, refund, failed/reversed UPI, ATM, mandate/AutoPay pre-debit, OTP to reject), redacted. Plus one statement of each account.

## 10. Still open
- Do you use UPI Lite in GPay/Paytm? (No bank SMS at all for those; only app notification or Takeout covers them.)
- Whether `core` flavor is worth shipping or `capture` + adb instructions is enough.
- Budgets: in P1 (simple monthly category limits) or later?
- Exact Play Protect behavior in Dec 2026 — the deciding P0 result for GitHub distribution.
