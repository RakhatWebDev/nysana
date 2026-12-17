import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../../l10n/generated/nysana_app_localizations.dart';
import '../../../shared/club_calendar.dart';
import 'club_events_section.dart';
import 'club_providers.dart';
import 'club_text.dart';

/// One club event (`/training/club/:id/event/:eventId`, T39): when and
/// where, «Иду / Не иду», «Что взять» with ticks on this phone, who
/// answered; head and leaders change, cancel or delete it, and start the
/// club competition of a tournament with those who are going.
class ClubEventScreen extends ConsumerStatefulWidget {
  const ClubEventScreen({
    required this.clubId,
    required this.eventId,
    super.key,
  });

  final String clubId;
  final String eventId;

  @override
  ConsumerState<ClubEventScreen> createState() => _ClubEventScreenState();
}

class _ClubEventScreenState extends ConsumerState<ClubEventScreen> {
  late Set<String> _ticked = ref
      .read(packingTicksProvider)
      .load(widget.eventId);

  /// My answer while the server takes it, so the buttons move at once.
  bool? _pending;
  bool _hasPending = false;

  Future<void> _answer(ClubEvent e, bool going) async {
    // A second tap on the chosen answer takes it back.
    final next = e.myGoing == going ? null : going;
    setState(() {
      _pending = next;
      _hasPending = true;
    });
    final ok = await runEventCall(
      context,
      ref,
      widget.clubId,
      (r) => r.rsvp(e.id, next),
    );
    if (!mounted) return;
    ref.invalidate(eventPeopleProvider(e.id));
    if (!ok) setState(() => _hasPending = false);
  }

