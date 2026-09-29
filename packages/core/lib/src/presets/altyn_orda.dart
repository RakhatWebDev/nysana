/// Черновики системных пресетов ALTYN ORDA (§4.7). НЕ зафиксированы:
/// @1 фиксируется после precheck (§7.2) и закрытия вопросов §10.
final class PresetDraft {
  final String key;
  final Map<String, String> name;
  final Map<String, Object?> params;
  final bool frozen;
  final List<String> openQuestions;

  /// Черновик неизменяем целиком: [params], [name] и [openQuestions]
  /// копируются в неизменяемые коллекции, чтобы общий глобальный список не
  /// правили на месте.
  PresetDraft({
    required this.key,
    required Map<String, String> name,
    required Map<String, Object?> params,
    required List<String> openQuestions,
    this.frozen = false,
  }) : name = Map.unmodifiable(name),
       params = _deepFrozen(params)! as Map<String, Object?>,
       openQuestions = List.unmodifiable(openQuestions);
}

Object? _deepFrozen(Object? v) => switch (v) {
  final Map<String, Object?> m => Map<String, Object?>.unmodifiable({
    for (final e in m.entries) e.key: _deepFrozen(e.value),
  }),
  final List<Object?> l => List<Object?>.unmodifiable([
    for (final x in l) _deepFrozen(x),
  ]),
  _ => v,
};

const List<int> _binary = [0, 1];

Map<String, Object?> _discipline({
  required int ends,
  required int arrows,
  required String input,
  required int endTimeS,
  required List<Object?> shootoff,
}) => {
  'stages': [
    {
      'format': 'qualification.ends@1',
      'params': {
        'ends': ends,
        'arrows_per_end': arrows,
        'arrow_values': _binary,
        'input': input,
        'entry_mode': 'single',
        // Без countback и без порядка по фамилии: оставшиеся равенства,
        // влияющие на посев/отбор, разрешает только tie.resolved.
        'tiebreak': [
          {'kind': 'total'},
          {'kind': 'shootoff'},
        ],
        'end_time_s': endTimeS,
      },
      'advance': {'count_from': 'bracket_size', 'boundary_tie': 'resolve'},
    },
    {
      'format': 'bracket.single_elimination@1',
      'params': {
        'bracket_size': {'kind': 'fixed', 'size': 32},
        'third_place': true,
        'byes': 'top_seeds',
        'dsq_effect': 'annul_all',
        'protest_window': {'duration_s': 1800, 'anchor': 'match_completed'},
        'match': {
          'format': 'match.cumulative@1',
          'params': {
            'rounds': 3,
            'arrows_per_round': arrows,
            'arrow_values': _binary,
            'input': input,
            'entry_mode': 'single',
            'end_time_s': endTimeS,
            'shootoff': shootoff,
          },
        },
      },
    },
  ],
};

const List<String> _common = ['10.1', '10.3', '10.4', '10.5a', 'input_mode'];

final List<PresetDraft> altynOrdaPresetDrafts = List.unmodifiable([
  PresetDraft(
    key: 'puta',
    name: const {'kk': 'Пута', 'ru': 'Пута', 'en': 'Puta'},
    params: _discipline(
      ends: 7,
      arrows: 9,
      input: 'per_arrow',
      endTimeS: 180,
      shootoff: [
        {'kind': 'arrows', 'arrows': 9, 'arrow_values': _binary},
        {'kind': 'arrows', 'arrows': 1, 'arrow_values': _binary},
        {'kind': 'closest_to_center', 'measure': 'mm'},
      ],
    ),
    openQuestions: _common,
  ),
  PresetDraft(
    key: 'qalqan',
    name: const {'kk': 'Қалқан', 'ru': 'Калкан', 'en': 'Qalqan'},
    params: _discipline(
      ends: 7,
      arrows: 9,
      input: 'end_total',
      endTimeS: 180,
      shootoff: [
        {'kind': 'arrows', 'arrows': 9, 'arrow_values': _binary},
        {'kind': 'arrows', 'arrows': 1, 'arrow_values': _binary},
        {'kind': 'closest_to_center', 'measure': 'judged'},
      ],
    ),
    openQuestions: _common,
  ),
  PresetDraft(
    key: 'jamby',
    name: const {'kk': 'Жамбы', 'ru': 'Жамбы', 'en': 'Jamby'},
    params: _discipline(
      ends: 5,
      arrows: 5,
      input: 'per_arrow',
      endTimeS: 100,
      // Фаза 2 — по мишени Орта Азия (зоны 5–1, промах 0). Что после неё
      // при новом равенстве — открытый вопрос 10.2: фазы кончаются, ядро
      // ставит shootoff_exhausted и ждёт shootoff.judged.
      shootoff: [
        {'kind': 'arrows', 'arrows': 5, 'arrow_values': _binary},
        {
          'kind': 'arrows',
          'arrows': 1,
          'arrow_values': [0, 1, 2, 3, 4, 5],
        },
      ],
    ),
    openQuestions: [..._common, '10.2'],
  ),
]);
