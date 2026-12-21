import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import '../../shared/judge_work.dart';
import 'judge_desk.dart';
import 'judge_end_sheet.dart';
import 'judge_providers.dart';
import 'judge_text.dart';

/// `/judge/:assignment/:competition`: «Мои мишени». Before work: «Начать
/// работу» (device + lease). Then each target with its archers and their
/// ends; tapping an archer enters their next end.
class JudgeTargetsScreen extends ConsumerWidget {
  const JudgeTargetsScreen({
    super.key,
    required this.assignmentId,
    required this.competitionId,
  });

  final String assignmentId;
  final String competitionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final work = ref.watch(judgeWorkProvider);
    return switch (work) {
      AsyncData(:final value) => () {
        final a = value
            .where((a) => a.assignmentId == assignmentId)
            .firstOrNull;
        final p = a?.programs
            .where((p) => p.competitionId == competitionId)
            .firstOrNull;
        if (a == null || p == null) {
          return Scaffold(
            appBar: AppBar(title: Text(l10n.judgeTitle)),
            body: EmptyState(
              icon: Icons.search_off_outlined,
              title: l10n.judgeNotFound,
            ),
          );
        }
        return _Desk(assignment: a, program: p);
      }(),
      AsyncError() => Scaffold(
        appBar: AppBar(title: Text(l10n.judgeTitle)),
        body: ErrorBanner(onRetry: () => ref.invalidate(judgeWorkProvider)),
      ),
      _ => const Scaffold(body: Center(child: CircularProgressIndicator())),
    };
  }
}

class _Desk extends ConsumerStatefulWidget {
  const _Desk({required this.assignment, required this.program});

  final JudgeAssignment assignment;
  final JudgeProgram program;

  @override
  ConsumerState<_Desk> createState() => _DeskState();
}

class _DeskState extends ConsumerState<_Desk> {
  JudgeDesk? _desk;
  StreamSubscription<void>? _changes;
  bool? _working;
  bool _starting = false;
  String? _error;
  JudgeBoard _board = const JudgeBoard();

  @override
  void dispose() {
    unawaited(_changes?.cancel());
    super.dispose();
  }

  Future<void> _attach(JudgeDesk desk) async {
    if (identical(desk, _desk)) return;
    _desk = desk;
    await _changes?.cancel();
    _changes = desk.changes.listen((_) => unawaited(_reload()));
    final working = await desk.isWorking(widget.assignment.scope);
    if (!mounted) return;
    setState(() => _working = working);
    await _reload();
  }

  Future<void> _reload() async {
    final desk = _desk;
    final stage = widget.program.stageId;
    if (desk == null || stage == null || _working != true) return;
    final board = await desk.board(stage);
    if (mounted) setState(() => _board = board);
  }

