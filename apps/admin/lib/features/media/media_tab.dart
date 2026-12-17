import 'dart:convert';

import 'package:archive/archive.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../data/media_repository.dart';
import '../../data/operator_repository.dart';
import '../../l10n/generated/admin_localizations.dart';
import '../../shared/config.dart';
import '../../shared/files/file_access.dart';
import '../../shared/texts.dart';

/// Where public pages live when the build has no `NYSANA_PUBLIC_URL`.
const _defaultPublicUrl = 'https://nysana-live.pages.dev';

/// Languages of the ready video titles.
const videoLanguages = ['kk', 'ru'];

/// «Медиа» of one tournament: the moments with their times for the
/// mobilographer, as a list to copy or a CSV, and a ready YouTube title and
/// description for every listed match (step 1); the scoreboard plates of
/// the matches for the edit and the OBS link (step 2).
class MediaTab extends ConsumerStatefulWidget {
  const MediaTab({super.key, required this.tournamentId});

  final String tournamentId;

  @override
  ConsumerState<MediaTab> createState() => _MediaTabState();
}

class _MediaTabState extends ConsumerState<MediaTab> {
  /// The day shown; null — every day.
  DateTime? _day;
  bool _perfect = false;

  /// Plates of every match, not only from the semifinals on.
  bool _allMatches = false;

  /// Language of the plates.
  String _plateLang = videoLanguages.first;

  /// The match whose plates are being drawn.
  String? _drawing;

