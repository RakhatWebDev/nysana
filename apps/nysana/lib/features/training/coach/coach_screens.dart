import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_ui/nysana_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../l10n/generated/nysana_app_localizations.dart';
import '../drills.dart';
import '../progress_screen.dart' show progressTitle;
import '../training_providers.dart';
import '../training_text.dart';
import 'coach_providers.dart';
import 'task_progress.dart';

String _percent(double? p) => p == null ? '—' : '${p.round()} %';

String coachErrorText(NysanaAppLocalizations l10n, Object? e) => switch (e) {
  CoachError.network => l10n.coachErrorNetwork,
  CoachError.notShared => l10n.coachErrorNotShared,
  CoachError.notCoach => l10n.coachErrorNotCoach,
  CoachError.invalid => l10n.coachErrorInvalid,
  _ => l10n.coachErrorUnknown,
};

/// What a task asks for, in one line.
String taskTitle(
  NysanaAppLocalizations l10n,
  CoachTask t,
  List<Drill> drills,
  String lang,
) => switch (t.kind) {
  CoachTaskKind.volume => l10n.coachTaskVolume(t.arrows ?? 0),
  CoachTaskKind.result => l10n.coachTaskResult(
    t.percent ?? 0,
    disciplineName(l10n, t.targetKey) ?? '',
    t.arrows ?? 0,
  ),
  CoachTaskKind.drill => l10n.coachTaskDrill(
    drills.where((d) => d.id == t.drillId).firstOrNull?.titleIn(lang) ??
        t.drillId ??
        '',
    t.times ?? 1,
  ),
  CoachTaskKind.free => t.title ?? '',
};

/// How far the task got, in one line.
String taskProgressText(
  NysanaAppLocalizations l10n,
  CoachTask t,
  TaskProgress p,
) {
  final state = switch (p.state) {
    TaskState.done => l10n.coachTaskDone,
    TaskState.missed => l10n.coachTaskMissed,
    TaskState.open => l10n.coachTaskDue(t.dueOn),
  };
  final how = switch (t.kind) {
    CoachTaskKind.volume => l10n.coachTaskOf(p.value, p.goal),
    CoachTaskKind.result => l10n.coachTaskResultSoFar(p.value, p.arrows ?? 0),
    CoachTaskKind.drill => l10n.coachTaskOf(p.value, p.goal),
    CoachTaskKind.free => null,
  };
  return [?how, state].join(' · ');
}

/// One task with its progress bar; [trailing] — «Сделал» or delete.
class TaskCard extends StatelessWidget {
  const TaskCard({
    required this.task,
    required this.progress,
    this.trailing,
    this.showCoach = false,
    super.key,
  });

  final CoachTask task;
  final TaskProgress progress;
  final Widget? trailing;
  final bool showCoach;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    final drills = ProviderScope.containerOf(
      context,
    ).read(drillsProvider).value;
    return Padding(
      padding: const EdgeInsets.only(bottom: NysanaSpacing.sm),
      child: NysanaCard(
        key: ValueKey('task-${task.id}'),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    taskTitle(l10n, task, drills ?? const [], lang),
                    style: theme.textTheme.titleMedium,
                  ),
                  if (showCoach)
                    Text(
                      [?task.coachName, ?task.clubName].join(' · '),
                      style: theme.textTheme.bodySmall,
                    ),
                  if (task.comment case final c?)
                    Text(c, style: theme.textTheme.bodyMedium),
                  const SizedBox(height: NysanaSpacing.xs),
                  if (task.kind != CoachTaskKind.free)
                    LinearProgressIndicator(value: progress.share),
                  Text(
                    taskProgressText(l10n, task, progress),
                    key: ValueKey('task-progress-${task.id}'),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ club section

/// In a club: «Показывать тренерам мои тренировки» for every member and
/// «Мои ученики» for a coach.
class CoachClubSection extends ConsumerWidget {
  const CoachClubSection({required this.club, super.key});

  final ClubSummary club;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final shares = ref.watch(myCoachSharesProvider).value;
    final shared = shares?.containsKey(club.id) ?? false;
    final notes = shares?[club.id] ?? false;
    Future<void> set({required bool share, bool notes = false}) async {
      try {
        await ref
            .read(coachRepositoryProvider)
            .setShare(club.id, share: share, notes: notes);
      } on CoachError catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(coachErrorText(l10n, e))));
        }
      }
      ref.invalidate(myCoachSharesProvider);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: NysanaSpacing.lg),
        Text(l10n.coachTitle, style: theme.textTheme.titleMedium),
        if (club.roles.contains(ClubRole.coach)) ...[
          const SizedBox(height: NysanaSpacing.sm),
          NysanaButton(
            key: const ValueKey('coach-students'),
            label: l10n.coachMyStudents,
            icon: Icons.groups_outlined,
            variant: NysanaButtonVariant.secondary,
            onPressed: () => context.go('/training/club/${club.id}/students'),
          ),
        ],
        SwitchListTile(
          key: const ValueKey('coach-share'),
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.coachShare),
          subtitle: Text(l10n.coachShareHint),
          value: shared,
          onChanged: shares == null ? null : (v) => set(share: v),
        ),
        if (shared)
          SwitchListTile(
            key: const ValueKey('coach-share-notes'),
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.coachShareNotes),
            value: notes,
            onChanged: (v) => set(share: true, notes: v),
          ),
      ],
    );
  }
}