  Future<void> _start() async {
    final desk = _desk;
    if (desk == null) return;
    setState(() {
      _starting = true;
      _error = null;
    });
    try {
      await desk.startWork(widget.assignment.scope);
      if (!mounted) return;
      setState(() => _working = true);
      await _reload();
    } on JudgeDeskError catch (e) {
      if (mounted) setState(() => _error = e.code);
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _enter(JudgeArcher archer, int end) async {
    final desk = _desk;
    final stage = widget.program.stageId;
    if (desk == null || stage == null) return;
    final value = await showJudgeEndSheet(
      context,
      program: widget.program,
      archer: archer,
      end: end,
    );
    if (value == null) return;
    try {
      await desk.enterEnd(
        stageId: stage,
        entryId: archer.entryId,
        end: end,
        total: value.total,
        arrows: value.arrows,
      );
    } on JudgeDeskError catch (e) {
      if (mounted) setState(() => _error = e.code);
    }
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final language = Localizations.localeOf(context).languageCode;
    final p = widget.program;
    final deskAsync = ref.watch(
      judgeDeskProvider(widget.assignment.tournamentId),
    );
    if (deskAsync case AsyncData(value: final desk?)) {
      unawaited(_attach(desk));
    }
    final hasDesk = deskAsync is AsyncData && deskAsync.value != null;
    final closed = _board.inputClosed;
    final canEnter = _working == true && p.started && closed == null;
    final targets = <int, List<JudgeArcher>>{};
    for (final a in p.archers) {
      (targets[a.targetNo] ??= []).add(a);
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.judgeMyTargets),
        actions: [
          if (_working == true)
            IconButton(
              tooltip: l10n.judgeSyncNow,
              icon: const Icon(Icons.sync),
              onPressed: () => unawaited(_desk?.syncNow()),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(judgeWorkProvider);
          await _desk?.syncNow();
        },
        child: ListView(
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          children: [
            NysanaHeroCard(
              padding: const EdgeInsets.all(NysanaSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.assignment.nameIn(language),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: NysanaBrand.heroInk,
                    ),
                  ),
                  const SizedBox(height: NysanaSpacing.xs),
                  Text(
                    '${p.titleIn(language)} · '
                    '${(p.bracket?.isLeague ?? false) ? l10n.judgeEndsFormat(p.bracket!.rounds, p.bracket!.arrowsPerRound) : l10n.judgeEndsFormat(p.ends, p.arrowsPerEnd)}',
                  ),
                  const SizedBox(height: NysanaSpacing.sm),
                  stageChip(l10n, p),
                ],
              ),
            ),
            const SizedBox(height: NysanaSpacing.md),
            if (_board.offline) ...[
              const OfflineBanner(),
              const SizedBox(height: NysanaSpacing.sm),
            ],
            if (_board.unsent > 0) ...[
              StatusChip(
                label: l10n.judgeUnsent(_board.unsent),
                kind: StatusKind.warning,
                icon: Icons.cloud_upload_outlined,
              ),
              const SizedBox(height: NysanaSpacing.sm),
            ],
            if (_error case final code?) ...[
              Text(
                judgeErrorText(l10n, code),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              const SizedBox(height: NysanaSpacing.sm),
            ],
            if (closed != null && _working == true) ...[
              Text(
                judgeErrorText(l10n, closed),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              const SizedBox(height: NysanaSpacing.sm),
            ],
            if (_working == false)
              NysanaCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(l10n.judgeStartHint),
                    const SizedBox(height: NysanaSpacing.md),
                    NysanaButton(
                      label: l10n.judgeStartWork,
                      icon: Icons.play_arrow,
                      loading: _starting,
                      onPressed: hasDesk ? _start : null,
                    ),
                  ],
                ),
              ),
            if (p.bracket case final b?)
              _BracketSection(
                bracket: b,
                open: _working == true
                    ? (m) => unawaited(
                        context.push(
                          '/judge/${widget.assignment.assignmentId}/'
                          '${p.competitionId}/match/${m.matchId}',
                        ),
                      )
                    : null,
              ),
            if (_working == true &&
                !p.started &&
                (p.bracket == null || widget.assignment.targets.isNotEmpty))
              Text(
                p.phase == JudgePhase.waiting
                    ? l10n.judgeStageNotStartedHint
                    : l10n.judgeStageClosedHint,
              ),
            const SizedBox(height: NysanaSpacing.md),
            for (final MapEntry(key: no, value: archers)
                in targets.entries) ...[
              Text(
                l10n.judgeTarget(no),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: NysanaSpacing.xs),
              for (final a in archers)
                _ArcherRow(
                  archer: a,
                  program: p,
                  board: _board,
                  onEnter: canEnter ? (end) => unawaited(_enter(a, end)) : null,
                ),
              const SizedBox(height: NysanaSpacing.md),
            ],
          ],
        ),
      ),
    );
  }
}

/// The bracket's matches with two archers; tapping one opens it.
class _BracketSection extends StatelessWidget {
  const _BracketSection({required this.bracket, required this.open});

