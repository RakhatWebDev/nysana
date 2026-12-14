import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The drill cards of the library (T30): `assets/training/drills.json`.
/// Taken from open sources for now; a coach replaces the file later and the
/// screens stay as they are.
const drillsAsset = 'assets/training/drills.json';

/// «Голова» or «Техника».
enum DrillKind { mind, technique }

/// When a card helps.
enum DrillSituation {
  trailing,
  pressure,
  leading,
  targetPanic,
  beforeCompetition,
  everyTraining,
}

/// A phase of a breathing drill.
enum BreathPhase { inhale, hold, exhale }

/// One card of the library.
final class Drill {
  const Drill({
    required this.id,
    required this.kind,
    required this.situations,
    required this.minutes,
    required this.level,
    required this.title,
    required this.steps,
    required this.source,
    this.breathing,
    this.blockPurpose,
  });

  final String id;
  final DrillKind kind;
  final Set<DrillSituation> situations;
  final int minutes;

  /// 1 (easy) to 3.
  final int level;

  /// Texts by language (`kk`, `ru`, `en`).
  final Map<String, String> title;
  final Map<String, List<String>> steps;

  /// A URL, or `apps-review` (the project's review of training apps).
  final String source;

  /// The breathing pattern of a breathing drill; otherwise null (a timer on
  /// [minutes]).
  final List<({BreathPhase phase, int seconds})>? breathing;

  /// The purpose of the block «В тренировку» adds (`technique`); null — the
  /// card adds none.
  final String? blockPurpose;

  String titleIn(String lang) => title[lang] ?? title['ru']!;
  List<String> stepsIn(String lang) => steps[lang] ?? steps['ru']!;
}

/// The cards of [json]; a broken file or card throws a [FormatException]
/// that names the card.
List<Drill> parseDrills(String json) {
  final Object? root;
  try {
    root = jsonDecode(json);
  } on FormatException catch (e) {
    throw FormatException('drills: ${e.message}');
  }
  final list = root is Map ? root['drills'] : null;
  if (list is! List) throw const FormatException('drills: no list');
  return [for (final c in list) _drill(c)];
}

Drill _drill(Object? c) {
  final id = c is Map ? c['id'] : null;
  Never bad(String what) => throw FormatException('drill $id: $what');
  if (c is! Map || id is! String || id.isEmpty) bad('no id');
  T get<T>(String key) {
    final v = c[key];
    return v is T ? v : bad(key);
  }

  final kind = switch (c['kind']) {
    'mind' => DrillKind.mind,
    'technique' => DrillKind.technique,
    _ => bad('kind'),
  };
  final situations = {
    for (final s in get<List<Object?>>('situations'))
      DrillSituation.values.firstWhere(
        (x) => x.name == s,
        orElse: () => bad('situation $s'),
      ),
  };
  final title = <String, String>{
    for (final e in get<Map<Object?, Object?>>('title').entries)
      if (e.key is String &&
          e.value is String &&
          (e.value! as String).isNotEmpty)
        e.key! as String: e.value! as String,
  };
  final steps = <String, List<String>>{
    for (final e in get<Map<Object?, Object?>>('steps').entries)
      if (e.key is String && e.value is List && (e.value! as List).isNotEmpty)
        e.key! as String: [
          for (final s in e.value! as List)
            s is String && s.isNotEmpty ? s : bad('step'),
        ],
  };
  for (final lang in ['kk', 'ru']) {
    if (!title.containsKey(lang)) bad('title $lang');
    if (!steps.containsKey(lang)) bad('steps $lang');
  }
  final level = get<int>('level');
  if (level < 1 || level > 3) bad('level');
  final source = get<String>('source');
  if (source.isEmpty) bad('source');
  final b = c['breathing'];
  final breathing = b == null
      ? null
      : [
          for (final p in b is List ? b : bad('breathing'))
            (
              phase: switch (p is Map ? p['phase'] : null) {
                'in' => BreathPhase.inhale,
                'hold' => BreathPhase.hold,
                'out' => BreathPhase.exhale,
                _ => bad('breathing phase'),
              },
              seconds: switch (p is Map ? p['seconds'] : null) {
                final int s when s > 0 => s,
                _ => bad('breathing seconds'),
              },
            ),
        ];
  final purpose = c['block_purpose'];
  return Drill(
    id: id,
    kind: kind,
    situations: situations,
    minutes: get<int>('minutes'),
    level: level,
    title: title,
    steps: steps,
    source: source,
    breathing: breathing,
    blockPurpose: purpose is String ? purpose : null,
  );
}

/// The library, read once from the assets.
final drillsProvider = FutureProvider<List<Drill>>(
  // Structured data: once parsed, the cards come back synchronously.
  (ref) => rootBundle.loadStructuredData(
    drillsAsset,
    (raw) async => parseDrills(raw),
  ),
  name: 'drillsProvider',
);
