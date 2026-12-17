import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../../l10n/generated/nysana_app_localizations.dart';
import '../../../shared/club_calendar.dart';
import 'club_providers.dart';
import 'club_schedule_section.dart' show parseClubTime;
import 'club_text.dart';

/// «Сборы», «Турнир», «Встреча», «Другое».
String eventKindText(NysanaAppLocalizations l10n, ClubEventKind k) =>
    switch (k) {
      ClubEventKind.camp => l10n.clubEventKindCamp,
      ClubEventKind.tournament => l10n.clubEventKindTournament,
      ClubEventKind.meeting => l10n.clubEventKindMeeting,
      ClubEventKind.other => l10n.clubEventKindOther,
    };

IconData eventKindIcon(ClubEventKind k) => switch (k) {
  ClubEventKind.camp => Icons.terrain_outlined,
  ClubEventKind.tournament => Icons.emoji_events_outlined,
  ClubEventKind.meeting => Icons.forum_outlined,
  ClubEventKind.other => Icons.event_outlined,
};

/// «сб, 20 дек., 10:00» or «сб, 20 дек. — вс, 21 дек., 10:00».
String eventWhenText(BuildContext context, ClubEvent e) {
  final locale = Localizations.localeOf(context).toLanguageTag();
  final day = DateFormat.MMMEd(locale);
  final time = DateFormat.Hm(locale).format(e.startsAt);
  final end = e.endsAt;
  if (end == null || dayOf(end) == dayOf(e.startsAt)) {
    return '${day.format(e.startsAt)}, $time';
  }
  return '${day.format(e.startsAt)} — ${day.format(end)}, $time';
}

/// Runs [call] on the club repository; on success reloads the events
/// (the club's and the person's), on failure says why.
Future<bool> runEventCall(
  BuildContext context,
  WidgetRef ref,
  String clubId,
  Future<void> Function(ClubRepository) call,
) async {
  final l10n = NysanaAppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  try {
    await call(ref.read(clubRepositoryProvider));
    ref
      ..invalidate(clubEventsProvider(clubId))
      ..invalidate(myClubEventsProvider)
      ..invalidate(clubPostsProvider(clubId));
    return true;
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(switch (e) {
          ClubError.notLead => l10n.clubErrorNotLead,
          ClubError.invalid => l10n.clubEventInvalid,
          ClubError.notFound => l10n.clubEventNotFound,
          _ => clubErrorText(l10n, e),
        }),
      ),
    );
    return false;
  }
}

/// Opens the event form; saves what the leader filled in.
Future<void> editClubEvent(
  BuildContext context,
  WidgetRef ref,
  String clubId,
  ClubEvent? event,
) async {
  final draft = await showModalBottomSheet<ClubEventDraft>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _EventForm(event: event, now: ref.read(clockProvider)()),
  );
  if (draft == null || !context.mounted) return;
  await runEventCall(
    context,
    ref,
    clubId,
    (r) => r.saveEvent(clubId, draft, id: event?.id),
  );
}

/// «Объявления» and «События» on the club page. Opening the page counts
/// as seeing what is new in the club (the dot on «Мой клуб» goes away).
class ClubNewsSections extends ConsumerStatefulWidget {
  const ClubNewsSections({required this.club, super.key});

  final ClubSummary club;

  @override
  ConsumerState<ClubNewsSections> createState() => _ClubNewsSectionsState();
}

class _ClubNewsSectionsState extends ConsumerState<ClubNewsSections> {
  @override
  void initState() {
    super.initState();
    final at = ref.read(clockProvider)();
    // After this frame: providers cannot change while the page builds.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await ref.read(clubSeenProvider).save(widget.club.id, at);
      if (mounted) ref.invalidate(clubsWithNewsProvider);
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _PostsSection(clubId: widget.club.id),
      _EventsSection(clubId: widget.club.id, canEdit: widget.club.canLead),
    ],
  );
}

class _PostsSection extends ConsumerWidget {
  const _PostsSection({required this.clubId});

