import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../data/operator_repository.dart';
import '../../data/participant_list_types.dart';
import '../../data/participant_lists_repository.dart';
import '../../data/providers.dart';
import '../../l10n/generated/admin_localizations.dart';
import '../../shared/files/file_access.dart';
import '../../shared/preferences.dart';
import '../../shared/texts.dart';
import 'lists_screen.dart';
import 'sheet_files.dart';
import 'sheet_parser.dart';

/// What to do with a row: a new profile ([personId] null) or an existing
/// person.
typedef RowChoice = ({String? personId});

/// The decision a row starts with: no look-alikes — a new profile; exactly
/// one look-alike born the same year — that person; otherwise the operator
/// decides (null).
RowChoice? defaultChoice(List<MatchCandidate>? candidates) {
  if (candidates == null || candidates.isEmpty) return (personId: null);
  final sameYear = [
    for (final c in candidates)
      if (c.yearMatch) c,
  ];
  return sameYear.length == 1 ? (personId: sameYear.single.person.id) : null;
}

/// «Загрузить список»: pick the file → check its rows → compare with the
/// registry → pick new or existing where unsure → create.
class ImportScreen extends ConsumerStatefulWidget {
  const ImportScreen({super.key, this.today});

  /// Fixes "today" for tests (birth dates in the future are errors).
  final DateTime? today;

