part of 'session_screen.dart';

/// A match block: «Я / соперник» by ends, the score and the difference
/// (behind / level / ahead), and for the current match the next end — own
/// result first, then the opponent's; a virtual opponent's end is shown
/// before the archer shoots. After an end (not the last) the reset strip
/// offers 30 s of breathing. A tie after the last end asks who was closer
/// to the centre.
class _MatchCard extends ConsumerStatefulWidget {
  const _MatchCard({
    super.key,
    required this.block,
    required this.current,
    this.readOnly = false,
  });

  final TrainingBlockInfo block;
  final bool current;

  /// A club competition copy: shown, never changed.
  final bool readOnly;

  @override
  ConsumerState<_MatchCard> createState() => _MatchCardState();
}

class _MatchCardState extends ConsumerState<_MatchCard> {
  /// The end the state below belongs to.
  int _for = -1;

  /// Own result of the next end, waiting for the opponent's.
  ({int? hits, List<int>? scores})? _mine;

  /// The virtual opponent's next end, drawn before the archer shoots.
  ({int? hits, List<int>? scores})? _virtual;

  /// The reset strip shows after this many ends.
  int? _resetAfter;

  Future<void> _record(
    ({int? hits, List<int>? scores}) mine,
    ({int? hits, List<int>? scores}) theirs,
  ) async {
    final b = widget.block;
    final shot = b.ends.length + 1;
    setState(() {
      _resetAfter = shot < matchScore(b).endsPlanned ? shot : null;
    });
    await _write(
      context,
      ref,
      (d) => d.addMatchEnd(
        b.id,
        hits: mine.hits,
        scores: mine.scores,
        opponentHits: theirs.hits,
        opponentScores: theirs.scores,
      ),
    );
  }

  Widget _pad(
    TrainingBlockInfo b,
    String key,
    ValueChanged<({int? hits, List<int>? scores})> onDone,
  ) => b.scoring == Scoring.zones
      ? ZonesPad(
          key: ValueKey(key),
          arrows: b.arrowsPerEnd,
          zones: b.zones,
          onDone: (s) => onDone((hits: null, scores: s)),
        )
      : HitsPad(
          key: ValueKey(key),
          arrows: b.arrowsPerEnd,
          onPick: (h) => onDone((hits: h, scores: null)),
        );

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final b = widget.block;
    final score = matchScore(b);
    final next = b.ends.length + 1;
    final virtual = b.opponentKind == OpponentKind.virtual;
    final open = widget.current && b.ends.length < score.endsPlanned;
    if (_for != next) {
      _for = next;
      _mine = null;
      _virtual = null;
    }
    final history = ref.watch(trainingSessionsProvider).value;
    if (open && virtual && history != null) {
      // Drawn from the block and the end number: the same end every time
      // the card is built, and it hits the rings the archer hits.
      _virtual ??= VirtualOpponent(
        scenario: b.scenario ?? MatchScenario.even,
        level: b.level ?? 0.5,
        zones: b.zones,
        arrows: b.arrowsPerEnd,
        zoneCounts: archerZones(
          [for (final s in history) s.view],
          targetKey: b.disciplineKey,
          distanceM: b.distanceM,
          now: DateTime.now(),
        ),
        random: Random(virtualSeed(b.id, next)),
      ).nextEnd();
    }
    final diff = score.diff;
    final opponent = virtual
        ? l10n.trainingVirtualVs(
            scenarioName(l10n, b.scenario ?? MatchScenario.even),
          )
        : l10n.trainingVs(b.opponentName ?? b.opponentPersonId ?? '');

