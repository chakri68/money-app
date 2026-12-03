// Synthetic channel answers only.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/capture/capture_api.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('money/capture');

  test('messages: asks by queue id, reads each row, sentAt falls back to receivedAt', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return [
        {'id': 3, 'source': 'sms', 'receivedAt': 2000, 'sentAt': 1000, 'sender': 'XX-TESTBK', 'body': 'Synthetic 3'},
        // A row queued before sentAt was stored.
        {'id': 4, 'source': 'sms', 'receivedAt': 5000, 'sender': 'XX-TESTBK', 'body': 'Synthetic 4'},
      ];
    });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null),
    );

    final m = await const CaptureApi().messages([3, 4]);
    expect(calls.single.method, 'messages');
    expect(calls.single.arguments, {
      'ids': [3, 4],
    });
    expect([for (final x in m) x.id], [3, 4]);
    expect(m.first.sentAt, DateTime.fromMillisecondsSinceEpoch(1000));
    expect(m.last.sentAt, DateTime.fromMillisecondsSinceEpoch(5000));
    expect((m.first.sender, m.first.body), ('XX-TESTBK', 'Synthetic 3'));

    // No ids: no call.
    expect(await const CaptureApi().messages([]), isEmpty);
    expect(calls, hasLength(1));
  });
}