  @override
  ConsumerState<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends ConsumerState<ImportScreen> {
  final _title = TextEditingController();
  String? _fileName;
  SheetFileError? _fileError;
  ParsedSheet? _sheet;
  Map<int, List<MatchCandidate>>? _matches;
  final Map<int, RowChoice?> _choices = {};
  bool _busy = false;
  OpFailed<Object?>? _failure;

  /// One id per opened file: a repeated "Create" after a lost answer is
  /// refused by the server instead of creating everyone twice.
  String _listId = _newUuid();

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  String get _language => ref.read(appLocaleProvider).languageCode;

  Future<void> _pick() async {
    final file = await ref.read(fileAccessProvider).pick(accept: '.xlsx,.csv');
    if (file == null || !mounted) return;
    final read = readParticipantFile(
      file.name,
      file.bytes,
      today: widget.today,
    );
    setState(() {
      _fileName = file.name;
      _matches = null;
      _choices.clear();
      _failure = null;
      _listId = _newUuid();
      switch (read) {
        case SheetFileOk(:final sheet):
          _sheet = sheet;
          _fileError = null;
          _title.text = file.name.replaceAll(
            RegExp(r'\.(xlsx|csv|txt)$', caseSensitive: false),
            '',
          );
        case SheetFileFailed(:final error):
          _sheet = null;
          _fileError = error;
      }
    });
  }

  Future<void> _match() async {
    final sheet = _sheet!;
    setState(() {
      _busy = true;
      _failure = null;
    });
    final result = await ref.read(participantListsRepositoryProvider).match([
      for (final r in sheet.valid) r.toMatchJson(),
    ], languageCode: _language);
    if (!mounted) return;
    setState(() {
      _busy = false;
      switch (result) {
        case OpOk(:final value):
          _matches = value;
          _choices
            ..clear()
            ..addAll({
              for (final r in sheet.valid)
                r.rowNo: defaultChoice(value[r.rowNo]),
            });
        case final OpFailed<Object?> f:
          _failure = f;
      }
    });
  }

  Future<void> _create() async {
    final sheet = _sheet!;
    setState(() {
      _busy = true;
      _failure = null;
    });
    final result = await ref
        .read(participantListsRepositoryProvider)
        .import(
          listId: _listId,
          title: _title.text.trim(),
          rows: [
            for (final r in sheet.valid)
              r.toImportJson(personId: _choices[r.rowNo]?.personId),
          ],
          languageCode: _language,
        );
    if (!mounted) return;
    switch (result) {
      case OpOk(:final value):
        ref.invalidate(participantListsProvider);
        context.go('/lists/${value.id}');
      case final OpFailed<Object?> f:
        setState(() {
          _busy = false;
          _failure = f;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    final sheet = _sheet;
    final matches = _matches;
    final unresolved = sheet == null || matches == null
        ? 0
        : sheet.valid.where((r) => _choices[r.rowNo] == null).length;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: NysanaSizes.contentMaxWidth,
        ),
        child: ListView(
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: l10n.back,
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => context.go('/lists'),
                ),
                const SizedBox(width: NysanaSpacing.sm),
                Expanded(
                  child: Text(
                    l10n.importTitle,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: NysanaSpacing.sm),
            Text(l10n.importHowTo),
            const SizedBox(height: NysanaSpacing.lg),
            Wrap(
              spacing: NysanaSpacing.sm,
              runSpacing: NysanaSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                NysanaButton(
                  label: _fileName == null
                      ? l10n.importPick
                      : l10n.importPickAnother,
                  icon: Icons.upload_file,
                  variant: _fileName == null
                      ? NysanaButtonVariant.primary
                      : NysanaButtonVariant.secondary,
                  onPressed: _busy ? null : _pick,
                ),
                const TemplateButton(),
                if (_fileName case final name?) Text(name),
              ],
            ),
            if (_fileError case final error?) ...[
              const SizedBox(height: NysanaSpacing.lg),
              _Notice(text: l10n.sheetFileError(error), error: true),
            ],
            if (sheet != null) ...[
              const SizedBox(height: NysanaSpacing.lg),
              if (!sheet.hasBirthColumn)
                _Notice(text: l10n.importNoBirthColumn, error: true),
              Text(
                l10n.importSummary(
                  sheet.rows.length,
                  sheet.valid.length,
                  sheet.invalid.length,
                ),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (sheet.invalid.isNotEmpty) ...[
                const SizedBox(height: NysanaSpacing.sm),
                _Notice(text: l10n.importInvalidHint, error: true),
                for (final r in sheet.invalid)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    leading: const Icon(Icons.error_outline),
                    title: Text(
                      '${l10n.rowNo(r.rowNo)} · '
                      '${r.displayName.isEmpty ? '—' : r.displayName}',
                    ),
                    subtitle: Text(r.issues.map(l10n.rowIssue).join(' · ')),
                  ),
              ],
              const SizedBox(height: NysanaSpacing.lg),
              NysanaTextField(
                label: l10n.importListTitle,
                hint: l10n.importListTitleHint,
                controller: _title,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: NysanaSpacing.lg),
              if (matches == null)
                NysanaButton(
                  label: l10n.importMatch(sheet.valid.length),
                  icon: Icons.manage_search,
                  loading: _busy,
                  onPressed: sheet.valid.isEmpty ? null : _match,
                ),
            ],
            if (_failure case final f?) ...[
              const SizedBox(height: NysanaSpacing.lg),
              _Notice(
                text: f.row == null
                    ? l10n.opError(f.error)
                    : '${l10n.rowNo(f.row!)}: ${l10n.opError(f.error)}',
                error: true,
              ),
            ],
            if (sheet != null && matches != null) ...[
              Text(
                l10n.importMatched(
                  matches.length,
                  sheet.valid.length - matches.length,
                ),
              ),
              const SizedBox(height: NysanaSpacing.md),
              for (final r in sheet.valid)
                _RowDecision(
                  row: r,
                  candidates: matches[r.rowNo] ?? const [],
                  choice: _choices[r.rowNo],
                  onChoice: (c) => setState(() => _choices[r.rowNo] = c),
                ),
              const SizedBox(height: NysanaSpacing.lg),
              if (unresolved > 0)
                _Notice(text: l10n.importUnresolved(unresolved), error: false),
              const SizedBox(height: NysanaSpacing.sm),
              NysanaButton(
                label: l10n.importCreate(sheet.valid.length),
                icon: Icons.badge_outlined,
                loading: _busy,
                onPressed: unresolved == 0 && _title.text.trim().isNotEmpty
                    ? _create
                    : null,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A row of the file and, when the registry has look-alikes, the choice
/// between them and a new profile.
class _RowDecision extends StatelessWidget {
  const _RowDecision({
    required this.row,
    required this.candidates,
    required this.choice,
    required this.onChoice,
  });

  final SheetRow row;
  final List<MatchCandidate> candidates;
  final RowChoice? choice;
  final ValueChanged<RowChoice> onChoice;

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    final details = [
      if (row.birthDate case final d?)
        l10n.date(d)
      else if (row.birthYear case final y?)
        l10n.bornIn('$y'),
      if (row.sex case final s?) l10n.sexShort(s),
      ?row.region,
      ?row.team,
    ].join(' · ');
    final title = Text('${l10n.rowNo(row.rowNo)} · ${row.displayName}');
    if (candidates.isEmpty) {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        leading: const Icon(Icons.person_add_alt),
        title: title,
        subtitle: Text('$details\n${l10n.importNew}'),
      );
    }
    return Card(
      margin: const EdgeInsets.symmetric(vertical: NysanaSpacing.xs),
      child: Padding(
        padding: const EdgeInsets.all(NysanaSpacing.md),
        child: RadioGroup<String>(
          groupValue: choice == null ? null : (choice!.personId ?? ''),
          onChanged: (v) =>
              onChoice((personId: v == null || v.isEmpty ? null : v)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    choice == null
                        ? Icons.help_outline
                        : Icons.check_circle_outline,
                  ),
                  const SizedBox(width: NysanaSpacing.sm),
                  Expanded(child: title),
                ],
              ),
              Text(details),
              const SizedBox(height: NysanaSpacing.xs),
              for (final c in candidates)
                RadioListTile<String>(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: c.person.id,
                  title: Text(
                    '${l10n.importSame} ${c.person.nysanaNo} · ${c.person.displayName}',
                  ),
                  subtitle: Text(
                    [
                      if (c.person.birthYear case final y?) l10n.bornIn('$y'),
                      if (c.yearMatch) l10n.importYearMatch,
                      if (c.person.owned) l10n.chipOwned,
                      if (c.person.isMinor) l10n.chipMinor,
                    ].join(' · '),
                  ),
                ),
              RadioListTile<String>(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: '',
                title: Text(l10n.importNewAnyway),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text, required this.error});

  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: NysanaSpacing.sm),
      padding: const EdgeInsets.all(NysanaSpacing.md),
      decoration: BoxDecoration(
        color: error ? scheme.errorContainer : scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(NysanaSpacing.sm),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: error ? scheme.onErrorContainer : scheme.onSecondaryContainer,
        ),
      ),
    );
  }
}

String _newUuid() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
      '${h.substring(16, 20)}-${h.substring(20)}';
}