  final JudgeBracket bracket;
  final void Function(JudgeBracketMatch match)? open;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final b = bracket;
    final matches = b.playable;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          b.isLeague ? l10n.judgeLeague : l10n.judgeBracket,
          style: text.titleMedium,
        ),
        const SizedBox(height: NysanaSpacing.xs),
        if (b.phase == JudgePhase.waiting)
          Text(l10n.judgeBracketWaiting)
        else if (matches.isEmpty)
          Text(l10n.judgeBracketEmpty)
        else
          for (final m in matches)
            NysanaCard(
              key: Key('judge-match-${m.matchId}'),
              onTap: open == null ? null : () => open!(m),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${judgeRoundName(l10n, b, m)} · '
                    '${judgeMatchStatus(l10n, m.status)}',
                    style: text.labelMedium,
                  ),
                  const SizedBox(height: NysanaSpacing.xs),
                  Text(
                    m.name1,
                    style: m.winnerEntry != null && m.winnerEntry == m.entry1
                        ? text.titleSmall
                        : text.bodyMedium,
                  ),
                  Text(
                    m.name2,
                    style: m.winnerEntry != null && m.winnerEntry == m.entry2
                        ? text.titleSmall
                        : text.bodyMedium,
                  ),
                ],
              ),
            ),
        const SizedBox(height: NysanaSpacing.lg),
      ],
    );
  }
}

class _ArcherRow extends StatelessWidget {
  const _ArcherRow({
    required this.archer,
    required this.program,
    required this.board,
    required this.onEnter,
  });

  final JudgeArcher archer;
  final JudgeProgram program;
  final JudgeBoard board;
  final void Function(int end)? onEnter;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    var total = 0;
    int? next;
    for (var e = 1; e <= program.ends; e++) {
      final end = board.end(archer.entryId, e);
      if (end?.status != ScreenStatus.rejected) total += end?.total ?? 0;
      if (end == null || end.status == ScreenStatus.rejected) next ??= e;
    }
    final onEnter = this.onEnter;
    return NysanaCard(
      onTap: onEnter != null && next != null ? () => onEnter(next!) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(archer.position, style: text.titleMedium),
              const SizedBox(width: NysanaSpacing.md),
              Expanded(
                child: Text(
                  archer.name.isEmpty ? (archer.nysanaNo ?? '') : archer.name,
                  style: text.titleSmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: NysanaSpacing.xs),
          Text(l10n.judgeTotal(total), style: text.titleMedium),
          const SizedBox(height: NysanaSpacing.sm),
          Wrap(
            spacing: NysanaSpacing.xs,
            runSpacing: NysanaSpacing.xs,
            children: [
              for (var e = 1; e <= program.ends; e++)
                _EndCell(
                  number: e,
                  end: board.end(archer.entryId, e),
                  next: e == next && onEnter != null,
                ),
            ],
          ),
          for (var e = 1; e <= program.ends; e++)
            if (board.end(archer.entryId, e) case final end?
                when _problems.contains(end.status))
              Padding(
                padding: const EdgeInsets.only(top: NysanaSpacing.xs),
                child: Text(
                  l10n.judgeEndProblem(e, switch (end.reason) {
                    'outside_lease' || 'out_of_scope' || 'lease_expired' =>
                      '${endStatusText(l10n, end.status)}: '
                          '${l10n.judgeReasonRestart}',
                    final String r => '${endStatusText(l10n, end.status)} ($r)',
                    null => endStatusText(l10n, end.status),
                  }),
                  style: text.bodySmall,
                ),
              ),
          if (next != null && onEnter != null) ...[
            const SizedBox(height: NysanaSpacing.xs),
            Text(l10n.judgeTapToEnter(next), style: text.bodySmall),
          ],
        ],
      ),
    );
  }
}

const _problems = {
  ScreenStatus.rejected,
  ScreenStatus.conflict,
  ScreenStatus.quarantined,
  ScreenStatus.needsHeadJudge,
  ScreenStatus.diverged,
};

class _EndCell extends StatelessWidget {
  const _EndCell({required this.number, required this.end, required this.next});

  final int number;
  final JudgeEnd? end;
  final bool next;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final end = this.end;
    if (end == null) {
      return StatusChip(
        label: next ? '$number: …' : '$number: —',
        kind: next ? StatusKind.info : StatusKind.neutral,
      );
    }
    return Tooltip(
      message: endStatusText(l10n, end.status),
      child: StatusChip(
        label: '$number: ${end.total ?? '—'}',
        kind: endStatusKind(end.status),
      ),
    );
  }
}
