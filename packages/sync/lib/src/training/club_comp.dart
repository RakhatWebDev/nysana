/// Клубное соревнование (третья волна, T33): таблица квалификации,
/// перестрелка на черте прохода, сетка 1/2 · 1/4 · 1/8, итоговые места.
/// Чистые функции без хранения: дневник (`ClubCompDiary`) собирает
/// из них вид соревнования.
library;

import 'dart:convert';

/// Размер сетки: сколько мест в первом круге.
enum BracketSize {
  semi(4),
  quarter(8),
  eighth(16);

  const BracketSize(this.slots);

  final int slots;

  /// Кругов в сетке (без матча за 3-е место).
  int get rounds => switch (this) {
    semi => 2,
    quarter => 3,
    eighth => 4,
  };

  static BracketSize? fromSlots(Object? n) {
    for (final b in values) {
      if (b.slots == n) return b;
    }
    return null;
  }
}

/// Сетка, которую приложение предлагает по числу участников
/// (решение Рахата: до 8 — 1/2, 9–16 — 1/4, от 17 — 1/8).
BracketSize suggestBracket(int entrants) => entrants <= 8
    ? BracketSize.semi
    : entrants <= 16
    ? BracketSize.quarter
    : BracketSize.eighth;

/// Подходов в матче сетки (как матч второй волны).
const compMatchEnds = 3;

enum CompErrorKind {
  /// На черте прохода равенство — нужна перестрелка.
  shootoffNeeded,

  /// В сетке уже есть подходы — квалификацию не поправить.
  bracketStarted,

  /// Не все матчи сетки сыграны.
  matchesOpen,

  /// Квалификация не дописана: сетку и перестрелку рано.
  qualOpen,
}

final class CompError implements Exception {
  const CompError.shootoffNeeded(this.group, this.places)
    : kind = CompErrorKind.shootoffNeeded;

  const CompError.bracketStarted()
    : kind = CompErrorKind.bracketStarted,
      group = const [],
      places = 0;

  const CompError.matchesOpen()
    : kind = CompErrorKind.matchesOpen,
      group = const [],
      places = 0;

  const CompError.qualOpen()
    : kind = CompErrorKind.qualOpen,
      group = const [],
      places = 0;

  final CompErrorKind kind;

  /// Кто перестреливается (для [CompErrorKind.shootoffNeeded]).
  final List<String> group;

  /// Сколько из них проходит.
  final int places;

  @override
  String toString() => 'CompError.${kind.name}($group, $places)';
}

/// Итог квалификации участника.
final class QualRow {
  const QualRow({required this.entryId, required this.total, this.centre = 0});

  final String entryId;
  final int total;

  /// Стрел в старшей зоне мишени (для мишеней «1 за попадание» — 0).
  final int centre;
}

/// Строка таблицы квалификации.
final class Standing {
  const Standing({
    required this.entryId,
    required this.place,
    required this.total,
    required this.centre,
    required this.tiedAtCut,
  });

  final String entryId;

  /// Место; равные делят его.
  final int place;
  final int total;
  final int centre;

  /// Строка из группы равных, которую режет черта прохода.
  final bool tiedAtCut;
}

/// Таблица: по сумме, потом по стрелам в центр; равные делят место.
List<Standing> standings(List<QualRow> rows, {required int cut}) {
  final sorted = [...rows]
    ..sort((x, y) {
      final t = y.total.compareTo(x.total);
      if (t != 0) return t;
      final c = y.centre.compareTo(x.centre);
      if (c != 0) return c;
      return x.entryId.compareTo(y.entryId);
    });
  final out = <Standing>[];
  var i = 0;
  while (i < sorted.length) {
    var j = i + 1;
    while (j < sorted.length &&
        sorted[j].total == sorted[i].total &&
        sorted[j].centre == sorted[i].centre) {
      j++;
    }
    final crosses = i < cut && j > cut;
    for (var k = i; k < j; k++) {
      out.add(
        Standing(
          entryId: sorted[k].entryId,
          place: i + 1,
          total: sorted[k].total,
          centre: sorted[k].centre,
          tiedAtCut: crosses,
        ),
      );
    }
    i = j;
  }
  return out;
}

