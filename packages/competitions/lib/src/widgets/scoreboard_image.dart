import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_competitions_localizations.dart';
import '../data/models.dart';
import '../view/program_view.dart';
import 'labels.dart';

/// One archer's row of the scoreboard plate.
@immutable
final class PlateSide {
  const PlateSide({
    required this.name,
    required this.team,
    required this.seed,
    required this.rounds,
    required this.total,
    required this.winner,
  });

  final String name;
  final String team;
  final int? seed;
  final List<int?> rounds;
  final int? total;
  final bool winner;
}

/// What the scoreboard plate of a match shows — the same plate as the
/// public page `/o/<slug>/<match>` (apps/nysana/edge/overlay.mjs), for the
/// next-day edit: a picture after each round.
@immutable
final class ScoreboardPlate {
  const ScoreboardPlate({
    required this.header,
    required this.side1,
    required this.side2,
    this.footer,
  });

  /// «Пута · Мужчины · Финал».
  final String header;
  final PlateSide side1;
  final PlateSide side2;

  /// «Победа в перестрелке» on the last plate of a shoot-off.
  final String? footer;
}

/// Rounds shot in [m] (the longer side).
int roundsShot(BracketMatch m) =>
    m.rounds1.length > m.rounds2.length ? m.rounds1.length : m.rounds2.length;

/// The plate of [match] as it stood after round [upTo] (1-based; the
/// match's own state when [upTo] is the last round shot). Totals of
/// `match.cumulative` are the sums of the rounds.
ScoreboardPlate scoreboardPlateFor(
  NysanaCompetitionsLocalizations l10n,
  TournamentData data,
  BracketMatch match,
  int upTo,
  String languageCode,
) {
  final played = roundsShot(match);
  final shown = upTo.clamp(0, played);
  final complete = shown >= played;
  final decided = complete && match.status == MatchStatus.decided;
  final stage = data.stages.where((s) => s.id == match.stageId).firstOrNull;
  final program = data.programs
      .where((p) => p.competitionId == stage?.competitionId)
      .firstOrNull;
  final stageIds = {
    for (final s in data.stages)
      if (s.competitionId == stage?.competitionId) s.id,
  };
  final seeds = <String, int>{
    for (final s in data.standings)
      if (stageIds.contains(s.stageId) && s.seed != null) s.entryId: s.seed!,
  };
  final rounds = data.matches
      .where((m) => m.stageId == match.stageId && m.kind == BracketKind.main)
      .fold<int>(match.round, (r, m) => m.round > r ? m.round : r);
  final round = roundText(
    l10n,
    roundLabel(kind: match.kind, round: match.round, rounds: rounds),
  );

  PlateSide side(String? id, List<int?> all, int? total) {
    final shot = all.take(shown).toList();
    final sum = shot.fold<int>(0, (a, v) => a + (v ?? 0));
    final entry = id == null ? null : data.entries[id];
    return PlateSide(
      name: entryText(l10n, entry, languageCode),
      team: entry?.delegationName.resolve(languageCode) ?? '',
      seed: id == null ? null : seeds[id],
      rounds: shot,
      total: shown == 0 ? null : (complete ? total ?? sum : sum),
      winner: decided && id != null && match.winnerEntry == id,
    );
  }

  return ScoreboardPlate(
    header: [
      if (program != null) program.label(languageCode),
      round,
    ].join(' · '),
    side1: side(match.entry1, match.rounds1, match.total1),
    side2: side(match.entry2, match.rounds2, match.total2),
    footer: decided && match.method == MatchMethod.shootoff
        ? l10n.competitionsScoreboardShootoff
        : null,
  );
}

const _font =
    'packages/${NysanaTypeScale.package}/${NysanaTypeScale.fontFamily}';

/// Size of the picture: a Full HD video frame.
const scoreboardImageSize = Size(1920, 1080);

