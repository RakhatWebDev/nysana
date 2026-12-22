import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../../l10n/generated/nysana_app_localizations.dart';
import '../../../shared/pilot.dart';
import '../score_pads.dart';
import '../training_providers.dart';
import '../training_text.dart';
import 'club_providers.dart';
import 'club_records.dart';

/// «Общая доска» on the phone that keeps it (`/training/board/:id`, pilot
/// prep part 3): a row per archer, a column per end, the round total and
/// place counted by themselves, like the whiteboard with a marker. The
/// phone is passed around: «Серия N: ввести» asks everyone in turn. «Ещё
/// серия», «Ещё круг», «Завершить» (a copy to every club member on the
/// board) and «Сыграть сетку» (any member, like the board). Works offline.
class BoardScreen extends ConsumerStatefulWidget {
  const BoardScreen({required this.boardId, super.key});

  final String boardId;

  @override
  ConsumerState<BoardScreen> createState() => _BoardScreenState();
}

class _BoardScreenState extends ConsumerState<BoardScreen> {
  /// The round on screen; `null` — the current (last) one.
  int? _round;

  Future<bool> _write(Future<void> Function(TrainingDiary d) action) async {
    final diary = ref.read(trainingDiaryProvider).value;
    if (diary == null) return false;
    try {
      await action(diary);
      return true;
    } on BoardError catch (e) {
      _say(switch (e.kind) {
        BoardErrorKind.empty => (l10n) => l10n.boardEmpty,
        BoardErrorKind.roundEmpty => (l10n) => l10n.boardRoundEmpty,
        BoardErrorKind.needTwo => (l10n) => l10n.boardNeedTwo,
        BoardErrorKind.finished => (l10n) => l10n.boardFinished,
        BoardErrorKind.openRound => (l10n) => l10n.openRoundSetupHint,
      });
      return false;
    } catch (_) {
      _say((l10n) => l10n.compError);
      return false;
    }
  }

