# Fixtures

Everything committed here, and every message in the repo's tests, is **synthetic**: made up in the formats banks really use, with made-up numbers, references, UPI IDs and names. Real messages never go in the repo, not even redacted.

## `raw/`: real data, on your machine only (git-ignored)

- `raw/sms.jsonl`: your real messages, one case per line, in the same format as `sms/synthetic_llm_eval.jsonl` (`id`, `sender`, `body`, `expect`). `packages/ingestion/test/raw_corpus_test.dart` checks that code finds each message's amount and account, and that a correct reading of it passes validation. Failures name the case id and field, never the text. Skipped when the file is absent (on GitHub, in CI).
- `raw/private_values.txt`: values from your real accounts and messages, one per line (`#` for comments): last-4 digits, UPI references, UPI IDs, names, card names. `packages/ingestion/test/private_values_test.dart` fails if any of them is in a tracked file. Add to it whenever a real message is used to reproduce a bug.
- Anything else (statements, `.eml` exports) can sit here too; it is never committed.

## Writing a synthetic test message from a real one

Keep the bank's wording and layout; change every value:
- Account / card last-4: a made-up one (`XX1234`, `XX5678`, `*9876`), never the real digits.
- UPI reference / RRN / NEFT reference: different digits of the same length (`612345678901`).
- UPI IDs of people and personal IDs: `person1@okaxis`, `me10000001`. Well-known merchant IDs (`zomato.payu@hdfcbank`) may stay.
- Names, phone numbers, emails, addresses, card product names, links: placeholders (`Acme`, `9876543210`, `example.com`).
- Amounts and dates: change them too.

Then add the real values to `raw/private_values.txt`.

## Spreadsheets

`packages/statements/test/fixtures/` is generated from the synthetic month in `packages/statements/test/support/synth.dart` by `packages/statements/tool/make_spreadsheet_fixtures.dart`; never save a real statement there.