    return NysanaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${l10n.trainingKindMatch} · ${setupTitle(l10n, b.setup)}',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              Text(
                blockResult(l10n, b),
                key: ValueKey('match-score-${b.id}'),
                style: theme.textTheme.titleMedium,
              ),
            ],
          ),
          BlockGearLine(block: b),
          const SizedBox(height: NysanaSpacing.xs),
          Row(
            children: [
              Expanded(
                child: Text(opponent, style: theme.textTheme.bodyMedium),
              ),
              StatusChip(
                key: const ValueKey('match-diff'),
                label: diff < 0
                    ? l10n.trainingMatchBehind(-diff)
                    : diff > 0
                    ? l10n.trainingMatchAhead(diff)
                    : l10n.trainingMatchLevel,
                kind: diff < 0
                    ? StatusKind.error
                    : diff > 0
                    ? StatusKind.success
                    : StatusKind.neutral,
              ),
            ],
          ),
          if (b.ends.isNotEmpty) ...[
            const SizedBox(height: NysanaSpacing.sm),
            Wrap(
              spacing: NysanaSpacing.xs,
              runSpacing: NysanaSpacing.xs,
              children: [
                for (final (i, e) in b.ends.indexed)
                  ActionChip(
                    key: ValueKey('training-end-${e.id}'),
                    label: Text('${e.points}:${e.opponentPoints}'),
                    tooltip: l10n.trainingEndNumber(i + 1),
                    onPressed: widget.readOnly
                        ? null
                        : () => _editEnd(b, e, i + 1),
                  ),
              ],
            ),
          ],
          if (open) ...[
            if (_resetAfter == b.ends.length) ...[
              const SizedBox(height: NysanaSpacing.md),
              ResetStrip(
                key: ValueKey('reset-${b.id}-${b.ends.length}'),
                anchor:
                    ref.watch(trainingRoutineProvider).value?.anchorPhrase ??
                    l10n.trainingResetDefaultAnchor,
                onDone: () => setState(() => _resetAfter = null),
              ),
            ],
            const SizedBox(height: NysanaSpacing.md),
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.trainingEndOfPlan(next, score.endsPlanned),
                    key: const ValueKey('training-next-end'),
                    style: theme.textTheme.labelLarge,
                  ),
                ),
                EndTimerButton(arrows: b.arrowsPerEnd),
              ],
            ),
            if (_virtual case final v?) ...[
              const SizedBox(height: NysanaSpacing.sm),
              Text(
                l10n.trainingMatchOpponentShot(
                  v.hits?.toString() ?? v.scores!.join(' '),
                ),
                key: const ValueKey('match-virtual-end'),
                style: theme.textTheme.titleMedium,
              ),
            ],
            const SizedBox(height: NysanaSpacing.sm),
            Text(
              _mine == null
                  ? l10n.trainingMatchMyEnd
                  : l10n.trainingMatchOpponentEnd,
              key: const ValueKey('match-pad-label'),
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: NysanaSpacing.sm),
            if (virtual && _virtual == null)
              // The archer's history is still loading: no end to shoot
              // against yet.
              const Center(child: CircularProgressIndicator())
            else if (_mine == null)
              _pad(
                b,
                'match-mine-${b.id}-$next',
                (r) =>
                    virtual ? _record(r, _virtual!) : setState(() => _mine = r),
              )
            else
              _pad(b, 'match-theirs-${b.id}-$next', (r) => _record(_mine!, r)),
            // A tie is decided whenever it shows: also in a finished training
            // or after an edit.
          ] else if (score.needsShootoff && !widget.readOnly) ...[
            const SizedBox(height: NysanaSpacing.md),
            Text(
              l10n.trainingShootoffQuestion,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: NysanaSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: NysanaButton(
                    key: const ValueKey('match-shootoff-me'),
                    label: l10n.trainingMe,
                    onPressed: () => _write(
                      context,
                      ref,
                      (d) => d.setShootoffWinner(b.id, MatchSide.me),
                    ),
                  ),
                ),
                const SizedBox(width: NysanaSpacing.md),
                Expanded(
                  child: NysanaButton(
                    key: const ValueKey('match-shootoff-opponent'),
                    label: l10n.trainingOpponent,
                    variant: NysanaButtonVariant.secondary,
                    onPressed: () => _write(
                      context,
                      ref,
                      (d) => d.setShootoffWinner(b.id, MatchSide.opponent),
                    ),
                  ),
                ),
              ],
            ),
          ] else ...[
            const SizedBox(height: NysanaSpacing.sm),
            Align(
              alignment: Alignment.centerLeft,
              child: StatusChip(
                key: const ValueKey('match-result'),
                label: switch (score.winner) {
                  MatchSide.me => l10n.trainingMatchWon,
                  MatchSide.opponent => l10n.trainingMatchLost,
                  null => l10n.trainingMatchUnfinished,
                },
                kind: switch (score.winner) {
                  MatchSide.me => StatusKind.success,
                  MatchSide.opponent => StatusKind.error,
                  null => StatusKind.neutral,
                },
              ),
            ),
            if (score.finished) ...[
              if (b.reflectionTags.isNotEmpty || b.reflectionNote != null)
                Padding(
                  padding: const EdgeInsets.only(top: NysanaSpacing.sm),
                  child: Text(
                    [
                      for (final t in b.reflectionTags)
                        reflectionTagName(l10n, t),
                      ?b.reflectionNote,
                    ].join(' · '),
                    key: const ValueKey('match-reflection'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              if (!widget.readOnly)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const ValueKey('match-reflect'),
                    icon: const Icon(Icons.rate_review_outlined),
                    label: Text(l10n.trainingReflect),
                    onPressed: () => _reflect(b),
                  ),
                ),
            ],
          ],
        ],
      ),
    );
  }

  Future<void> _reflect(TrainingBlockInfo b) async {
    final l10n = NysanaAppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final r = await showModalBottomSheet<_Reflection>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _ReflectionSheet(block: b),
    );
    if (r == null || !mounted) return;
    final ok = await _write(context, ref, (d) async {
      await d.setMatchReflection(
        b.id,
        tags: r.tags,
        routineHelped: r.helped,
        note: r.note,
      );
      return true;
    });
    if (ok == true) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.trainingReflectSaved)),
      );
    }
  }

  Future<void> _editEnd(
    TrainingBlockInfo b,
    TrainingEndInfo e,
    int number,
  ) async {
    final result = await showModalBottomSheet<_MatchEndEdit>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _MatchEndSheet(block: b, end: e, number: number),
    );
    if (result == null || !mounted) return;
    await _write(
      context,
      ref,
      (d) => result.delete
          ? d.deleteEnd(e.id)
          : d.updateEnd(
              e.id,
              hits: result.mine!.hits,
              scores: result.mine!.scores,
              opponentHits: result.theirs!.hits,
              opponentScores: result.theirs!.scores,
            ),
    );
  }
}