  void _say(String Function(NysanaAppLocalizations) text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text(NysanaAppLocalizations.of(context)))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final async = ref.watch(trainingBoardProvider(widget.boardId));
    final v = async.value;
    if (v == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.boardTitle)),
        body: async.isLoading
            ? const Center(child: CircularProgressIndicator())
            : EmptyState(
                icon: Icons.search_off,
                title: l10n.trainingNotFound,
                actionLabel: l10n.shellTabTraining,
                onAction: () => context.go('/training'),
              ),
      );
    }
    final round = (_round ?? v.rounds).clamp(1, v.rounds);
    final current = round == v.rounds;
    return Scaffold(
      appBar: AppBar(
        title: Text(v.openRound ? l10n.openRoundWeekTitle : l10n.boardTitle),
        actions: [
          PopupMenuButton<String>(
            key: const ValueKey('board-menu'),
            onSelected: (a) => switch (a) {
              'bracket' => _bracket(v),
              'delete' => _delete(),
              _ => null,
            },
            itemBuilder: (_) => [
              if (v.hasEnds && !v.openRound)
                PopupMenuItem(
                  key: const ValueKey('board-bracket'),
                  value: 'bracket',
                  child: Text(l10n.boardBracket),
                ),
              PopupMenuItem(
                key: const ValueKey('board-delete'),
                value: 'delete',
                child: Text(l10n.boardDelete),
              ),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        children: [
          Text(
            [
              disciplineName(l10n, v.targetKey) ?? v.targetLabel ?? '',
              if (v.distanceM case final d?) distanceText(l10n, d),
              '${v.endsIn(round)}×${v.arrows}',
              if (v.finished) l10n.compStatusFinished,
            ].where((s) => s.isNotEmpty).join(' · '),
            key: const ValueKey('board-header'),
            style: theme.textTheme.bodyMedium,
          ),
          if (v.rejected != null)
            _Note(
              key: const ValueKey('board-rejected'),
              text: l10n.boardRejected,
            )
          else if (v.unsent)
            _Note(key: const ValueKey('board-unsent'), text: l10n.boardUnsent)
          else if (v.finished)
            _Note(
              key: const ValueKey('board-finished'),
              text: l10n.boardFinished,
            ),
          if (v.rounds > 1) ...[
            const SizedBox(height: NysanaSpacing.md),
            Wrap(
              spacing: NysanaSpacing.sm,
              runSpacing: NysanaSpacing.sm,
              children: [
                for (var r = 1; r <= v.rounds; r++)
                  ChoiceChip(
                    key: ValueKey('board-round-$r'),
                    label: Text(l10n.boardRound(r)),
                    selected: r == round,
                    onSelected: (_) => setState(() => _round = r),
                  ),
              ],
            ),
          ],
          const SizedBox(height: NysanaSpacing.md),
          _Grid(
            view: v,
            round: round,
            onCell: (e, n) => _enter(v, [e], n, round),
            onClear: (e, n) =>
                _write((d) => d.deleteBoardEnd(e.id, n, round: round)),
            onPerson: v.finished ? null : (e) => _person(e),
            recordHolders: clubRecordHoldersOf(ref, v.clubId),
          ),
          if (!v.finished && current) ...[
            TextButton.icon(
              key: const ValueKey('board-add-person'),
              onPressed: () => _addPerson(v),
              icon: const Icon(Icons.person_add_alt),
              label: Text(l10n.boardAddPerson),
            ),
            const SizedBox(height: NysanaSpacing.sm),
            NysanaButton(
              key: const ValueKey('board-enter'),
              label: l10n.boardEnter(v.nextEnd),
              icon: Icons.edit,
              onPressed: v.entries.isEmpty
                  ? null
                  : () => _enter(
                      v,
                      [
                        for (final e in v.entries)
                          if (e.end(v.rounds, v.nextEnd) == null) e,
                      ],
                      v.nextEnd,
                      v.rounds,
                    ),
            ),
            if (!v.openRound) ...[
              const SizedBox(height: NysanaSpacing.sm),
              Wrap(
                spacing: NysanaSpacing.sm,
                runSpacing: NysanaSpacing.sm,
                children: [
                  OutlinedButton.icon(
                    key: const ValueKey('board-more-end'),
                    onPressed: v.ends >= maxBoardEnds
                        ? null
                        : () => _write((d) => d.addBoardSeries(v.id)),
                    icon: const Icon(Icons.add),
                    label: Text(l10n.boardMoreEnd),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey('board-more-round'),
                    onPressed: v.rounds >= maxBoardRounds
                        ? null
                        : () async {
                            if (await _write((d) => d.newBoardRound(v.id))) {
                              setState(() => _round = null);
                            }
                          },
                    icon: const Icon(Icons.replay),
                    label: Text(l10n.boardMoreRound),
                  ),
                ],
              ),
            ],
          ],
          if (v.rounds > 1) ...[
            const SizedBox(height: NysanaSpacing.lg),
            Text(l10n.boardAllRounds, style: theme.textTheme.titleMedium),
            for (final s in v.places())
              ListTile(
                key: ValueKey('board-overall-${s.entryId}'),
                contentPadding: EdgeInsets.zero,
                leading: Text('${s.place}', style: theme.textTheme.titleLarge),
                title: Text(v.entry(s.entryId)?.name ?? ''),
                trailing: Text(
                  '${s.total}',
                  style: theme.textTheme.titleMedium,
                ),
              ),
          ],
          if (!v.finished) ...[
            const SizedBox(height: NysanaSpacing.lg),
            NysanaButton(
              key: const ValueKey('board-finish'),
              label: l10n.boardFinish,
              icon: Icons.flag_outlined,
              variant: NysanaButtonVariant.secondary,
              onPressed: () async {
                if (await _write((d) => d.finishBoard(v.id))) {
                  ref.read(pilotProvider).event(PilotEvents.boardFinished);
                }
              },
            ),
          ],
        ],
      ),
    );
  }

  /// Enters end [endNo] of [round] for [who] one after another (the phone
  /// goes round the group); closing the pad stops.
  Future<void> _enter(
    BoardView v,
    List<BoardEntry> who,
    int endNo,
    int round,
  ) async {
    for (var i = 0; i < who.length; i++) {
      final e = who[i];
      final old = e.end(round, endNo);
      final result =
          await showModalBottomSheet<({int? hits, List<int>? scores})>(
            context: context,
            isScrollControlled: true,
            builder: (context) => _PadSheet(
              title: NysanaAppLocalizations.of(
                context,
              ).boardOf(e.name, endNo, i + 1, who.length),
              arrows: v.arrows,
              zones: v.scoring == Scoring.zones ? v.target?.zones : null,
              hits: old?.hits,
              scores: old?.scores,
              draftKey: 'board/${e.id}/$round/$endNo',
            ),
          );
      if (result == null || !mounted) return;
      final ok = await _write(
        (d) => d.setBoardEnd(
          e.id,
          endNo,
          round: round,
          hits: result.hits,
          scores: result.scores,
        ),
      );
      if (!ok || !mounted) return;
    }
  }

  Future<void> _addPerson(BoardView v) async {
    final l10n = NysanaAppLocalizations.of(context);
    final roster = ref.read(clubRosterProvider(v.clubId)).value;
    final on = {for (final e in v.entries) e.memberUserId};
    final members = [
      for (final m in roster?.members ?? const <ClubMember>[])
        if (m.status == MemberStatus.active && !on.contains(m.userId)) m,
    ];
    final guest = TextEditingController();
    final picked = await showModalBottomSheet<CompEntrant>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(sheet).viewInsets.bottom,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(NysanaSpacing.lg),
            children: [
              Text(
                l10n.boardAddPerson,
                style: Theme.of(sheet).textTheme.titleMedium,
              ),
              for (final m in members)
                ListTile(
                  key: ValueKey('board-pick-${m.userId}'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(m.label),
                  onTap: () => Navigator.of(sheet).pop(
                    CompEntrant(displayName: m.label, memberUserId: m.userId),
                  ),
                ),
              TextField(
                key: const ValueKey('board-add-guest-name'),
                controller: guest,
                maxLength: 100,
                decoration: InputDecoration(labelText: l10n.compGuestName),
                onSubmitted: (s) {
                  if (s.trim().isNotEmpty) {
                    Navigator.of(sheet).pop(CompEntrant(displayName: s));
                  }
                },
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  key: const ValueKey('board-add-guest'),
                  onPressed: () {
                    if (guest.text.trim().isNotEmpty) {
                      Navigator.of(
                        sheet,
                      ).pop(CompEntrant(displayName: guest.text));
                    }
                  },
                  child: Text(l10n.compGuestAdd),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    guest.dispose();
    if (picked == null) return;
    await _write((d) => d.addBoardEntrant(v.id, picked));
  }

  Future<void> _person(BoardEntry e) async {
    final l10n = NysanaAppLocalizations.of(context);
    final remove = await showModalBottomSheet<bool>(
      context: context,
      builder: (sheet) => SafeArea(
        child: ListTile(
          key: const ValueKey('board-remove-person'),
          leading: const Icon(Icons.person_remove_outlined),
          title: Text(l10n.boardRemovePerson),
          subtitle: Text(e.name),
          onTap: () => Navigator.of(sheet).pop(true),
        ),
      ),
    );
    if (remove == true) await _write((d) => d.removeBoardEntrant(e.id));
  }

  Future<void> _bracket(BoardView v) async {
    final l10n = NysanaAppLocalizations.of(context);
    final ok = await showConfirmSheet(
      context,
      title: l10n.boardBracket,
      message: l10n.boardBracketHint,
      confirmLabel: l10n.boardBracket,
    );
    if (!ok || !mounted) return;
    final diary = ref.read(trainingDiaryProvider).value;
    if (diary == null) return;
    final router = GoRouter.of(context);
    try {
      final compId = await diary.playBoardBracket(v.id);
      router.pushReplacement('/training/comp/$compId');
    } on BoardError catch (_) {
      _say((l10n) => l10n.boardNeedTwo);
    } catch (_) {
      _say((l10n) => l10n.compError);
    }
  }

  Future<void> _delete() async {
    final l10n = NysanaAppLocalizations.of(context);
    final ok = await showConfirmSheet(
      context,
      title: l10n.boardDeleteTitle,
      message: l10n.boardDeleteMessage,
      confirmLabel: l10n.boardDelete,
    );
    if (!ok || !mounted) return;
    final router = GoRouter.of(context);
    if (await _write((d) => d.deleteBoard(widget.boardId))) {
      router.pop();
    }
  }
}

class _Note extends StatelessWidget {
  const _Note({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: NysanaSpacing.sm),
    child: Text(text, style: Theme.of(context).textTheme.bodySmall),
  );
}

/// The whiteboard: name, the ends of the round, total and place. A tap on
/// a cell enters that end, a long press clears it, a tap on a name offers
/// to remove the person.
class _Grid extends StatelessWidget {
  const _Grid({
    required this.view,
    required this.round,
    required this.onCell,
    required this.onClear,
    this.onPerson,
    this.recordHolders = const {},
  });

  final BoardView view;
  final int round;
  final void Function(BoardEntry e, int endNo) onCell;
  final void Function(BoardEntry e, int endNo) onClear;
  final void Function(BoardEntry e)? onPerson;

  /// Members (user ids) holding a club record: a badge by the name.
  final Set<String> recordHolders;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final ends = view.endsIn(round);
    final place = {for (final s in view.places(round)) s.entryId: s.place};
    final played = view.entries.any((e) => e.hasRound(round));
    Widget cell(
      Widget child, {
      Key? key,
      VoidCallback? tap,
      VoidCallback? long,
    }) => InkWell(
      key: key,
      onTap: tap,
      onLongPress: long,
      child: SizedBox(
        height: NysanaSizes.minTouchTarget,
        child: Center(child: child),
      ),
    );
    Widget head(String text) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          text,
          style: theme.textTheme.labelSmall,
          textAlign: TextAlign.center,
          maxLines: 1,
        ),
      ),
    );
    // The whole round fits a phone (5×5 on 390 px): narrower cells first,
    // a horizontal scroll only for long rounds.
    return LayoutBuilder(
      builder: (context, box) {
        const nameMin = 96.0;
        final fit = (box.maxWidth - nameMin) / (ends + 2);
        final w = fit.clamp(30.0, NysanaSizes.minTouchTarget);
        final fits = fit >= 30;
        final table = Table(
          defaultColumnWidth: FixedColumnWidth(w),
          columnWidths: {
            0: fits ? const FlexColumnWidth() : const IntrinsicColumnWidth(),
          },
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          children: [
            TableRow(
              children: [
                const SizedBox.shrink(),
                for (var n = 1; n <= ends; n++) head('$n'),
                head(l10n.boardTotal),
                head(l10n.boardPlace),
              ],
            ),
            for (final e in view.entries)
              TableRow(
                key: ValueKey('board-row-${e.id}'),
                children: [
                  InkWell(
                    onTap: onPerson == null ? null : () => onPerson!(e),
                    child: Padding(
                      padding: const EdgeInsets.only(right: NysanaSpacing.sm),
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              e.guest
                                  ? '${e.name} · ${l10n.compGuest}'
                                  : e.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (recordHolders.contains(e.memberUserId))
                            ClubRecordBadge(
                              key: ValueKey('board-record-${e.id}'),
                            ),
                        ],
                      ),
                    ),
                  ),
                  for (var n = 1; n <= ends; n++)
                    cell(
                      Text(
                        e.end(round, n) == null
                            ? '·'
                            : '${e.end(round, n)!.points}',
                        style: theme.textTheme.titleMedium,
                      ),
                      key: ValueKey('board-cell-${e.id}-$n'),
                      tap: () => onCell(e, n),
                      long: e.end(round, n) == null
                          ? null
                          : () => onClear(e, n),
                    ),
                  cell(
                    Text(
                      '${e.roundTotal(round)}',
                      key: ValueKey('board-total-${e.id}'),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  cell(
                    Text(
                      played ? '${place[e.id]}' : '',
                      key: ValueKey('board-place-${e.id}'),
                    ),
                  ),
                ],
              ),
          ],
        );
        return fits
            ? table
            : SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: table,
              );
      },
    );
  }
}

/// One end of one archer: hits or a score per arrow.
class _PadSheet extends StatelessWidget {
  const _PadSheet({
    required this.title,
    required this.arrows,
    this.zones,
    this.hits,
    this.scores,
    this.draftKey,
  });

  final String title;
  final int arrows;
  final List<int>? zones;
  final int? hits;
  final List<int>? scores;

  /// Keeps the arrows of an unfinished end; not used when correcting one.
  final String? draftKey;

  @override
  Widget build(BuildContext context) {
    final z = zones;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: NysanaSpacing.md),
            if (z != null)
              ZonesPad(
                key: const ValueKey('board-pad'),
                arrows: arrows,
                zones: z,
                initial: scores,
                draftKey: scores == null ? draftKey : null,
                onDone: (s) =>
                    Navigator.of(context).pop((hits: null, scores: s)),
              )
            else
              HitsPad(
                key: const ValueKey('board-pad'),
                arrows: arrows,
                selected: hits,
                onPick: (h) =>
                    Navigator.of(context).pop((hits: h, scores: null)),
              ),
          ],
        ),
      ),
    );
  }
}
