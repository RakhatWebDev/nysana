import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../../l10n/generated/nysana_app_localizations.dart';
import '../../../shared/club_calendar.dart';
import 'club_providers.dart';
import 'club_text.dart';

/// «Пн, Ср» in the UI language.
String weekdaysText(BuildContext context, Set<int> days) {
  final locale = Localizations.localeOf(context).toLanguageTag();
  // 2024-01-01 was a Monday.
  return [
    for (final d in days.toList()..sort())
      DateFormat.E(locale).format(DateTime(2024, 1, d)),
  ].join(', ');
}

/// «вт, 15 дек., 19:00».
String _sessionText(BuildContext context, DateTime start) {
  final locale = Localizations.localeOf(context).toLanguageTag();
  return '${DateFormat.MMMEd(locale).format(start)}, '
      '${DateFormat.Hm(locale).format(start)}';
}

/// «Расписание» on the club page: the recurring trainings, the next ones
/// with cancelled days, and for the head and leaders adding, editing,
/// deleting a row and cancelling one day.
class ClubScheduleSection extends ConsumerWidget {
  const ClubScheduleSection({
    required this.clubId,
    required this.canEdit,
    super.key,
  });

  final String clubId;
  final bool canEdit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final rows = ref.watch(clubScheduleProvider(clubId)).value;
    if (rows == null) return const SizedBox.shrink();
    final now = ref.watch(clockProvider)();
    final next = upcomingSessions(rows, now).take(4).toList();
    return Column(
      key: const ValueKey('club-schedule'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: NysanaSpacing.lg),
        Text(l10n.clubSchedule, style: theme.textTheme.titleMedium),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: NysanaSpacing.xs),
            child: Text(
              l10n.clubScheduleEmpty,
              key: const ValueKey('club-schedule-empty'),
              style: theme.textTheme.bodySmall,
            ),
          ),
        for (final t in rows)
          ListTile(
            key: ValueKey('club-schedule-${t.id}'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event_repeat),
            title: Text('${weekdaysText(context, t.weekdays)} · ${t.time}'),
            subtitle: t.place.isEmpty && t.note.isEmpty
                ? null
                : Text(
                    [t.place, t.note].where((s) => s.isNotEmpty).join(' · '),
                  ),
            trailing: canEdit ? const Icon(Icons.edit_outlined) : null,
            onTap: canEdit ? () => _edit(context, ref, t) : null,
          ),
        if (next.isNotEmpty) ...[
          const SizedBox(height: NysanaSpacing.sm),
          Text(l10n.clubScheduleNext, style: theme.textTheme.labelLarge),
          for (final s in next)
            ListTile(
              key: ValueKey(
                'club-session-${s.training.id}-'
                '${s.start.month}-${s.start.day}',
              ),
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(
                _sessionText(context, s.start),
                style: s.cancelled
                    ? const TextStyle(decoration: TextDecoration.lineThrough)
                    : null,
              ),
              subtitle: s.cancelled ? Text(l10n.clubScheduleCancelled) : null,
              trailing: canEdit
                  ? IconButton(
                      key: ValueKey(
                        'club-session-toggle-${s.training.id}-'
                        '${s.start.month}-${s.start.day}',
                      ),
                      tooltip: s.cancelled
                          ? l10n.clubScheduleRestoreDay
                          : l10n.clubScheduleCancelDay,
                      icon: Icon(
                        s.cancelled ? Icons.event_available : Icons.event_busy,
                      ),
                      onPressed: () => _run(
                        context,
                        ref,
                        (r) => r.skipDay(
                          clubId,
                          s.training.id,
                          s.day,
                          skip: !s.cancelled,
                        ),
                      ),
                    )
                  : null,
            ),
        ],
        if (canEdit) ...[
          const SizedBox(height: NysanaSpacing.sm),
          NysanaButton(
            key: const ValueKey('club-schedule-add'),
            label: l10n.clubScheduleAdd,
            icon: Icons.add,
            variant: NysanaButtonVariant.secondary,
            onPressed: () => _edit(context, ref, null),
          ),
          Padding(
            padding: const EdgeInsets.only(top: NysanaSpacing.xs),
            child: Text(
              l10n.clubScheduleHint,
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ],
    );
  }

  /// Runs [call]; on success reloads the schedules (the club page's and
  /// the reminders'), on failure says why.
  Future<bool> _run(
    BuildContext context,
    WidgetRef ref,
    Future<void> Function(ClubRepository) call,
  ) async {
    final l10n = NysanaAppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await call(ref.read(clubRepositoryProvider));
      ref
        ..invalidate(clubScheduleProvider(clubId))
        ..invalidate(myClubSchedulesProvider);
      return true;
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            e == ClubError.notLead
                ? l10n.clubErrorNotLead
                : e == ClubError.invalid
                ? l10n.clubScheduleInvalid
                : clubErrorText(l10n, e),
          ),
        ),
      );
      return false;
    }
  }

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    ClubTraining? row,
  ) async {
    final result = await showModalBottomSheet<_EditResult>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ScheduleForm(row: row),
    );
    if (result == null || !context.mounted) return;
    await _run(context, ref, switch (result) {
      _Delete() => (r) => r.deleteSchedule(clubId, row!.id),
      _Save(:final days, :final time, :final place, :final note) =>
        (r) => r.saveSchedule(
          clubId,
          id: row?.id,
          weekdays: days,
          time: time,
          place: place,
          note: note,
        ),
    });
  }
}

