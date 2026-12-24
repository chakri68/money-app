# To do

Ordered. Move items to **Done** with the commit hash when finished. The rules
in [`docs/architecture/decisions.md`](architecture/decisions.md) apply to all of
them; in particular, long work goes in a background job ([ADR-002](architecture/adr-002-background-work.md)).

## Next

- **Tester feedback, wave 2 (2026-12-22), for 1.0.8:** **done** (commit below). (1) A
  payment's message and "Something wrong?" moved to the end of its sheet. (2) Every change
  made in the sheet (name, category, a format fix, a note for the AI) is said in the sheet
  under where it started, with Undo (snackbars sat under the sheet, unseen). (3) The new
  category sheet's icons and colours in even columns, edge to edge. (4) Name on every
  payment, showing the name: its payee's (every payment to them), the remembered UPI id's,
  this payment alone (no payee, or labelled: a name-only `PaymentLabel`), or one entered
  by hand's edit. (5) Ask knows the owner's payment notes (a `note` filter, a Notes line in
  the prompt, the rule reader). (6) "Which payments?" after a name, a category or Not a
  a payment: only this one, all with its payee, or this one and new ones (earlier ones
  pinned as they show; a payee hidden all or from a day on, Settings → Hidden payees).
  (7) A note for the AI from a payment re-reads only messages that mention its payee
  (`NotesReread.terms`). (8) Re-reads with notes keep the backlog's pace: more than
  `backlogThreshold` only while charging with the screen off (was: always at once, fix
  wave M3); "Read now" asks first ("Read now?", the time it takes). Phone checks: a name given to a payment with no payee
  survives a re-read and restart; Ask "hill trip"-style questions on the device's model.
- **Tester feedback, wave 1 (2026-12-22)**, the reading-and-fixing part: **done** (`b234a45`).
  A payment's sheet opens with its message (what was read marked in place, how it was read),
  "Something wrong?" → "What's off?" (name, category, "Show it the right words" on this
  message's format, not a payment, duplicate, a note for the AI), Delete on payments read from
  a message ("Why delete it?"), the same sheet on Review, a one-time tip on Activity
  (decisions.md, wave 1). Phone checks: "Show it the right words" from a payment opens its
  format and the re-read follows (Settings → AI reading shows the apply job); Not a payment
  and Duplicate survive "Re-read" and an app restart; Undo of each; a statement row's
  Duplicate (a "Same as" on a row no longer waiting is refused: says "Couldn't change it");
  the tip at the phone's font size. The other wave-1 items (categories, model download,
  intro carousel, Settings lag) are separate.
- **Google Play (capture app, India): local prep done** (`3312142`, `docs/play.md`):
  the AAB in the release workflow, a 64-bit-only capture app, the shared SMS disclosure
  (first run and Settings), the privacy page at thingsintheory.com/money/privacy/ (site
  repo). Owner, in Play Console: create the app, upload the signing key
  (PEPK), fill in the forms, record the demo video, start the closed test (14–15 testers,
  14 days), submit the SMS declaration. **Submitted 2026-12-22** (closed test Alpha,
  1.0.6 / code 7); **published the same day**; 1.0.7 (code 8) live the same day; 1.0.8 (code 9) uploaded by CI and published on 2026-12-24 (the first automated upload). Next: 1.0.8 checks the in-app update prompt on a Play install; testers join, 14 days, apply for production.
- **Tester feedback, wave 1 (2026-12-22), for 1.0.7:** (1) Delete on every payment: one
  read from SMS asks why first (Not a payment / Duplicate / Wrong amount or details) and
  hides it, with Undo; never comes back on a re-read. (2) Activity rows: no grey ripple
  (press fade, ui-ux conventions). (3) Categories: "New category" in a payment's category
  picker (name, icon, colour), same sheet as Settings -> Categories. (4) Model nudge: a sheet
  once after setup when no model is installed (Download opens the browser at the official
  file, then Import) and a dismissible Overview card until one is. (5) Intro carousel before
  setup: 4 slides (SMS spending; stays on your phone; splits and trips; optional AI), Skip on
  each. (6) Latest readings: off Settings, behind one row that loads them when opened (the
  300 readings loaded with Settings were the lag). (7) A payment's message: "Fix how this is
  read" (the fix-format page for its format) and "Tell the AI" (a model note prefilled).
  **(3), (4), (5) done** (`bc3fd77`): "New category" at the end of the payment's picker and
  a "New" chip in the add sheet; 36 icons (appended); the intro slides (`?state=firstrun`,
  `?open=intro`); the model sheet (`?open=modelnudge`) and Overview card
  (`?tab=0&model=none`). Phone checks: Download opens the browser and the 2.5 GB file
  downloads, then Import from Downloads; the card goes once a model is in (Settings too,
  on return); the intro's back gesture; the core build shows no card.
- **Turn R8 back on before Feb 2027** (Play: "DEX code optimisation below threshold",
  obfuscation 4%; fix-by Feb 2027 or visibility and publishing may suffer). R8 is off in
  `android/app/build.gradle.kts` because v1.0.0 crashed at start (WorkManager's Room
  `WorkDatabase_Impl` was stripped). Add keep rules for WorkManager/Room, LiteRT-LM JNI, ML
  Kit and sqlite3mc; enable minify (and resource shrinking if safe); upload `mapping.txt`
  with each Play release from the workflow (also clears the deobfuscation warning). Test on
  the phone: first run, SMS read, local model + self-test, receipts, backup/restore,
  statements. Not during the 14-day closed test. Play's edge-to-edge note needs no change.
- **T19 receipt photos: done and reviewed** (`858c458`, fix waves `160426f`, `12445d5`):
  encrypted blob store F8, schema v10, add/view/share/remove, backup with receipts. Phone
  checks: camera, photo picker (GPS stripped), a PDF, two PDFs on one payment (swipe both
  ways), share to Drive/Quick Share and come straight back, a tall till-slip PDF, P3 photo
  colours, Undo, privacy mode, restore. Known, accepted for now: a receipt on a payment
  marked "Not a payment" stays kept (not shown, in backups) so Undo can bring it back;
  undoing a "Same as" leaves merged receipts on the target; two messages leaving one
  payment in the same millisecond tie (unreachable by hand; tie-break by evidence id if
  ever needed). The old WIP stash can be dropped once the phone checks pass.
- **Queued by the owner (2026-12-06), in this order, after T19:**
  1. **Activity filters: done and reviewed** (`e318295`, `23a577c`, follow-up `84d5579`).
     Phone: chip row at the phone's font size, date picker in dark mode.
  2. **Split from receipt items: done and reviewed** (`0d024ad`, `3f2fa0c`, `6af7694`,
     `26a9da3`). Phone: does the owner's model read photos (logcat MoneyLlm vision=true),
     speed per receipt, ML Kit offline, Stop while waiting leaves the SMS read running, an SMS
     mid-receipt is read right after, no logging jobs in dumpsys jobscheduler, 30-item receipt,
     memory with 4 tiles. Known: renaming a person flags the item split as changed by hand.
     Original plan: the local model (vision if the on-phone
     Gemma has it, else on-device text recognition) reads line items; the owner assigns
     items to people; tax/tip shared pro rata; code checks items + tax/tip equal the
     payment before splitting, and says so when they don't (never guesses).
  3. **Notes for the model: done and reviewed** (`bcb0289`, `2a8a853`, `3858cb5`): a second
     short notes pass per spend message (the SMS prompt is at its length cap), names and
     categories only; owner accepted the extra call and no renaming of money received. Phone:
     self-test stays 23/23 with notes, Try timing, an adversarial note, undo without notes,
     no note text in logcat. Original plan: owner notes ("Zepto is
     groceries", "this UPI ID is rent") in a fixed slot of the prompt; validation
     unchanged (ADR-003); "Try on recent messages" preview before saving.
  4. **Bank statements: CSV/XLS/XLSX/HTML done and reviewed** (plan
     `docs/superpowers/plans/2026-12-07-statement-import.md`): F4a core (`93eaccf`…`ff48257`),
     F4b readers (`4509721`, `55d374f`, `8c39b40`), F4c matching (`3bc0600`…`798c2d9`), F4d
     storage, schema 11 (`6bd3ed0`…`4e1a9cb`), F4e pipeline (`b79dbd3`…`950e067`), F4f screens
     (`bdbc710`…`5e8f021`), F4g names/balances/coverage (`8d80fa4`…`91ba5cf`), F4h own-account
     moves (`570a872`…`7e97c52`; owner: cash withdrawals are spend in "Cash"; loan EMIs and
     insurance premiums get "Loans & EMIs"). **Left: F4i PDF**, after a PdfRenderer spike on the
     Pixel 8. Phone checks: a real CSV/XLS per bank (pass/fail and error class only), password
     XLSX, 5k-row parse/stage/decide/undo timings (`MoneyPerf statement`), names pass pacing.
- **F5 notes on any payment: done and reviewed** (`61ae8f3`, `a0be1d5`, `b10b900`, `8a03bd9`;
  schema 12; upgrades now run once under the write lock, and a newer ledger is refused).
- **F6 tappable pay links: done and reviewed** (`1b338d3`, `485cfc8`): the hand-off page is live
  at https://chakri.me/money-pay/ (public repo `chakri68/money-pay`, only `index.html`, copied
  from `web/pay/index.html`; republish by copying the file there and checking the served sha256
  and the CSP hashes). Owner sets it in Settings → Reminders → Tappable pay links. Group
  reminders and Split on WhatsApp (equal splits). Owner-default: members netted against other
  dealings stay out of group messages. Page redesigned (full-height rounded card, amount hero,
  pill actions; logic unchanged) `043c64a`, live as money-pay `d44c2bd`.
- **Phone checks of T19, F1–F6 passed** (owner, 2026-12-08: "Everything works!") on build
  `2b0452f` (schema 12 upgrade clean, first frame ~0.7 s, figures ~2.6 s).
- **UI redesign in progress** (from `docs/design/philosophy.md`; tabs Overview · Activity ·
  Spaces · Review). Done: UI-1 foundations (`a630d46`, `fe7d27b`), UI-2 Overview and Activity
  (`ab6dd7b`, `39857a5`, `3aceb50`), UI-3a surfaces and sheets (`ca43218`, `29350b3`), UI-3b
  Spaces, Review, Settings, first run (`a453e86`, `1b73567`). Small follow-ups from the UI-3b
  re-review: privacy mode still shows rupees in `txn_sheet` ("₹X of ₹Y paid back", "₹X was more
  than they owed"), group settle snack bars and payback result messages (route through
  `inlineAmount`); first run at 2× on 360×640 hides the second fact below the fold; two long
  finder lines in `reminders_test`. Next: UI-3 sheets (payment, add, Ask), Spaces, Review,
  Settings, shared `Surface` borders; then phone check with real data (shortcut icons at night,
  themed icon weight).
- **T21 quick labels for any payment left as "Other"** (owner, 2026-12-06): the quick-label
  notification (T20) also for card/wallet/any-source spends whose category is still Other after
  the model and payee memory; buttons: top 2 quick labels + "Other…" opening the category picker
  for that payment. Next after the UI-3b fix wave.