  final String clubId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final posts = ref.watch(clubPostsProvider(clubId));
    final list = posts.value;
    // Offline the announcements are not kept: the section waits.
    if (list == null) return const SizedBox.shrink();
    final canEdit = list.firstOrNull?.canEdit ?? _canPost(ref);
    if (list.isEmpty && !canEdit) return const SizedBox.shrink();
    final locale = l10n.localeName;
    return Column(
      key: const ValueKey('club-posts'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: NysanaSpacing.lg),
        Text(l10n.clubPosts, style: theme.textTheme.titleMedium),
        if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: NysanaSpacing.xs),
            child: Text(l10n.clubPostsEmpty, style: theme.textTheme.bodySmall),
          ),
        for (final p in list.take(5))
          Padding(
            padding: const EdgeInsets.only(top: NysanaSpacing.sm),
            child: NysanaCard(
              key: ValueKey('club-post-${p.id}'),
              onTap: p.canEdit ? () => _edit(context, ref, p) : null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (p.pinned)
                    Row(
                      children: [
                        Icon(
                          Icons.push_pin,
                          size: 16,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: NysanaSpacing.xs),
                        Text(
                          l10n.clubPostPinned,
                          style: theme.textTheme.labelMedium,
                        ),
                      ],
                    ),
                  Text(p.body),
                  const SizedBox(height: NysanaSpacing.xs),
                  Text(
                    [
                      ?p.authorName,
                      DateFormat.MMMd(locale).format(p.createdAt),
                    ].join(' · '),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        if (canEdit) ...[
          const SizedBox(height: NysanaSpacing.sm),
          NysanaButton(
            key: const ValueKey('club-post-add'),
            label: l10n.clubPostAdd,
            icon: Icons.campaign_outlined,
            variant: NysanaButtonVariant.secondary,
            onPressed: () => _edit(context, ref, null),
          ),
        ],
      ],
    );
  }

  bool _canPost(WidgetRef ref) {
    final club = ref
        .watch(myClubsProvider)
        .value
        ?.where((c) => c.id == clubId)
        .firstOrNull;
    return club != null &&
        (club.canLead || club.roles.contains(ClubRole.coach));
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, ClubPost? p) async {
    final result = await showModalBottomSheet<_PostResult>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _PostForm(post: p),
    );
    if (result == null || !context.mounted) return;
    await runEventCall(context, ref, clubId, switch (result) {
      _PostDelete() => (r) => r.deletePost(p!.id),
      _PostSave(:final body, :final pinned) => (r) => r.savePost(
        clubId,
        body,
        id: p?.id,
        pinned: pinned,
      ),
    });
  }
}

sealed class _PostResult {
  const _PostResult();
}

final class _PostDelete extends _PostResult {
  const _PostDelete();
}

final class _PostSave extends _PostResult {
  const _PostSave(this.body, {required this.pinned});
  final String body;
  final bool pinned;
}

class _PostForm extends StatefulWidget {
  const _PostForm({this.post});

  final ClubPost? post;

  @override
  State<_PostForm> createState() => _PostFormState();
}

class _PostFormState extends State<_PostForm> {
  late final _body = TextEditingController(text: widget.post?.body ?? '');
  late bool _pinned = widget.post?.pinned ?? false;

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const ValueKey('club-post-body'),
              controller: _body,
              minLines: 3,
              maxLines: 8,
              maxLength: 2000,
              decoration: InputDecoration(labelText: l10n.clubPostBody),
              onChanged: (_) => setState(() {}),
            ),
            SwitchListTile(
              key: const ValueKey('club-post-pin'),
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.clubPostPin),
              value: _pinned,
              onChanged: (v) => setState(() => _pinned = v),
            ),
            const SizedBox(height: NysanaSpacing.sm),
            NysanaButton(
              key: const ValueKey('club-post-save'),
              label: l10n.clubPostSave,
              onPressed: _body.text.trim().isEmpty
                  ? null
                  : () => Navigator.of(
                      context,
                    ).pop(_PostSave(_body.text.trim(), pinned: _pinned)),
            ),
            if (widget.post != null)
              NysanaButton(
                key: const ValueKey('club-post-delete'),
                label: l10n.clubPostDelete,
                variant: NysanaButtonVariant.text,
                onPressed: () => Navigator.of(context).pop(const _PostDelete()),
              ),
          ],
        ),
      ),
    );
  }
}

