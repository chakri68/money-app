import 'package:money_ingestion/money_ingestion.dart';
import 'package:test/test.dart';

void main() {
  test('sms message ids: made in one place, read back', () {
    expect(smsMessageId(42), 'sms:42');
    expect(smsEventId(smsMessageId(42)), 42);
    final m = SourceMessage.sms(
      eventId: 7,
      sender: 'XX-TESTBK',
      sentAt: DateTime(2026, 12),
      receivedAt: DateTime(2026, 12),
      body: 'Synthetic',
    );
    expect(m.id, smsMessageId(7));
    expect(smsEventId('email:7'), isNull);
    expect(smsEventId('sms:x'), isNull);
  });
}