- **Cash withdrawals and own-account transfers** (from the T21 review, 2026-12-06): ATM
  withdrawals and IMPS/NEFT transfers to the owner's other bank accounts can sit in "Other" and so
  get a quick-label question. Give withdrawals a cash notion (a transfer to Cash, decided by code
  or a validated model category) and recognise own accounts beyond the owner's UPI ID; then
  exclude both from quick labels. No keyword heuristics.
- **T21 follow-up R1** (2026-12-06): ask once covers a payee's payments up to 15 minutes after it
  asked (`askClockSkew`), so a second payment to that shop within 15 minutes never gets a quick
  label. Exact fix: store which payment ask once asked about and cover only payments up to it
  (storage change).
- **Performance pass, after the UI redesign** (owner, 2026-12-06). PERF-1 done and reviewed (`4158ac9`, `f527319`, `4622983`, `ff8d9cc`): snapshot/settings/queue work on a worker isolate with fallback, hidden tabs idle, lazy Activity, Kotlin binder calls off the main thread, `MoneyPerf` telemetry in profile builds. Measured on the phone 2026-12-06: worker every time, no fallback; first frame ~1.2 s, figures ~3 s after (cold DB open), reloads ~0.1 s; scrolling total_p90 10–14 ms, few jank33; sheets over Overview the weakest (jank16 12–25 per window, likely the frosted sheet). Owner: "feels perfect". Optional later: the frosted sheet/bars, and the 3 s first snapshot. App lock fix found there: USE_BIOMETRIC was missing (`0d44024`). Original scope: random stutters and lags on
  the phone. Profile on the Pixel 8 in profile mode (frame build/raster times, jank per screen:
  launch, tab switches, Activity scroll, sheets, Overview chart, Ask); make sure nothing heavy runs
  on the UI isolate (DB reads/decoding, snapshot building, JSON, regex/format parsing, model
  calls, file I/O, large sorts) — move it to isolates/background or cache it; cut needless
  rebuilds (whole-screen setState, snapshot rebuilds on every change), expensive blurs/shadows/
  saveLayer, unbounded lists, image/font loading at first frame; startup time. Measure before and
  after with numbers on the device.
- **UI exploration: start from `docs/design/philosophy.md`** (owner, 2026-12-05):
  its palette (pear/forest/paper/charcoal), Manrope + Geist and the `m`
  monogram icon are the agreed starting point. First settle the open
  decisions with the owner (four vs five tabs, Spaces vs Splits, palette and
  fonts after preview screenshots in both themes), then restyle screen by
  screen through shared tokens and motion tokens. The guide's status note
  lists where it differs from the app.
- **App icon redesign, with the UI exploration** (owner, 2026-12-05): the
  current emerald ₹ mark is a placeholder. Ideas shown to the owner (sketches in `docs/design/icon-*.html`, open in a browser): a serif
  ₹ (Gelasio) in emerald or gold, a chat bubble with a ₹ (SMS → money), a
  spending ring, an "M" monogram as a line chart, a shield with a ₹, a
  card/wallet. Decide together with the new UI direction.
- **Quick labels on the phone** (T20): pay a ride (Rapido, Uber, an auto)
  to the driver's personal UPI ID. Within an hour of the bank SMS, its
  new-payment notification is replaced by "₹<amount> to <name>" with three
  label buttons (quiet: no second sound). Tap one from the lock screen:
  the text is redacted ("A payment to label"), the button still works, the
  notification goes, and the payment shows as the label in Transport.
  Open another such payment's sheet: "What was it?" with all labels; pick
  one, then Undo. Settings → Notifications → Quick labels: add "Chai
  stall" (Food) with "Remember this UPI ID" on, label a payment to a shop's
  personal UPI ID with it, and check the next payment there is labelled by
  itself (and Forget on its sheet stops that). Ask "Rapido last month".
  Reorder labels and check the notification's buttons follow use, not
  order. A payment to a shop (a merchant UPI ID) or a friend in People is
  never offered labels. Note which shape the ride's SMS has: with the UPI
  ID, or "To NAME … Ref <12 digits>" (both should be offered); a question
  never comes for a notification already swiped away or a summary.
- **Pick people from contacts on the phone** (T11b): in a payment's split
  editor tap "From contacts", pick someone (no contacts permission is
  asked), check they are added by name and that picking them again (or the
  same number under another name) reuses them; Back from the picker adds
  nobody; typing a name still works. Pick the contact of a friend typed
  earlier by first name only: the editor asks "Is <contact> the <name> you
  split with?"; answer with the name and check no second person appears.
  From the Splits tab tap a person: rename, set or clear the phone, merge a
  duplicate. Both flavors install (core has no ledger, so its editor is not
  reachable yet). After the upgrade to schema 7 the existing people and
  splits are all there.
- **Remind with a UPI pay link on the phone** (T12): Splits → a person who
  owes → Remind. The first time it asks for your UPI ID (try a wrong one,
  then yours); check the message's amount and the "UPI: <id> (<name>) ·
  ₹<amount>" line. "Send on WhatsApp" (a person with a number) opens their
  chat with the text typed in, nothing sent until you send it; "Other
  apps" opens the share sheet; a phone without WhatsApp falls back to the
  share sheet and says so. Record whether WhatsApp (and Google Messages)
  make the `upi://` line tappable. On the friend's phone open the link in
  GPay, PhonePe, Paytm and BHIM: does it pay you, is the amount kept and
  the note shown, is there a "risky payment" warning or a cap on the
  amount for a personal UPI ID? Also pay by typing the UPI ID line. Back on
  the Splits tab the row says "Reminded today". `money://splits/<id>`
  (`am start -d`) opens that person. Settings → Reminders changes or
  removes the UPI ID.
- **Auto-settle on the phone** (T13): split a real payment with a friend
  whose number is known (so their UPI id is), ask them to pay back their
  exact part by UPI; within a minute of the bank SMS a "<Name> paid you
  back ₹X" notification shows (lock screen: "A split was settled"), the
  Splits row says "Paid back <date>", the credit in Activity "Paid back ·
  <payment>", and Overview's spent and received are unchanged. Tap Undo on
  the notification (also from the lock screen): the part is open again and
  that payment never settles it again. Ask for a different amount: their
  sheet shows "₹X from <Name> on <date>" with Apply… and Not for splits;
  Apply… to a part bigger than the payment: the row says "₹X of ₹Y paid
  back" and the rest is still owed; Undo on the sheet says "₹X is open
  again". The first open after the update upgrades the ledger to schema 8
  (settled shares count as paid in full; nothing else changes).
  Turn Settings → Reminders → "Settle automatically…" off and check an
  exact payback is only suggested. Record which UPI apps' credit SMS carry
  the payer's UPI id (GPay, PhonePe, Paytm, BHIM): without it nothing can
  match.
- **Groups and trips on the phone** (T14): the first open after the update
  upgrades the ledger to schema 9 (nothing else changes). Splits → New
  group "Goa trip" with dates and two friends; open it, "Your payments":
  the days' payments with checkboxes, add two (split equally, the rest
  paisa yours); "Someone paid": a friend's hotel; check Overview's spent,
  budgets and Activity are unchanged. Settle up: "X pays you" → Mark
  received (their parts of your payments are paid first; Undo), "You pay
  Y" → Pay opens a UPI app with the exact amount and the trip as note
  (record GPay, PhonePe, Paytm, BHIM; nothing is paid by the app) → Mark
  paid; "X pays Y" → Mark settled. A friend's exact UPI payback of a group
  part still auto-settles it (T13). Share sends the summary. In a
  payment's split editor pick the group (its members join). Merge two
  people where one part is settled and one not: it works and adds them.
  Archive a settled group. `am start -d money://splits/group/<id>` opens it.
  Review fixes: Pay with no UPI app installed says "No UPI app to pay
  with."; with several, Android asks which; record which apps refuse a
  payment the link starts (pay by the copied UPI ID instead). A friend's
  UPI payment equal to their line in a trip settles that line (nudge
  "Settled what they owed in <trip>", Undo takes it all back); a payment
  of another amount offers the trip line under Apply…; a trip settled with
  Mark settled stays settled when the friend later pays a loose split.
  Re-review: Pay starts `upi://pay` with `CATEGORY_BROWSABLE` (`Share.kt`),
  which only reaches UPI apps whose filter declares BROWSABLE: check GPay,
  PhonePe, Paytm and BHIM each open from Pay, then keep or drop the
  category (N5). Money a friend sent before a trip's entries is offered,
  not settled; deleting a settle-up a payment made undoes that payment.
- **App lock and privacy tile on the phone** (T15): Settings → Security →
  App lock: the fingerprint prompt shows first (cancel it: the switch
  stays off); on a phone with no screen lock the switch is disabled and
  says why. With it on, close and reopen Money: the lock screen, then the
  fingerprint; cancel: "Unlock" asks again; also unlock with the PIN.
  Timeout: at 1 min, leave for 30 s (opens without asking) and for 2 min
  (asks); "At once" asks every time; pulling down the shade never locks.
  Recents: with the lock on the thumbnail is blank (record the Android
  version; below 13 it turns secure on pause), screenshots of the open app
  still work; "Hide in Recents and screenshots" blocks screenshots too.
  While locked tap the widget's "+", a shortcut and a notification: the
  lock shows and only the last one opens after the unlock, never before;
  `am start -d money://budget` cold and warm the same. Notification buttons
  (Ask once, Undo) still work from the lock screen without opening the
  app. Add the "Privacy mode" tile: on hides the widget's amount at once
  and the app's amounts (warm and on next open); off with the app lock on
  opens Settings → Security behind the lock (unlock, then turn it off
  there); off without the app lock from the lock screen asks to unlock the
  phone first; the tile shows the state after a reboot (before the first
  unlock it is unavailable). The eye on Overview is remembered across
  restarts. Fix wave: set the clock back a few minutes while away (lock
  on, 5 min): it asks; "At once" on an Android 9/10 phone (or the PIN
  path) unlocks once, no loop; Back on the lock screen leaves the app and
  never closes a sheet under it; with a Bluetooth keyboard Tab/Enter on the
  lock screen do nothing in the app; App lock off asks for the fingerprint.
  Re-review: start "App lock" off, press Home with the prompt up, come back
  after the timeout: locked (Android 9/10: open from Recents, Back on the
  PIN screen: locked, not open); with "At once" an unlock never prompts
  twice; the prompt shows on the first return (record any phone that
  cancels it at once).
  Note: a phone whose screen lock is cleared without its credential (MDM,
  some OEM recovery paths) opens Money and turns the lock off (M4).