// --------------------------------------------------------------- students

/// «Мои ученики» (`/training/club/:id/students`): who shares, their week.
class CoachStudentsScreen extends ConsumerWidget {
  const CoachStudentsScreen({required this.clubId, super.key});

  final String clubId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final students = ref.watch(coachStudentsProvider(clubId));
    return Scaffold(
      appBar: AppBar(title: Text(l10n.coachMyStudents)),
      body: switch (students) {
        AsyncData(:final value) when value.isEmpty => Padding(
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          child: Text(l10n.coachNoStudents, key: const ValueKey('coach-none')),
        ),
        AsyncData(:final value) => ListView(
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          children: [
            for (final s in value)
              ListTile(
                key: ValueKey('coach-student-${s.userId}'),
                contentPadding: EdgeInsets.zero,
                title: Text(s.label),
                subtitle: _WeekLine(clubId: clubId, studentId: s.userId),
                trailing: const Icon(Icons.chevron_right),
                onTap: () =>
                    context.go('/training/club/$clubId/student/${s.userId}'),
              ),
          ],
        ),
        AsyncError(:final error) => Padding(
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          child: Text(coachErrorText(l10n, error)),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

class _WeekLine extends ConsumerWidget {
  const _WeekLine({required this.clubId, required this.studentId});

  final String clubId;
  final String studentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final data = ref.watch(studentDataProvider((clubId, studentId))).value;
    if (data == null) return const Text('…');
    final p = computeTrainingProgress(data.sessions, now: DateTime.now());
    return Text(
      l10n.coachWeek(
        l10n.trainingArrows(p.weekArrows),
        l10n.trainingSessionsCount(p.weekSessions),
      ),
    );
  }
}

/// A student's card (`/training/club/:id/student/:uid`): week, progress,
/// tasks, recent trainings. Read-only.
class CoachStudentScreen extends ConsumerWidget {
  const CoachStudentScreen({
    required this.clubId,
    required this.studentId,
    super.key,
  });

  final String clubId;
  final String studentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final key = (clubId, studentId);
    final student = ref
        .watch(coachStudentsProvider(clubId))
        .value
        ?.where((s) => s.userId == studentId)
        .firstOrNull;
    final data = ref.watch(studentDataProvider(key));
    final tasks = ref.watch(studentTasksProvider(key)).value ?? const [];
    final me = switch (ref.watch(sessionProvider).value) {
      SignedInSession(:final userId) => userId,
      _ => null,
    };
    return Scaffold(
      appBar: AppBar(title: Text(student?.label ?? l10n.coachStudent)),
      body: switch (data) {
        AsyncData(value: final d) => () {
          final now = DateTime.now();
          final p = computeTrainingProgress(d.sessions, now: now);
          final recent = d.sessions.take(10).toList();
          return ListView(
            padding: const EdgeInsets.all(NysanaSpacing.lg),
            children: [
              NysanaCard(
                key: const ValueKey('coach-week'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.coachWeekTitle,
                      style: theme.textTheme.titleMedium,
                    ),
                    Text(
                      l10n.coachWeek(
                        l10n.trainingArrows(p.weekArrows),
                        l10n.trainingSessionsCount(p.weekSessions),
                      ),
                    ),
                    Text(
                      l10n.coachMonth(l10n.trainingArrows(p.monthArrows)),
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: NysanaSpacing.md),
              for (final line in p.lines.take(4))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(progressTitle(l10n, line.key)),
                  trailing: Text(_percent(line.current.percent)),
                  subtitle: Text(l10n.trainingArrows(line.current.arrows)),
                ),
              const SizedBox(height: NysanaSpacing.md),
              Text(l10n.coachTasks, style: theme.textTheme.titleMedium),
              const SizedBox(height: NysanaSpacing.sm),
              for (final t in tasks)
                TaskCard(
                  task: t,
                  progress: taskProgress(t, d.sessions, d.drills, now),
                  trailing: t.coachId == me
                      ? IconButton(
                          key: ValueKey('coach-task-delete-${t.id}'),
                          tooltip: l10n.coachTaskDelete,
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            try {
                              await ref
                                  .read(coachRepositoryProvider)
                                  .deleteTask(t.id);
                            } on CoachError catch (e) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(coachErrorText(l10n, e)),
                                  ),
                                );
                              }
                            }
                            ref.invalidate(studentTasksProvider(key));
                          },
                        )
                      : null,
                ),
              NysanaButton(
                key: const ValueKey('coach-add-task'),
                label: l10n.coachGiveTask,
                icon: Icons.add_task,
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) =>
                      _TaskSheet(clubId: clubId, studentId: studentId),
                ),
              ),
              const SizedBox(height: NysanaSpacing.lg),
              Text(l10n.coachRecent, style: theme.textTheme.titleMedium),
              if (recent.isEmpty) Text(l10n.coachNoTrainings),
              for (final v in recent) _RecentTile(view: v),
            ],
          );
        }(),
        AsyncError(:final error) => Padding(
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          child: Text(
            coachErrorText(l10n, error),
            key: const ValueKey('coach-error'),
          ),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

class _RecentTile extends StatelessWidget {
  const _RecentTile({required this.view});

  final TrainingSessionView view;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    var arrows = 0;
    var hits = 0;
    for (final b in view.blocks) {
      if (!b.isScored) continue;
      for (final e in b.ends) {
        arrows += e.arrows;
        hits += e.hitCount;
      }
    }
    final at = view.session.startedAt.toLocal();
    return ListTile(
      key: ValueKey('coach-session-${view.session.id}'),
      contentPadding: EdgeInsets.zero,
      title: Text(
        [
          l10n.coachDay(at),
          l10n.trainingArrows(view.arrows),
          if (arrows > 0) _percent(hits * 100 / arrows),
        ].join(' · '),
      ),
      subtitle: view.session.note == null ? null : Text(view.session.note!),
    );
  }
}