sealed class _EditResult {
  const _EditResult();
}

final class _Delete extends _EditResult {
  const _Delete();
}

final class _Save extends _EditResult {
  const _Save(this.days, this.time, this.place, this.note);
  final Set<int> days;
  final String time;
  final String place;
  final String note;
}

/// `HH:MM` from «19:00», «7:30», «19.00»; `null` if it is not a time.
String? parseClubTime(String raw) {
  final m = RegExp(r'^\s*(\d{1,2})[:.](\d{2})\s*$').firstMatch(raw);
  if (m == null) return null;
  final h = int.parse(m[1]!);
  final min = int.parse(m[2]!);
  if (h > 23 || min > 59) return null;
  return '${h.toString().padLeft(2, '0')}:${min.toString().padLeft(2, '0')}';
}

class _ScheduleForm extends StatefulWidget {
  const _ScheduleForm({this.row});

  final ClubTraining? row;

  @override
  State<_ScheduleForm> createState() => _ScheduleFormState();
}

class _ScheduleFormState extends State<_ScheduleForm> {
  late final Set<int> _days = {...?widget.row?.weekdays};
  late final _time = TextEditingController(text: widget.row?.time ?? '');
  late final _place = TextEditingController(text: widget.row?.place ?? '');
  late final _note = TextEditingController(text: widget.row?.note ?? '');
  var _tried = false;

  @override
  void dispose() {
    _time.dispose();
    _place.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final time = parseClubTime(_time.text);
    final valid = _days.isNotEmpty && time != null;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.clubScheduleEditTitle, style: theme.textTheme.titleLarge),
            const SizedBox(height: NysanaSpacing.md),
            Text(l10n.clubScheduleDays, style: theme.textTheme.labelLarge),
            Wrap(
              spacing: NysanaSpacing.xs,
              children: [
                for (var d = 1; d <= 7; d++)
                  FilterChip(
                    key: ValueKey('club-schedule-day-$d'),
                    label: Text(weekdaysText(context, {d})),
                    selected: _days.contains(d),
                    onSelected: (on) => setState(() {
                      if (on) {
                        _days.add(d);
                      } else {
                        _days.remove(d);
                      }
                    }),
                  ),
              ],
            ),
            const SizedBox(height: NysanaSpacing.md),
            TextField(
              key: const ValueKey('club-schedule-time'),
              controller: _time,
              keyboardType: TextInputType.datetime,
              decoration: InputDecoration(labelText: l10n.clubScheduleTime),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: NysanaSpacing.sm),
            TextField(
              key: const ValueKey('club-schedule-place'),
              controller: _place,
              maxLength: 80,
              decoration: InputDecoration(labelText: l10n.clubSchedulePlace),
            ),
            TextField(
              key: const ValueKey('club-schedule-note'),
              controller: _note,
              maxLength: 120,
              decoration: InputDecoration(labelText: l10n.clubScheduleNote),
            ),
            if (_tried && !valid)
              Text(
                l10n.clubScheduleInvalid,
                key: const ValueKey('club-schedule-invalid'),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            const SizedBox(height: NysanaSpacing.md),
            NysanaButton(
              key: const ValueKey('club-schedule-save'),
              label: l10n.clubScheduleSave,
              onPressed: () {
                if (!valid) {
                  setState(() => _tried = true);
                  return;
                }
                Navigator.of(context).pop(
                  _Save(
                    {..._days},
                    time,
                    _place.text.trim(),
                    _note.text.trim(),
                  ),
                );
              },
            ),
            if (widget.row != null)
              NysanaButton(
                key: const ValueKey('club-schedule-delete'),
                label: l10n.clubScheduleDelete,
                variant: NysanaButtonVariant.text,
                onPressed: () => Navigator.of(context).pop(const _Delete()),
              ),
          ],
        ),
      ),
    );
  }
}
