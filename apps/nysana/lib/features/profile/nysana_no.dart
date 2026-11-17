/// An optional `KZ-` prefix (any case) and 1–12 ASCII digits.
final _nysanaNo = RegExp(r'^(?:[Kk][Zz]-)?([0-9]{1,12})$');

/// The Nysana ID number in a `/p/:no` address, or null when [raw] is not
/// one.
///
/// Accepts the canonical form (`KZ-10001`, `KZ-0042`) and its variants: a
/// bare number (`10001`), a lower-case prefix (`kz-10001`), extra leading
/// zeros and surrounding spaces. The number is at least 1. The canonical
/// text of a number is `formatNysanaNo` from `nysana_id`.
int? parseNysanaNo(String raw) {
  final match = _nysanaNo.firstMatch(raw.trim());
  if (match == null) return null;
  final number = int.parse(match.group(1)!);
  return number >= 1 ? number : null;
}
