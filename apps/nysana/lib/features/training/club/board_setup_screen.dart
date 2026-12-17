import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../../l10n/generated/nysana_app_localizations.dart';
import '../../../shared/pilot.dart';
import '../training_providers.dart';
import '../training_text.dart';
import 'club_providers.dart';

/// «Общая доска» setup (`/training/club/:id/board`, pilot prep part 3):
/// any club member starts it. Who shoots (members ticked from the roster,
/// the one holding the phone ticked first, guests by name), the target,
/// ends per round and arrows. Works offline from the cached roster.
///
/// With [openRound] it starts this week's open round board: Zhamby, 30 m,
/// 5×5, no target or format to choose.
class BoardSetupScreen extends ConsumerStatefulWidget {
  const BoardSetupScreen({
    required this.clubId,
    this.openRound = false,
    super.key,
  });

  final String clubId;
  final bool openRound;

  @override
  ConsumerState<BoardSetupScreen> createState() => _BoardSetupScreenState();
}

class _BoardSetupScreenState extends ConsumerState<BoardSetupScreen> {
  /// Ticked members; `null` — not touched yet (only «я» is ticked).
  Set<String>? _on;
  final _guests = <String>[];
  final _guest = TextEditingController();
  String _target = trainingTargets.first.key;
  int _ends = trainingTargets.first.ends;
  int _arrows = trainingTargets.first.arrowsPerEnd;
  bool _busy = false;

  @override
  void dispose() {
    _guest.dispose();
    super.dispose();
  }

  void _pickTarget(String key) {
    final t = targetOf(key)!;
    setState(() {
      _target = key;
      _ends = t.ends;
      _arrows = t.arrowsPerEnd;
    });
  }

  void _addGuest() {
    final name = _guest.text.trim();
    if (name.isEmpty) return;
    setState(() {
      _guests.add(name.length > 100 ? name.substring(0, 100) : name);
      _guest.clear();
    });
  }

  Future<void> _start(List<CompEntrant> entrants) async {
    final l10n = NysanaAppLocalizations.of(context);
    if (entrants.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.boardNeedOne)));
      return;
    }
    setState(() => _busy = true);
    try {
      final diary = await ref.read(trainingDiaryProvider.future);
      if (diary == null) return;
      final id = await diary.startBoard(
        BoardSetup(
          clubId: widget.clubId,
          targetKey: _target,
          ends: _ends,
          arrows: _arrows,
          entrants: entrants,
          openRound: widget.openRound,
        ),
      );
      ref.read(pilotProvider).event(PilotEvents.boardStarted);
      if (mounted) context.pushReplacement('/training/board/$id');
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.compError)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final me = switch (ref.watch(sessionProvider).value) {
      SignedInSession(:final userId) => userId,
      _ => null,
    };
    final roster = ref.watch(clubRosterProvider(widget.clubId)).value;
    final members = [
      for (final m in roster?.members ?? const <ClubMember>[])
        if (m.status == MemberStatus.active) m,
    ]..sort((a, b) => a.userId == me ? -1 : (b.userId == me ? 1 : 0));
    final on = _on ?? {?me};
    final entrants = [
      for (final m in members)
        if (on.contains(m.userId))
          CompEntrant(displayName: m.label, memberUserId: m.userId),
      for (final g in _guests) CompEntrant(displayName: g),
    ];
    Widget label(String text) => Padding(
      padding: const EdgeInsets.only(
        top: NysanaSpacing.lg,
        bottom: NysanaSpacing.sm,
      ),
      child: Text(text, style: theme.textTheme.titleMedium),
    );
    Widget stepper(
      String text,
      int value,
      int min,
      int max,
      String key,
      ValueChanged<int> set,
    ) => Row(
      children: [
        Expanded(child: Text(text)),
        IconButton(
          key: ValueKey('$key-minus'),
          onPressed: value > min ? () => set(value - 1) : null,
          icon: const Icon(Icons.remove),
        ),
        IconButton(
          key: ValueKey('$key-plus'),
          onPressed: value < max ? () => set(value + 1) : null,
          icon: const Icon(Icons.add),
        ),
      ],
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.openRound ? l10n.openRoundTitle : l10n.boardTitle),
      ),
      body: ListView(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        children: [
          if (widget.openRound) ...[
            Text(
              l10n.openRoundFormat,
              key: const ValueKey('board-open-format'),
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: NysanaSpacing.xs),
            Text(l10n.openRoundRules, style: theme.textTheme.bodySmall),
            const SizedBox(height: NysanaSpacing.xs),
            Text(l10n.openRoundSetupHint, style: theme.textTheme.bodySmall),
          ] else
            Text(l10n.boardHint, style: theme.textTheme.bodySmall),
          label(l10n.boardWho),
          for (final m in members)
            CheckboxListTile(
              key: ValueKey('board-member-${m.userId}'),
              contentPadding: EdgeInsets.zero,
              value: on.contains(m.userId),
              title: Text(
                m.userId == me ? '${m.label} · ${l10n.boardMe}' : m.label,
              ),
              onChanged: (v) => setState(() {
                final next = {...on};
                v == true ? next.add(m.userId) : next.remove(m.userId);
                _on = next;
              }),
            ),
          for (var i = 0; i < _guests.length; i++)
            ListTile(
              key: ValueKey('board-guest-$i'),
              contentPadding: EdgeInsets.zero,
              title: Text(_guests[i]),
              subtitle: Text(l10n.compGuest),
              trailing: IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => setState(() => _guests.removeAt(i)),
              ),
            ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('board-guest-name'),
                  controller: _guest,
                  maxLength: 100,
                  decoration: InputDecoration(labelText: l10n.compGuestName),
                  onSubmitted: (_) => _addGuest(),
                ),
              ),
              IconButton(
                key: const ValueKey('board-guest-add'),
                tooltip: l10n.compGuestAdd,
                onPressed: _addGuest,
                icon: const Icon(Icons.person_add_alt),
              ),
            ],
          ),
          if (!widget.openRound) ...[
            label(l10n.compTarget),
            Wrap(
              spacing: NysanaSpacing.sm,
              runSpacing: NysanaSpacing.sm,
              children: [
                for (final t in trainingTargets)
                  ChoiceChip(
                    key: ValueKey('board-target-${t.key}'),
                    label: Text(disciplineName(l10n, t.key) ?? t.key),
                    selected: _target == t.key,
                    onSelected: (_) => _pickTarget(t.key),
                  ),
              ],
            ),
            const SizedBox(height: NysanaSpacing.sm),
            stepper(
              l10n.boardEnds(_ends),
              _ends,
              1,
              maxBoardEnds,
              'board-ends',
              (v) => setState(() => _ends = v),
            ),
            stepper(
              l10n.boardArrows(_arrows),
              _arrows,
              1,
              36,
              'board-arrows',
              (v) => setState(() => _arrows = v),
            ),
          ],
          const SizedBox(height: NysanaSpacing.lg),
          NysanaButton(
            key: const ValueKey('board-start'),
            label: l10n.boardNew,
            icon: Icons.play_arrow,
            onPressed: _busy ? null : () => _start(entrants),
          ),
        ],
      ),
    );
  }
}
