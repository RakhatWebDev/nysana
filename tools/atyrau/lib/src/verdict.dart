/// The verdicts of a compared item (core spec §7.6 and its addition in the
/// subproject 5 spec §4.1), shared by `compare` and `known_corrections.yaml`.
library;

import 'protocols.dart' show noValue;

/// How a source without such an item is printed (and pinned).
const noItem = '(none)';

/// The §7.6 table (and what a missing source means).
enum Verdict {
  agree('agree', 'core = Firestore = protocol'),
  coreBug('core_bug', 'core bug (core ≠ Firestore = protocol)'),
  protocolEdit(
    'protocol_edit',
    'protocol edited by hand or transcription error (core = Firestore ≠ '
        'protocol)',
  ),
  firestoreError(
    'firestore_error',
    'error in the old data (core = protocol ≠ Firestore)',
  ),
  manual(
    'manual',
    'manual review (all three differ, or core ≠ Firestore without a protocol '
        'row)',
  ),
  coverage(
    'coverage',
    'protocol coverage: no protocol row for it, or a protocol row that '
        'matches nothing imported',
  ),
  unreconciled(
    'unreconciled',
    'the two protocol copies disagree (unreconciled.csv): check the PDF and '
        'reconcile again; cannot be described',
  );

  const Verdict(this.code, this.meaning);

  final String code;
  final String meaning;
}

/// The §7.6 table. `null` = the source has no such item (no protocol row);
/// [noValue] (`-`) = the source has the item without a value.
Verdict classify(String? core, String? firestore, String? protocol) {
  if (protocol == null) {
    return core == firestore ? Verdict.agree : Verdict.manual;
  }
  final cf = core == firestore;
  final fp = firestore == protocol;
  final cp = core == protocol;
  if (cf && fp) return Verdict.agree;
  if (fp) return Verdict.coreBug;
  if (cf) return Verdict.protocolEdit;
  if (cp) return Verdict.firestoreError;
  return Verdict.manual;
}

/// The verdict of item [id] with the values as printed ([noItem] for a
/// source without the item): coverage and unreconciled items by their id,
/// every other item by the §7.6 table.
Verdict verdictOf(String id, String core, String firestore, String protocol) {
  if (id.startsWith('unreconciled/')) return Verdict.unreconciled;
  if (id.endsWith('/row') || id.endsWith('/unmatched')) return Verdict.coverage;
  String? v(String s) => s == noItem ? null : s;
  return classify(v(core), v(firestore), v(protocol));
}
