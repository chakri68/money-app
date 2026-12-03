# ADR-003: The local model reads every money message

Status: accepted, 2026-12-01. Supersedes the "rules first" part of ADR-001.

## Decision

Every captured message with an amount in it is read by the on-device model
(LiteRT-LM), in the background `read` job (ADR-002 lane `model`). The model
does the heavy lifting; rules are no longer the main path.

The stored reading of a message is `resolveReading(body, rules, modelReading)`:

1. A format the user marked "not a payment" stays ignored (never sent to the model).
2. Not read yet: the user's confirmed format if any, else the basic parser.
   This is provisional and is replaced when the model reads the message.
3. Model reading that passes validation: that is the reading
   (`parser: ai:<model>`), unless a confirmed format reads the same message
   differently (amount, direction, or a field both have): then review.
4. Model reading that fails validation: the confirmed format if any, else
   review with the validator's reason. Exception (2026-12-03): an answer with
   no usable amount (unparseable, or an amount not in the message), or the
   basic parser's amount with no direction, that does not call the message
   a non-transaction is no reading at all, so the basic parser's reading
   also stands (provisional, unverified); see decisions.md.

Validation is unchanged: values must be verbatim in the message, the amount
must be one of its amounts, the direction needs a verb, and "will be
debited/failed/reversed" can never be posted.

## Triggers

- After new SMS are processed (`ProcessQueueWorker`), and on app start.
- The job loops until nothing is left, so messages arriving mid-run are read.
- Readings are saved per message (`read:<id>` in `ai_store`) with the model
  and a prompt hash; a new model or prompt re-reads messages.

## Why

The user wants the model to do the work, not a rule system. Cost is fine:
~6.5–8 s and roughly 0.04% battery per message on a Pixel 8 GPU, all local.
The mistakes seen earlier were mostly the prompt (it called mandates
"upcoming"); the prompt now has explicit rules and worked examples.

## Consequences

- Confirmed formats remain as a cross-check and as the user's way to fix a
  format the model keeps getting wrong.
- The backlog (~600 messages) takes over an hour on first run; it runs in the
  foreground job with progress and Stop, newest messages first.
- Live SMS notifications still use the instant parse; the model's reading
  replaces it a few seconds later (see TODO).