final class _MatchEndEdit {
  const _MatchEndEdit({this.mine, this.theirs, this.delete = false});

  final ({int? hits, List<int>? scores})? mine;
  final ({int? hits, List<int>? scores})? theirs;
  final bool delete;
}

/// Fixing a match end: own result, then the opponent's; or delete it.
class _MatchEndSheet extends StatefulWidget {
  const _MatchEndSheet({
    required this.block,
    required this.end,
    required this.number,
  });

  final TrainingBlockInfo block;
  final TrainingEndInfo end;
  final int number;

  @override
  State<_MatchEndSheet> createState() => _MatchEndSheetState();
}

class _MatchEndSheetState extends State<_MatchEndSheet> {
  ({int? hits, List<int>? scores})? _mine;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final b = widget.block;
    final e = widget.end;
    final mine = _mine;
    final zones = b.scoring == Scoring.zones;
    return Padding(
      padding: const EdgeInsets.all(NysanaSpacing.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.trainingEndNumber(widget.number),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: NysanaSpacing.sm),
          Text(
            mine == null
                ? l10n.trainingMatchMyEnd
                : l10n.trainingMatchOpponentEnd,
            key: const ValueKey('match-edit-label'),
          ),
          const SizedBox(height: NysanaSpacing.sm),
          if (mine == null)
            zones
                ? ZonesPad(
                    key: const ValueKey('match-edit-mine'),
                    arrows: e.arrows,
                    zones: b.zones,
                    initial: e.scores,
                    onDone: (s) =>
                        setState(() => _mine = (hits: null, scores: s)),
                  )
                : HitsPad(
                    key: const ValueKey('match-edit-mine'),
                    arrows: e.arrows,
                    selected: e.hits,
                    onPick: (h) =>
                        setState(() => _mine = (hits: h, scores: null)),
                  )
          else
            zones
                ? ZonesPad(
                    key: const ValueKey('match-edit-theirs'),
                    arrows: e.arrows,
                    zones: b.zones,
                    initial: e.opponentScores,
                    onDone: (s) => Navigator.of(context).pop(
                      _MatchEndEdit(
                        mine: mine,
                        theirs: (hits: null, scores: s),
                      ),
                    ),
                  )
                : HitsPad(
                    key: const ValueKey('match-edit-theirs'),
                    arrows: e.arrows,
                    selected: e.opponentHits,
                    onPick: (h) => Navigator.of(context).pop(
                      _MatchEndEdit(
                        mine: mine,
                        theirs: (hits: h, scores: null),
                      ),
                    ),
                  ),
          const SizedBox(height: NysanaSpacing.lg),
          NysanaButton(
            key: const ValueKey('training-end-delete'),
            label: l10n.trainingEndDelete,
            icon: Icons.delete_outline,
            variant: NysanaButtonVariant.text,
            onPressed: () =>
                Navigator.of(context).pop(const _MatchEndEdit(delete: true)),
          ),
        ],
      ),
    );
  }
}

