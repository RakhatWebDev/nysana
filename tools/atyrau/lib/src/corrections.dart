/// `known_corrections.yaml`: the discrepancies of `compare` that the owner
/// described and approved (core spec §7.6, subproject 5 spec §4).
///
/// ```yaml
/// corrections:
///   - id: countback-below-the-cut          # unique, [a-z0-9-]
///     category: legacy_rule                # see CorrectionCategory
///     what: Equal totals below the cut have distinct places in the old app.
///     why: The old app orders them by countback, then name; the regulation
///       shares the place.
///     approved_by: owner, 2026-10-01
///     items:                  # compare item ids with the approved values
///       - {id: qualification/Jamby/Mens/7C/place, core: '33', firestore: '34', protocol: '34'}
/// ```
///
/// Every field is required and non-empty; an item belongs to one correction
/// only. Each item pins the three values exactly as `compare` prints them
/// (`-` for "no value", `(none)` for "no such item"). A discrepancy is
/// described only when its id, its three values and so its verdict are the
/// approved ones — nothing is matched by pattern, and a changed value
/// (a retyped protocol cell, a different core result) makes the item
/// undescribed again. The category must fit the verdict of the pinned
/// values ([CorrectionCategory.verdicts]); a mismatch is an error of the
/// file. The report prints the correction id and category, never the free
/// text (it may name people).
library;

import 'package:yaml/yaml.dart';

import 'firestore/model.dart' show maskValue;
import 'verdict.dart';

/// Why a discrepancy is accepted.
enum CorrectionCategory {
  /// §7.6: the order of equal totals inside the top N is taken from the
  /// protocol.
  tieOrderProtocol('tie_order_protocol'),

  /// §7.6: the order at the qualification boundary is checked against
  /// Firestore only (the protocols have no per-arrow data; the Repeated
  /// Shooting column is empty).
  boundaryOrderFirestore('boundary_order_firestore'),

  /// §7.6: a rule of the old application that the regulation does not have
  /// (countback, order by name).
  legacyRule('legacy_rule'),

  /// §7.6 table, "ядро = Firestore ≠ протокол": the protocol was edited by
  /// hand, or the transcription is wrong; checked against the PDF.
  protocolEdit('protocol_edit'),

  /// An error of the old data the owner decided in precheck (`data_error`):
  /// the core and the protocol agree, Firestore does not.
  dataError('data_error');

  const CorrectionCategory(this.wire);

  final String wire;

  /// The verdicts this category may describe (subproject 5 spec §4.1):
  /// - `legacy_rule`: the core applies the regulation, the old app and its
  ///   protocol its own rule → core ≠ Firestore = protocol (`core_bug`), or
  ///   `manual`;
  /// - `tie_order_protocol`: the core took the protocol's order, Firestore
  ///   has its own → core = protocol ≠ Firestore (`firestore_error`), or
  ///   `manual`;
  /// - `boundary_order_firestore`: the core took Firestore's order, the
  ///   protocol shows none or another → core = Firestore ≠ protocol
  ///   (`protocol_edit`), or `manual`;
  /// - `protocol_edit`: the protocol differs from what was recorded →
  ///   `protocol_edit`, or `coverage` (a lost page, a row with nothing
  ///   behind it);
  /// - `data_error`: an old-data error → `firestore_error`, or `manual`
  ///   (e.g. the protocol differs as well).
  ///
  /// Nothing describes `unreconciled`.
  Set<Verdict> get verdicts => switch (this) {
    legacyRule => {Verdict.coreBug, Verdict.manual},
    tieOrderProtocol => {Verdict.firestoreError, Verdict.manual},
    boundaryOrderFirestore => {Verdict.protocolEdit, Verdict.manual},
    protocolEdit => {Verdict.protocolEdit, Verdict.coverage},
    dataError => {Verdict.firestoreError, Verdict.manual},
  };
}

/// The words `compare` prints for coverage items.
const _coverageWords = {
  'entry',
  'athlete',
  'row',
  'no row',
  'match',
  'no match',
  'no entry',
  'no imported athlete',
  'no programme',
  'copies disagree',
};

/// A value as `compare` prints it: a number, `-`, `(none)`, a target key
/// (`12A`), `bye` or a coverage word.
bool printableValue(String v) =>
    RegExp(r'^(-?[0-9]+|-|\(none\)|[0-9]+[A-Z]|bye)$').hasMatch(v) ||
    _coverageWords.contains(v);

/// [v] when [printableValue], else [maskValue].
String shownPinned(String v) => printableValue(v) ? v : maskValue(v);

/// One described item: its id and the approved values, as `compare` prints
/// them.
class PinnedItem {
  const PinnedItem(
    this.id, {
    required this.core,
    required this.firestore,
    required this.protocol,
  });

  final String id;
  final String core;
  final String firestore;
  final String protocol;

  Verdict get verdict => verdictOf(id, core, firestore, protocol);

  /// The approved values for a report or a message: each as it is when it
  /// looks like a value compare prints ([printableValue]), else masked —
  /// the file is the owner's free text.
  String get values =>
      'core ${shownPinned(core)}, Firestore ${shownPinned(firestore)}, '
      'protocol ${shownPinned(protocol)}';
}

/// One described discrepancy (or group of them).
class KnownCorrection {
  const KnownCorrection({
    required this.id,
    required this.category,
    required this.what,
    required this.why,
    required this.approvedBy,
    required this.items,
  });

  final String id;
  final CorrectionCategory category;
  final String what;
  final String why;
  final String approvedBy;

  /// The described items with their approved values.
  final List<PinnedItem> items;
}

/// A malformed `known_corrections.yaml`.
class CorrectionsFormatException implements Exception {
  const CorrectionsFormatException(this.message);

