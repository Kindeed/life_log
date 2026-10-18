import 'package:flutter_test/flutter_test.dart';
import 'package:life_log/core/state/latest_read_gate.dart';

void main() {
  test('waiters follow a superseding read without awaiting stale IO', () async {
    final gate = LatestReadGate();
    final first = gate.begin();
    var settled = false;
    final waiting = gate.settled.then((_) => settled = true);
    final second = gate.begin();
    await Future<void>.delayed(Duration.zero);
    expect(settled, isFalse);
    gate.finish(first);
    await Future<void>.delayed(Duration.zero);
    expect(settled, isFalse);
    gate.finish(second);
    await waiting;
    expect(settled, isTrue);
    expect(gate.isCurrent(first), isFalse);
  });

  test(
    'account invalidation releases waiters and rejects old completion',
    () async {
      final gate = LatestReadGate();
      final old = gate.begin();
      final waiting = gate.settled;
      gate.invalidate();
      await waiting;
      expect(gate.isCurrent(old), isFalse);
      final current = gate.begin();
      gate.finish(old);
      var settled = false;
      final currentWaiting = gate.settled.then((_) => settled = true);
      await Future<void>.delayed(Duration.zero);
      expect(settled, isFalse);
      gate.finish(current);
      await currentWaiting;
    },
  );

  test('dispose releases current wait and rejects the last request', () async {
    final gate = LatestReadGate();
    final request = gate.begin();
    final waiting = gate.settled;
    gate.dispose();
    await waiting;
    expect(gate.isCurrent(request), isFalse);
    expect(gate.isDisposed, isTrue);
  });
}
