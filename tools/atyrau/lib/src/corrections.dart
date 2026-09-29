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
///     items:                               # compare item ids, exactly
///       - qualification/Jamby/Mens/7C/place
/// ```
///
/// Every field is required and non-empty; an item belongs to one correction
/// only. A correction removes a discrepancy from the undescribed ones only
/// for the items it names — nothing is matched by pattern, so a new
/// discrepancy is never described by accident. The report prints the
/// correction id and category, never the free text (it may name people).
library;

import 'package:yaml/yaml.dart';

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

  /// Compare item ids (see `compare.dart`).
  final List<String> items;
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
          for (final i in c.items) i: c,
      };

  static final empty = KnownCorrections(const []);

  final List<KnownCorrection> corrections;

  /// Item id → the correction that describes it.
  final Map<String, KnownCorrection> byItem;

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
      final itemIds = <String>[];
      for (final i in items) {
        if (i is! String || i.trim().isEmpty) {
          throw CorrectionsFormatException(
            '$where ($id): every item is a compare item id (text)',
          );
        }
        final item = i.trim();
        final before = owner[item];
        if (before != null) {
          throw CorrectionsFormatException(
            '$where ($id): item "$item" is already described by "$before"',
          );
        }
        owner[item] = id;
        itemIds.add(item);
      }
      out.add(
        KnownCorrection(
          id: id,
          category: category,
          what: text('what'),
          why: text('why'),
          approvedBy: text('approved_by'),
          items: List.unmodifiable(itemIds),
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
      b.writeln('      - ${_quote(i)}');
    }
  }
  return b.toString();
}
