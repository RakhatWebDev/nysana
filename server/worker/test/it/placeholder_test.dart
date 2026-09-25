// Заглушка: делает `dart test test/it` (CI, задача с Supabase) успешным до
// того, как более поздняя задача добавит сюда настоящие интеграционные
// тесты воркера против локальной БД.
import 'package:test/test.dart';

void main() {
  test('test/it is wired into CI', () {
    expect(true, isTrue);
  });
}
