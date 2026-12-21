/// What Money tells someone before Android's SMS permission prompt, wherever
/// it is asked (first run and Settings): what is read, what is skipped, and
/// that it stays on the phone. Google Play's prominent-disclosure rule wants
/// this said in the app, right before the prompt (docs/play.md).
library;

/// What is read, and why.
const smsDisclosureWhat = 'Money records your payments from the SMS your banks, cards and wallets send.';

/// What is never kept (SmsFilter drops these before anything is stored).
const smsDisclosureSkipped = 'OTPs and messages from people are skipped and never saved.';

/// Where it happens.
const smsDisclosureWhere = 'It reads them on this phone only. Nothing is uploaded.';