/// Один круг перестрелки: по стреле каждому из ещё не решённых.
final class ShootoffRound {
  const ShootoffRound({required this.arrows, this.closest});

  /// Очки стрелы (для «1 за попадание» — 1 или 0).
  final Map<String, int> arrows;

  /// Кого ведущий отметил ближе к центру среди равных стрел.
  final String? closest;

  Map<String, Object?> toJson() => {
    'arrows': arrows,
    if (closest != null) 'closest': closest,
  };

  static ShootoffRound fromJson(Map<String, Object?> j) => ShootoffRound(
    arrows: {
      for (final e in ((j['arrows'] as Map?) ?? const {}).entries)
        e.key as String: (e.value as num).toInt(),
    },
    closest: j['closest'] as String?,
  );
}

/// Кто прошёл в сетку и кто остался в таблице.
final class CutResult {
  const CutResult({
    required this.seeds,
    required this.out,
    required this.outGroup,
  });

  /// Прошедшие в порядке посева (1-й посев первый).
  final List<String> seeds;

  /// Не прошедшие в порядке мест.
  final List<String> out;

  /// Номер группы равных среди [out]: одна группа — одно место.
  final Map<String, int> outGroup;
}

/// Черта прохода: [cut] мест. Равные на черте решаются кругами
/// [rounds]; пока не решены — [CompError.shootoffNeeded]. Равные выше
/// черты сеются жребием от [drawSeed].
CutResult resolveCut(
  List<Standing> s,
  int cut,
  List<ShootoffRound> rounds, {
  required String drawSeed,
}) {
  // Группы равных по месту, в порядке таблицы.
  final groups = <List<String>>[];
  int? lastPlace;
  for (final row in s) {
    if (row.place != lastPlace) groups.add([]);
    groups.last.add(row.entryId);
    lastPlace = row.place;
  }

  final seeds = <String>[];
  final outGroups = <List<String>>[];
  for (final g in groups) {
    final left = cut - seeds.length;
    if (left <= 0) {
      outGroups.add(g);
    } else if (g.length <= left) {
      seeds.addAll(drawOrder(g, drawSeed));
    } else {
      final (passed, dropped) = _shootoff(g, left, rounds, drawSeed);
      seeds.addAll(passed);
      outGroups.addAll(dropped);
    }
  }
  final out = <String>[];
  final outGroup = <String, int>{};
  for (var i = 0; i < outGroups.length; i++) {
    for (final id in outGroups[i]) {
      out.add(id);
      outGroup[id] = i;
    }
  }
  return CutResult(seeds: seeds, out: out, outGroup: outGroup);
}

/// Перестрелка группы [group] на [places] мест: возвращает прошедших
/// по порядку и выбывших группами (раньше выбывшие — ниже).
(List<String>, List<List<String>>) _shootoff(
  List<String> group,
  int places,
  List<ShootoffRound> rounds,
  String drawSeed,
) {
  final passed = <String>[];
  final dropped = <List<String>>[];
  var open = [...group];
  var need = places;
  for (final round in rounds) {
    if (need <= 0 || open.length <= need) break;
    if (!open.every(round.arrows.containsKey)) break;
    // Подгруппы по очкам стрелы, «ближе к центру» выше равных.
    final tiers = <List<String>>[];
    final ordered = [...open]
      ..sort((a, b) {
        final d = round.arrows[b]!.compareTo(round.arrows[a]!);
        if (d != 0) return d;
        if (a == round.closest) return -1;
        if (b == round.closest) return 1;
        return 0;
      });
    String? key(String id) =>
        id == round.closest ? '${round.arrows[id]}c' : '${round.arrows[id]}';
    String? last;
    for (final id in ordered) {
      final k = key(id);
      if (k != last) tiers.add([]);
      tiers.last.add(id);
      last = k;
    }
    final next = <String>[];
    final roundDropped = <List<String>>[];
    for (final t in tiers) {
      // Пока выше идёт перестрелка за оставшиеся места, нижние стрелы
      // не проходят, даже если мест хватает: они выбыли в этом круге.
      if (need <= 0 || next.isNotEmpty) {
        roundDropped.add(t);
      } else if (t.length <= need) {
        passed.addAll(drawOrder(t, drawSeed));
        need -= t.length;
      } else {
        next.addAll(t);
      }
    }
    // Выбывшие в этом круге выше выбывших раньше.
    dropped.insertAll(0, roundDropped);
    open = next;
    if (open.isEmpty) break;
  }
  if (need > 0 && open.length > need) {
    throw CompError.shootoffNeeded(open, need);
  }
  if (need > 0) {
    passed.addAll(drawOrder(open, drawSeed));
    open = [];
  }
  return (passed, [if (open.isNotEmpty) open, ...dropped]);
}