/// «События»: upcoming events of the club (and the last month's), a tap
/// opens the event; head and leaders add new ones.
class _EventsSection extends ConsumerWidget {
  const _EventsSection({required this.clubId, required this.canEdit});

  final String clubId;
  final bool canEdit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final events = ref.watch(clubEventsProvider(clubId)).value;
    if (events == null) return const SizedBox.shrink();
    final now = ref.watch(clockProvider)();
    // Upcoming first (soonest on top), then the past month's (newest first).
    final ahead = [
      for (final e in events)
        if (!e.lastsUntil.isBefore(dayOf(now))) e,
    ];
    final past = [
      for (final e in events.reversed)
        if (e.lastsUntil.isBefore(dayOf(now))) e,
    ];
    return Column(
      key: const ValueKey('club-events'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: NysanaSpacing.lg),
        Text(l10n.clubEvents, style: theme.textTheme.titleMedium),
        if (events.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: NysanaSpacing.xs),
            child: Text(
              l10n.clubEventsEmpty,
              key: const ValueKey('club-events-empty'),
              style: theme.textTheme.bodySmall,
            ),
          ),
        for (final e in [...ahead, ...past.take(3)])
          ListTile(
            key: ValueKey('club-event-${e.id}'),
            contentPadding: EdgeInsets.zero,
            leading: Icon(eventKindIcon(e.kind)),
            title: Text(
              e.title,
              style: e.cancelled
                  ? const TextStyle(decoration: TextDecoration.lineThrough)
                  : null,
            ),
            subtitle: Text(
              [
                eventWhenText(context, e),
                if (e.cancelled)
                  l10n.clubEventCancelled
                else if (e.myGoing case final g?)
                  g ? l10n.clubEventGoing : l10n.clubEventNotGoing,
                if (e.place.isNotEmpty) e.place,
              ].join(' · '),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/training/club/$clubId/event/${e.id}'),
          ),
        if (canEdit) ...[
          const SizedBox(height: NysanaSpacing.sm),
          NysanaButton(
            key: const ValueKey('club-event-add'),
            label: l10n.clubEventAdd,
            icon: Icons.add,
            variant: NysanaButtonVariant.secondary,
            onPressed: () => editClubEvent(context, ref, clubId, null),
          ),
        ],
      ],
    );
  }
}

class _EventForm extends StatefulWidget {
  const _EventForm({required this.now, this.event});

  final ClubEvent? event;
  final DateTime now;

  @override
  State<_EventForm> createState() => _EventFormState();
}

class _EventFormState extends State<_EventForm> {
  late ClubEventKind _kind = widget.event?.kind ?? ClubEventKind.tournament;
  late final _title = TextEditingController(text: widget.event?.title ?? '');
  late DateTime? _day = switch (widget.event?.startsAt) {
    final s? => dayOf(s),
    _ => null,
  };
  late DateTime? _lastDay = switch (widget.event?.endsAt) {
    final s? => dayOf(s),
    _ => null,
  };
  late final _time = TextEditingController(
    text: switch (widget.event?.startsAt) {
      final s? =>
        '${s.hour.toString().padLeft(2, '0')}:'
            '${s.minute.toString().padLeft(2, '0')}',
      _ => '',
    },
  );
  late final _place = TextEditingController(text: widget.event?.place ?? '');
  late final _note = TextEditingController(text: widget.event?.note ?? '');
  late final _packing = TextEditingController(
    text: (widget.event?.packing ?? const []).join('\n'),
  );
  var _tried = false;