// ------------------------------------------------------------- task sheet

final _digits = [FilteringTextInputFormatter.digitsOnly];

class _TaskSheet extends ConsumerStatefulWidget {
  const _TaskSheet({required this.clubId, required this.studentId});

  final String clubId;
  final String studentId;

  @override
  ConsumerState<_TaskSheet> createState() => _TaskSheetState();
}

class _TaskSheetState extends ConsumerState<_TaskSheet> {
  var _kind = CoachTaskKind.volume;
  var _target = 'jamby';
  var _days = 7;
  String? _drill;
  final _arrows = TextEditingController(text: '300');
  final _percent = TextEditingController(text: '70');
  final _times = TextEditingController(text: '3');
  final _title = TextEditingController();
  final _comment = TextEditingController();
  var _saving = false;

  @override
  void dispose() {
    for (final c in [_arrows, _percent, _times, _title, _comment]) {
      c.dispose();
    }
    super.dispose();
  }

  CoachTask? _task() {
    final today = DateTime.now();
    final start = DateTime(today.year, today.month, today.day);
    int? n(TextEditingController c) => int.tryParse(c.text.trim());
    final comment = _comment.text.trim();
    final task = CoachTask(
      id: const Uuid().v4(),
      clubId: widget.clubId,
      studentId: widget.studentId,
      kind: _kind,
      startsOn: start,
      dueOn: start.add(Duration(days: _days)),
      comment: comment.isEmpty ? null : comment,
      arrows: switch (_kind) {
        CoachTaskKind.volume || CoachTaskKind.result => n(_arrows),
        _ => null,
      },
      percent: _kind == CoachTaskKind.result ? n(_percent) : null,
      targetKey: _kind == CoachTaskKind.result ? _target : null,
      drillId: _kind == CoachTaskKind.drill ? _drill : null,
      times: _kind == CoachTaskKind.drill ? n(_times) : null,
      title: _kind == CoachTaskKind.free && _title.text.trim().isNotEmpty
          ? _title.text.trim()
          : null,
    );
    final ok = switch (_kind) {
      CoachTaskKind.volume => (task.arrows ?? 0) >= 1,
      CoachTaskKind.result =>
        (task.arrows ?? 0) >= 1 &&
            (task.percent ?? 0) >= 1 &&
            (task.percent ?? 0) <= 100,
      CoachTaskKind.drill => task.drillId != null && (task.times ?? 0) >= 1,
      CoachTaskKind.free => task.title != null,
    };
    return ok ? task : null;
  }