/// Таблица после перестрелки: прошедшие над чертой (в порядке таблицы,
/// равные выше черты делят место), под чертой — выбывшие в порядке
/// перестрелки, места по группам [CutResult.outGroup]. Без этого
/// победитель перестрелки оставался под чертой, а проигравший — над ней.
List<Standing> tableAfterCut(List<Standing> table, CutResult cut) {
  final byId = {for (final s in table) s.entryId: s};
  final seeds = cut.seeds.toSet();
  final above = [
    for (final s in table)
      if (seeds.contains(s.entryId))
        Standing(
          entryId: s.entryId,
          place: s.place,
          total: s.total,
          centre: s.centre,
          tiedAtCut: s.tiedAtCut,
        ),
  ];
  final below = <Standing>[];
  int? group;
  var place = 0;
  for (var i = 0; i < cut.out.length; i++) {
    final id = cut.out[i];
    final s = byId[id];
    if (s == null) continue;
    final g = cut.outGroup[id];
    if (g != group) place = above.length + i + 1;
    group = g;
    below.add(
      Standing(
        entryId: id,
        place: place,
        total: s.total,
        centre: s.centre,
        tiedAtCut: s.tiedAtCut,
      ),
    );
  }
  return [...above, ...below];
}

/// Жребий: повторяемый порядок от [seed] (id соревнования), не зависит
/// от порядка входа.
List<String> drawOrder(List<String> tied, String seed) {
  int h(String id) {
    var x = 0x811c9dc5;
    for (final b in utf8.encode('$seed:$id')) {
      x ^= b;
      x = (x * 0x01000193) & 0xffffffff;
    }
    return x;
  }

  return [...tied]..sort((a, b) {
    final d = h(a).compareTo(h(b));
    return d != 0 ? d : a.compareTo(b);
  });
}

/// Классический порядок посевов в первом круге: для 8 —
/// `[1,8,4,5,2,7,3,6]` (пары соседние).
List<int> seedOrder(int slots) {
  var order = [1];
  while (order.length < slots) {
    final n = order.length * 2;
    order = [
      for (final x in order) ...[x, n + 1 - x],
    ];
  }
  return order;
}

/// Подходы матча сетки.
final class MatchResult {
  const MatchResult({
    this.endsA = const [],
    this.endsB = const [],
    this.shootoffWinner,
  });

  /// Сумма каждого подхода стороны A (по порядку).
  final List<int> endsA;
  final List<int> endsB;

  /// 'a' или 'b' — кто ближе к центру при ничьей.
  final String? shootoffWinner;

  bool get started => endsA.isNotEmpty || endsB.isNotEmpty;
}

/// Матч сетки. Круг 0 — первый; матч за 3-е место — последний круг,
/// `slot` 1.
final class BracketMatch {
  const BracketMatch({
    required this.round,
    required this.slot,
    this.a,
    this.b,
    this.aOpen = false,
    this.bOpen = false,
    this.bronze = false,
    this.result,
  });

  final int round;
  final int slot;

  /// Участник стороны; null — пропуск (или ещё не известен, если [aOpen]).
  final String? a;
  final String? b;

  /// Сторона ждёт исхода предыдущего матча.
  final bool aOpen;
  final bool bOpen;
  final bool bronze;
  final MatchResult? result;

  /// Матч без соперника: не стреляют.
  bool get isBye => !aOpen && !bOpen && (a == null || b == null);

  /// Оба соперника известны — можно стрелять.
  bool get ready => !aOpen && !bOpen && a != null && b != null;