- **Encrypted backup on the phone** (T16): Settings → Backup → Back up
  now: the picker opens twice ("Money backup A" then "B"; choose Drive and
  a USB stick or Downloads; check both files appear and Settings lists both
  with their dates, and that backups alternate A, B, A), the
  passphrase sheet asks twice (strength hint, lost-passphrase warning),
  "Backing up…" then "Backed up today" with size and place; the file opens
  nowhere without the passphrase. Turn on "Back up every week": the
  passphrase is asked once; check the next run happens on its own a week
  later (or force the job) and that removing the Drive file says "The backup
  place is gone". Leave the app during a backup: it finishes. Time the
  backup of the real ledger (KDF 256000 on the phone). Fix wave: check
  that Drive (and a USB stick) accept the "wt" write or fall back to "w"
  with a matching read-back, and that a backup that fails part way
  (airplane mode during the copy) leaves the other file whole and is
  written again next time. Restore only by the
  owner's choice and with a backup made just before (never uninstall or
  clear the app): pick it, wrong passphrase said, the summary matches,
  confirm, Money opens on the restored data, the old ledger file is gone
  after the next start; new SMS still post; while it runs, adding a
  payment says it could not be saved. Pick both A and B: the newer is
  offered. A restore from first-run setup goes on to SMS access, the
  import from the backup's day (payments after the backup come back) and
  the model; with the app lock on in the backup the done page says so. The backup reminder shows 30
  days after the first payment without a backup and opens Settings →
  Backup.
- **Unusual charge alerts on the phone** (T17): make one real payment
  that should alert (a new shop over ₹2,000, or lower the new-payee
  minimum in Settings → Notifications → Unusual charges to ₹500 first):
  within a minute of the bank SMS (or once the model has read it; up to
  an hour for a format it has not confirmed) "₹X at <payee>" shows with "This is fine"
  and "Open" (lock screen: "Check a recent charge", nothing else); "Open"
  and a tap open the payment, whose sheet shows "Unusual: new payee". Tap
  "This is fine" on the notification from the lock screen: the
  notification goes and the sheet's mark is gone after the next load; on
  another alert use the sheet's "This is fine", then Undo (the mark is
  back). An alert shows at once in quiet hours too. "Open" takes the
  notification away. The first run after installing alerts nothing (it
  records the last two days). Restore a backup made just after an alert:
  no second alert.
- **Ask on the phone** (T18): run the model's self-test (Settings → model)
  and check the summary's "Ask n/6 right" (the six synthetic Ask cases);
  note any case it gets wrong. Then open Overview → "Ask about your money"
  (and `adb shell am start -d money://ask`): ask "How much on <a payee> last
  month?", a category this month and "top 5 payees this year"; the sheet
  says "Reading your question…" for a few seconds (a "Reading your
  question" notification), then the figure equals the payee's or the
  category's Overview figure, and the chips say the query. Change the period
  and the category by their chips (instant, no notification). Misspell a
  payee: "I don't know the payee …, did you mean …". Ask while a backlog
  read runs ("Read now"): the answer says the model was busy (simple
  rules). Close and reopen the sheet: the last answer is there. The
  self-test summary gives Ask's time per question ("~n s each"); if a
  question takes much over 10 s, consider skipping the foreground
  notification for `question` or keeping the engine warm for a minute
  (T18 review M5). Press Stop on "Reading your question": the sheet says
  the model stopped (not restarted on reopening); "Use simple rules" there
  and while waiting answers at once. Tap a suggestion: answered at once, no
  notification. Ask "card bill last month": the transfers note and "Show
  transfers" list the card payments.
- **A UPI QR image with a reminder** (T12 review I2): send a QR of the same
  `upi://pay` link as an image with the text (`ACTION_SEND` image/png with
  `EXTRA_TEXT`, a `FileProvider` URI with a read grant), since GPay,
  PhonePe and Paytm scan from the gallery. Needs a QR encoder (a small
  vendored one or a dependency). No server, no link shorteners.
- **Digest: payments the model is still reading** (T9 review M3): the
  digest counts Review as the tab does, so holds waiting for the model (a
  read waiting for the charger at 21:00) are in neither the total nor "to
  review". Consider a "N still being read" line.
- **New-payment tap → `money://txn/<id>`** (T9 review M6): a bare
  `money://activity` link resets Activity's view (day chip, filter,
  search) so a new payment is never hidden; opening the payment's sheet
  instead would leave the view alone. Next task touching new-payment nudges.

- **Unusable-readings count is computed when Settings opens** (model-json re-review): it scans every reading; move the count into the read job's saved state before ledgers reach thousands of messages.

- **Refunds read as "reversal"**: with the short prompt (2026-12-03) the
  self-test's one miss is "Rs.199.00 refunded to your ... Card" called a
  reversal (held for review, safe). Try a refund example within the prompt
  length cap (`smsExtractPromptMaxChars`).
- **Re-read old messages so they get the model's names and categories**:
  messages read before the prompt asked for `merchant_name` for every business
  and a `category` keep the old reading (e.g. a store payment shown as
  "UPI ••5678"). The prompt hash changed, so the read job re-reads the tracked
  range on the charger with the screen off (~6.5 s a message; the prompt is capped at 5,300 characters, see decisions.md); check on the
  phone that it finishes and the names and categories appear. If it is too
  slow, add a re-read that refreshes only the display fields, or a "Read
  again" on one transaction (no mass re-read job was added in the 2026-12-03
  fix round).
- **Re-run the self-test on the phone** (T11): 29 cases now (6 card bills:
  5 statements/reminders, 1 bill paid from the bank). Bills are read by code
  and agreed by the model, so a miss shows as `wrong:bill`. Then check real
  card bills on the phone: Upcoming shows them by due date, the reminder comes
  3 days before, a payment from the bank marks it paid and is not spend.
- **Check the model's names and categories on the phone**: in the same
  self-test run, look at Activity: how often the model names a business, how
  often its category differs from the keyword table, and whether it ever
  names a person.
- **Own-account transfers on the ledger** (card bill payments done in T11):
  card → PayZapp wallet → merchant must not count twice. Also income:
  Overview counts **every credit as income** today (refunds, friends'
  transfers and own-account transfers included); classify credits with the
  same work.
  Ask's transfer view and its note ("Card bill payments count as
  transfers") widen to own-account moves when this lands (T18 re-review R1).
- **Card payments without a card number** (T11): "credit card bill payment
  via BillDesk" with no last 4 stays spend (the card cannot be told). If the
  user has one card in the ledger, it could be taken as that card.
- **Upcoming due dates for other reminders** (T10 renewals, T11 card bills
  have real dates): a new mandate's pre-debit notice still shows "Seen
  <date>" for 7 days. Parse its due date into the reading, show by due date,
  and drop it once a matching debit posts.
- **Insights chained by background work while the app is open** (T10 review
  I2, mostly closed): a run chained by the app (start, a write) is listed by
  Kotlin's job status while it waits and the screens reload when it ends; one
  chained by the queue worker after a live SMS is seen only if the app's poll
  is already running (else at the next load). A kv change stream would close
  it.
- **Renewal grouping edge** (T10 review M8): A is told alone two days
  before; if B becomes due the same day by the next morning, the group nudge
  names A again. Rare; acceptable.
- **Pre-debit notices as an AutoPay hint** (T10 review I1, optional): RBI
  requires one before each e-mandate debit; they are already upcoming items
  and could mark a payee as AutoPay-backed even when the debit message does
  not say so.
- **A price that went down is not told** (T10): only rises post a nudge and
  get the pill; consider a quiet "now ₹X" line.
- **Measure the ledger reload cost on the phone**: each refresh opens the
  encrypted ledger and reads the tracked range; a long read refreshes every
  10 messages (foreground only).
- **Check settling review items on the phone** (a write from the UI engine
  while a headless job writes; a "Not a payment" survives the next read and
  apply job), and how many held readings the owner's ledger shows on Review.
- **Spent or Received for a direction-unclear hold**: a held reading with a
  checked amount and no direction ("direction unclear") offers only Not a
  payment and Show message on Review (It's a payment cannot post it). Let the
  user say which it was, stored as the decision, so it can post.
- **Check splits on the phone**: the 2 → 3 upgrade on the real ledger, the
  Splits empty state and the long-press editor were checked on 2026-12-03.
  Left: split, edit, settle and delete on the real ledger; the split survives
  the next read and apply job.
- **Check adding payments by hand on the phone**: the 3 → 4 upgrade on the
  real ledger, quick add (a cash entry counted) and delete, and the Spent
  selection in dark were checked on 2026-12-03. Left: edit and Undo, a
  category change; an SMS arriving after a hand entry with the card attaches
  to it (and "Not the same payment" splits them); with "Other account" it asks
  on Review; an entry after its SMS waits on Review; the selections in the
  light theme; the landscape insets fix (the gear clear of a side navigation
  bar).
- **Ledger on the core flavor**: manual entries are core's main source, but core
  has no ledger yet (decisions.md, UI). Needs the Keystore key code in the main
  source set, `ledgerKey`/`ledgerDirectory` in the core bridge, a load path
  without the capture channel (Track-from, model state) and a first run without
  the SMS steps; then core shows the "+".
- **Undo a merge of two messages**: "Not the same payment" exists for a hand
  entry merged with a message; two messages the app merged by window still
  cannot be taken apart from the app.
- **Payee memory finds a renamed payee only by a message form it has seen**:
  every raw counterparty a profile's payments showed is noted
  (`payee_raw_keys`), so a rename keeps the choice; a payee renamed *and* seen
  in a new message form at once (e.g. a new card descriptor) starts fresh.
- **A payee's display name and hand entries** (T6 review M2): the add sheet's
  chips use the payee's on-screen title, and an entry is keyed by its typed
  text (`PayeeRef.entered`). The task that first shows
  `PayeeChoices.displayName` as a title must map the override back to the
  payee's key on save (or store the ref or raw key with the entry), else an
  entry picked from a renamed chip starts a new payee. A test already checks
  that a chip's name keys its payee (`payee_memory_test`, round trip).
  T10 shows the override as a subscription's title (display only: "Not a
  subscription" is written by the payee's derived key, and nothing is saved
  from that title), so this note is still open for the add sheet.
- **Match the add sheet's account by id, not label** (T6 review M3): a payee's
  last account is found by `Txn.account`'s label ("Card ••2391"), so two
  accounts with the same mask at different banks can pick the wrong one;
  carry the account id on `Txn` and `Payment.account`.