/// Draws [p] as a 1920×1080 PNG with a transparent background and the plate
/// in the lower left, ready to lay over a video in an editor.
Future<Uint8List> renderScoreboardImage(ScoreboardPlate p) async {
  const w = 1920.0, h = 1080.0;
  const left = 96.0, bottom = 72.0;
  const headH = 44.0, rowH = 92.0, seedW = 44.0, whoW = 560.0;
  const cellW = 68.0, totalW = 112.0, padL = 24.0;
  const ink = Color(0xEB0C0E12);
  const dim = Color(0x99FFFFFF);
  const white = Color(0xFFFFFFFF);
  const dark = Color(0xFF111111);
  final n = p.side1.rounds.length > p.side2.rounds.length
      ? p.side1.rounds.length
      : p.side2.rounds.length;
  final plateW = padL + seedW + whoW + n * cellW + totalW;
  final footH = p.footer == null ? 0.0 : 48.0;
  final top = h - bottom - footH - 2 * rowH;

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, w, h));

  ui.Paragraph para(
    String s, {
    required double size,
    Color color = white,
    FontWeight weight = FontWeight.w700,
    double width = 2000,
    TextAlign align = TextAlign.left,
  }) {
    final b =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(
              fontFamily: _font,
              fontSize: size,
              fontWeight: weight,
              maxLines: 1,
              ellipsis: '…',
              textAlign: align,
              height: 1.15,
            ),
          )
          ..pushStyle(
            ui.TextStyle(
              color: color,
              fontFeatures: const [ui.FontFeature.tabularFigures()],
            ),
          )
          ..addText(s);
    return b.build()..layout(ui.ParagraphConstraints(width: width));
  }

  void centered(String s, Rect r, double size, Color color) {
    final t = para(
      s,
      size: size,
      color: color,
      weight: FontWeight.w800,
      width: r.width,
      align: TextAlign.center,
    );
    canvas.drawParagraph(t, Offset(r.left, r.center.dy - t.height / 2));
  }

  // Header tab.
  final head = para(p.header, size: 24, color: dark, weight: FontWeight.w800);
  final headW = head.longestLine + 40;
  canvas.drawRRect(
    RRect.fromRectAndCorners(
      Rect.fromLTWH(left, top - headH, headW, headH),
      topLeft: const Radius.circular(10),
      topRight: const Radius.circular(10),
    ),
    Paint()..color = NysanaBrand.gold,
  );
  canvas.drawParagraph(
    head,
    Offset(left + 20, top - headH + (headH - head.height) / 2),
  );

  // Rows.
  final body = Rect.fromLTWH(left, top, plateW, 2 * rowH);
  final rr = RRect.fromRectAndCorners(
    body,
    topRight: const Radius.circular(12),
    bottomLeft: const Radius.circular(12),
    bottomRight: const Radius.circular(12),
  );
  canvas
    ..save()
    ..clipRRect(rr)
    ..drawRect(body, Paint()..color = ink);
  for (var i = 0; i < 2; i++) {
    final s = i == 0 ? p.side1 : p.side2;
    final o = i == 0 ? p.side2 : p.side1;
    final y = top + i * rowH;
    if (i == 1) {
      canvas.drawRect(
        Rect.fromLTWH(left, y, plateW, 1),
        Paint()..color = const Color(0x14FFFFFF),
      );
    }
    var x = left + padL;
    if (s.seed != null) {
      final t = para('${s.seed}', size: 22, color: dim);
      canvas.drawParagraph(t, Offset(x, y + (rowH - t.height) / 2));
    }
    x += seedW;
    final name = para(
      s.winner ? '${s.name} ✓' : s.name,
      size: 36,
      weight: FontWeight.w800,
      width: whoW - 24,
    );
    final team = s.team.isEmpty
        ? null
        : para(
            s.team,
            size: 20,
            color: dim,
            weight: FontWeight.w400,
            width: whoW - 24,
          );
    final blockH = name.height + (team == null ? 0 : team.height + 2);
    final ny = y + (rowH - blockH) / 2;
    canvas.drawParagraph(name, Offset(x, ny));
    if (team != null) {
      canvas.drawParagraph(team, Offset(x, ny + name.height + 2));
    }
    x += whoW;
    for (var r = 0; r < n; r++) {
      final v = r < s.rounds.length ? s.rounds[r] : null;
      final ov = r < o.rounds.length ? o.rounds[r] : null;
      final won = v != null && ov != null && v > ov;
      centered(
        v == null ? '–' : '$v',
        Rect.fromLTWH(x, y, cellW, rowH),
        30,
        won ? white : const Color(0xCCFFFFFF),
      );
      x += cellW;
    }
    final totalRect = Rect.fromLTWH(x, y, totalW, rowH);
    canvas.drawRect(
      totalRect,
      Paint()..color = s.winner ? NysanaBrand.gold : const Color(0x1AFFFFFF),
    );
    if (s.total != null) {
      centered('${s.total}', totalRect, 48, s.winner ? dark : white);
    }
  }
  canvas.restore();

  // Footer.
  final footer = p.footer;
  if (footer != null) {
    final t = para(footer, size: 20, color: NysanaBrand.gold);
    final fr = RRect.fromRectAndRadius(
      Rect.fromLTWH(left, top + 2 * rowH + 8, t.longestLine + 32, 36),
      const Radius.circular(8),
    );
    canvas
      ..drawRRect(fr, Paint()..color = ink)
      ..drawParagraph(
        t,
        Offset(left + 16, fr.outerRect.center.dy - t.height / 2),
      );
  }

  final picture = recorder.endRecording();
  final image = await picture.toImage(w.toInt(), h.toInt());
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  picture.dispose();
  image.dispose();
  return bytes!.buffer.asUint8List();
}