  @override
  void dispose() {
    for (final c in [_title, _time, _place, _note, _packing]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<DateTime?> _pick(DateTime? initial, DateTime first) {
    final now = widget.now;
    return showDatePicker(
      context: context,
      initialDate: initial ?? (first.isAfter(now) ? first : now),
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 2),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = l10n.localeName;
    final time = parseClubTime(_time.text);
    final day = _day;
    final valid = _title.text.trim().isNotEmpty && day != null && time != null;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: NysanaSpacing.xs,
              children: [
                for (final k in ClubEventKind.values)
                  ChoiceChip(
                    key: ValueKey('club-event-kind-${k.name}'),
                    label: Text(eventKindText(l10n, k)),
                    selected: _kind == k,
                    onSelected: (_) => setState(() => _kind = k),
                  ),
              ],
            ),
            const SizedBox(height: NysanaSpacing.sm),
            TextField(
              key: const ValueKey('club-event-title'),
              controller: _title,
              maxLength: 120,
              decoration: InputDecoration(labelText: l10n.clubEventName),
              onChanged: (_) => setState(() {}),
            ),
            ListTile(
              key: const ValueKey('club-event-date'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.calendar_today_outlined),
              title: Text(
                day == null
                    ? l10n.clubEventPickDate
                    : DateFormat.yMMMEd(locale).format(day),
              ),
              subtitle: Text(l10n.clubEventDate),
              onTap: () async {
                final d = await _pick(day, widget.now);
                if (d != null) setState(() => _day = d);
              },
            ),
            TextField(
              key: const ValueKey('club-event-time'),
              controller: _time,
              keyboardType: TextInputType.datetime,
              decoration: InputDecoration(labelText: l10n.clubEventTime),
              onChanged: (_) => setState(() {}),
            ),
            ListTile(
              key: const ValueKey('club-event-end'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.date_range_outlined),
              title: Text(
                _lastDay == null
                    ? l10n.clubEventEndDate
                    : DateFormat.yMMMEd(locale).format(_lastDay!),
              ),
              trailing: _lastDay == null
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() => _lastDay = null),
                    ),
              onTap: () async {
                final d = await _pick(_lastDay, day ?? widget.now);
                if (d != null) setState(() => _lastDay = d);
              },
            ),
            TextField(
              key: const ValueKey('club-event-place'),
              controller: _place,
              maxLength: 200,
              decoration: InputDecoration(labelText: l10n.clubEventPlace),
            ),
            TextField(
              key: const ValueKey('club-event-note'),
              controller: _note,
              maxLines: 4,
              minLines: 1,
              maxLength: 2000,
              decoration: InputDecoration(labelText: l10n.clubEventNote),
            ),
            TextField(
              key: const ValueKey('club-event-packing'),
              controller: _packing,
              maxLines: 8,
              minLines: 2,
              decoration: InputDecoration(labelText: l10n.clubEventPacking),
            ),
            if (_tried && !valid)
              Text(
                l10n.clubEventInvalid,
                key: const ValueKey('club-event-invalid'),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            const SizedBox(height: NysanaSpacing.md),
            NysanaButton(
              key: const ValueKey('club-event-save'),
              label: l10n.clubEventSave,
              onPressed: () {
                if (!valid) {
                  setState(() => _tried = true);
                  return;
                }
                final [h, m] = time.split(':').map(int.parse).toList();
                final start = DateTime(day.year, day.month, day.day, h, m);
                final last = _lastDay;
                Navigator.of(context).pop(
                  ClubEventDraft(
                    kind: _kind,
                    title: _title.text.trim(),
                    startsAt: start,
                    // Several days: until the end of the last one.
                    endsAt: last == null || !last.isAfter(day)
                        ? null
                        : DateTime(last.year, last.month, last.day, 23, 59),
                    place: _place.text.trim(),
                    note: _note.text.trim(),
                    packing: [
                      for (final l in _packing.text.split('\n'))
                        if (l.trim().isNotEmpty)
                          l.trim().length > 80
                              ? l.trim().substring(0, 80)
                              : l.trim(),
                    ].take(30).toList(),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