- **Confirm a usual amount** (T6 review M7): nothing in the app calls
  `PayeeActions.setUsualAmount` yet, so on the phone the hint is only
  insights' steady amount (the preview's Zomato ₹450 is a sample of a
  confirmed one). Add "Remember ₹X as usual" (the hint's long press, or the
  payment's sheet).
- **Snackbars with Undo stay until dismissed** (Flutter's default for a snackbar
  with an action): Review, Splits and sheet ones queue up; the hand-entry ones
  now go after 6 s (`persist: false`). Decide one rule for all.
- **A split does not follow its payment when a re-read changes the amount**:
  the re-read posts a new transaction and the split stays on the voided one
  (orphaned, listed but not counted). Offer "Move the split to this payment" when the
  orphan's messages now back exactly one posted payment.
- **Re-decide a message left alone on a transaction after a Detach**: when a
  message is detached from a transaction (re-read, decision change), the other
  messages still linked to it are not re-decided (same for automatic and
  user links), so one left alone may now match another payment: possible
  double count until it is read again. Hand entries left on it are re-decided
  at once (they are never read again).
- **Words and phrases for non-HDFC institutions from real messages** (the
  registry carries vocabulary for HDFC only).
- **Check the ledger on the phone**: first open in the headless worker,
  "reconcile all" over the backlog, the summary line (now on Settings).
- **Check track-from on the phone**: the summary drops the 90-day backfill to this
  month; moving the date earlier imports and records the range.
- **Check polite reads on the phone**: an import leaves the read waiting with the
  screen on; it starts on the charger with the screen off (within ~10 min, or at
  once while the app process lives), stops when the screen comes on, and a new
  SMS is still read at once; Read now works.
- **History import behind a job if it proves slow**: setup and Settings run
  `importHistory` (an inbox scan) from the screen; move it to a background job
  if a large inbox makes it slow (ADR-002).
- **Check first-run setup on the phone**: a fresh install (permission dialog,
  import count, model picker, "Start" opens Overview); an upgrade with data
  opens straight on Overview; denying SMS still lets setup finish.
- **Check the first upgrade start on the phone**: the legacy-reading rewrite and
  the ledger backfill run while the read job runs.
- **OTP filter drops real transaction SMS** whose footer says "do not share" /
  "never share your OTP" (Kotlin `SmsFilter` and the Dart generic `_otp`);
  revisit for non-HDFC banks.
- **Amounts without a Rs/INR/₹ prefix** ("debited by 20.0") are not captured;
  Dart `amountPrefix` is case-sensitive ("Inr") while the Kotlin hint is not.
- **`api.events()` limit 5000 caps apply and "reconcile all"**; capture rule B
  raises message volume.

Then:

0. **Everyday features on shared foundations** (plan `docs/superpowers/plans/2026-12-03-everyday-features.md`, branch `everyday`): insights, payee memory, nudges, routes, prefs, jobs, people/UPI, blobs, security; then quick add widget/tile, smart defaults, ask-once categories, budgets, digest, subscriptions, card bills, split reminders with UPI links, auto-settle, groups, app lock, encrypted backup, unusual charge alerts, Ask, receipt photos.

1. **Coverage meter on Overview**: the snapshot's coverage is null (no
   "how much of your spending the app sees" figure yet); define it from the
   ledger (e.g. accounts and sources seen this month) and show it. (The real
   UI on the ledger is done, see Done; the Mobbin pass was dropped: the solid
   surfaces look was chosen on 2026-12-03.)
2. **Ride receipts name driver payments** (owner, 2026-12-03: Rapido/Uber rides
   paid by UPI straight to the driver show as a personal UPI id). Email capture
   over IMAP (Gmail app password, on the phone only, spec §3 P1) for ride
   receipts first (Rapido, Uber, Ola): parse fare, time, payment mode; a
   receipt is evidence, never spend on its own; it attaches to the one UPI
   debit of the same amount within the ride's time window (single candidate,
   else Review) and names it ("Rapido ride", transport) while the driver's id
   stays the raw payee. Cash rides stay unmatched. Then food/shopping receipts.
3. **Check the first full AI reading run** over the tracked range (messages
   since the Track-from date, read on the charger with the screen off):
   how many end in review, and why (the self-test has 29 cases now; re-run it
   on the phone after this branch).
4. **Live notifications from the model**: a new SMS is notified from the instant
   parse; update or delay it until the model's reading (a few seconds).
5. **Payee quality**: HDFC writes some UPI IDs with a space instead of '@'
   ("me10000001 mairtel"); show them as one VPA. PayZapp wallet debits name
   the wallet as the payee.
6. **Check the light jobs on the phone** (T4): a nudge held overnight shows
   at the end of quiet hours (`nudgeFlush`); the digest and reminders runs
   appear in Settings → Notifications → Background checks at about their
   time (inexact under Doze; note how late); `job:insights` is saved after a
   read; a reboot keeps the scheduled runs.
7. **Check links and notifications on the phone** (T3): a warm tap on a
   new-payment notification shows one shell on Activity (or Review); a cold
   tap; the permission dialog from Settings → Notifications; the channels.
8. **Check quick add on the phone** (T5, capture build; none of it runs in
   the preview):
   - Widget: add "Spent today" from the launcher's widget list; it shows
     today's spend (as Activity's day total) a few seconds after an SMS
     payment or after opening the app; light and dark follow the system
     theme (switch it with the widget on screen); "+" opens the add sheet,
     "Cash" opens it on Spent with Cash picked, "Review" opens Review, each
     warm (app open, also with a sheet with typed input: it stays under) and
     cold (app swiped away); add ₹45 cash from the widget's "Cash", go
     home: the figure includes it within about 15 s; within 10 minutes
     after midnight it shows "—" (not yesterday's figure), then ₹0 or
     today's figure within a minute; with the phone's language set to
     Marathi (or Bengali) it still shows a figure; Settings → Notifications → "Today's spend on the home-screen
     widget" off shows "••••" at once; a reboot keeps it right (the
     widget receiver is not exported: placement, boot and clock changes
     must still redraw it).
   - Tile: add "Add payment" to quick settings; a tap collapses the shade
     and opens the add sheet (Android 14+ and older if at hand); on a
     locked phone it asks to unlock first.
   - Shortcuts: long-press the launcher icon: "Add payment", "Add cash",
     "Review" each open their screen; with the app open and text typed in a
     sheet, the app is not restarted (ShortcutActivity, not exported,
     hands the link on); the shortcuts' `targetPackage` is a literal
     checked against the build's id: they must open at all.
   - Each surface: the add sheet opens on the amount with the keypad up.
9. **Ask once: the model's category hint** (later, LLM first): when the
   model is already loaded for a read (never loaded just for this), ask it
   one narrow question per pending question's shop: which of food,
   groceries, transport, shopping, bills, subscriptions fits
   "<merchant_name>" ("other" not allowed); code keeps it only if it is one
   of those, and stores it as a display-only hint (payee memory) for the
   question's title ("Acme Cafe → Food?") and first button. Never the
   payment's category without the user's tap (ADR-003). Size it from the
   phone check below (how often the model leaves a named shop in Other).