  bool get started => result?.started ?? false;

  int get sumA => result?.endsA.fold<int>(0, (s, x) => s + x) ?? 0;
  int get sumB => result?.endsB.fold<int>(0, (s, x) => s + x) ?? 0;

  /// Победитель; null — матч не доигран (или пустой пропуск).
  String? get winner {
    if (aOpen || bOpen) return null;
    if (a == null) return b;
    if (b == null) return a;
    final r = result;
    if (r == null ||
        r.endsA.length < compMatchEnds ||
        r.endsB.length < compMatchEnds) {
      return null;
    }
    if (sumA != sumB) return sumA > sumB ? a : b;
    return switch (r.shootoffWinner) {
      'a' => a,
      'b' => b,
      _ => null,
    };
  }

  /// Проигравший сыгранного матча (у пропуска — null).
  String? get loser {
    final w = winner;
    if (w == null || !ready) return null;
    return w == a ? b : a;
  }

  /// Исход известен: сыгран или пропуск.
  bool get done => isBye || winner != null;
}

/// Сетка целиком по посевам [seeds] и сыгранным подходам [results]
/// (ключ — круг и место). Пустые места — пропуски.
List<BracketMatch> buildBracket(
  List<String> seeds,
  BracketSize size, {
  Map<(int, int), MatchResult> results = const {},
  bool bronze = true,
}) {
  final order = seedOrder(size.slots);
  String? seed(int n) => n <= seeds.length ? seeds[n - 1] : null;
  final all = <BracketMatch>[];
  var prev = <BracketMatch>[
    for (var s = 0; s < size.slots ~/ 2; s++)
      BracketMatch(
        round: 0,
        slot: s,
        a: seed(order[2 * s]),
        b: seed(order[2 * s + 1]),
        result: results[(0, s)],
      ),
  ];
  all.addAll(prev);
  for (var r = 1; r < size.rounds; r++) {
    final cur = <BracketMatch>[
      for (var s = 0; s < prev.length ~/ 2; s++)
        BracketMatch(
          round: r,
          slot: s,
          a: prev[2 * s].winner,
          b: prev[2 * s + 1].winner,
          aOpen: !prev[2 * s].done,
          bOpen: !prev[2 * s + 1].done,
          result: results[(r, s)],
        ),
    ];
    if (r == size.rounds - 1 && bronze) {
      final s0 = prev[0];
      final s1 = prev[1];
      cur.add(
        BracketMatch(
          round: r,
          slot: 1,
          a: s0.loser,
          b: s1.loser,
          aOpen: !s0.done,
          bOpen: !s1.done,
          bronze: true,
          result: results[(r, 1)],
        ),
      );
    }
    all.addAll(cur);
    prev = cur;
  }
  return all;
}

/// Итоговое место.
final class FinalPlace {
  const FinalPlace({required this.entryId, required this.place});

  final String entryId;
  final int place;
}

/// Места: 1–2 по финалу, 3–4 по матчу за 3-е (без него — два третьих),
/// дальше по кругу вылета, внутри круга — по посеву; потом не
/// прошедшие по таблице ([out], равные по [outGroup] делят место).
List<FinalPlace> places(
  List<BracketMatch> bracket, {
  required List<String> seeds,
  required List<String> out,
  Map<String, int> outGroup = const {},
}) {
  if (bracket.any((m) => !m.done)) throw const CompError.matchesOpen();
  final rounds = bracket.fold<int>(
    0,
    (n, m) => m.round + 1 > n ? m.round + 1 : n,
  );
  final seedNo = {for (var i = 0; i < seeds.length; i++) seeds[i]: i};
  int bySeed(String a, String b) =>
      (seedNo[a] ?? 1 << 20).compareTo(seedNo[b] ?? 1 << 20);
  final result = <FinalPlace>[];
  void add(Iterable<String?> ids, {bool shared = false}) {
    final list = ids.whereType<String>().toList()..sort(bySeed);
    final first = result.length + 1;
    for (var i = 0; i < list.length; i++) {
      result.add(
        FinalPlace(entryId: list[i], place: shared ? first : first + i),
      );
    }
  }

  final fin = bracket.firstWhere((m) => m.round == rounds - 1 && !m.bronze);
  add([fin.winner]);
  add([fin.loser]);
  final bronze = bracket.where((m) => m.bronze).firstOrNull;
  if (bronze != null) {
    add([bronze.winner]);
    add([bronze.loser]);
  } else if (rounds >= 2) {
    add([
      for (final m in bracket.where((m) => m.round == rounds - 2)) m.loser,
    ], shared: true);
  }
  for (var r = rounds - 3; r >= 0; r--) {
    add([for (final m in bracket.where((m) => m.round == r)) m.loser]);
  }
  final base = result.length;
  int? lastGroup;
  var groupPlace = base + 1;
  for (var i = 0; i < out.length; i++) {
    final g = outGroup[out[i]];
    if (g == null || g != lastGroup) groupPlace = base + i + 1;
    result.add(FinalPlace(entryId: out[i], place: groupPlace));
    lastGroup = g;
  }
  return result;
}

