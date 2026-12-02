/// One message from any source, as the parsers see it.
library;

import 'institutions.dart' as institutions;

enum MessageSource { sms, email, statement, notification }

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
  }) =>
      SourceMessage(
        id: 'sms:$eventId',
        source: MessageSource.sms,
        sender: sender,
        senderKey: institutions.senderKey(sender),
        institutionId: institutions.institutionForSender(sender)?.id,
        sentAt: sentAt,
        receivedAt: receivedAt,
        body: body,
      );
}