  final String message;

  @override
  String toString() => 'known_corrections.yaml: $message';
}

final _id = RegExp(r'^[a-z0-9][a-z0-9-]{0,63}$');

class KnownCorrections {
  KnownCorrections(this.corrections)
    : byItem = {
        for (final c in corrections)
          for (final i in c.items) i.id: (c, i),
      };

  static final empty = KnownCorrections(const []);

  final List<KnownCorrection> corrections;

  /// Item id → the correction that names it and its approved values.
  final Map<String, (KnownCorrection, PinnedItem)> byItem;

  static KnownCorrections parse(String text) {
    final Object? doc;
    try {
      doc = loadYaml(text);
    } on YamlException catch (e) {
      throw CorrectionsFormatException('invalid YAML: ${e.message}');
    }
    if (doc == null) return empty;
    if (doc is! YamlMap) {
      throw const CorrectionsFormatException('the file must be a map');
    }
    for (final k in doc.keys) {
      if (k != 'corrections') {
        throw CorrectionsFormatException(
          'unknown key "$k" (expected corrections)',
        );
      }
    }
    final list = doc['corrections'];
    if (list == null) return empty;
    if (list is! YamlList) {
      throw const CorrectionsFormatException('corrections must be a list');
    }
    final out = <KnownCorrection>[];
    final ids = <String>{};
    final owner = <String, String>{};
    for (var n = 0; n < list.length; n++) {
      final raw = list[n];
      final where = 'corrections[$n]';
      if (raw is! YamlMap) {
        throw CorrectionsFormatException('$where must be a map');
      }
      const fields = ['id', 'category', 'what', 'why', 'approved_by', 'items'];
      for (final k in raw.keys) {
        if (!fields.contains(k)) {
          throw CorrectionsFormatException(
            '$where: unknown key "$k" (expected ${fields.join(', ')})',
          );
        }
      }
      String text(String k) {
        final v = raw[k];
        if (v is! String || v.trim().isEmpty) {
          throw CorrectionsFormatException(
            '$where: "$k" is required (a non-empty text)',
          );
        }
        return v.trim();
      }

      final id = text('id');
      if (!_id.hasMatch(id)) {
        throw CorrectionsFormatException(
          '$where: id must match [a-z0-9][a-z0-9-]{0,63}',
        );
      }
      if (!ids.add(id)) {
        throw CorrectionsFormatException('$where: id "$id" is used twice');
      }
      final wire = text('category');
      final category = CorrectionCategory.values
          .where((c) => c.wire == wire)
          .firstOrNull;
      if (category == null) {
        throw CorrectionsFormatException(
          '$where ($id): category "$wire" is not one of '
          '${CorrectionCategory.values.map((c) => c.wire).join(', ')}',
        );
      }
      final items = raw['items'];
      if (items is! YamlList || items.isEmpty) {
        throw CorrectionsFormatException(
          '$where ($id): items must be a non-empty list of compare item ids',
        );
      }
      final pinned = <PinnedItem>[];
      for (final i in items) {
        const keys = ['id', 'core', 'firestore', 'protocol'];
        if (i is! YamlMap ||
            i.keys.length != keys.length ||
            !keys.every(i.containsKey)) {
          throw CorrectionsFormatException(
            '$where ($id): every item is a map {id, core, firestore, '
            'protocol} with the approved values as compare prints them',
          );
        }
        String value(String k) {
          final v = i[k];
          if (v == null || (v is! String && v is! num) || '$v'.trim().isEmpty) {
            throw CorrectionsFormatException(
              '$where ($id): item $k must be a value as compare prints it '
              '("-" for no value, "(none)" for no such item)',
            );
          }
          return '$v'.trim();
        }

        final item = PinnedItem(
          value('id'),
          core: value('core'),
          firestore: value('firestore'),
          protocol: value('protocol'),
        );
        final before = owner[item.id];
        if (before != null) {
          throw CorrectionsFormatException(
            '$where ($id): item "${item.id}" is already described by '
            '"$before"',
          );
        }
        final verdict = item.verdict;
        if (!category.verdicts.contains(verdict)) {
          throw CorrectionsFormatException(
            '$where ($id): category ${category.wire} does not fit verdict '
            '${verdict.code} of item "${item.id}" (${item.values}); it '
            'describes ${category.verdicts.map((v) => v.code).join(', ')}',
          );
        }
        owner[item.id] = id;
        pinned.add(item);
      }
      out.add(
        KnownCorrection(
          id: id,
          category: category,
          what: text('what'),
          why: text('why'),
          approvedBy: text('approved_by'),
          items: List.unmodifiable(pinned),
        ),
      );
    }
    return KnownCorrections(List.unmodifiable(out));
  }
}

String _quote(String s) =>
    '"${s.replaceAll(r'\', r'\\').replaceAll('"', r'\"').replaceAll('\n', r'\n')}"';

/// YAML text of [corrections] (the format [KnownCorrections.parse] reads).
String correctionsYaml(List<KnownCorrection> corrections) {
  final b = StringBuffer('corrections:\n');
  for (final c in corrections) {
    b
      ..writeln('  - id: ${c.id}')
      ..writeln('    category: ${c.category.wire}')
      ..writeln('    what: ${_quote(c.what)}')
      ..writeln('    why: ${_quote(c.why)}')
      ..writeln('    approved_by: ${_quote(c.approvedBy)}')
      ..writeln('    items:');
    for (final i in c.items) {
      b.writeln(
        '      - {id: ${_quote(i.id)}, core: ${_quote(i.core)}, '
        'firestore: ${_quote(i.firestore)}, protocol: ${_quote(i.protocol)}}',
      );
    }
  }
  return b.toString();
}