  Future<void> _save() async {
    final l10n = NysanaAppLocalizations.of(context);
    final task = _task();
    if (task == null) return;
    setState(() => _saving = true);
    try {
      await ref.read(coachRepositoryProvider).saveTask(task);
      ref.invalidate(studentTasksProvider((widget.clubId, widget.studentId)));
      if (mounted) Navigator.of(context).pop();
    } on CoachError catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(coachErrorText(l10n, e))));
      }
    }
  }

  Widget _number(String key, TextEditingController c, String label) =>
      TextField(
        key: ValueKey(key),
        controller: c,
        keyboardType: TextInputType.number,
        inputFormatters: _digits,
        decoration: InputDecoration(labelText: label),
        onChanged: (_) => setState(() {}),
      );

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    final drills = ref.watch(drillsProvider).value ?? const <Drill>[];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l10n.coachGiveTask, style: theme.textTheme.titleLarge),
              const SizedBox(height: NysanaSpacing.md),
              Wrap(
                spacing: NysanaSpacing.sm,
                children: [
                  for (final k in CoachTaskKind.values)
                    ChoiceChip(
                      key: ValueKey('coach-kind-${k.name}'),
                      label: Text(switch (k) {
                        CoachTaskKind.volume => l10n.coachKindVolume,
                        CoachTaskKind.result => l10n.coachKindResult,
                        CoachTaskKind.drill => l10n.coachKindDrill,
                        CoachTaskKind.free => l10n.coachKindFree,
                      }),
                      selected: _kind == k,
                      onSelected: (_) => setState(() => _kind = k),
                    ),
                ],
              ),
              const SizedBox(height: NysanaSpacing.md),
              ...switch (_kind) {
                CoachTaskKind.volume => [
                  _number('coach-task-arrows', _arrows, l10n.coachArrows),
                ],
                CoachTaskKind.result => [
                  Wrap(
                    spacing: NysanaSpacing.sm,
                    children: [
                      for (final t in trainingTargets)
                        ChoiceChip(
                          key: ValueKey('coach-target-${t.key}'),
                          label: Text(disciplineName(l10n, t.key) ?? t.key),
                          selected: _target == t.key,
                          onSelected: (_) => setState(() => _target = t.key),
                        ),
                    ],
                  ),
                  _number('coach-task-percent', _percent, l10n.coachPercent),
                  _number('coach-task-arrows', _arrows, l10n.coachMinArrows),
                ],
                CoachTaskKind.drill => [
                  DropdownButtonFormField<String>(
                    key: const ValueKey('coach-task-drill'),
                    initialValue: _drill,
                    isExpanded: true,
                    hint: Text(l10n.coachPickDrill),
                    items: [
                      for (final d in drills)
                        DropdownMenuItem(
                          value: d.id,
                          child: Text(d.titleIn(lang)),
                        ),
                    ],
                    onChanged: (v) => setState(() => _drill = v),
                  ),
                  _number('coach-task-times', _times, l10n.coachTimes),
                ],
                CoachTaskKind.free => [
                  TextField(
                    key: const ValueKey('coach-task-title'),
                    controller: _title,
                    maxLength: 120,
                    decoration: InputDecoration(labelText: l10n.coachWhat),
                    onChanged: (_) => setState(() {}),
                  ),
                ],
              },
              const SizedBox(height: NysanaSpacing.md),
              Text(l10n.coachDueIn, style: theme.textTheme.labelLarge),
              Wrap(
                spacing: NysanaSpacing.sm,
                children: [
                  for (final d in const [7, 14, 30])
                    ChoiceChip(
                      key: ValueKey('coach-due-$d'),
                      label: Text(l10n.coachDays(d)),
                      selected: _days == d,
                      onSelected: (_) => setState(() => _days = d),
                    ),
                ],
              ),
              TextField(
                key: const ValueKey('coach-task-comment'),
                controller: _comment,
                maxLength: 500,
                maxLines: 3,
                minLines: 1,
                decoration: InputDecoration(labelText: l10n.coachComment),
              ),
              const SizedBox(height: NysanaSpacing.md),
              NysanaButton(
                key: const ValueKey('coach-task-save'),
                label: l10n.coachGive,
                onPressed: _saving || _task() == null ? null : _save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// --------------------------------------------------------- student's tasks

/// «Задания тренера» on «Тренировки»: shown while there are tasks.
class CoachTasksEntry extends ConsumerWidget {
  const CoachTasksEntry({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final tasks = ref.watch(myCoachTasksProvider).value ?? const [];
    if (tasks.isEmpty) return const SizedBox.shrink();
    final views = [
      for (final s
          in ref.watch(trainingSessionsProvider).value ??
              const <TrainingSessionSummary>[])
        s.view,
    ];
    final drills = ref.watch(trainingDrillLogProvider).value ?? const [];
    final now = DateTime.now();
    final open = tasks
        .where(
          (t) => taskProgress(t, views, drills, now).state == TaskState.open,
        )
        .length;
    return Padding(
      padding: const EdgeInsets.only(bottom: NysanaSpacing.md),
      child: NysanaCard(
        key: const ValueKey('training-tasks'),
        onTap: () => context.go('/training/tasks'),
        child: Row(
          children: [
            const Icon(Icons.assignment_outlined),
            const SizedBox(width: NysanaSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.coachMyTasks, style: theme.textTheme.titleMedium),
                  Text(
                    l10n.coachOpenTasks(open),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    );
  }
}

/// «Задания тренера» (`/training/tasks`): progress from own trainings.
class MyTasksScreen extends ConsumerWidget {
  const MyTasksScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final tasks = ref.watch(myCoachTasksProvider);
    final views = [
      for (final s
          in ref.watch(trainingSessionsProvider).value ??
              const <TrainingSessionSummary>[])
        s.view,
    ];
    final drills = ref.watch(trainingDrillLogProvider).value ?? const [];
    final now = DateTime.now();
    return Scaffold(
      appBar: AppBar(title: Text(l10n.coachMyTasks)),
      body: switch (tasks) {
        AsyncData(:final value) when value.isEmpty => Padding(
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          child: Text(l10n.coachNoTasks),
        ),
        AsyncData(:final value) => ListView(
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          children: [
            for (final t in value)
              TaskCard(
                task: t,
                showCoach: true,
                progress: taskProgress(t, views, drills, now),
                trailing: t.kind == CoachTaskKind.free
                    ? Checkbox(
                        key: ValueKey('task-done-${t.id}'),
                        value: t.doneAt != null,
                        onChanged: (v) async {
                          try {
                            await ref
                                .read(coachRepositoryProvider)
                                .setTaskDone(t.id, done: v ?? false);
                          } on CoachError catch (e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(coachErrorText(l10n, e)),
                                ),
                              );
                            }
                          }
                          ref.invalidate(myCoachTasksProvider);
                        },
                      )
                    : null,
              ),
          ],
        ),
        AsyncError(:final error) => Padding(
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          child: Text(coachErrorText(l10n, error)),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}