/// Вид финала после квалификации: сетка (1/2 · 1/4 · 1/8) или лесенка.
enum FinalFormat {
  bracket,
  ladder;

  static FinalFormat fromWire(Object? s) => s == 'ladder' ? ladder : bracket;
}

/// Сколько мест в лесенке.
const ladderMin = 3;
const ladderMax = 8;

/// Размер лесенки, который приложение предлагает: 8, а если участников
/// меньше — все.
int suggestLadder(int entrants) => entrants < ladderMax
    ? (entrants < ladderMin ? ladderMin : entrants)
    : ladderMax;

/// Лесенка («финал Ланкастера»): посев N стреляет с N−1, победитель — с
/// N−2 … последний матч — с посевом 1 (финал). Матч — ступень: `round` —
/// номер ступени (0 — посевы N−1 и N), `slot` 0; сторона `a` — посев,
/// который входит на этой ступени, `b` — поднимающийся снизу.
List<BracketMatch> buildLadder(
  List<String> seeds, {
  Map<(int, int), MatchResult> results = const {},
}) {
  final n = seeds.length;
  if (n < 2) return const [];
  final out = <BracketMatch>[
    BracketMatch(
      round: 0,
      slot: 0,
      a: seeds[n - 2],
      b: seeds[n - 1],
      result: results[(0, 0)],
    ),
  ];
  for (var i = 1; i <= n - 2; i++) {
    final prev = out.last;
    out.add(
      BracketMatch(
        round: i,
        slot: 0,
        a: seeds[n - 2 - i],
        b: prev.winner,
        bOpen: !prev.done,
        result: results[(i, 0)],
      ),
    );
  }
  return out;
}

/// Ступеней (матчей) в лесенке на [size] мест.
int ladderSteps(int size) => size < 2 ? 0 : size - 1;

/// Посев, который входит в лесенку на ступени [step] (для N мест).
int ladderSeedAt(int size, int step) => size - 1 - step;

/// Места лесенки: 1–2 по финалу; проигравший ступени, на которой вошёл
/// посев k, — место k+1; потом не прошедшие по таблице.
List<FinalPlace> ladderPlaces(
  List<BracketMatch> ladder, {
  required List<String> out,
  Map<String, int> outGroup = const {},
}) {
  if (ladder.isEmpty || ladder.any((m) => !m.done)) {
    throw const CompError.matchesOpen();
  }
  final result = <FinalPlace>[
    FinalPlace(entryId: ladder.last.winner!, place: 1),
  ];
  for (var i = ladder.length - 1; i >= 0; i--) {
    result.add(FinalPlace(entryId: ladder[i].loser!, place: result.length + 1));
  }
  final base = result.length;
  int? lastGroup;
  var groupPlace = base + 1;
  for (var i = 0; i < out.length; i++) {
    final g = outGroup[out[i]];
    if (g == null || g != lastGroup) groupPlace = base + i + 1;
    result.add(FinalPlace(entryId: out[i], place: groupPlace));
    lastGroup = g;
  }
  return result;
}

// ---- Жамбы на выбывание ----

/// Потолок дистанции выбывания (как `distance_m` в базе).
const knockoutMaxDistanceM = 150.0;

