import '../schema/field_spec.dart';
import 'match_params.dart';
import 'param_error.dart';
import 'protest_window.dart';

const UnionSpec bracketSizeSpec = UnionSpec('kind', {
  'fixed': ObjectSpec(required: {'size': IntSpec(min: 2, max: 1024)}),
  'rule': ObjectSpec(
    required: {
      'rule': ListSpec(
        ObjectSpec(
          required: {'size': IntSpec(min: 2, max: 1024)},
          optional: {
            'lt': IntSpec(min: 1, max: 100000),
            'lte': IntSpec(min: 1, max: 100000),
          },
        ),
        minItems: 1,
        maxItems: 10,
      ),
    },
  ),
});

const ObjectSpec bracketSpec = ObjectSpec(
  required: {
    'bracket_size': bracketSizeSpec,
    'third_place': BoolSpec(),
    'byes': EnumSpec(['top_seeds']),
    'dsq_effect': EnumSpec(['forfeit_remaining', 'annul_all']),
    // match.sets присутствует в схеме, но не включён в v1 (§11).
    'match': UnionSpec('format', {
      'match.cumulative@1': ObjectSpec(
        required: {'params': matchCumulativeSpec},
      ),
      'match.sets@1': ObjectSpec(required: {'params': ObjectSpec()}),
    }),
  },
  optional: {'protest_window': protestWindowSpec},
);

sealed class BracketSize {
  const BracketSize();

  /// Размер сетки для [participants] участников квалификации (§4.2).
  int resolve(int participants);
}

final class FixedBracketSize extends BracketSize {
  final int size;
  const FixedBracketSize(this.size);

  @override
  int resolve(int participants) => size;
}

final class SizeRule {
  final int size;
  final int? lt;
  final int? lte;
  const SizeRule({required this.size, this.lt, this.lte});

  bool matches(int n) =>
      (lt != null && n < lt!) ||
      (lte != null && n <= lte!) ||
      (lt == null && lte == null);
}

final class RuleBracketSize extends BracketSize {
  final List<SizeRule> rules;
  const RuleBracketSize(this.rules);

  @override
  int resolve(int participants) =>
      rules.firstWhere((r) => r.matches(participants)).size;
}

final class BracketParams {
  final BracketSize size;
  final bool thirdPlace;
  final DsqEffect dsqEffect;
  final MatchCumulativeParams match;
  final ProtestWindow? protestWindow;

  const BracketParams({
    required this.size,
    required this.thirdPlace,
    required this.dsqEffect,
    required this.match,
    this.protestWindow,
  });

  static bool _isPowerOfTwo(int n) => n >= 2 && (n & (n - 1)) == 0;

  static BracketParams parse(
    Map<String, Object?> j,
    String path,
    List<ParamError> out,
  ) {
    final sj = j['bracket_size'] as Map<String, Object?>;
    final BracketSize size;
    if (sj['kind'] == 'fixed') {
      final s = sj['size'] as int;
      if (!_isPowerOfTwo(s)) {
        out.add(
          ParamError(
            '$path.bracket_size.size',
            'semantic',
            'size must be a power of two',
          ),
        );
      }
      size = FixedBracketSize(s);
    } else {
      final rules = [
        for (final r in (sj['rule'] as List).cast<Map<String, Object?>>())
          SizeRule(
            size: r['size'] as int,
            lt: r['lt'] as int?,
            lte: r['lte'] as int?,
          ),
      ];
      final last = rules.last;
      if (last.lt != null || last.lte != null) {
        out.add(
          ParamError(
            '$path.bracket_size.rule',
            'semantic',
            'last rule must be a catch-all',
          ),
        );
      }
      for (var i = 0; i < rules.length; i++) {
        final r = rules[i];
        if (!_isPowerOfTwo(r.size)) {
          out.add(
            ParamError(
              '$path.bracket_size.rule[$i].size',
              'semantic',
              'size must be a power of two',
            ),
          );
        }
        if (i < rules.length - 1 && (r.lt == null) == (r.lte == null)) {
          out.add(
            ParamError(
              '$path.bracket_size.rule[$i]',
              'semantic',
              'exactly one of lt/lte',
            ),
          );
        }
      }
      // Правила проверяются по порядку: исключающая граница каждого
      // следующего (lte n ≡ lt n+1) должна быть больше предыдущей, иначе
      // правило никогда не сработает.
      int? previousBound;
      for (var i = 0; i < rules.length - 1; i++) {
        final r = rules[i];
        final bound = r.lt ?? (r.lte == null ? null : r.lte! + 1);
        if (bound == null) continue;
        if (previousBound != null && bound <= previousBound) {
          out.add(
            ParamError(
              '$path.bracket_size.rule[$i]',
              'semantic',
              'thresholds must increase: this rule is never reached',
            ),
          );
        }
        previousBound = bound;
      }
      size = RuleBracketSize(rules);
    }
    final mj = j['match'] as Map<String, Object?>;
    final pw = j['protest_window'] as Map<String, Object?>?;
    final MatchCumulativeParams match;
    if (mj['format'] == 'match.sets@1') {
      out.add(
        ParamError(
          '$path.match.format',
          'not_enabled_in_v1',
          'match.sets is after v1',
        ),
      );
      match = const MatchCumulativeParams(
        rounds: 1,
        arrowsPerRound: 1,
        arrowValues: [0],
        input: 'per_arrow',
        entryMode: 'single',
        shootoff: [],
      );
    } else {
      match = MatchCumulativeParams.parse(
        mj['params'] as Map<String, Object?>,
        '$path.match.params',
        out,
      );
    }
    return BracketParams(
      size: size,
      thirdPlace: j['third_place'] as bool,
      dsqEffect: DsqEffect.parse(j['dsq_effect'] as String),
      match: match,
      protestWindow: pw == null ? null : ProtestWindow.fromJson(pw),
    );
  }
}

/// Что делает дисквалификация с результатами заявки (`dsq_effect`, §4.3):
/// `forfeit_remaining` — сохраняет сыгранное, оставшиеся матчи — поражения;
/// `annul_all` — аннулирует все результаты.
enum DsqEffect {
  forfeitRemaining('forfeit_remaining'),
  annulAll('annul_all');

  const DsqEffect(this.json);

  /// Значение в параметрах дисциплины.
  final String json;

  /// По значению из параметров; неизвестное — [ArgumentError] (раньше
  /// любая строка, кроме `forfeit_remaining`, молча считалась `annul_all`).
  static DsqEffect parse(String s) => values.firstWhere(
    (v) => v.json == s,
    orElse: () => throw ArgumentError.value(s, 'dsq_effect'),
  );
}