  void _reload() => ref.invalidate(mediaDataProvider(widget.tournamentId));

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    return switch (ref.watch(mediaDataProvider(widget.tournamentId))) {
      AsyncData(value: OpOk(:final value)) => _content(context, value),
      AsyncData(value: OpFailed(:final error)) => ErrorBanner(
        message: l10n.opError(error),
        onRetry: _reload,
      ),
      AsyncError() => ErrorBanner(onRetry: _reload),
      _ => const Center(child: CircularProgressIndicator()),
    };
  }

  Widget _content(BuildContext context, MediaData media) {
    final l10n = AdminLocalizations.of(context);
    final data = media.data;
    if (data == null) {
      return EmptyState(
        icon: Icons.lock_outline,
        title: l10n.mediaPrivate,
        actionLabel: l10n.mediaReload,
        onAction: _reload,
      );
    }
    final lang = Localizations.localeOf(context).languageCode;
    final c = lookupNysanaCompetitionsLocalizations(Locale(lang));
    final all = buildMediaMoments(data, media.feed);
    final days = <DateTime>{
      for (final m in all)
        if (m.at case final at?) DateTime(at.year, at.month, at.day),
    }.toList()..sort();
    final day = days.contains(_day) ? _day : null;
    final shown = [
      for (final m in all)
        if ((_perfect || m.kind != MomentKind.perfectRound) &&
            (day == null ||
                (m.at != null &&
                    DateTime(m.at!.year, m.at!.month, m.at!.day) == day)))
          m,
    ];

    return ListView(
      children: [
        Text(l10n.mediaIntro),
        const SizedBox(height: NysanaSpacing.sm),
        Wrap(
          spacing: NysanaSpacing.sm,
          runSpacing: NysanaSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (days.length > 1) ...[
              ChoiceChip(
                label: Text(l10n.mediaAllDays),
                selected: day == null,
                onSelected: (_) => setState(() => _day = null),
              ),
              for (final d in days)
                ChoiceChip(
                  label: Text(l10n.date(d)),
                  selected: day == d,
                  onSelected: (_) => setState(() => _day = d),
                ),
            ],
            FilterChip(
              key: const Key('media-perfect'),
              label: Text(l10n.mediaPerfectRounds),
              selected: _perfect,
              onSelected: (v) => setState(() => _perfect = v),
            ),
          ],
        ),
        const SizedBox(height: NysanaSpacing.sm),
        Wrap(
          spacing: NysanaSpacing.sm,
          runSpacing: NysanaSpacing.xs,
          children: [
            FilledButton.icon(
              key: const Key('media-copy'),
              onPressed: shown.isEmpty
                  ? null
                  : () => _copy(context, momentsText(c, data, shown, lang)),
              icon: const Icon(Icons.copy),
              label: Text(l10n.mediaCopyList),
            ),
            OutlinedButton.icon(
              key: const Key('media-csv'),
              onPressed: shown.isEmpty
                  ? null
                  : () => ref
                        .read(fileAccessProvider)
                        .save(
                          'moments-${data.tournament.slug}.csv',
                          // BOM: Excel opens UTF-8 CSV with Cyrillic.
                          utf8.encode(
                            '\uFEFF${momentsCsv(c, data, shown, lang)}\n',
                          ),
                          mimeType: 'text/csv',
                        ),
              icon: const Icon(Icons.download),
              label: Text(l10n.mediaCsv),
            ),
            IconButton(
              tooltip: l10n.mediaReload,
              onPressed: _reload,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        const SizedBox(height: NysanaSpacing.md),
        if (shown.isEmpty)
          EmptyState(icon: Icons.movie_outlined, title: l10n.mediaNoMoments)
        else
          for (final m in shown) _tile(context, c, data, media.feed, m, lang),
        const SizedBox(height: NysanaSpacing.lg),
        ..._plates(context, data, media.feed.slug, lang),
      ],
    );
  }

  /// «Табло для монтажа и OBS»: from the semifinals on (the show matches),
  /// or every match.
  List<Widget> _plates(
    BuildContext context,
    TournamentData data,
    String slug,
    String lang,
  ) {
    final l10n = AdminLocalizations.of(context);
    final c = lookupNysanaCompetitionsLocalizations(Locale(lang));
    final roundsOf = <String, int>{};
    for (final m in data.matches) {
      if (m.kind == BracketKind.main && m.round > (roundsOf[m.stageId] ?? 0)) {
        roundsOf[m.stageId] = m.round;
      }
    }
    final stageComp = {for (final s in data.stages) s.id: s.competitionId};
    final programs = [for (final p in data.programs) p.competitionId];
    final matches =
        [
          for (final m in data.matches)
            if (m.entry1 != null &&
                m.entry2 != null &&
                m.status != MatchStatus.voided &&
                (_allMatches ||
                    m.kind == BracketKind.third ||
                    m.round >= (roundsOf[m.stageId] ?? 0) - 1))
              m,
        ]..sort((a, b) {
          final pa = programs.indexOf(stageComp[a.stageId] ?? '');
          final pb = programs.indexOf(stageComp[b.stageId] ?? '');
          if (pa != pb) return pa.compareTo(pb);
          if (a.round != b.round) return b.round.compareTo(a.round);
          if (a.kind != b.kind) return a.kind == BracketKind.main ? -1 : 1;
          return a.position.compareTo(b.position);
        });
    return [
      Text(l10n.mediaPlates, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: NysanaSpacing.xs),
      Text(l10n.mediaPlatesIntro),
      const SizedBox(height: NysanaSpacing.sm),
      Wrap(
        spacing: NysanaSpacing.sm,
        runSpacing: NysanaSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final l in videoLanguages)
            ChoiceChip(
              key: Key('plate-lang-$l'),
              label: Text(l10n.mediaLanguage(l)),
              selected: _plateLang == l,
              onSelected: (_) => setState(() => _plateLang = l),
            ),
          FilterChip(
            key: const Key('plate-all'),
            label: Text(l10n.mediaPlatesAll),
            selected: _allMatches,
            onSelected: (v) => setState(() => _allMatches = v),
          ),
        ],
      ),
      const SizedBox(height: NysanaSpacing.sm),
      if (matches.isEmpty)
        Text(l10n.mediaPlatesNone)
      else
        for (final m in matches) _plateTile(context, c, data, slug, m, lang),
    ];
  }

  Widget _plateTile(
    BuildContext context,
    NysanaCompetitionsLocalizations c,
    TournamentData data,
    String slug,
    BracketMatch m,
    String lang,
  ) {
    final l10n = AdminLocalizations.of(context);
    final stage = data.stages.where((s) => s.id == m.stageId).firstOrNull;
    final program = data.programs
        .where((p) => p.competitionId == stage?.competitionId)
        .firstOrNull;
    final rounds = data.matches
        .where((x) => x.stageId == m.stageId && x.kind == BracketKind.main)
        .fold<int>(m.round, (r, x) => x.round > r ? x.round : r);
    final where = [
      if (program != null) program.label(lang),
      roundText(c, roundLabel(kind: m.kind, round: m.round, rounds: rounds)),
    ].join(' · ');
    final score = roundsShot(m) == 0
        ? ''
        : ' · ${m.total1 ?? 0}:${m.total2 ?? 0}';
    final drawing = _drawing == m.id;
    return ListTile(
      key: ValueKey('plate-${m.id}'),
      title: Text(where),
      subtitle: Text('${pairText(c, data, m, lang)}$score'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (drawing)
            const Padding(
              padding: EdgeInsets.all(NysanaSpacing.sm),
              child: SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            IconButton(
              key: Key('plate-zip-${m.id}'),
              tooltip: l10n.mediaPlatesDownload,
              icon: const Icon(Icons.download),
              onPressed: roundsShot(m) == 0 || _drawing != null
                  ? null
                  : () => _downloadPlates(data, slug, m),
            ),
          IconButton(
            key: Key('plate-obs-${m.id}'),
            tooltip: l10n.mediaPlatesObs,
            icon: const Icon(Icons.cast),
            onPressed: () => _copy(
              context,
              '${_publicBase()}/o/$slug/${m.id}?lang=$_plateLang',
            ),
          ),
        ],
      ),
    );
  }

  /// One plate after each round shot, as a ZIP of transparent PNGs.
  Future<void> _downloadPlates(
    TournamentData data,
    String slug,
    BracketMatch m,
  ) async {
    final lang = _plateLang;
    final c = lookupNysanaCompetitionsLocalizations(Locale(lang));
    final files = ref.read(fileAccessProvider);
    setState(() => _drawing = m.id);
    try {
      final archive = Archive();
      for (var r = 1; r <= roundsShot(m); r++) {
        final png = await renderScoreboardImage(
          scoreboardPlateFor(c, data, m, r, lang),
        );
        archive.addFile(ArchiveFile('round-$r.png', png.length, png));
      }
      final zip = ZipEncoder().encode(archive)!;
      files.save(
        'scoreboard-$slug-${m.id}-$lang.zip',
        Uint8List.fromList(zip),
        mimeType: 'application/zip',
      );
    } finally {
      if (mounted) setState(() => _drawing = null);
    }
  }

  String _publicBase() {
    final configured = ref.read(appConfigProvider).publicUrl;
    final base = configured.isEmpty ? _defaultPublicUrl : configured;
    return base.endsWith('/') ? base.substring(0, base.length - 1) : base;
  }

  Widget _tile(
    BuildContext context,
    NysanaCompetitionsLocalizations c,
    TournamentData data,
    MediaFeed feed,
    MediaMoment m,
    String lang,
  ) {
    final l10n = AdminLocalizations.of(context);
    final match = m.match;
    final where = [
      m.program.label(lang),
      if (m.label case final label?) roundText(c, label),
    ].join(' · ');
    final who = switch (match) {
      final match? when m.kind != MomentKind.perfectRound => pairText(
        c,
        data,
        match,
        lang,
      ),
      _ when m.kind == MomentKind.record => entryText(
        c,
        data.entries[m.entryId],
        lang,
      ),
      _ => null,
    };
    final what = momentWhatText(c, data, m, lang);
    return ListTile(
      key: ValueKey('moment-${m.kind.name}-${match?.id ?? m.entryId}-${m.a}'),
      leading: SizedBox(
        width: 96,
        child: Text(
          momentTimeText(c, m),
          style: Theme.of(context).textTheme.titleSmall,
        ),
      ),
      title: Text(where),
      subtitle: Text(who == null ? what : '$who: $what'),
      trailing: match == null || m.kind == MomentKind.perfectRound
          ? null
          : IconButton(
              tooltip: l10n.mediaVideoTitle,
              icon: const Icon(Icons.smart_display_outlined),
              onPressed: () => _showVideoText(context, data, feed.slug, match),
            ),
    );
  }

  Future<void> _showVideoText(
    BuildContext context,
    TournamentData data,
    String slug,
    BracketMatch match,
  ) {
    final l10n = AdminLocalizations.of(context);
    final base = _publicBase();
    final texts = {
      for (final lang in videoLanguages)
        lang: videoTextFor(
          lookupNysanaCompetitionsLocalizations(Locale(lang)),
          data,
          match,
          lang,
          tournamentUrl: '$base/t/$slug',
          matchUrl: '$base/match/$slug/${match.id}',
        ),
    };
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.mediaVideoTitle),
        content: SizedBox(
          width: 640,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final MapEntry(key: lang, value: v) in texts.entries) ...[
                  Text(
                    l10n.mediaLanguage(lang),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: NysanaSpacing.xs),
                  if (v == null)
                    Text(l10n.mediaNameHidden)
                  else ...[
                    SelectableText(
                      v.title,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: NysanaSpacing.xs),
                    SelectableText(v.description),
                    const SizedBox(height: NysanaSpacing.xs),
                    Wrap(
                      spacing: NysanaSpacing.sm,
                      children: [
                        OutlinedButton(
                          key: Key('video-title-$lang'),
                          onPressed: () => _copy(context, v.title),
                          child: Text(l10n.mediaCopyTitle),
                        ),
                        OutlinedButton(
                          key: Key('video-description-$lang'),
                          onPressed: () => _copy(context, v.description),
                          child: Text(l10n.mediaCopyDescription),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: NysanaSpacing.md),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.mediaClose),
          ),
        ],
      ),
    );
  }

  Future<void> _copy(BuildContext context, String text) async {
    final messenger = ScaffoldMessenger.of(context);
    final done = AdminLocalizations.of(context).mediaCopied;
    await Clipboard.setData(ClipboardData(text: text));
    messenger.showSnackBar(SnackBar(content: Text(done)));
  }
}