final class _Reflection {
  const _Reflection({required this.tags, this.helped, this.note});

  final List<String> tags;
  final RoutineHelped? helped;
  final String? note;
}

/// «Разобрать матч»: «Где поплыл?», «Ритуал помог?», a note; all optional.
class _ReflectionSheet extends StatefulWidget {
  const _ReflectionSheet({required this.block});

  final TrainingBlockInfo block;

  @override
  State<_ReflectionSheet> createState() => _ReflectionSheetState();
}

class _ReflectionSheetState extends State<_ReflectionSheet> {
  late final _tags = {...widget.block.reflectionTags};
  late RoutineHelped? _helped = widget.block.routineHelped;
  late final _note = TextEditingController(
    text: widget.block.reflectionNote ?? '',
  );

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l10n.trainingReflect, style: theme.textTheme.titleLarge),
            const SizedBox(height: NysanaSpacing.lg),
            Text(l10n.trainingReflectWhere, style: theme.textTheme.titleSmall),
            const SizedBox(height: NysanaSpacing.sm),
            Wrap(
              spacing: NysanaSpacing.sm,
              runSpacing: NysanaSpacing.sm,
              children: [
                for (final t in matchReflectionTags)
                  FilterChip(
                    key: ValueKey('match-tag-$t'),
                    label: Text(reflectionTagName(l10n, t)),
                    selected: _tags.contains(t),
                    onSelected: (on) =>
                        setState(() => on ? _tags.add(t) : _tags.remove(t)),
                  ),
              ],
            ),
            const SizedBox(height: NysanaSpacing.lg),
            Text(
              l10n.trainingReflectRoutine,
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: NysanaSpacing.sm),
            Wrap(
              spacing: NysanaSpacing.sm,
              children: [
                for (final r in RoutineHelped.values)
                  ChoiceChip(
                    key: ValueKey('match-routine-${r.name}'),
                    label: Text(routineHelpedName(l10n, r)),
                    selected: _helped == r,
                    onSelected: (on) => setState(() => _helped = on ? r : null),
                  ),
              ],
            ),
            const SizedBox(height: NysanaSpacing.lg),
            TextField(
              key: const ValueKey('match-reflection-note'),
              controller: _note,
              maxLength: maxReflectionNoteLength,
              minLines: 1,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: l10n.trainingReflectNote,
                counterText: '',
              ),
            ),
            const SizedBox(height: NysanaSpacing.xl),
            NysanaButton(
              key: const ValueKey('match-reflection-save'),
              label: l10n.trainingSave,
              onPressed: () => Navigator.of(context).pop(
                _Reflection(
                  tags: [
                    for (final t in matchReflectionTags)
                      if (_tags.contains(t)) t,
                  ],
                  helped: _helped,
                  note: _note.text,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
