/// Наибольшее целое, точно представимое и на VM, и в JS (2^53 - 1).
const int maxSafeInt = 9007199254740991;

/// Возвращает [v]; в отладке падает, если значение вышло за 2^53 (§4.5).
int checkedInt(int v) {
  assert(v <= maxSafeInt && v >= -maxSafeInt, 'integer $v exceeds 2^53');
  return v;
}