  Future<void> _tick(String item, bool on) async {
    setState(() {
      _ticked = on ? {..._ticked, item} : ({..._ticked}..remove(item));
    });
    await ref.read(packingTicksProvider).save(widget.eventId, _ticked);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final events = ref.watch(clubEventsProvider(widget.clubId));
    ref.listen(clubEventsProvider(widget.clubId), (_, _) {
      if (_hasPending) setState(() => _hasPending = false);
    });
    final found = events.value
        ?.where((e) => e.id == widget.eventId)
        .firstOrNull;
    final e = found == null || !_hasPending
        ? found
        : found.copyWith(myGoing: _pending, clearGoing: _pending == null);
    final Widget body;
    if (e == null) {
      body = Center(
        child: switch (events) {
          AsyncError(:final error) => Text(clubErrorText(l10n, error)),
          AsyncData() => Text(
            l10n.clubEventNotFound,
            key: const ValueKey('club-event-gone'),
          ),
          _ => const CircularProgressIndicator(),
        },
      );
    } else {
      final people = ref.watch(eventPeopleProvider(e.id)).value;
      final ahead = !e.lastsUntil.isBefore(ref.watch(clockProvider)());
      body = ListView(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        children: [
          Row(
            children: [
              Icon(eventKindIcon(e.kind)),
              const SizedBox(width: NysanaSpacing.sm),
              Text(
                eventKindText(l10n, e.kind),
                style: theme.textTheme.labelLarge,
              ),
              if (e.cancelled) ...[
                const SizedBox(width: NysanaSpacing.sm),
                Text(
                  l10n.clubEventCancelled,
                  key: const ValueKey('club-event-cancelled'),
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: NysanaSpacing.sm),
          Text(
            e.title,
            style: theme.textTheme.headlineSmall?.copyWith(
              decoration: e.cancelled ? TextDecoration.lineThrough : null,
            ),
          ),
          const SizedBox(height: NysanaSpacing.xs),
          Text(eventWhenText(context, e), style: theme.textTheme.titleMedium),
          if (e.place.isNotEmpty) Text(e.place),
          if (e.note.isNotEmpty) ...[
            const SizedBox(height: NysanaSpacing.md),
            Text(e.note),
          ],
          if (!e.cancelled && ahead) ...[
            const SizedBox(height: NysanaSpacing.lg),
            Row(
              children: [
                Expanded(
                  child: _AnswerButton(
                    key: const ValueKey('club-event-going'),
                    label: l10n.clubEventGoing,
                    icon: Icons.check,
                    selected: e.myGoing == true,
                    onTap: () => _answer(e, true),
                  ),
                ),
                const SizedBox(width: NysanaSpacing.sm),
                Expanded(
                  child: _AnswerButton(
                    key: const ValueKey('club-event-not-going'),
                    label: l10n.clubEventNotGoing,
                    icon: Icons.close,
                    selected: e.myGoing == false,
                    onTap: () => _answer(e, false),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: NysanaSpacing.sm),
          Text(
            l10n.clubEventCounts(e.going, e.notGoing),
            key: const ValueKey('club-event-counts'),
            style: theme.textTheme.bodySmall,
          ),
          if (e.packing.isNotEmpty) ...[
            const SizedBox(height: NysanaSpacing.lg),
            Text(
              l10n.clubEventPackingTitle,
              style: theme.textTheme.titleMedium,
            ),
            Text(l10n.clubEventPackingHint, style: theme.textTheme.bodySmall),
            for (final (i, item) in e.packing.indexed)
              CheckboxListTile(
                key: ValueKey('club-event-pack-$i'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _ticked.contains(item),
                title: Text(item),
                onChanged: (v) => _tick(item, v ?? false),
              ),
          ],
          if (e.canEdit &&
              e.kind == ClubEventKind.tournament &&
              !e.cancelled) ...[
            const SizedBox(height: NysanaSpacing.lg),
            NysanaButton(
              key: const ValueKey('club-event-comp'),
              label: l10n.clubEventStartComp,
              icon: Icons.emoji_events_outlined,
              onPressed: () => context.push(
                '/training/club/${widget.clubId}/comp?event=${e.id}',
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: NysanaSpacing.xs),
              child: Text(
                l10n.clubEventStartCompHint,
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
          if (people != null && people.isNotEmpty) ...[
            const SizedBox(height: NysanaSpacing.lg),
            Text(l10n.clubEventPeople, style: theme.textTheme.titleMedium),
            for (final p in people)
              ListTile(
                key: ValueKey('club-event-person-${p.userId}'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: Icon(
                  p.going ? Icons.check_circle_outline : Icons.cancel_outlined,
                  color: p.going
                      ? theme.colorScheme.primary
                      : theme.colorScheme.outline,
                ),
                title: Text(p.displayName ?? p.nysanaNo ?? ''),
                subtitle: p.displayName == null ? null : Text(p.nysanaNo ?? ''),
              ),
          ],
          if (e.canEdit) ...[
            const SizedBox(height: NysanaSpacing.lg),
            NysanaButton(
              key: const ValueKey('club-event-edit'),
              label: l10n.clubEventEdit,
              icon: Icons.edit_outlined,
              variant: NysanaButtonVariant.secondary,
              onPressed: () => editClubEvent(context, ref, widget.clubId, e),
            ),
            NysanaButton(
              key: const ValueKey('club-event-cancel'),
              label: e.cancelled ? l10n.clubEventRestore : l10n.clubEventCancel,
              variant: NysanaButtonVariant.text,
              onPressed: () => runEventCall(
                context,
                ref,
                widget.clubId,
                (r) => r.cancelEvent(e.id, cancel: !e.cancelled),
              ),
            ),
            NysanaButton(
              key: const ValueKey('club-event-delete'),
              label: l10n.clubEventDelete,
              variant: NysanaButtonVariant.text,
              onPressed: () async {
                final ok = await runEventCall(
                  context,
                  ref,
                  widget.clubId,
                  (r) => r.deleteEvent(e.id),
                );
                if (ok && context.mounted) context.pop();
              },
            ),
          ],
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(found?.clubName ?? l10n.clubEvents)),
      body: body,
    );
  }
}

class _AnswerButton extends StatelessWidget {
  const _AnswerButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => selected
      ? FilledButton.icon(
          onPressed: onTap,
          icon: Icon(icon),
          label: Text(label),
        )
      : OutlinedButton.icon(
          onPressed: onTap,
          icon: Icon(icon),
          label: Text(label),
        );
}
