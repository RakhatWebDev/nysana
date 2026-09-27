import 'package:nysana_worker/src/app.dart';
import 'package:test/test.dart';

void main() {
  test('a wake during a pass is not lost, even if a previous wait ended on '
      'its timer', () async {
    final w = Waker();
    // Предыдущее ожидание кончилось по таймеру: его waiter так и висит.
    w.next().ignore();
    w.reset();
    // Проход идёт; приходит уведомление.
    w.wake();
    await Future<void>.delayed(Duration.zero);

    var woke = false;
    w.next().then((_) => woke = true).ignore();
    await Future<void>.delayed(Duration.zero);
    expect(woke, isTrue);
  });

  test('reset before a pass drops wakes the pass will cover', () async {
    final w = Waker()..wake();
    w.reset();

    var woke = false;
    w.next().then((_) => woke = true).ignore();
    await Future<void>.delayed(Duration.zero);
    expect(woke, isFalse);

    w.wake();
    await Future<void>.delayed(Duration.zero);
    expect(woke, isTrue);
  });
}
