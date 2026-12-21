import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_core/nysana_core.dart' show isLeaguePreset;
import 'package:nysana_ui/nysana_ui.dart';

import '../broadcast/broadcast_card.dart';

import '../../data/operator_repository.dart';
import '../../data/operator_types.dart';
import '../../data/participant_list_types.dart';
import '../../data/providers.dart';
import '../../data/setup_repository.dart';
import '../../data/setup_types.dart';
import '../../l10n/generated/admin_localizations.dart';
import '../../shared/texts.dart';
import '../media/media_tab.dart';
import '../media/prize_tab.dart';

/// The tournament constructor (T22 part 1): programmes, participants,
/// targets and judges of one tournament. A programme whose qualification
/// has started is read only.
class SetupScreen extends ConsumerStatefulWidget {
  const SetupScreen({super.key, required this.tournamentId});

  final String tournamentId;

  @override
  ConsumerState<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends ConsumerState<SetupScreen> {
  String? _program;
  bool _busy = false;

  SetupRepository get _repo => ref.read(setupRepositoryProvider);

  void _reload() =>
      ref.invalidate(tournamentSetupProvider(widget.tournamentId));

  /// Runs a change, shows its failure (or [done]) and reads the setup again.
  Future<void> _run<T>(
    Future<OpResult<T>> Function() call, {
    String Function(T value)? done,
  }) async {
    setState(() => _busy = true);
    final result = await call();
    if (!mounted) return;
    setState(() => _busy = false);
    final l10n = AdminLocalizations.of(context);
    final text = switch (result) {
      OpOk(:final value) => done?.call(value),
      OpFailed(:final error) => l10n.opError(error),
    };
    if (text != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    final body = switch (ref.watch(
      tournamentSetupProvider(widget.tournamentId),
    )) {
      AsyncData(value: OpOk(:final value)) => _content(context, value, lang),
      AsyncData(value: OpFailed(:final error)) => ErrorBanner(
        message: l10n.opError(error),
        onRetry: _reload,
      ),
      AsyncError() => ErrorBanner(onRetry: _reload),
      _ => const Center(child: CircularProgressIndicator()),
    };
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: NysanaSizes.contentMaxWidth,
        ),
        child: Padding(
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          child: body,
        ),
      ),
    );
  }

  Widget _content(BuildContext context, TournamentSetup s, String lang) {
    final l10n = AdminLocalizations.of(context);
    final t = s.tournament;
    final program =
        s.programs.where((p) => p.competitionId == _program).firstOrNull ??
        s.programs.firstOrNull;
    return DefaultTabController(
      length: 7,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(t.name(lang), style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: NysanaSpacing.xs),
          Text(
            [
              '${l10n.date(t.startsOn)} – ${l10n.date(t.endsOn)}',
              if (t.venue.isNotEmpty) t.venue,
              t.slug,
              l10n.setupStatus(t.status),
            ].join(' · '),
          ),
          const SizedBox(height: NysanaSpacing.md),
          TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: l10n.setupTabPrograms),
              Tab(text: l10n.setupTabEntries),
              Tab(text: l10n.setupTabTargets),
              Tab(text: l10n.setupTabStaff),
              Tab(text: l10n.setupTabMedia),
              Tab(text: l10n.setupTabPrizes),
              Tab(text: l10n.arenaBroadcast),
            ],
          ),
          const SizedBox(height: NysanaSpacing.md),
          Expanded(
            child: TabBarView(
              children: [
                _programs(context, s, lang),
                _withProgram(context, s, program, lang, _entries),
                _withProgram(context, s, program, lang, _targets),
                _staff(context, s, lang),
                MediaTab(tournamentId: widget.tournamentId),
                PrizeTab(
                  tournamentId: widget.tournamentId,
                  programs: {
                    for (final p in s.programs)
                      p.competitionId: _programName(p, lang, l10n),
                  },
                ),
                ListView(
                  children: [BroadcastCard(tournamentId: widget.tournamentId)],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _programName(SetupProgram p, String lang, AdminLocalizations l10n) =>
      '${p.presetName(lang)} · ${l10n.setupCategory(p.category)}';

  Widget _programs(BuildContext context, TournamentSetup s, String lang) {
    final l10n = AdminLocalizations.of(context);
    return ListView(
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            key: const Key('setup-add-program'),
            onPressed: _busy ? null : () => _addProgram(context, s),
            icon: const Icon(Icons.add),
            label: Text(l10n.setupAddProgram),
          ),
        ),
        if (s.programs.isEmpty)
          EmptyState(icon: Icons.flag_outlined, title: l10n.setupNoPrograms),
        for (final p in s.programs)
          ListTile(
            key: ValueKey('setup-console-${p.competitionId}'),
            onTap: () => context.go('/console/${p.competitionId}'),
            title: Text(_programName(p, lang, l10n)),
            leading: const Icon(Icons.flag_outlined),
            subtitle: Text(
              [
                l10n.setupEntriesCount(p.entries.length),
                if (p.started) l10n.setupStarted,
              ].join(' · '),
            ),
            trailing: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                IconButton(
                  tooltip: l10n.consoleTitle,
                  onPressed: () => context.go('/console/${p.competitionId}'),
                  icon: const Icon(Icons.gavel_outlined),
                ),
                if (!p.started && p.entries.isEmpty)
                  IconButton(
                    tooltip: l10n.setupRemove,
                    icon: const Icon(Icons.delete_outline),
                    onPressed: _busy
                        ? null
                        : () =>
                              _run(() => _repo.removeProgram(p.competitionId)),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _addProgram(BuildContext context, TournamentSetup s) async {
    final l10n = AdminLocalizations.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    var preset = setupPresets.first.key;
    var category = SetupCategory.men;
    var league = SetupCategory.leagues.first;
    bool isLeague(String key) =>
        isLeaguePreset(setupPresets.firstWhere((p) => p.key == key).params);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, set) => AlertDialog(
          title: Text(l10n.setupAddProgram),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButton<String>(
                key: const Key('setup-preset'),
                value: preset,
                items: [
                  for (final p in setupPresets)
                    DropdownMenuItem(
                      value: p.key,
                      child: Text(p.name[lang] ?? p.name['ru'] ?? p.key),
                    ),
                ],
                onChanged: (v) => set(() => preset = v ?? preset),
              ),
              const SizedBox(height: NysanaSpacing.md),
              SegmentedButton<SetupCategory>(
                segments: [
                  for (final c in SetupCategory.values)
                    ButtonSegment(value: c, label: Text(l10n.setupCategory(c))),
                ],
                selected: {category},
                onSelectionChanged: (v) => set(() => category = v.first),
              ),
              if (isLeague(preset)) ...[
                const SizedBox(height: NysanaSpacing.md),
                DropdownButton<String>(
                  key: const Key('setup-league'),
                  value: league,
                  items: [
                    for (final l in SetupCategory.leagues)
                      DropdownMenuItem(
                        value: l,
                        child: Text(l10n.setupLeague(l)),
                      ),
                  ],
                  onChanged: (v) => set(() => league = v ?? league),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              key: const Key('setup-add-program-ok'),
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(l10n.setupAdd),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final chosen = isLeague(preset) ? category.inLeague(league) : category;
    await _run(() => _repo.addProgram(s.tournament.id, preset, chosen));
  }

  Widget _withProgram(
    BuildContext context,
    TournamentSetup s,
    SetupProgram? program,
    String lang,
    Widget Function(BuildContext, TournamentSetup, SetupProgram, String) body,
  ) {
    final l10n = AdminLocalizations.of(context);
    if (program == null) {
      return EmptyState(icon: Icons.flag_outlined, title: l10n.setupNoPrograms);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (s.programs.length > 1)
          Align(
            alignment: Alignment.centerLeft,
            child: DropdownButton<String>(
              key: const Key('setup-program'),
              value: program.competitionId,
              items: [
                for (final p in s.programs)
                  DropdownMenuItem(
                    value: p.competitionId,
                    child: Text(_programName(p, lang, l10n)),
                  ),
              ],
              onChanged: (v) => setState(() => _program = v),
            ),
          ),
        if (program.started)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: NysanaSpacing.sm),
            child: Text(l10n.setupStartedReadOnly),
          ),
        Expanded(child: body(context, s, program, lang)),
      ],
    );
  }

  Widget _entries(
    BuildContext context,
    TournamentSetup s,
    SetupProgram p,
    String lang,
  ) {
    final l10n = AdminLocalizations.of(context);
    final open = !p.started && !_busy;
    return ListView(
      children: [
        if (!p.started)
          Wrap(
            spacing: NysanaSpacing.sm,
            children: [
              FilledButton.icon(
                key: const Key('setup-from-list'),
                onPressed: open ? () => _fromList(context, p) : null,
                icon: const Icon(Icons.table_view_outlined),
                label: Text(l10n.setupFromList),
              ),
              OutlinedButton.icon(
                key: const Key('setup-add-person'),
                onPressed: open
                    ? () async {
                        final person = await _pickPerson(context);
                        if (person == null) return;
                        await _run(
                          () => _repo.addEntry(p.competitionId, person.id),
                        );
                      }
                    : null,
                icon: const Icon(Icons.person_add_alt),
                label: Text(l10n.setupAddPerson),
              ),
            ],
          ),
        if (p.entries.isEmpty)
          EmptyState(icon: Icons.group_outlined, title: l10n.setupNoEntries),
        for (final e in p.entries)
          ListTile(
            title: Text(e.name),
            subtitle: Text(
              [
                e.nysanaId,
                if (e.country != null) e.country!,
                if (e.target != null) '${e.target}${e.position}',
              ].join(' · '),
            ),
            trailing: p.started
                ? null
                : IconButton(
                    tooltip: l10n.setupRemove,
                    icon: const Icon(Icons.close),
                    onPressed: open
                        ? () => _run(() => _repo.removeEntry(e.entryId))
                        : null,
                  ),
          ),
      ],
    );
  }

  Future<void> _fromList(BuildContext context, SetupProgram p) async {
    final l10n = AdminLocalizations.of(context);
    final lists = await ref.read(participantListsProvider.future);
    if (!context.mounted) return;
    final value = switch (lists) {
      OpOk(:final value) => value,
      OpFailed() => const <ParticipantListSummary>[],
    };
    final listId = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(l10n.setupFromList),
        children: [
          if (value.isEmpty)
            Padding(
              padding: const EdgeInsets.all(NysanaSpacing.lg),
              child: Text(l10n.setupNoLists),
            ),
          for (final l in value)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(l.id),
              child: Text('${l.title} · ${l.rows}'),
            ),
        ],
      ),
    );
    if (listId == null) return;
    await _run(
      () => _repo.addFromList(p.competitionId, listId),
      done: (r) =>
          l10n.setupListResult(r.added, r.existing, r.wrongSex, r.noSex),
    );
  }

  Future<PersonBrief?> _pickPerson(BuildContext context) =>
      showDialog<PersonBrief>(
        context: context,
        builder: (_) => const _PersonPicker(),
      );

  Widget _targets(
    BuildContext context,
    TournamentSetup s,
    SetupProgram p,
    String lang,
  ) {
    final l10n = AdminLocalizations.of(context);
    final open = !p.started && !_busy;
    final unplaced = [
      for (final e in p.entries)
        if (e.target == null) e,
    ];
    Widget chip(SetupEntry e) => ActionChip(
      key: Key('setup-place-${e.entryId}'),
      label: Text(e.target == null ? e.name : '${e.position} · ${e.name}'),
      onPressed: open ? () => _setPlace(context, e) : null,
    );
    return ListView(
      children: [
        if (!p.started)
          Wrap(
            spacing: NysanaSpacing.sm,
            children: [
              FilledButton(
                key: const Key('setup-targets-auto'),
                onPressed: open
                    ? () => _run(() => _repo.placeInOrder(p.competitionId))
                    : null,
                child: Text(l10n.setupPlaceInOrder(4)),
              ),
              OutlinedButton(
                key: const Key('setup-targets-auto-2'),
                onPressed: open
                    ? () => _run(
                        () => _repo.placeInOrder(p.competitionId, perTarget: 2),
                      )
                    : null,
                child: Text(l10n.setupPlaceInOrder(2)),
              ),
            ],
          ),
        for (var t = 1; t <= p.targetCount; t++)
          Padding(
            padding: const EdgeInsets.only(top: NysanaSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.setupTarget(t),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: NysanaSpacing.xs),
                Wrap(
                  spacing: NysanaSpacing.xs,
                  runSpacing: NysanaSpacing.xs,
                  children: [
                    for (final e in p.entries)
                      if (e.target == t) chip(e),
                  ],
                ),
              ],
            ),
          ),
        if (unplaced.isNotEmpty) ...[
          const SizedBox(height: NysanaSpacing.md),
          Text(l10n.setupUnplaced),
          Wrap(
            spacing: NysanaSpacing.xs,
            children: [for (final e in unplaced) chip(e)],
          ),
        ],
      ],
    );
  }

  Future<void> _setPlace(BuildContext context, SetupEntry e) async {
    final place = await showDialog<(int, String)>(
      context: context,
      builder: (_) => _PlaceDialog(entry: e),
    );
    if (place == null) return;
    await _run(() => _repo.setPlace(e.entryId, place.$1, place.$2));
  }

  Widget _staff(BuildContext context, TournamentSetup s, String lang) {
    final l10n = AdminLocalizations.of(context);
    String scope(SetupStaff a) {
      final p = s.programs
          .where((p) => p.competitionId == a.competitionId)
          .firstOrNull;
      if (p == null) return '';
      return '${_programName(p, lang, l10n)} · '
          '${a.targets.isEmpty ? l10n.setupWholeProgram : l10n.setupTargets(a.targets.join(', '))}';
    }

    return ListView(
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            key: const Key('setup-add-staff'),
            onPressed: _busy ? null : () => _addStaff(context, s),
            icon: const Icon(Icons.badge_outlined),
            label: Text(l10n.setupAddStaff),
          ),
        ),
        if (s.staff.isEmpty)
          EmptyState(icon: Icons.badge_outlined, title: l10n.setupNoStaff),
        for (final a in s.staff)
          ListTile(
            title: Text('${l10n.setupRole(a.role)} · ${a.name}'),
            subtitle: Text(
              [
                if (a.nysanaNo != null) 'KZ-${a.nysanaNo}',
                if (a.role == 'judge') scope(a),
              ].join(' · '),
            ),
            trailing: IconButton(
              tooltip: l10n.setupRemove,
              icon: const Icon(Icons.close),
              onPressed: _busy
                  ? null
                  : () => _run(() => _repo.revokeStaff(a.assignmentId)),
            ),
          ),
      ],
    );
  }

  Future<void> _addStaff(BuildContext context, TournamentSetup s) async {
    final l10n = AdminLocalizations.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    final person = await _pickPerson(context);
    if (person == null || !context.mounted) return;
    var role = 'judge';
    var program = s.programs.firstOrNull;
    final targets = <int>{};
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, set) => AlertDialog(
          title: Text('${person.displayName} · ${person.nysanaNo}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButton<String>(
                key: const Key('setup-role'),
                value: role,
                items: [
                  for (final r in setupRoles)
                    DropdownMenuItem(value: r, child: Text(l10n.setupRole(r))),
                ],
                onChanged: (v) => set(() => role = v ?? role),
              ),
              if (role == 'judge' && program != null) ...[
                DropdownButton<String>(
                  value: program!.competitionId,
                  items: [
                    for (final p in s.programs)
                      DropdownMenuItem(
                        value: p.competitionId,
                        child: Text(_programName(p, lang, l10n)),
                      ),
                  ],
                  onChanged: (v) => set(() {
                    program = s.programs.firstWhere(
                      (p) => p.competitionId == v,
                    );
                    targets.clear();
                  }),
                ),
                Text(l10n.setupTargetsLabel),
                Wrap(
                  spacing: NysanaSpacing.xs,
                  children: [
                    for (var t = 1; t <= program!.targetCount; t++)
                      FilterChip(
                        key: Key('setup-judge-target-$t'),
                        label: Text('$t'),
                        selected: targets.contains(t),
                        onSelected: (on) =>
                            set(() => on ? targets.add(t) : targets.remove(t)),
                      ),
                  ],
                ),
                if (program!.targetCount == 0) Text(l10n.setupPlaceFirst),
                if (targets.isEmpty) Text(l10n.setupTargetsNone),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              key: const Key('setup-staff-ok'),
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(l10n.setupAdd),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final judge = role == 'judge';
    await _run(
      () => _repo.assignStaff(
        s.tournament.id,
        person.id,
        role,
        competitionId: judge ? program?.competitionId : null,
        targets: judge ? (targets.toList()..sort()) : null,
      ),
    );
  }
}