/// Кругов не больше (как `end_no` подхода в базе).
const knockoutMaxRounds = 60;

/// Один круг выбывания.
final class KnockoutRound {
  const KnockoutRound({
    required this.no,
    required this.distanceM,
    required this.shooters,
    required this.hit,
    required this.decided,
  });

  /// Номер круга (с 1).
  final int no;
  final double distanceM;

  /// Кто стреляет в этом круге (оставшиеся к его началу).
  final List<String> shooters;

  /// Кто попал (хотя бы одной стрелой).
  final Set<String> hit;

  /// Все стрелки записаны: круг решён.
  final bool decided;

  /// Промахнулись все: никто не выбыл, круг повторяется на этой дистанции.
  bool get allMissed => decided && hit.isEmpty;
}

/// Ход выбывания по записанным кругам.
final class KnockoutState {
  const KnockoutState({
    required this.rounds,
    required this.alive,
    required this.outRound,
    required this.reachedM,
  });

  /// Круги по порядку; последний — текущий, если он ещё не решён.
  final List<KnockoutRound> rounds;

  /// Кто ещё в игре.
  final List<String> alive;

  /// В каком круге выбыл участник.
  final Map<String, int> outRound;

  /// Последняя дистанция, где участник попал (не попал ни разу — нет).
  final Map<String, double> reachedM;

  /// Победитель: остался один.
  String? get winner => alive.length == 1 ? alive.single : null;

  /// Текущий (нерешённый) круг; `null` — игра окончена.
  KnockoutRound? get current =>
      winner != null || rounds.isEmpty || rounds.last.decided
      ? null
      : rounds.last;

  /// Решено ли хоть что-то (есть с чем завершать).
  bool get anyDecided => rounds.any((r) => r.decided);
}

/// Ход игры: [entries] — все участники, [hits] — попадания по (участник,
/// круг). Записи выбывших в поздних кругах не учитываются.
KnockoutState knockoutState(
  List<String> entries,
  Map<(String, int), int> hits, {
  required double startM,
  required double stepM,
}) {
  var alive = [...entries];
  final rounds = <KnockoutRound>[];
  final outRound = <String, int>{};
  final reached = <String, double>{};
  var steps = 0;
  for (var r = 1; r <= knockoutMaxRounds && alive.length > 1; r++) {
    final d = (startM + stepM * steps)
        .clamp(0, knockoutMaxDistanceM)
        .toDouble();
    final shot = [
      for (final id in alive)
        if (hits.containsKey((id, r))) id,
    ];
    final hit = {
      for (final id in shot)
        if (hits[(id, r)]! > 0) id,
    };
    final decided = shot.length == alive.length;
    rounds.add(
      KnockoutRound(
        no: r,
        distanceM: d,
        shooters: alive,
        hit: hit,
        decided: decided,
      ),
    );
    if (!decided) break;
    if (hit.isEmpty) continue; // все мимо: повтор на той же дистанции
    for (final id in hit) {
      reached[id] = d;
    }
    for (final id in alive) {
      if (!hit.contains(id)) outRound[id] = r;
    }
    alive = [
      for (final id in alive)
        if (hit.contains(id)) id,
    ];
    steps++;
  }
  // Последний решённый круг дал победителя — нового круга нет.
  return KnockoutState(
    rounds: rounds,
    alive: alive,
    outRound: outRound,
    reachedM: reached,
  );
}

/// Места: оставшиеся делят 1-е (один — победитель); дальше — кто выбыл
/// позже, тот выше; выбывшие в одном круге делят место.
List<FinalPlace> knockoutPlaces(KnockoutState s) {
  final out = <FinalPlace>[
    for (final id in s.alive) FinalPlace(entryId: id, place: 1),
  ];
  final byRound = <int, List<String>>{};
  for (final e in s.outRound.entries) {
    (byRound[e.value] ??= []).add(e.key);
  }
  for (final r in byRound.keys.toList()..sort((a, b) => b.compareTo(a))) {
    final place = out.length + 1;
    for (final id in byRound[r]!..sort()) {
      out.add(FinalPlace(entryId: id, place: place));
    }
  }
  return out;
}