10. **Check ask once on the phone** (T7, capture build; the notification
   and its buttons do not run in the preview):
   - A payment to a new shop the model names and places in "Other" (or
     none) gives one notification within about a minute: "<Shop> → <guess>?"
     or "<Shop>: which category?", three category buttons; locked, only "A
     question about a payment" shows and no buttons until unlocked (lock
     screen details off).
   - A button with the app swiped away: the notification goes at once; a
     few seconds later Activity shows that category for every payment to
     the shop, and Settings → Notifications → Background checks shows
     "Notification answers" ran. Tap a button twice fast (two buttons if
     the system allows): the last one wins, nothing breaks.
   - A tap on the notification body opens the payment's sheet with the
     category picker up (warm and cold).
   - A button tapped while the app is open on Activity: the category
     updates without leaving the app (the job writes in another engine;
     pulling the shade does not reload; note if it needs a resume).
   - With "Details on the lock screen" on, the buttons work from the lock
     screen without unlocking (accepted for a category choice).
   - Only live payments: right after a history import or a new Track-from
     date, no questions about the imported payments; at most three
     questions a day.
   - Picking the category in the app (the payment's sheet) removes the
     notification.
   - Two new shops at once: one question now, the other about an hour later
     ("Next payment question" in Background checks); at night (quiet hours)
     one is held to 08:00 and the next comes about 09:00; never two at once.
   - Never asked: a payment to a person (a personal UPI id, a phone number,
     "UPI ••"), a transfer, an investment, money received, a shop already
     asked or chosen, any payment entered by hand (a cash entry to "Ravi"
     with the category left as shown is never asked); "Questions about
     payments" off in Settings stops them.
   - Note how often the model names a shop it leaves in Other (that is who
     gets asked).
11. **Check budgets on the phone** (T8, capture build):
   - With no budget the Overview looks as before plus "Set a budget"; set a
     monthly total from it (the hint is last month's spend rounded up to
     ₹500, only when last month was tracked from its 1st) and a category
     budget from Settings → Budgets; both show at once.
   - The spend card's "₹X left · ₹Y/day for N days" matches the spent
     figure above it; the bar's tick sits at today's share of the month.
   - A payment that takes a budget past 80% gives one "Budget update" on the
     lock screen ("80% of your monthly budget used" unlocked), held in quiet
     hours; past 100%: "Monthly budget used up" replaces it; never twice in a
     month for one limit, never 80% after 100% (move a payment out of a
     category budget to try), and a raised limit alerts again at its own
     80%; the tap opens the Budgets page (warm and cold). "Budget alerts"
     off in Settings stops them.
   - Changing a payment's category moves it between category budgets
     without a restart.
12. **Check the spending summary on the phone** (T9, capture build):
   - Settings → Notifications → Spending summary: Daily at 9:00 PM by
     default; Weekly shows "On Sunday"; Off stops it (the scheduled run is
     cancelled). A time inside quiet hours says it waits until they end.
   - At the time, one notification: collapsed "Today: ₹X spent · N
     payments"; expanded, the top category (or one payment's payee), the
     monthly budget's "₹Y left this month · ₹Z/day" when a total budget is
     set, and "N to review" when Review has items. The figures match the
     Overview and Activity's day total (payments after the time excepted).
   - Lock screen: only "Your spending summary" (no amounts or payees)
     unless "Details on the lock screen" is on.
   - Tap (warm and cold): Activity with a "3 Dec ×" chip and Spent picked;
     the chip's × shows all days. Weekly: "30 Nov – 6 Dec ×".
   - A day with no spend and nothing to review sends nothing. Never twice
     for one day or week; after the phone is off over a summary time, at
     most the latest one comes (up to 6 h late), never a backlog.
   - Set the time to 23:00 (inside the default quiet hours): each night's
     shows at 08:00 as "Yesterday: …", every day (none lost); Doze/App
     Standby lateness noted (WorkManager is inexact).
   - Set 08:00: Settings says "Summary of the previous day"; the summary is
     "Yesterday: …" and opens yesterday ("Yesterday ×" chip).
   - Nothing spent but items in Review: "Nothing spent today · N to
     review" opens Review.
13. **Check subscriptions on the phone** (T10, capture build):
   - After the upgrade start, Subscriptions says "Looking for
     subscriptions…" until the insights job has run (saved shape v4), then
     fills in without leaving the page; Overview → Upcoming shows renewals
     with real dates ("Due 6 Dec", "In 3 days · AutoPay").
   - A plan whose price rose a little (₹649 → ₹699) is still listed, at the
     new price, with the pill; a mandate or AutoPay debit says "AutoPay"
     (after the apply job re-reads the stored messages once).
   - Upcoming "See all", Settings → Subscriptions and `money://subscriptions`
     open the page: "₹X a month", renewing ones soonest first, a price rise
     pill, Stopped collapsed. The owner checks the list: no shop bought from
     monthly at varying amounts, no SIP; anything wrong goes with ⋮ → Not a
     subscription (Undo in the snackbar), and stays gone after a restart;
     "Not subscriptions (n)" at the bottom brings one back with Show again.
   - A tap opens the newest payment's sheet.
   - Two days before a renewal, at 09:00: "<Name> renews in 2 days · ₹X"
     (lock screen "A subscription update"); two due the same day come as one
     "2 renewals in 2 days · ₹Y"; never twice; the tap opens Subscriptions.
     Settings → Notifications → Renewals off stops them.

- **Owner list (2026-12-18)**: Gifts category, Rename on the payment sheet and app receipts'
  struck-through prices: done (`be95a50`). Left:
  - **Settings frame drops: code fixes done, phone check left**: "Latest readings" built 300
    rows on one card (now 20, the rest on a lazy page), every change notice reloaded the
    whole page (now one load at a time, notices meanwhile become one more), counts worked
    out in the build (now in the off-UI load). Phone: scroll Settings during a model read
    (`MoneyPerf`); if it still drops frames, the frosted top bar is next.
  - **One notification per payment**: ask once's question now replaces the payment's
    new-payment notification, as quick labels already did (owner: two per SMS).
  - **Own categories: done** (Settings → Categories): add, rename, recolour, remove your own (up to
    12); hide built-ins except Other, Income, Transfers. Removing or hiding forgets the owner's
    choices and budget of it (payments show the app's pick), with Undo. Phone: add one, pick it on
    a payment and a payee, reopen the app (worker load), budget it, remove and Undo.
  - **Item split when the payment is less than the receipt** (part paid by app wallet or
    credits): the sheet compares with the bank payment only and offers no way out. Owner's
    report was cut off; ask what blocked saving before building.

## Later

- **Studio signature, next pieces** (after the Settings footer and breathing loader):
  Pebbles (the studio's three-stone graphic, accent stone in the middle, in the app's
  colours) as empty-state illustrations; a footer on the money-pay page, "money. · by
  things in theory"; optionally a line on first-run setup, "a things in theory app".
  Keep the app's own fonts and colours (`docs/design/philosophy.md` §2).

- **Budget on your share** (owner decision, with T13 auto-settle): budgets
  count full amounts like "Spent this month"; maybe show "₹X of this is owed
  to you" on the Budgets page (insights `Measure.ownShare`), or budget your
  share only. Also **refund netting**: a refund is income today and never
  lowers a budget; net it once refunds are matched to their purchases.

- **Read failures**: a message the model always fails on is skipped only for
  that run, so three such messages next to each other can still stall the
  backlog; save a per-message failure marker (per model and prompt) and plan
  those last. Show the last read error on the AI reading card (a broken model
  is invisible today).

- Measure SMS-to-notification latency in a release build (debug: ~26 s).
- Find out why the "worker ran" log line from `ProcessQueueWorker` never appears.
- Real HDFC SMS from the owner into `fixtures/raw/sms.jsonl` (git-ignored, on this machine only; `raw_corpus_test.dart` runs them).
- Model download flow (instead of import only).
- Email capture over IMAP (P1): HDFC alerts, then merchant receipts (Zomato,
  Swiggy, Rapido, Uber, Amazon) for itemised splits.
- Notification listener as a capture trigger (P2).
- Open questions: see `spec.md` §10.

## Done

- One changelog (`CHANGELOG.md`) for GitHub releases, Play's "What's new" (workflow artifact) and thingsintheory.com/money/changes/ (`scripts/changelog.py`); tester-led changes marked. Owner: date 1.0.7 before tagging, review and deploy the site's changes page (`b008815`)
- Play in-app updates: quiet "Update ready" bar with Restart; forced at priority 4+ or 3 days stale; capture only, no new permissions (`ddc0d27`). Verify on a Play install (closed track or internal app sharing, then a higher version code)
- Studio signature: Settings footer linking to thingsintheory.com, the breathing loader (`3568b44`)
- Studio signature in its own face, Overview colophon and pull-past-the-end finale, orbit loader (`7887285`)
- Studio finale, owner's pass: never by accident (pull from the end, plays on release), longer pull with the mark rising out of its line, orbit, tap to go back with a pressing-finger hint, no ripple on the signature (`3622051`, `77e6390`, `2141a87`)
- Tab switches glide: the pill slides, screens switch with an iOS-style layered push (`67f14b0`)

Branch `model-json`:
- A bad model answer no longer withdraws a counted payment; tolerant model
  JSON (`3fb8a1d`)
- Prompt cut to 5.2k characters, capped by a test (at 7.1k the phone model
  garbled its answers; self-test 1/23 → 22/23, 0 bad JSON) (`a8a26ae`)
- Review fixes: over-long amounts are no usable amount (never throw;
  `Money.parse` caps 13 whole digits), no-direction answers keep the basic
  reading, a throwing model reading never stalls the read or apply job,
  "N readings unusable" in Settings, self-test counts tolerated answers,
  prompt example values apart from the self-test's (`ddea3dd`)

Branch `everyday` ([ADR-005](architecture/adr-005-shared-foundations.md)):
- T1 Insights (F1): `packages/insights`, pure Dart: `Period` (local midnight, like for like), `SpendQuery`/`evaluate` (totals, daily, by category, top payees, filters by category/payee/account/person), `monthToDate`, budget state (left, pace, thresholds), recurrences, anomaly reasons, digests, settlement; property tests. Overview figures switched to it (golden test against the old code); ADR-005 (`9cb45fd`)
- T1 review fixes: UTC-safe times (`Payment`, `Period`; zone test under Santiago/Chatham/UTC); `SpendQuery` measures, group-by, exclusions, amount bounds, quarter/year periods, leap-safe `previous()`, value equality and `describe()`; recurrences banded by amount, price changes kept (`currentMinor`, `previousMinor`), lapsed, fortnightly/quarterly, spread/mandate/other-payment facts; `MoneyFlow.transfer`, `paidBy`; split balances in insights (`balancesOf`, `netBalances`); Overview left/percentage/category bar, Activity day totals and the preview's additions from insights; anomaly magnitudes; digest of a running period (`76792c3`)
  - Known money sums outside insights (ADR-005 exceptions): the split editor's check of typed parts against the payment (input validation); the preview's hand-made sample daily curve (`lib/preview/sample_snapshot.dart`).
- T1 re-review fixes: a price change is found across other payments to the same payee; `Measure.net` needs both flows (asserted); `SpendQuery.weekStart` (`4a934af`)
- T1 recurrence fix: a one-off payment never passes for a price change of a series (`a33492b`)
- T2 Payee memory (F2): `payee_profiles` (schema 5) keyed by (direction, display-name key) with the raw counterparty key as a fallback: category, a confirmed usual amount, a display-name override, "asked about category", "this is fine" reasons; first/last seen, count and the median come from insights (`payeeFacts`). Drift step 4 → 5 copies Task 9's payee category keys (both directions for direction-less ones; old rows kept, no longer read), idempotent, tested on a real v4 file, cut short and with two engines. `lib/app/payee_memory.dart` (`PayeeRef`, `PayeeMemory.of/profiles`, `PayeeActions`, `shownCategory`) is the only app path: category change, the add sheet's category, Overview/Activity/search categories (`986565f`)
- T2 review fixes: `payee_raw_keys` keeps every raw counterparty a profile was seen with (the loader notes missing ones once), so choices moved from schema 4 survive a model rename; a payee category chosen on a payment clears that payment's own choice in the same transaction (Undo restores both); `Txn.payeeRef` set by the loader; newest profile per name; `allPayeeProfiles()`; storage `PayeeRecord` (`16b640f`)
- T3 Nudges (F3), routes (F4) and prefs (F5): `lib/app/prefs.dart` typed settings over the shared encrypted key-value store (`lib/app/kv.dart`; Track-from and the setup flag moved behind it with the same keys and JSON; notification toggles, quiet hours 22:30–08:00, digest daily 21:00, budgets, thresholds 80/100, lock, privacy; schema version); `lib/app/routes.dart` sealed `AppRoute` with `money://` links (round-trip property test), one handler in `AppShell` (tab, then `RouteOpener` for sheets and Settings; `RouteGate` hook for T15), `MainActivity` VIEW filter and `money/links` channel (cold and warm), both flavors; `lib/app/nudges/` `Nudge` + `NudgeCenter` (toggle, dedupe, quiet hours defer/drop, rate limit, permission asked in context once, lock-screen redaction; log under `nudge:<kind>`, usable headless) and Kotlin `Notifier.post` with a channel per kind; new-payment notifications go through it; Settings → Notifications (device and preview) (`48907a4`)
- T3 review fixes: Flutter's own deep linking off (`flutter_deeplinking_enabled`, manifest test) and `NavigatorLinkGuard`, so a warm link never pushes a second shell; `flush` never asks for the permission and nothing is held without it; `NudgeCenter.cancel`; notification actions design recorded (non-exported receiver + job); links keep sheets with input; tap intent CLEAR_TOP; truthful quiet-hours and lock-screen copy; setup names notifications and marks them asked; route round-trip asserts; one `Prefs` per api; permission request timeout (`936c6b8`)
- T4 Jobs (F6): `insights`, `digest`, `reminders` and `nudgeFlush` light jobs in the existing `AiJobWorker` (a lane each, no foreground notification); typed entries (`lib/app/jobs/entries.dart`) run by `JobRunner` (idempotent per period, saves as it goes, resumes, posts once; last run per kind under `job:<kind>`); insights chained after ledger changes, recurrences saved for screens (`SavedInsights`); digest/reminders scheduled from Prefs by `JobPlanner` (rescheduled on change, catch-up when due); held nudges flushed when quiet hours end (stale ones dropped); nudge log compare-and-set across engines (`aiUpdate`); payee raw keys noted before re-reads (T2 N1); Settings lists background checks with their last run (`67ef63b`)
- T4 review fixes: a job plans only its own next run; versioned insights period and rerun of undecodable finished runs; stateless insights hooks (month-keyed dedupe); real nudge outcomes per run; flush on quiet-hours change and past a failed show; apply always notes payee raw keys; live recurrences first under the cap; digest/reminders refresh insights first; Kotlin schedule synchronized, light kinds not startable, 10-min light timeout (`568feca`)
- T5 Quick add from anywhere (capture build): home-screen widget (today's spend from saved insights, `widget:today`; "—" after midnight until insights runs; hidden by Prefs `widget.amount` or privacy mode; "+", "Cash", "Review"), quick-settings tile "Add payment" (collapses the shade; unlock first), launcher shortcuts "Add payment", "Add cash", "Review" (via `ShortcutActivity`); all through `Links.viewIntent` and the one route handler; `AddRoute.cash`; the add sheet opens on the amount; widget palette kept equal to `AppColors` by a test (`0b4c7e3`)
- T5 review fixes: the widget's day key in ASCII digits (`Locale.ROOT`; Marathi/Bengali/Arabic phones); every hand-entry write chains insights, so a quick add updates the widget; midnight redraw within a 10-minute window (`setWindow`); `ShortcutActivity` and `MoneyWidget` not exported; shortcuts' `targetPackage` generated per variant and tested against `BuildConfig.APPLICATION_ID`; truthful widget-toggle copy; widget sizes in `dimens.xml`; T15 note on persisting privacy mode (`29d0129`)
- T5 re-review fixes: shortcuts' `targetPackage` back to a literal (the system cannot resolve a resource there), asserted equal to `BuildConfig.APPLICATION_ID` per variant; Review settle/undo chain insights too (`8750084`)
- T6 Smart defaults: payee chips ranked by insights (`rankPayees`: 90 days, recency decay, per direction) and filtered as typed; a picked payee's category, usual amount as a tap-to-fill hint (confirmed, else insights' steady median), and account (payee's last, else Prefs `entry.lastAccount`, else Cash; the route's Cash wins) (`b710200`)
- T6 review fixes: the steady amount needs the newest payment to agree (no old price after a change); chips before typing skip transfers, investments, masked "UPI ••" names and payees not paid in 90 days (typing still finds them; people kept); score ties by most recent; `entry.lastAccount` written only when changed; build-time defaults computed once; `payee:` ignored when editing; chip-name round-trip test; TODO notes for display names, account ids, confirming a usual amount (`d13a325`)
- T7 Ask once: a new business whose payment lands in Other gets one question ("<Shop> → <guess>?" or "<Shop>: which category?") with three category buttons, at most one an hour, held in quiet hours, asked once per payee (payee memory's `askedCategoryAt`), never for people, placeholders, transfers, investments, credits or hand entries without a payee; decided by the insights job, the rest by a new `ask` light job an hour later; the tap opens the payment's category picker (`money://txn/<id>?section=category`); answering in the app cancels it. Generic nudge actions for T11/T13: `Nudge.actions` → explicit immutable broadcasts to the non-exported `NudgeActionReceiver` → one store key per tap → the new `nudgeAction` light job → the kind's `NudgeActionHandler` → `NudgeCenter.cancel` (`9438f23`)
- T7 review fixes: hand entries never asked (a typed payee is no merchant); a held question past its end is flushed and nothing is scheduled in the past; only payments captured live (an `sms-live` message within 24 h) and at most 3 questions a day; an in-app answer drops that question's pending taps and a tap older than a later choice is skipped (`PayeeChoices.categoryAt`); the tap retry in a `finally` and app start schedules `nudgeAction` when taps wait; explicit receiver component asserted; overlong payee keys skipped; non-identifying `AskCandidate.toString`; lock-screen buttons noted for T11/T13 (`ced0bd6`)
- T8 Budgets: a monthly total and per-category budgets in Prefs (unset by default); figures from insights (`monthlyBudgets`, pace marker, `suggestedBudget` rounded up to ₹500); Overview "₹X left · ₹Y/day for N days" or "₹Z over" with a progress bar and today's tick, category budget rows, "Set a budget"; the Budgets page and keypad sheet (keypad shared with the add sheet) from `money://budget`, the Overview and Settings; stateless 80%/100% alerts from the insights job (highest only, `budget:<yyyy-mm>:<id>:<t>`); "Over by" renamed "Net this month"; category changes chain insights; digest/reminders compute insights without saving (R1, R2); M12 recorded as not changed; jobs tests on a fixed NudgeCenter clock; owner's lock-screen actions decision recorded (`427e598`)
- T8 review fixes: budget and Net figures in whole rupees that add up (`BudgetState.shown`, `MonthToDate.leftShownMinor`); alerts never go backwards (generic `Nudge.coveredBy` in NudgeCenter, also for held ones at flush); a changed limit re-arms (limit in the key); alert body without days left; only category writes and renames chain insights; Budgets card under the spend card; generic alert wording on the Budgets page; "based on October" hint; `Space.xxs`; stale "Over by" docs; full amounts and refunds recorded, budget-on-your-share TODO (`cfb62ed`)
- T9 Digest: a daily or weekly spending summary from the `digest` job through NudgeCenter (`lib/app/digest.dart`, `DigestEntry.digestNudges`): insights' `digestOf` (top categories, like-for-like week, whole-rupee shown figures that add up) and the total budget's pace; quiet when nothing was spent and nothing waits in Review; one per day or ISO week, no back-fill, a held one dropped when stale (12 h), named when not shown on its day; expanded notification text (`BigTextStyle`); tap opens Activity at that day or week with Spent picked: `ActivityRoute.range`, `ActivityFilter`, `RouteFocus` (taken once), a removable day chip; Settings → Notifications: Off/Daily/Weekly, time and day, a quiet-hours note; T8 nit: budget colour follows `BudgetState.shown` (less than ₹1 over is "₹0 left", amber); `?digest=weekly|off` in the preview (`0dfa2eb`)
- T9 review fixes: digest rate window 6 h (a held summary no longer blocks the next: none lost at 23:00 or under Doze); keyed by occurrence (`digest:day:`/`digest:week:<date>`; a moved weekday sends both); a time before 12:00 sums up the previous day (Settings says so); nothing spent → opens Review; a past month's window gives that month's budget; days named for when they show ("Yesterday"); `floorToRupee` in insights; "Today ×"/"Yesterday ×" chips; selected segment w600; TODO for M3, M6 (`b38ea70`)
- T10 Subscriptions and renewals: insights' `isSubscription` (fixed price; monthly, quarterly, yearly, or weekly/fortnightly through a mandate; confidence ≥ 50, ≥ 25 backed or yearly; investments, transfers, income excluded) and `monthlyEquivalentMinor` (exact, one rounding); a single new-price payment continues a series only within half to twice its price (T1 review); the insights job saves the verdict, newest payment id and price-change date (saved shape v3), read into `MoneySnapshot.recurrences`; Subscriptions page (`money://subscriptions`, from Upcoming "See all", a renewal tile and Settings): "₹X a month", renewing soonest first, "Price went up ₹A → ₹B", Stopped collapsed, tap opens the newest payment, ⋮ → Not a subscription (payee memory flag `notSubscription` in the existing flags map, no migration; Undo); Overview Upcoming with real due dates ("Due 6 Dec", "In 3 days · AutoPay"), the ledger's reminders after; reminders job: renewal heads-ups 1–2 days out, several the same day as one, price rises once, through NudgeCenter (kind `renewal` live, lock screen "Upcoming renewal"); mandate hint from the counterparty; category writes chaining insights tested (T4 review M5); preview `?open=subscriptions` (`3facf55`)
- T10 review fixes: price steps within a band split the series (₹649 → ₹699 stays a subscription, flagged on the first new payment; a step beyond 2× flagged when a second payment confirms it); `Observation.viaMandate` read by code from the message (Region phrases), `PostedTxn.mandate`, backfilled by the apply pass; "Looking for subscriptions…" until insights saved (shape v4); Kotlin lists a soon-due light run so the poll reloads the screens after a chained insights run; "Not subscriptions (n)" with Show again; minors M1–M7, M9, M10 (`ab6aafc`)
- T11 Card bills: bills read by code from statement and bill-due messages (card, total, minimum, due date within 60 days; HDFC, ICICI, SBI Card, Axis, Amex-like wordings) and agreed by the model, prompt unchanged; kept in the reading's JSON (`Observation.bill`, `cardPayment`), no migration; a payment towards one of the user's own cards is `MoneyFlow.transfer` (not spend or income; the bank debit and the card's credit counted once by insights' `billStatus`); Upcoming "Acme card ••2391 · Due 27 Nov · In 3 days", "Was due" when late, cleared when paid; bill sheet (`money://bill/<card>?due=`) with Mark as paid / Not paid yet (payee memory flag); reminders job: "Card bill ₹X due in 3 days" and on the due day if unpaid, Paid button, cancelled when a payment posts (kind `billDue`, lock screen "Card bill due"); self-test 29 cases; preview `?open=bill|billpaid` (`b327bf2`)
- T11 review fixes: a card bill payment needs a known paying account that is not the card (purchases worded like payments stay spend); credits only on the card; hand-marked bills stay under Upcoming as "Marked paid" until due (undo reachable); provisional "Not checked" bills when the model's answer is unusable; year-less due dates and more card number shapes; nearest labelled due date; cycle from the newest statement; Spent/Received leave transfers out, rows neutral with ⇄; ask once skips transfers; matcher compares nested JSON (`440b0c2`)
- T11 re-review: a cycle restarts only when the total changes (a paid bill stays paid after an "ignore if paid" reminder without a minimum); reminders of bills the model later disagrees with are taken back (`4ba2f56`)
- T11b People (F7) and contacts: schema 6 (`people.phone`, unique; `person_vpas`), one people API in storage (find or create by name, phone or UPI id; add/remove UPI ids; rename; merge with exact paise) and in the app (`lib/app/people.dart`); phone and UPI id normalisation, VPA memory and `UpiLink` (`upi://pay`, NPCI escaping, exact rupees) in packages/domain; "From contacts" in the split editor through one `PersonChooser` (system picker on phone numbers, no contacts permission, Kotlin `ContactPicker` on `money/people`, both flavors); preview picker gives a sample contact (`4803604`)
- T11b review fixes: a contact that may be a person typed by a shorter name is asked about first ([Asha] / [New person]); person sheet (Splits tab row, long press in the chooser): rename, change/clear phone, UPI id "Not theirs" (schema 7 `person_vpa_refusals`, VPA memory skips it), merge with the blocking payments named; phone normalisation hardened (format marks, `+91 0`, extensions; Kotlin's normalised number as fallback; "no number" said); narration UPI ids; UpiLink trims; chooser gives the person; merge property and encrypted two-engine migration tests (`74d150b`)
- T11b re-review: no question for an exact name; chips refreshed after a person sheet change; typed conflict kinds and blocking payments named (payee · date · amount) from anywhere; v6-file migration tests (`4648c53`)
- T11b R2 rest: split editor rows hold the person's id (saved by id); a rename or merge from a person sheet (chooser chip or a tap on a row's name) moves the row to the new name or the survivor, so saving never recreates them (`63db580`)
- T12 Remind: a person who owes (insights' balance) gets Remind on their sheet (Splits row, `money://splits/<id>`): the whole balance or one open part, a message with an exact `upi://pay` link to the owner's own UPI id (Prefs `me.upiId`/`me.name`, asked once inline, validated by `normaliseVpa`, changed in Settings → Reminders; `pn` always, `tn` ≤ 50), handed to WhatsApp at their number (`wa.me`, falls back to the share sheet) or the share sheet through Kotlin `Share.kt` on `money/people` (both flavors, no new dependency); "Reminded 2 days ago" from `reminded:<id>` in the shared store (no migration); preview `?open=remind`, `?upi=none` (`d7d3faa`)
- T12 review fixes: a person the owner also owes (an open received-money part) gets only the net, "for our splits, after what I owe you"; message with a plain "UPI: <id> (<name>) · ₹<amount>" line before "Tap to pay: upi://…"; titles "A and B" / "A, B and N more"; a hand-off counts even if remembering fails; dates in another year carry it; one writer (`Reminders.savePayTo`) and Settings "Remove"; snackbar when WhatsApp is missing; unknown-person route test; QR-image and per-app phone checks in Next (`ad67c89`)
- T13 Auto-settle: a credit from a remembered person's UPI id (F7) settles exactly one open part of theirs with that amount on an earlier payment (the oldest of equal ones, said in the nudge), or their whole positive balance when it equals the credit; anything else from someone who owes is a suggestion on their sheet (Settle… a part, or Not for splits); pure `matchPaybacks` in insights with property tests; runs in the insights job over the last 30 days, records per credit in the encrypted store (`payback:<credit>`, compare-and-set, resumable, no migration); `settled` nudge "Ravi paid you back ₹1,000" with Undo through the Nudge actions path (no unlock needed), Undo also on the sheet and the Splits row, never settles again; balances only, the credit stays income labelled "Paid back · Dinner"; Settings → Reminders "Settle automatically when a friend pays back" (default on); Remove UPI ID asks first and shows busy; preview `?open=payback|nudge` (`7110191`)
- T13 review fixes: part payments (`split_shares.paid_minor`, schema 8; balances = amount − paid; a payment pays what is open, oldest first, never more than it was; over-payment noted); records keep what each part applied and Undo takes back only what its credit still owns, saying what it reopened; a cut run never lets two credits pay one part; merges move records; suggestions re-matched; auto-settle off offers the exact match; saving a split chains insights; "₹200 of ₹660 paid back" rows (`4b5d778`)
- T13 re-review minors: part-paid rows show what is still owed; a cut run never claims a hand settle (settle stamped with the credit's time); row Undo of a hand settle goes back to the part paid; editing or remaking a split keeps what each person paid (capped, the rest noted on the credits as more than owed) (`c2f188a`)
- T14 Groups and trips: groups with members (schema 9: `split_groups`, `group_members`, `splits.group_id` and member-paid entries / settle-ups as split rows with `paid_by`, never the owner's spend, income, budgets or Activity); add from the split editor, the owner's payments by date range (equal parts, remainder yours) or what someone else paid; insights per-member nets and a greedy settle-up plan (property tests), group-aware Splits balances; settle lines (a member's payment pays their parts oldest first through `payShare`, the rest a settle-up; Undo), Pay opens a UPI app via `openUpi`, Remind, Mark settled; merge lifted (amounts and paid summed, memberships move); share summary; group page, Groups section, archive; `money://splits/group/<id>`; preview Goa trip (`1e4ca63`)
- T14 review fixes: auto-settle is group-aware (a group's parts are never matched one by one; a credit equal to a member's line settles it, parts first then a settle-up, recorded so Undo takes back both; inexact credits offer group lines; the payment's sheet says "In <group>"); settle and Undo in one transaction with Undo saying what it took back; storage refuses non-members and deleting entries via deleteSplit; `equalParts` in domain; UPI link started directly, UPI ID copyable; Remind capped at what they owe overall, each line a choice; share text dates carry the year; SIP and bills last in Add payments; cash-basis invariant test (`acad12c`)
- T14 re-review fixes: a group line settles by itself only with money from after its latest entry and when the person's overall balance covers it (else a suggestion); the nudge names a line it also matched; payment sheets name archived groups; deleting a payment's settle-up is its Undo; people with a group payback stay on Splits (`f510425`)
- T15 App lock and privacy tile: `lib/app/security/` `AppLock` (the phone's biometric or screen lock through Kotlin `AppLock` on `money/security`, framework BiometricPrompt / keyguard confirm, no new dependency; locks at start and after the timeout in the background, injected clock; turning on needs a screen lock and an unlock) with `LockGate` over the whole Navigator and `RouteGate` holding every route until unlocked (newest wins); `FLAG_SECURE` while locked and with "Hide in Recents and screenshots", Recents blank with the lock on (API 33+ `setRecentsScreenshotEnabled`, else secure on pause); privacy mode persisted (`PrivacySwitch` over `Prefs.privacyMode`); Settings → Security (device and preview, `?state=locked`, `?open=security`, `?lock=on`); quick-settings "Privacy mode" tile writing the setting from Kotlin (`PrivacyPref`, contract file shared with Dart), widget hides at once, `widget` light job republishes, running app told (`dbb2e30`)
- T15 review fixes: time away from Kotlin `onStop`/`onStart` on `elapsedRealtime` (a clock set back or unknown time locks; no re-lock loop around the prompt's activity); `ExcludeFocus` under the lock and Back kept from Flutter while locked; a settings change never opens a locked app and turning the lock off asks first; an unreadable lock value counts as on; privacy off from the tile with the app lock on opens Settings → Security behind the lock (Kotlin reads `settings:lock` via the contract file, org.json decoders); tile I/O on one thread; privacy starts hidden; window push retried; widget job not listed (`73c041a`)
- T15 re-review fixes: stops and starts during the unlock prompt are recorded (Kotlin) and held by Dart until it answers; a cancelled prompt from the open app (turning the lock off) counts as a trip away, so leaving it or Back on its PIN screen later locks; a prompt from the lock screen never loops; the prompt waits for `onResume`; Kotlin reads strict JSON only; tile I/O survives a late unlock; KDoc fixed (`6428131`)
- T16 Encrypted backup and restore: a passphrase-keyed SQLCipher-4 `.moneybackup` (sqlite3mc; storage `writeBackup`/`BackupReader`: ledger tables, `kv` without device-only state, confirmed formats, `meta` with format, versions, counts and a SHA-256 per table, empty `blobs`, message texts only when "Include message texts" is on); saved with the SAF picker (persistable URI, no network); light resumable `backup` and `restore` jobs; restore writes a new ledger file under a new Keystore key and switches the pointer in one commit (the old file deleted after the next good open); weekly automatic backups with a Keystore-wrapped passphrase; the `backup` reminder (30 days, weekly); Settings → Backup and Restore from setup or Settings (`62c727a`)
- T16 review fixes: one restore run at a time (compare-and-set lease on `restore:run`, a new file per attempt, nothing the pointer names ever deleted; overlapping-run and kill-at-each-step tests); message ids moved past this phone's queue for a backup from another install (install id in the meta); the backup at the place kept and put back unless the new one reads back the same (size + SHA-256; "wt" then "w"); records best-effort, a restore always ends; ledger writes refused during a restore (`LedgerWriteGate`), apply job after it; first-run restore goes on with SMS access and the model; raw-key passphrases refused, NFC, no IME learning, `temp_store`, failed commit reversed, all messages paged, weekly passphrase dropped first, settings version, triggers/views, orphan sweep, security settings device-only (`2956638`)
- T16 re-review fixes: pointer changes and ledger-file deletions only in Kotlin under one lock (`ledgerDrop`, `ledgerDropPrevious`, `ledgerRevert`), the next key tied to one file name, a commit refused for a missing file, failed saved before clean-up, opening never creates a missing restored ledger (reverts to the replaced one); queue ids reserved as a block before the ledger is written; backups alternate between two picked files (A/B) with read-back, restore offers the newest that opens, Settings shows both dates; the lock hint after a restore; first-run restore imports SMS since the backup's day (`d99f53f`)
- T16 re-review 2 minors: a restore key refused while another file's key is held (unless the attempt taken over), a stray key dropped at start; the A/B turn and the restore's newest by a backup counter in the meta, not the clock (`ec2410d`)
- T17 Unusual charge alerts: insights `scoreUnusual` (new payee from ₹2,000 unless a stored profile, far above usual at max(3× the median, median + ₹1,000) with 3 earlier payments, a subscription's price rise as `priceChange` from T10's saved recurrences, duplicate within 10 minutes, odd hour 00:30–05:00 from ₹500 unless the payee is paid at night; spend only, strongest first; what the owner accepted with amounts; property tests); `lib/app/unusual_charges.dart` scores each payment of the last 48 hours once in the insights job (`alert:<txn>` records, carried by backups; resumable), kind `unusual` live with "This is fine" (nudge actions → payee memory, `setPayeeFine` with the amount) and "Open" (Kotlin gives it the tap's intent); the payment sheet's mark with "This is fine" and Undo; Settings → Notifications thresholds; preview `?open=unusual` and `?open=notifications` (`532e90e`; review fixes `641e4dc`, `1079aaa`: unusual alerts ignore quiet hours (owner), settled readings only (held only for an expected model read, then the `unusual` job), duplicates from ₹500 with an amount accepted, price rise alone not pushed, first run silent, Open cancels the alert)
- T18 Ask: insights `QuerySpec` (versioned JSON, read strictly: unknown fields dropped, a bad value in a known field unusable, never a wider query; property test), periods resolved by code with an injected clock, names resolved against the ledger (aliases, a unique start or whole words; ambiguous or misspelt names asked back with "did you mean"), `answerAsk` over `evaluate` (+ `SpendQuery.ids` for groups) so figures match Overview's; `askByRules` fallback; ingestion `askSystemPrompt` (≤ 3,300 characters with 40 payees, tested); the model reads the question in a model-lane job `question` (busy → rules, no model → rules, unusable → rules, cut → resumed; a newer question wins); `ask:run`/`ask:recent` device-only; Overview's Ask card and `money://ask` open the sheet (suggestions, recent, the answer with editable chips that re-run insights only, breakdown, matching payments); six synthetic Ask cases in the model self-test; preview `?open=ask|askunknown|askfresh` (`30ec043`)
- T18 review fixes: the model's spec read strictly (an unknown field or none → rules); resume busy/no model → rules, a question job ending unread → stopped (CAS), "Use simple rules" while waiting; suggestions answered without the model; card bills/transfers explained with "Show transfers" (`direction: transfer`); rules keep "over rs 500" and names before periods; self-test cases unlike the prompt, scored on the query, Ask time per question; count total hidden in privacy mode; field 200 characters; Ask card below "things to check" (`f932d3a`)
- T18 re-review minors: Ask's transfers = ledger transfers + the Transfers category, note and prompt say only card bills; "Use simple rules" on an unreadable question says so; edited runs normalised (`c4eeb52`)
- T20 Quick labels: a live UPI payment to a person-like payee (not a business, no stored payee name or category, not someone in People, settled reading, within 24 h) gets a `quickLabel` notification with the three most-used labels (30 days) replacing its new-payment one, and "What was it?" on its sheet with all labels; a label names that payment only (KV `label:<txn id>` + the per-payment category), or remembers the UPI ID (payee memory name + category); Undo/Forget; labelled payments are the label for insights and Ask, never asked by ask-once; Settings → Notifications → Quick labels (add, edit, reorder, delete, ≤ 8; Rapido/Uber/Ola by default) (`0715f43`)
- T20 review fixes: settled only once the model read it (a format's reading waits), questions no longer applying taken back; UPI by a 12-digit reference ("To NAME … Ref" shape), known people by name; asked only while the new-payment notification is on screen (none under a summary or swiped away); 3 h window; no mandates or own UPI id; Remember keyed by the UPI id; a labelled payment's category picked for it alone (`a3cb754`)
- T20 re-review fix: UPI by the message's wording (`railIn`: UPI / another rail / a bank account), so ATM, card and IMPS payments with a 12-digit reference are never offered labels; a category on a labelled payment is for it alone (widget test) (`e13ba14`)

Branch `real-ui`:
- Web preview builds again: device tabs moved to `lib/app/device_pages.dart` (only `lib/main.dart` imports it); `AppShell` takes its pages; `test/preview_imports_test.dart` guards the preview's import graph (`0c85eec`)
- Overview and Activity from the ledger: `MoneySource` seam (`lib/app/money_source.dart`; `LedgerMoneySource` device-only, `SampleMoneySource` in the preview) with loading, empty and "ledger unavailable" states; payee keyword → category table; storage reads `postedBetween`, `inReview`, `upcoming(since:)`; Splits empty state; Review read-only from the ledger; the old Activity spike controls on a device-only Settings page from the Overview gear; `DeviceSession` starts the apply job once per app start (`a0fedfd`)
- Overview figures: "Over by" when spend passes income; "vs last month" like for like (same day and time, clamped); categories also match a UPI id prefix; Split chip only when something is split; job refreshes only in the foreground; preview theme switch in Settings at phone width (`490ef08`)
- Transaction detail sheet: tap a payment (Activity or Overview's Recent) for amount, payee, time, account, category, reader, verified and its linked messages with their text, loaded on demand (`TxnDetailSource`; storage `evidenceOf`, capture channel `messages`); sample messages in the preview (`de63741`)
- Review items can be settled: It's a payment, Same as (candidates with payee, time and amount), Not a payment; the user's decision is stored in the ledger (`user_decisions`, schema 2 with a Drift step migration), stands over every re-read and reconcile-all, and is undone from the transaction sheet ("Decided by you · Undo") or the Review tab's settled list (`a71dc08`)
- User decisions post only checked amounts (`Observation.amountChecked`; `verified` needs a parsed reading); "Undo your decision" on items back in review; buttons right-aligned (`ec68776`)
- Held readings (`needsReview`, skipped by the ledger) on the Review tab with their reason, the amount only when checked, Show message, candidates for Same (same amount and direction, ±3 days) and the three decisions; parser holds the model has not read wait apart when a model is installed (`f4b147b`; plan `3706384`)
- Review fixes: the device shell test waits for loads (no flaky `pumpAndSettle` under the spinner); the basic parser's amount-less "not a completed" holds are held back, not counted; format items not counted (`0cbc2e2`)
- First-run setup for new installs: SMS permission (denied: go on, Settings later) → Track from (three choices) → import with the count → local model (picker, or skip) → done; every step skippable, Back and system back go one step back; `settings:setup` in the capture key-value store; an existing install (Track-from saved or stored messages) is marked done without the flow; the session starts after setup; preview `?state=firstrun` (`7f3413f`)
- Readable payees and categories; sheet polish: display names (`displayPayee`: merchant suggestion first, brand from a business UPI id, "UPI ••1234" for personal ones, ALL CAPS title-cased with acronyms kept, card '*' and Pvt/Ltd/Sub noise dropped, never a reference such as a mandate UMN; Upcoming falls back to "AutoPay"); raw counterparty under the name in the sheet; subscriptions and rent categories; one `sms:` id helper in ingestion; per-row catch in Kotlin `messages` and a channel test; one sign convention (debits unsigned, credits "+"); institution as the message tile heading; setup: Start always opens the app, the saved Track-from date shows after a restart (`cdad7bf`)
- Restyle (the owner rejected the glass look): design tokens in `lib/app/theme.dart` (`AppColors` light/dark, emerald accent, muted red, muted category set, `Space`, `Radii`, tabular hero amount); solid `Surface` cards with hairline borders; frosted glass only on the floating tab bar, the top bar once a page scrolls under it and bottom sheets (`lib/app/surfaces.dart`, `glass.dart` and the gradient backdrop gone); Overview hero number with Income and Left/Over by stat tiles; inverted filter pills; light and dark follow the system; preview `?open=settings|txn|message` for screenshots (`a28f6b4`)
- The model names payees and picks categories (owner's call): the prompt asks for `merchant_name` for every business (from a UPI id, card descriptor or company name; null only for a person) and a `category` from the app's list; both validated lightly and display only (`Observation.categorySuggestion`, `PostedTxn.category`); the model's name and category win, `displayPayee` and the keyword table are the fallback. Payee cleanup: store-id UPI ids give the brand, a person's id their name, email addresses their domain, reference words dropped per word, glued Ltd dropped, lower case capitalised; Upcoming "AutoPay" only for mandates, else "Card bill"/"Payment due"; "claude" no longer a UPI prefix, clothes and electronics stores are shopping; search matches the raw payee and the name; the sheet's Account row says "<Bank> credit card"/"account" without last 4 digits (`ebc0687`)
- Restyle review fixes: light accent #09804A (AA), Settings text readable (`outline` muted), distinct Fix reading highlights and a boxed dropdown, state-card icon tones, neutral secondary actions, investments/groceries away from the accent, near-opaque sheets that stop above the navigation bar, hairline raised tiles, Upcoming tiles sized from content (1.3x font test), Settings top gap, first-run margins and track, status bar icons by theme, chip labels by state, shadow and row-amount tokens, `AppColors` lerp; tests for backdrop blur count, per-tab and Settings top bars (`e0c2200`)
- Fix-round review fixes: made-up values replace real ones in examples, tests and docs; a dropped name or category no longer fails a format check; the prompt's "copy exactly" rule scoped to the money fields; mandate hex ids never a name ("AutoPay", also from mandate wording in the text); gateway-first UPI ids stay masked; short model names kept; onAccentSoft/onNegativeSoft for small text on soft fills; investments indigo; zara/lifestyle/trends fallback keywords tightened; selected chips w600; account kind prefers "A/c" over a bare "card" (`598c84c`)
- Re-review minors: a card issuer's upcoming item is "Card bill" before AutoPay wording in its text; investments a lighter indigo in dark mode (3:1 on its tint, tested for every category) (`25d0f74`)
- Split a payment with people (owner: "Allow splits from activity too"): from the transaction sheet or a long press on an Activity row; people added by name and remembered; equally, by amounts or by shares, exact in paise with the remainder yours (`packages/domain` `split.dart`, property tests); stored in the ledger (`people`, `splits`, `split_shares`, schema 3, Drift step 2 → 3 tested on a version-2 file); survives re-reads, orphaned (kept, marked) when its payment is voided; Splits tab with balances, payments per person, Settle and Undo; edit and delete from the sheet; Overview "₹X owed to you" beside the full spend; preview sample people and splits (`ed8eb09`)
- Split review fixes: orphaned splits listed but not counted; a too-large amount is explained, not thrown; no ₹0 parts; settling takes the write lock; orphan copy covers a re-read with another amount; typed amounts survive a method switch; "owed to you, all time" (`ec5e72f`)
- Add payments by hand and change a category (owner: "We need option to add expense and all too"): "+" on Activity and Overview → keypad-first sheet (spent/received, payee, category, when, account with Cash default, note; amount + Save for cash); a hand entry is ledger evidence of source kind `manual` (`manual_entries`, schema 4, Drift step 3 → 4) decided by `decide()`: a later SMS attaches (single candidate, 12 h), an entry after its SMS waits on Review with Same as, cash never matches; edit keeps the id, delete is a revision with Undo (split and category carried over); category chosen from the sheet is remembered per payee in `category_choices` and wins on Overview, Activity and search; core keeps "No ledger in this build" (no "+"); split editor: a person just added in Amounts mode is not called out at ₹0 until typed (`31f5635`)
- Hand entry review fixes: an SMS attaches to a hand entry only when both name the same account, else Review ("Is this the payment you added by hand?", Same as / Not the same); "Not the same payment" on a merged payment (the entry's ItsPayment decision; Undo = Same as); a hand entry in review is decided again when its candidate is voided; Undo after a delete carries the split over on Same as too; category stored in the same write as the entry (by the entry without a payee); payee category keyed by direction (old keys read as both, split on first change); an edit that now looks like a recorded payment says so; the date between Track-from and now, no future time; selected segments inverted like chips; hand entries not counted as linked messages (`b003344`)
- Re-review: "Not the same payment" also turns a message's "Same as" that payment into It's a payment (same write, Undo restores both), so its next read keeps the payment; It's a payment's scope pinned by a test (`27ae307`)
- Final review fixes: a message leaving a transaction re-decides the hand entries left on it (a "Same as" hand entry goes to review instead of a double count); Review offers It's a payment only when the item can post, and a checked amount with no direction says "Direction unclear"; "Not the same payment" converts only messages still on the payment; upcoming texts capped at 100; page padding, top bar and tab bar clear side system bars in landscape; docs (`3af99ff`)

Branch `track-from`:
- Track from a date: import, read, record and count only from it; default start of this month, saved once; Activity row with three choices (`6ce34f8`); formats card and decisions follow the date (`000be7a`)
- Polite long reads: a backlog (> 5 to read) waits for charging and screen off, pauses between messages, stops when the screen comes on and resumes later; live reads at once; Read now on the AI reading card (`12b05d3`)
- Polite reads review fixes: charging = plugged and a 2-min minimum re-queue delay (no loop under Adaptive Charging), live SMS first during a backlog (re-plan every 10), model closed after model jobs, Read now says when busy (`50d2a01`)
- Backlog reads survive a failing message (skipped for the run; 3 in a row end it); fresh live SMS re-planned after each read; moving Track-from earlier starts a read (`15f491a`)

Branch `multi-institution` ([ADR-004](architecture/adr-004-multi-institution-ledger.md)):
- Region pack and institution registry; HDFC literals in data, signatures unchanged (golden test) (`e91e679`, `57357c2`, `ba81782`)
- Source-neutral message and observation with `kind`; old stored JSON still loads; legacy readings recomputed (`f96f18b`, `f370027`, `c09367d`)
- Prompt with the sender, any institution, self-test beyond HDFC (`a78ff5b`)
- Capture rule B: any business sender with an amount (`78c1480`)
- `packages/reconciliation`: `decide`, accounts, stable ids on re-read, property tests (`c928445`, `b5d6384`)
- `packages/storage`: Drift ledger, SQLCipher (sqlite3mc), key from the Keystore (`7f445da`)
- Wiring: queue, read and apply jobs record into the ledger; "reconcile all" in the apply job; summary on Activity; raw key, safe first open (`3a8472e`)
- Branch review fixes: rules and model kinds never post or hide against the text (`e951455`); prompt merchant example grounded, account may follow "ending" (`2be7279`); docs, unmodifiable registry/vocabulary, in-memory temp store (`1b417a8`); rule readings checked against "not completed" text on every path (`932c214`); reconcile-all never downgrades, re-decides reviews (`c7949db`, `4a995fe`)


- Validator checks "not completed" before direction; future wording without a direction verb holds (`e77cde1`, `7606973`)
- SMS capture spike: receiver → encrypted queue → headless Dart → notification (`7deb9a1` and earlier)
- Local model in the app; user-selectable LiteRT-LM models; self-test (`627e7a8`, `9dc7798`)
- Format grouping improved: 410 → 73 formats (`627e7a8`)
- AI work as resumable background jobs (`a76f82c`)
- Activity opens fast: envelope encryption, 15.1 s -> 0.37 s for 690 rows (`77c9dd1`)
- Verify each format on a second message, preview, "Apply all verified", undo per rule,
  re-parse stored messages on app start; card wording and "will be deducted" handled
  in code (`b862579`)
- Fix a reading (pick fields from the message, live preview, pre-filled from the AI),
  ignore formats (single or bulk "not payments" checklist), links no longer split
  formats (versioned signatures; legacy rules re-keyed; saved readings kept) (`02718b2`)
- Fix reading: whole-phrase payee suggestions, dropdowns, select text in the message;
  hyphens split words (`939862d`, `44fbf9d`, `d846b3f`, `70b39f6`, `36a36cd`)
- Prompt: completed mandates vs reminders, account/reference rules, worked examples;
  self-test 16 cases (`83d7c29`)
- AI-first: the model reads every money message in a background job (ADR-003) (`67b9067`)
- Glass UI: theme, Overview, Activity list, Review, web preview with sample data (`70ca64c`)
