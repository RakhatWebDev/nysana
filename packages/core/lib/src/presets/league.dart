import 'altyn_orda.dart';

/// Пресеты лиги (T23, спец. §5.2): один круговой этап, матч по подходам
/// (сетам), очки 3 / 1 / 0. Счёт подхода — число попаданий (как вводит
/// судья в старом приложении). Жамбы 5 подходов × 5 стрел, Қалқан 7 × 9.
Map<String, Object?> _league({required int ends, required int arrows}) => {
  'stages': [
    {
      'format': 'league.round_robin@1',
      'params': {
        'match': {
          'format': 'match.sets@1',
          'params': {
            'ends': ends,
            'arrows_per_end': arrows,
            'arrow_values': [0, 1],
            'input': 'end_total',
            'entry_mode': 'single',
          },
        },
        'points': {'win': 3, 'draw': 1, 'loss': 0},
      },
    },
  ],
};

final List<PresetDraft> leaguePresetDrafts = List.unmodifiable([
  PresetDraft(
    key: 'jamby_league',
    name: const {
      'kk': 'Жамбы — лига',
      'ru': 'Жамбы — лига',
      'en': 'Jamby — league',
    },
    params: _league(ends: 5, arrows: 5),
    openQuestions: const [],
  ),
  PresetDraft(
    key: 'qalqan_league',
    name: const {
      'kk': 'Қалқан — лига',
      'ru': 'Калкан — лига',
      'en': 'Qalqan — league',
    },
    params: _league(ends: 7, arrows: 9),
    openQuestions: const [],
  ),
]);

/// Пресет — лига (а не квалификация с сеткой).
bool isLeaguePreset(Map<String, Object?> params) => switch (params['stages']) {
  [{'format': 'league.round_robin@1'}, ...] => true,
  _ => false,
};
