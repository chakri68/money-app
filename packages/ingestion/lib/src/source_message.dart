/// One message from any source, as the parsers see it.
library;

import 'institutions.dart' as institutions;

/// Where a message came from. [manual]: a payment the user entered by hand
/// (no message text; the reading is what they typed).
enum MessageSource { sms, email, statement, notification, manual }

/// The message id of capture queue event [eventId]: `sms:<id>`. The one
/// place this id is made; [smsEventId] reads it back.
String smsMessageId(int eventId) => 'sms:$eventId';

/// The capture queue event id in an `sms:<id>` message id, else null.
int? smsEventId(String messageId) => messageId.startsWith('sms:') ? int.tryParse(messageId.substring(4)) : null;

/// Stable account id for (institution, mask): `acct:<institution>:<mask>`.
/// A null institution is its own key ("unknown institution"). The one
/// place an account id is made (SMS readings, hand entries, statements).
String accountIdFor(String? institutionId, String mask) => 'acct:${institutionId ?? '?'}:$mask';

final class SourceMessage {
  final String id;
  final MessageSource source;
  final String sender;

  /// DLT core id for SMS (see [institutions.senderKey]), else the normalised address.
  final String senderKey;
  final String? institutionId;

  /// When the sender sent it; the time the money event is dated at.
  final DateTime sentAt;
  final DateTime receivedAt;
  final String? subject;
  final String body;

  const SourceMessage({
    required this.id,
    required this.source,
    required this.sender,
    required this.senderKey,
    this.institutionId,
    required this.sentAt,
    required this.receivedAt,
    this.subject,
    required this.body,
  });

  factory SourceMessage.sms({
    required int eventId,
    required String sender,
    required DateTime sentAt,
    required DateTime receivedAt,
    required String body,
  }) => SourceMessage(
    id: smsMessageId(eventId),
    source: MessageSource.sms,
    sender: sender,
    senderKey: institutions.senderKey(sender),
    institutionId: institutions.institutionForSender(sender)?.id,
    sentAt: sentAt,
    receivedAt: receivedAt,
    body: body,
  );
}