/// Finds a person by Nysana ID or name (the console's own search).
class _PersonPicker extends ConsumerStatefulWidget {
  const _PersonPicker();

  @override
  ConsumerState<_PersonPicker> createState() => _PersonPickerState();
}

class _PersonPickerState extends ConsumerState<_PersonPicker> {
  final _query = TextEditingController();
  List<PersonBrief>? _found;
  String? _error;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _query.text.trim();
    if (q.isEmpty) return;
    final lang = Localizations.localeOf(context).languageCode;
    final r = await ref
        .read(operatorRepositoryProvider)
        .findPeople(q, languageCode: lang);
    if (!mounted) return;
    setState(() {
      switch (r) {
        case OpOk(:final value):
          _found = [
            for (final p in value)
              if (p.mergedInto == null && !p.anonymized) p,
          ];
          _error = null;
        case OpFailed(:final error):
          _error = AdminLocalizations.of(context).opError(error);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.setupFindPerson),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('setup-person-query'),
              controller: _query,
              decoration: InputDecoration(
                labelText: l10n.setupFindPersonHint,
                suffixIcon: IconButton(
                  icon: const Icon(Icons.search),
                  onPressed: _search,
                ),
              ),
              onSubmitted: (_) => _search(),
            ),
            if (_error != null) Text(_error!),
            if (_found != null && _found!.isEmpty) Text(l10n.setupNobodyFound),
            for (final p in _found ?? const <PersonBrief>[])
              ListTile(
                key: Key('setup-person-${p.id}'),
                title: Text(p.displayName),
                subtitle: Text(
                  [p.nysanaNo, if (p.country != null) p.country!].join(' · '),
                ),
                onTap: () => Navigator.of(context).pop(p),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
      ],
    );
  }
}

/// A target number and a position A–D for one participant.
class _PlaceDialog extends StatefulWidget {
  const _PlaceDialog({required this.entry});

  final SetupEntry entry;

  @override
  State<_PlaceDialog> createState() => _PlaceDialogState();
}

class _PlaceDialogState extends State<_PlaceDialog> {
  late final _target = TextEditingController(
    text: '${widget.entry.target ?? 1}',
  );
  late String _position = widget.entry.position ?? 'A';

  @override
  void dispose() {
    _target.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    return AlertDialog(
      title: Text(widget.entry.name),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: const Key('setup-place-target'),
            controller: _target,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: l10n.setupTargetLabel),
          ),
          const SizedBox(height: NysanaSpacing.md),
          SegmentedButton<String>(
            segments: [
              for (final pos in const ['A', 'B', 'C', 'D'])
                ButtonSegment(value: pos, label: Text(pos)),
            ],
            selected: {_position},
            onSelectionChanged: (v) => setState(() => _position = v.first),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const Key('setup-place-ok'),
          onPressed: () {
            final n = int.tryParse(_target.text.trim());
            if (n == null) return;
            Navigator.of(context).pop((n, _position));
          },
          child: Text(l10n.setupSave),
        ),
      ],
    );
  }
}
