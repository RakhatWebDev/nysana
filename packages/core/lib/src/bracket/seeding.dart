/// Пары первого круга олимпийской сетки размера [size] (степень двойки).
/// Алгоритм «удвоения» даёт ровно таблицы старого приложения, включая
/// стороны (тест сверяет 4..64).
List<(int, int)> seedPairs(int size) {
  assert(size >= 2 && (size & (size - 1)) == 0, 'size must be a power of two');
  var pairs = <(int, int)>[(1, 2)];
  var m = 2;
  while (m < size) {
    m *= 2;
    pairs = [
      for (final (a, b) in pairs) ...[(a, m + 1 - a), (m + 1 - b, b)],
    ];
  }
  return pairs;
}
