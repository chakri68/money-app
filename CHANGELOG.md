# What's changed in money.

What changed in each version, newest first. These same notes appear on the
[GitHub releases](https://github.com/chakri68/money-app/releases), on
[thingsintheory.com/money/changes/](https://thingsintheory.com/money/changes/)
and in Google Play's "What's new". Lines marked "from tester feedback" came
from people testing the app: thank you.

<!--
How to edit (scripts/changelog.py reads this file; keep the shape):
- One section per version: "## 1.2.3 (22 December 2026)", or
  "## 1.2.3 (unreleased)" until it ships. Give it its date before tagging:
  the release workflow refuses an unreleased or missing section.
- One "- " line per change, in plain words a user would use. End it with
  " — from tester feedback" if a tester asked for it. Never name testers.
- Check: python3 scripts/changelog.py check
- Website page: python3 scripts/changelog.py html <site>/public/money/changes/index.html
-->

## 1.0.9 (unreleased)

- "Split on WhatsApp" sends a picture of the split: the total, who owes what, and a QR code to pay you. Payment apps block pay links between people, but scanning a QR works. — from tester feedback
- The message with it is short: who owes what and your UPI ID, no links. — from tester feedback
- The WhatsApp buttons find WhatsApp again when it's installed. — from tester feedback
- Renaming a payment sticks now. Names given to payments in a category you made were lost. — from tester feedback
- Spaces is tidier: groups first, then one line per person. Tap someone to see and settle their splits. People who only owe you inside a group show up under that group. — from tester feedback
- If you set up the app before the intro slides existed, you'll see them once after updating.

## 1.0.8 (23 December 2026)

- A payment's message and "Something wrong?" now sit at the bottom of its page. — from tester feedback
- Every fix, rename or category change says what it did right there, with Undo. — from tester feedback
- Change the name on any payment, and see its current name as you do its category. — from tester feedback
- The new category screen lines up its icons and colours evenly. — from tester feedback
- Ask about your payments by what your notes say, like "how much did the hill trip cost". — from tester feedback
- Changing a name or category, or marking something not a payment, asks which payments: only this one, all from that payee, or this one and new ones. — from tester feedback
- A note for the AI written on a payment re-reads only messages about that payee, not a whole month of them. — from tester feedback
- Settings lists payees you hid, so you can show them again.
- Long AI re-reads wait until your phone is charging and not in use, so they never slow it down. "Read now" warns first. — from tester feedback

## 1.0.7 (22 December 2026)

- Activity rows don't flash grey when tapped. — from tester feedback
- Settings opens faster: latest readings load only when opened. — from tester feedback
- Delete any payment. For one read from an SMS, it asks why first. — from tester feedback
- "Something wrong?" on every payment: fix it or tell the AI, and similar messages are read again. — from tester feedback
- See the bank message behind each payment, what was read highlighted. — from tester feedback
- Make your own categories from the picker, with more icons. — from tester feedback
- A short intro before setup. — from tester feedback
- Suggests the optional AI model, with a download link. — from tester feedback
- The app tells you when an update is ready on Google Play, so you can update from inside it.

## 1.0.6 (22 December 2026)

- money. is on Google Play, as a closed test for early testers.
- Installs from GitHub update from Google Play and keep their data.
- The SMS app now runs on 64-bit phones only, which the on-phone AI model needs.
- One clear note on why the app reads SMS, shown before Android asks, at setup and in Settings.

## 1.0.5 (20 December 2026)

- Switching tabs glides: the highlight slides across and the screens slide in over each other.
- Each tab keeps its place when you come back to it.
- Overview ends with the studio's signature; pull past the end for a small surprise.
- A new loading animation.

## 1.0.4 (20 December 2026)

- The end of Settings shows who makes the app, with a link to thingsintheory.com.
- Screens that are loading show a gently breathing mark instead of a spinner.

## 1.0.3 (20 December 2026)

- Make your own categories (up to 12), each with a name, icon and colour, in Settings → Categories.
- Hide the built-in categories you don't use.
- Removing a category can be undone.
- Settings scrolls more smoothly.
- One notification per payment: a question about a payment replaces its "new payment" notification.

## 1.0.2 (18 December 2026)

- A Gifts category.
- Rename a payee right from a payment; the new name shows on every payment to them.
- Receipts with struck-through prices are read at the price you paid.
- A receipt with a free item is no longer thrown away.

## 1.0.1 (8 December 2026)

- The first release. Reads payment SMS from any bank, card or wallet in the background, on your phone, with no internet access.
- A small AI model on your phone reads each message, and the app checks every detail before it counts.
- Import bank and card statements (CSV, XLS, XLSX, password-protected too) for whatever SMS missed.
- Split bills with people and groups, and send reminders with UPI pay links.
- Attach receipt photos, add notes, and filter Activity any way you like.
- App lock, encrypted storage and encrypted backups.
- Fixes 1.0.0, which closed as soon as it opened.
