import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../data/operator_repository.dart';
import '../../data/setup_repository.dart';
import '../../data/setup_types.dart';
import '../../l10n/generated/admin_localizations.dart';
import '../../shared/texts.dart';

/// «Новый турнир»: a draft, private tournament. Returns its id.
Future<String?> showNewTournamentDialog(BuildContext context) =>
    showDialog<String>(
      context: context,
      builder: (_) => const NewTournamentDialog(),
    );

/// `2027-03-01` → the date; anything else → null.
DateTime? parseIsoDate(String text) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(text.trim());
  if (m == null) return null;
  final d = DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  return d.month == int.parse(m[2]!) && d.day == int.parse(m[3]!) ? d : null;
}

class NewTournamentDialog extends ConsumerStatefulWidget {
  const NewTournamentDialog({super.key});

  @override
  ConsumerState<NewTournamentDialog> createState() =>
      _NewTournamentDialogState();
}

class _NewTournamentDialogState extends ConsumerState<NewTournamentDialog> {
  final _nameRu = TextEditingController();
  final _nameKk = TextEditingController();
  final _slug = TextEditingController();
  final _starts = TextEditingController();
  final _ends = TextEditingController();
  final _venue = TextEditingController();
  List<SetupOrganization>? _orgs;
  String? _org;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    ref.read(setupRepositoryProvider).organizations().then((r) {
      if (!mounted) return;
      setState(() {
        switch (r) {
          case OpOk(:final value):
            _orgs = value;
            _org = value.isEmpty ? null : value.first.id;
          case OpFailed(:final error):
            _orgs = const [];
            _error = AdminLocalizations.of(context).opError(error);
        }
      });
    });
  }

  @override
  void dispose() {
    for (final c in [_nameRu, _nameKk, _slug, _starts, _ends, _venue]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _create() async {
    final l10n = AdminLocalizations.of(context);
    final starts = parseIsoDate(_starts.text);
    final ends = parseIsoDate(_ends.text);
    if (_org == null ||
        _nameRu.text.trim().isEmpty ||
        starts == null ||
        ends == null) {
      setState(() => _error = l10n.setupNewIncomplete);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await ref
        .read(setupRepositoryProvider)
        .createTournament(
          orgId: _org!,
          slug: _slug.text.trim(),
          name: {
            'ru': _nameRu.text.trim(),
            if (_nameKk.text.trim().isNotEmpty) 'kk': _nameKk.text.trim(),
          },
          startsOn: starts,
          endsOn: ends,
          venue: _venue.text.trim(),
        );
    if (!mounted) return;
    switch (result) {
      case OpOk(:final value):
        Navigator.of(context).pop(value);
      case OpFailed(:final error):
        setState(() {
          _busy = false;
          _error = l10n.opError(error);
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    Widget field(TextEditingController c, String label, String key) => Padding(
      padding: const EdgeInsets.only(bottom: NysanaSpacing.sm),
      child: TextField(
        key: Key(key),
        controller: c,
        decoration: InputDecoration(labelText: label),
      ),
    );
    return AlertDialog(
      title: Text(l10n.setupNewTitle),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_orgs != null && _orgs!.length > 1)
                DropdownButtonFormField<String>(
                  initialValue: _org,
                  decoration: InputDecoration(labelText: l10n.setupNewOrg),
                  items: [
                    for (final o in _orgs!)
                      DropdownMenuItem(value: o.id, child: Text(o.name(lang))),
                  ],
                  onChanged: (v) => setState(() => _org = v),
                ),
              field(_nameRu, l10n.setupNewNameRu, 'setup-name-ru'),
              field(_nameKk, l10n.setupNewNameKk, 'setup-name-kk'),
              field(_slug, l10n.setupNewSlug, 'setup-slug'),
              field(_starts, l10n.setupNewStarts, 'setup-starts'),
              field(_ends, l10n.setupNewEnds, 'setup-ends'),
              field(_venue, l10n.setupNewVenue, 'setup-venue'),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const Key('setup-create'),
          onPressed: _busy || _orgs == null ? null : _create,
          child: Text(l10n.setupNewCreate),
        ),
      ],
    );
  }
}
