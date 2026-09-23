/// Устойчивая сортировка слиянием. `List.sort` в Dart не гарантирует
/// устойчивость, и порядок равных элементов на VM и JS может различаться
/// (спецификация §4.5). Возвращает новый список, вход не меняет.
List<T> stableSorted<T>(Iterable<T> items, int Function(T a, T b) compare) {
  final list = List<T>.of(items);
  if (list.length < 2) return list;
  final buffer = List<T>.of(list);
  _mergeSort(list, buffer, 0, list.length, compare);
  return list;
}

void _mergeSort<T>(
  List<T> a,
  List<T> buf,
  int lo,
  int hi,
  int Function(T, T) cmp,
) {
  if (hi - lo < 2) return;
  final mid = (lo + hi) >> 1;
  _mergeSort(a, buf, lo, mid, cmp);
  _mergeSort(a, buf, mid, hi, cmp);
  var i = lo, j = mid, k = lo;
  while (i < mid && j < hi) {
    // Строго "<": при равенстве берём из левой половины — это и есть устойчивость.
    if (cmp(a[j], a[i]) < 0) {
      buf[k++] = a[j++];
    } else {
      buf[k++] = a[i++];
    }
  }
  while (i < mid) {
    buf[k++] = a[i++];
  }
  while (j < hi) {
    buf[k++] = a[j++];
  }
  for (var x = lo; x < hi; x++) {
    a[x] = buf[x];
  }
}

/// Лексикографическое сравнение списков целых по возрастанию.
int compareIntLists(List<int> a, List<int> b) {
  final n = a.length < b.length ? a.length : b.length;
  for (var i = 0; i < n; i++) {
    final c = a[i].compareTo(b[i]);
    if (c != 0) return c;
  }
  return a.length.compareTo(b.length);
}
