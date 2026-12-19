import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/settings_frame.dart';

void main() {
  test('notices during a load become one more load, after the gap', () async {
    var loads = 0;
    final gates = <Completer<void>>[];
    final c = CoalescedLoad(() {
      loads++;
      final g = Completer<void>();
      gates.add(g);
      return g.future;
    }, gap: Duration.zero);

    final first = c();
    expect(loads, 1);
    expect(c.running, isTrue);
    final waits = [c(), c(), c()];
    expect(loads, 1, reason: 'one load at a time');

    var firstDone = false;
    var waitsDone = false;
    unawaited(first.then((_) => firstDone = true));
    unawaited(Future.wait(waits).then((_) => waitsDone = true));
    gates[0].complete();
    await pumpEventQueue();
    expect(firstDone, isTrue);
    expect(loads, 2, reason: 'the three notices: one more load');
    expect(waitsDone, isFalse, reason: 'they wait for the load that covers them');

    // A notice during the follow-up queues another.
    final late = c();
    gates[1].complete();
    await pumpEventQueue();
    expect(waitsDone, isTrue);
    expect(loads, 3);
    gates[2].complete();
    await late;
    expect(c.running, isFalse);
  });

  test('closed: no more loads, and waiters are let go', () async {
    var loads = 0;
    final gate = Completer<void>();
    final c = CoalescedLoad(() {
      loads++;
      return gate.future;
    }, gap: Duration.zero);
    unawaited(c());
    final waiting = c();
    c.close();
    gate.complete();
    await waiting;
    expect(loads, 1);
    await c();
    expect(loads, 1);
  });
}
