import '../../l10n/generated/nysana_competitions_localizations.dart';
import '../data/models.dart';
import '../view/media_moments.dart';
import '../view/program_view.dart';
import 'labels.dart';

/// «14:32» of [t].
String clockText(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// «28.01.2027» of [t].
String dateText(DateTime t) =>
    '${t.day.toString().padLeft(2, '0')}.${t.month.toString().padLeft(2, '0')}.${t.year}';

/// When a moment happened: «около 14:32», «14:10–14:32» for a final, or
/// «время неизвестно».
String momentTimeText(NysanaCompetitionsLocalizations l10n, MediaMoment m) {
  final at = m.at;
  if (at == null) return l10n.competitionsMediaNoTime;
  final until = m.until;
  if (until != null && clockText(until) != clockText(at)) {
    return '${clockText(at)}–${clockText(until)}';
  }
  return l10n.competitionsMediaAbout(clockText(at));
}

/// The pair of a match: «Сапаров Арман — Ахметов Нурлан».
String pairText(
  NysanaCompetitionsLocalizations l10n,
  TournamentData data,
  BracketMatch m,
  String languageCode,
) =>
    '${entryText(l10n, data.entries[m.entry1], languageCode)} — '
    '${entryText(l10n, data.entries[m.entry2], languageCode)}';

/// What happened, after the pair.
String momentWhatText(
  NysanaCompetitionsLocalizations l10n,
  TournamentData data,
  MediaMoment m,
  String languageCode,
) {
  final a = m.a ?? 0;
  final b = m.b ?? 0;
  return switch (m.kind) {
    MomentKind.finalMatch ||
    MomentKind.bronzeMatch => _resultText(l10n, m.match!),
    MomentKind.shootoff => l10n.competitionsMediaShootoff(a, b),
    MomentKind.comeback => l10n.competitionsMediaComeback(a, b),
    MomentKind.oneArrow => l10n.competitionsMediaOneArrow(a, b),
    MomentKind.upset => l10n.competitionsMediaUpset(a, b),
    MomentKind.record =>
      m.equalled
          ? l10n.competitionsMediaRecordEqualled(a)
          : l10n.competitionsMediaRecord(a),
    MomentKind.perfectRound => l10n.competitionsMediaPerfectRound(
      entryText(l10n, data.entries[m.entryId], languageCode),
      a,
    ),
  };
}

String _resultText(NysanaCompetitionsLocalizations l10n, BracketMatch m) {
  if (m.status != MatchStatus.decided) return l10n.competitionsMediaLive;
  final score = '${m.total1 ?? 0}:${m.total2 ?? 0}';
  final how = m.method == MatchMethod.shootoff
      ? ', ${l10n.competitionsMethodShootoff}'
      : '';
  return '$score$how';
}

/// One line of the list: «около 14:32 · Пута · Мужчины · 1/4 финала ·
/// Сапаров Арман — Ахметов Нурлан: перестрелка после 12:12».
String momentLine(
  NysanaCompetitionsLocalizations l10n,
  TournamentData data,
  MediaMoment m,
  String languageCode,
) {
  final where = [
    m.program.label(languageCode),
    if (m.label case final label?) roundText(l10n, label),
  ].join(' · ');
  final who = switch (m.match) {
    final match? when m.kind != MomentKind.perfectRound => pairText(
      l10n,
      data,
      match,
      languageCode,
    ),
    _ when m.kind == MomentKind.record => entryText(
      l10n,
      data.entries[m.entryId],
      languageCode,
    ),
    _ => null,
  };
  final what = momentWhatText(l10n, data, m, languageCode);
  return [
    momentTimeText(l10n, m),
    where,
    who == null ? what : '$who: $what',
  ].join(' · ');
}

/// The list as text for a messenger: title, the note on times, one line
/// per moment.
String momentsText(
  NysanaCompetitionsLocalizations l10n,
  TournamentData data,
  List<MediaMoment> moments,
  String languageCode,
) => [
  l10n.competitionsMediaListTitle(data.tournament.name.resolve(languageCode)),
  l10n.competitionsMediaTimeNote,
  '',
  for (final m in moments) momentLine(l10n, data, m, languageCode),
].join('\n');

/// The list as CSV (comma-separated, quoted): time, until, programme,
/// round, pair or archer, what.
String momentsCsv(
  NysanaCompetitionsLocalizations l10n,
  TournamentData data,
  List<MediaMoment> moments,
  String languageCode,
) {
  String q(String s) => '"${s.replaceAll('"', '""')}"';
  final rows = [
    for (final m in moments)
      [
        m.at == null ? '' : '${dateText(m.at!)} ${clockText(m.at!)}',
        m.until == null ? '' : clockText(m.until!),
        m.program.label(languageCode),
        if (m.label case final label?) roundText(l10n, label) else '',
        switch (m.match) {
          final match? => pairText(l10n, data, match, languageCode),
          null => entryText(l10n, data.entries[m.entryId], languageCode),
        },
        momentWhatText(l10n, data, m, languageCode),
      ].map(q).join(','),
  ];
  return rows.join('\n');
}

/// A ready title and description for a video of one match.
final class VideoText {
  const VideoText(this.title, this.description);
  final String title;
  final String description;
}

/// The event: the tournament's name with its year when the name has none.
String eventText(TournamentData data, String languageCode) {
  final name = data.tournament.name.resolve(languageCode);
  final year = '${data.tournament.startsOn.year}';
  return name.contains(year) ? name : '$name $year';
}

/// Title and description of a video of [match] in [l10n]'s language;
/// null when a name in it is hidden (it may not go into a public title).
/// [tournamentUrl] and [matchUrl] go into the description.
VideoText? videoTextFor(
  NysanaCompetitionsLocalizations l10n,
  TournamentData data,
  BracketMatch match,
  String languageCode, {
  required String tournamentUrl,
  required String matchUrl,
}) {
  final e1 = data.entries[match.entry1];
  final e2 = data.entries[match.entry2];
  final n1 = e1?.display.name(languageCode);
  final n2 = e2?.display.name(languageCode);
  if (n1 == null || n2 == null) return null;
  final stage = data.stages.where((s) => s.id == match.stageId).firstOrNull;
  final program = data.programs
      .where((p) => p.competitionId == stage?.competitionId)
      .firstOrNull;
  if (program == null) return null;
  final rounds = data.matches
      .where((m) => m.stageId == match.stageId && m.kind == BracketKind.main)
      .fold<int>(match.round, (r, m) => m.round > r ? m.round : r);
  final label = roundLabel(
    kind: match.kind,
    round: match.round,
    rounds: rounds,
  );
  final round = roundText(l10n, label);
  final programText = program.label(languageCode);
  final event = eventText(data, languageCode);

  final title = label is FinalRound || label is BronzeMatch
      ? '$round · $programText · $event'
      : l10n.competitionsVideoMatchTitle(n1, n2, round, programText, event);

  final t = data.tournament;
  final lines = <String>[
    '$programText · $round',
    [
      event,
      if ((t.venue ?? '').isNotEmpty) t.venue!,
      dateText(t.startsOn),
    ].join(', '),
    '',
    '$n1 — $n2',
  ];
  if (match.status == MatchStatus.decided) {
    final how = match.method == MatchMethod.shootoff
        ? ', ${l10n.competitionsMethodShootoff}'
        : '';
    lines.add(
      l10n.competitionsVideoScore(
        '${match.total1 ?? 0}:${match.total2 ?? 0}$how',
      ),
    );
    final pairs = [
      for (var i = 0; i < match.rounds1.length && i < match.rounds2.length; i++)
        if (match.rounds1[i] != null && match.rounds2[i] != null)
          '${match.rounds1[i]}:${match.rounds2[i]}',
    ];
    if (pairs.isNotEmpty) {
      lines.add(l10n.competitionsVideoRounds(pairs.join(', ')));
    }
    final winner = data.entries[match.winnerEntry]?.display.name(languageCode);
    if (winner != null) lines.add(l10n.competitionsVideoWinner(winner));
  }
  if (label is FinalRound) {
    final podium =
        data.finalPlaces
            .where((p) => p.competitionId == program.competitionId)
            .where((p) => p.place <= 3)
            .toList()
          ..sort((a, b) => a.place.compareTo(b.place));
    if (podium.isNotEmpty) {
      lines
        ..add('')
        ..add(l10n.competitionsVideoPodium);
      for (final p in podium) {
        lines.add(
          '${p.place}. ${entryText(l10n, data.entries[p.entryId], languageCode)}',
        );
      }
    }
  }
  lines
    ..add('')
    ..add(l10n.competitionsVideoResults(tournamentUrl))
    ..add(l10n.competitionsVideoMatchLink(matchUrl))
    ..add('')
    ..add(l10n.competitionsVideoFooter);
  return VideoText(title, lines.join('\n'));
}
