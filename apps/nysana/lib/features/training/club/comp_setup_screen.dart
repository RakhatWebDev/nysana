import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../../l10n/generated/nysana_app_localizations.dart';
import '../training_providers.dart';
import '../training_text.dart';
import 'club_providers.dart';

/// «Клубное соревнование» setup (`/training/club/:id/comp`, T33): who
/// shoots (club members and guests by name), the target, ends and arrows,
/// the bracket (1/2 · 1/4 · 1/8, suggested by the headcount) and the match
/// for 3rd place. Works offline from the cached roster.
class CompSetupScreen extends ConsumerStatefulWidget {
  const CompSetupScreen({required this.clubId, this.fromEvent, super.key});

  final String clubId;

  /// A club tournament event (T39): only those who answered «Иду» start
  /// ticked. Offline, or with no answers yet, everyone does.
  final String? fromEvent;

  @override
  ConsumerState<CompSetupScreen> createState() => _CompSetupScreenState();
}

class _CompSetupScreenState extends ConsumerState<CompSetupScreen> {
  /// Members whose tick differs from the start (everyone, or those going
  /// to [CompSetupScreen.fromEvent]).
  final _flipped = <String>{};

  bool _on(Set<String>? going, String userId) =>
      (going == null || going.contains(userId)) != _flipped.contains(userId);
  final _guests = <String>[];
  final _guest = TextEditingController();
  String _target = trainingTargets.first.key;
  int _ends = trainingTargets.first.ends;
  int _arrows = trainingTargets.first.arrowsPerEnd;
  BracketSize? _bracket;
  bool _ladder = false;
  int? _ladderSize;
  bool _bronze = true;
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
    if (entrants.length < 2) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.compNeedTwo)));
      return;
    }
    if (_ladder && entrants.length < ladderMin) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.compLadderNeedThree)));
      return;
    }
    setState(() => _busy = true);
    try {
      final diary = await ref.read(trainingDiaryProvider.future);
      if (diary == null) return;
      final id = await diary.startComp(
        CompSetup(
          clubId: widget.clubId,
          targetKey: _target,
          ends: _ends,
          arrows: _arrows,
          bracket: _bracket ?? suggestBracket(entrants.length),
          bronze: _bronze,
          finalFormat: _ladder ? FinalFormat.ladder : FinalFormat.bracket,
          ladderSize: _ladder ? _ladderSizeFor(entrants.length) : null,
          entrants: entrants,
        ),
      );
      if (mounted) context.pushReplacement('/training/comp/$id');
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

  /// Мест в лесенке: выбранное, но не больше участников.
  int _ladderSizeFor(int entrants) {
    final max = entrants.clamp(ladderMin, ladderMax);
    return (_ladderSize ?? suggestLadder(entrants)).clamp(ladderMin, max);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final roster = ref.watch(clubRosterProvider(widget.clubId)).value;
    final answers = widget.fromEvent == null
        ? null
        : ref.watch(eventPeopleProvider(widget.fromEvent!)).value;
    final going = answers == null || !answers.any((p) => p.going)
        ? null
        : {
            for (final p in answers)
              if (p.going) p.userId,
          };
    final members = [
      for (final m in roster?.members ?? const <ClubMember>[])
        if (m.status == MemberStatus.active) m,
    ];
    final entrants = [
      for (final m in members)
        if (_on(going, m.userId))
          CompEntrant(displayName: m.label, memberUserId: m.userId),
      for (final g in _guests) CompEntrant(displayName: g),
    ];
    final suggested = suggestBracket(entrants.length);
    final bracket = _bracket ?? suggested;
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
      appBar: AppBar(title: Text(l10n.compTitle)),
      body: ListView(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        children: [
          Text(l10n.compEntrants, style: theme.textTheme.titleMedium),
          for (final m in members)
            CheckboxListTile(
              key: ValueKey('comp-member-${m.userId}'),
              contentPadding: EdgeInsets.zero,
              value: _on(going, m.userId),
              title: Text(m.label),
              onChanged: (_) => setState(
                () => _flipped.contains(m.userId)
                    ? _flipped.remove(m.userId)
                    : _flipped.add(m.userId),
              ),
            ),
          for (var i = 0; i < _guests.length; i++)
            ListTile(
              key: ValueKey('comp-guest-$i'),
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
                  key: const ValueKey('comp-guest-name'),
                  controller: _guest,
                  maxLength: 100,
                  decoration: InputDecoration(labelText: l10n.compGuestName),
                  onSubmitted: (_) => _addGuest(),
                ),
              ),
              IconButton(
                key: const ValueKey('comp-guest-add'),
                tooltip: l10n.compGuestAdd,
                onPressed: _addGuest,
                icon: const Icon(Icons.person_add_alt),
              ),
            ],
          ),
          label(l10n.compTarget),
          Wrap(
            spacing: NysanaSpacing.sm,
            runSpacing: NysanaSpacing.sm,
            children: [
              for (final t in trainingTargets)
                ChoiceChip(
                  key: ValueKey('comp-target-${t.key}'),
                  label: Text(disciplineName(l10n, t.key) ?? t.key),
                  selected: _target == t.key,
                  onSelected: (_) => _pickTarget(t.key),
                ),
            ],
          ),
          const SizedBox(height: NysanaSpacing.sm),
          stepper(
            l10n.compEnds(_ends),
            _ends,
            1,
            30,
            'comp-ends',
            (v) => setState(() => _ends = v),
          ),
          stepper(
            l10n.compArrows(_arrows),
            _arrows,
            1,
            36,
            'comp-arrows',
            (v) => setState(() => _arrows = v),
          ),
          label(l10n.compFinalFormat),
          Wrap(
            spacing: NysanaSpacing.sm,
            children: [
              for (final b in BracketSize.values)
                ChoiceChip(
                  key: ValueKey('comp-bracket-${b.slots}'),
                  label: Text(bracketName(b)),
                  selected: !_ladder && bracket == b,
                  onSelected: (_) => setState(() {
                    _bracket = b;
                    _ladder = false;
                  }),
                ),
              ChoiceChip(
                key: const ValueKey('comp-ladder'),
                avatar: const Icon(Icons.stairs_outlined, size: 18),
                label: Text(l10n.compLadder),
                selected: _ladder,
                onSelected: (_) => setState(() => _ladder = true),
              ),
            ],
          ),
          const SizedBox(height: NysanaSpacing.sm),
          if (_ladder) ...[
            Text(
              l10n.compLadderSetupHint,
              key: const ValueKey('comp-ladder-setup-hint'),
              style: theme.textTheme.bodySmall,
            ),
            stepper(
              l10n.compLadderSize(_ladderSizeFor(entrants.length)),
              _ladderSizeFor(entrants.length),
              ladderMin,
              entrants.length.clamp(ladderMin, ladderMax),
              'comp-ladder-size',
              (v) => setState(() => _ladderSize = v),
            ),
          ] else ...[
            Text(
              l10n.compBracketHint(entrants.length, bracketName(suggested)),
              key: const ValueKey('comp-bracket-hint'),
              style: theme.textTheme.bodySmall,
            ),
            SwitchListTile(
              key: const ValueKey('comp-bronze'),
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.compBronze),
              value: _bronze,
              onChanged: (v) => setState(() => _bronze = v),
            ),
          ],
          const SizedBox(height: NysanaSpacing.lg),
          NysanaButton(
            key: const ValueKey('comp-start'),
            label: l10n.compStart,
            icon: Icons.play_arrow,
            onPressed: _busy ? null : () => _start(entrants),
          ),
        ],
      ),
    );
  }
}

/// «1/2», «1/4», «1/8».
String bracketName(BracketSize b) => switch (b) {
  BracketSize.semi => '1/2',
  BracketSize.quarter => '1/4',
  BracketSize.eighth => '1/8',
};
