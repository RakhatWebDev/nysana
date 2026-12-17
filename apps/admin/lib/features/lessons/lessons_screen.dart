import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../data/lessons_repository.dart';
import '../../l10n/generated/admin_localizations.dart';

String _code(Object e) => e is LessonsAdminError ? e.code : 'network';

LessonDraft _draftOf(AdminLesson l, {bool? published}) => LessonDraft(
  topic: l.topic,
  titleKk: l.titleKk ?? '',
  titleRu: l.titleRu ?? '',
  descriptionKk: l.descriptionKk ?? '',
  descriptionRu: l.descriptionRu ?? '',
  urlKk: l.urlKk ?? '',
  urlRu: l.urlRu ?? '',
  minutes: l.minutes,
  published: published ?? l.published,
);

/// «Уроки»: the video lessons of the app. The video lives on YouTube,
/// Instagram or TikTok; here is its link in Kazakh and/or Russian, the
/// topic, the order inside it, and whether the app shows it.
class LessonsScreen extends ConsumerWidget {
  const LessonsScreen({super.key});

  Future<void> _run(
    BuildContext context,
    WidgetRef ref,
    Future<void> Function(LessonsAdminRepository repo) call,
  ) async {
    final l10n = AdminLocalizations.of(context);
    try {
      await call(ref.read(lessonsAdminRepositoryProvider));
      ref.invalidate(adminLessonsProvider);
    } on Object catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.lessonError(_code(e)))));
      }
    }
  }

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref, [
    AdminLesson? lesson,
  ]) async {
    final result = await showDialog<_EditResult>(
      context: context,
      builder: (_) => _LessonDialog(lesson: lesson),
    );
    if (result == null || !context.mounted) return;
    await _run(context, ref, (repo) async {
      switch (result) {
        case _Save(:final draft):
          await repo.save(draft, id: lesson?.id);
        case _Delete():
          await repo.delete(lesson!.id);
      }
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AdminLocalizations.of(context);
    final theme = Theme.of(context);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960),
        child: ListView(
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          children: [
            Text(l10n.lessonsTitle, style: theme.textTheme.headlineSmall),
            const SizedBox(height: NysanaSpacing.sm),
            Text(l10n.lessonsIntro),
            const SizedBox(height: NysanaSpacing.md),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                key: const ValueKey('lesson-add'),
                onPressed: () => _edit(context, ref),
                icon: const Icon(Icons.add),
                label: Text(l10n.lessonAdd),
              ),
            ),
            const SizedBox(height: NysanaSpacing.md),
            switch (ref.watch(adminLessonsProvider)) {
              AsyncData(:final value) when value.isEmpty => EmptyState(
                icon: Icons.ondemand_video_outlined,
                title: l10n.lessonsEmpty,
              ),
              AsyncData(:final value) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final topic in lessonTopics)
                    if (value.where((l) => l.topic == topic).toList()
                        case final list when list.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: NysanaSpacing.sm,
                        ),
                        child: Text(
                          l10n.lessonTopic(topic),
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      for (final (i, lesson) in list.indexed)
                        _LessonTile(
                          lesson: lesson,
                          first: i == 0,
                          last: i == list.length - 1,
                          onEdit: () => _edit(context, ref, lesson),
                          onMove: (up) => _run(
                            context,
                            ref,
                            (repo) => repo.move(lesson.id, up: up),
                          ),
                          onPublish: (published) => _run(
                            context,
                            ref,
                            (repo) => repo.save(
                              _draftOf(lesson, published: published),
                              id: lesson.id,
                            ),
                          ),
                        ),
                    ],
                ],
              ),
              AsyncError(:final error) => EmptyState(
                icon: Icons.cloud_off_outlined,
                title: l10n.lessonError(_code(error)),
              ),
              _ => const Center(child: CircularProgressIndicator()),
            },
          ],
        ),
      ),
    );
  }
}

class _LessonTile extends StatelessWidget {
  const _LessonTile({
    required this.lesson,
    required this.first,
    required this.last,
    required this.onEdit,
    required this.onMove,
    required this.onPublish,
  });

  final AdminLesson lesson;
  final bool first;
  final bool last;
  final VoidCallback onEdit;
  final void Function(bool up) onMove;
  final void Function(bool published) onPublish;

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    final id = lesson.id;
    return Card(
      key: ValueKey('lesson-$id'),
      margin: const EdgeInsets.only(bottom: NysanaSpacing.sm),
      child: ListTile(
        onTap: onEdit,
        title: Text([?lesson.titleKk, ?lesson.titleRu].join(' / ')),
        subtitle: Text(
          [
            if (lesson.urlKk != null) l10n.lessonHasKk,
            if (lesson.urlRu != null) l10n.lessonHasRu,
            if (lesson.minutes case final m?) l10n.lessonMinutes(m),
            l10n.lessonOpens(lesson.opens30d),
          ].join(' · '),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              key: ValueKey('lesson-up-$id'),
              tooltip: l10n.lessonUp,
              icon: const Icon(Icons.arrow_upward),
              onPressed: first ? null : () => onMove(true),
            ),
            IconButton(
              key: ValueKey('lesson-down-$id'),
              tooltip: l10n.lessonDown,
              icon: const Icon(Icons.arrow_downward),
              onPressed: last ? null : () => onMove(false),
            ),
            const SizedBox(width: NysanaSpacing.sm),
            Text(lesson.published ? l10n.lessonShown : l10n.lessonHidden),
            Switch(
              key: ValueKey('lesson-published-$id'),
              value: lesson.published,
              onChanged: onPublish,
            ),
          ],
        ),
      ),
    );
  }
}

sealed class _EditResult {
  const _EditResult();
}

final class _Save extends _EditResult {
  const _Save(this.draft);

  final LessonDraft draft;
}

final class _Delete extends _EditResult {
  const _Delete();
}

/// Adds or changes a lesson. Checks the links before sending them; the
/// server checks again.
class _LessonDialog extends StatefulWidget {
  const _LessonDialog({this.lesson});

  final AdminLesson? lesson;

  @override
  State<_LessonDialog> createState() => _LessonDialogState();
}

class _LessonDialogState extends State<_LessonDialog> {
  late final AdminLesson? l = widget.lesson;
  late String _topic = l?.topic ?? lessonTopics.first;
  late bool _published = l?.published ?? true;
  late final _titleKk = TextEditingController(text: l?.titleKk);
  late final _titleRu = TextEditingController(text: l?.titleRu);
  late final _descKk = TextEditingController(text: l?.descriptionKk);
  late final _descRu = TextEditingController(text: l?.descriptionRu);
  late final _urlKk = TextEditingController(text: l?.urlKk);
  late final _urlRu = TextEditingController(text: l?.urlRu);
  late final _minutes = TextEditingController(
    text: l?.minutes == null ? '' : '${l!.minutes}',
  );
  String? _error;

  @override
  void dispose() {
    for (final c in [
      _titleKk,
      _titleRu,
      _descKk,
      _descRu,
      _urlKk,
      _urlRu,
      _minutes,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final l10n = AdminLocalizations.of(context);
    final urlKk = _urlKk.text.trim();
    final urlRu = _urlRu.text.trim();
    final minutesText = _minutes.text.trim();
    final minutes = int.tryParse(minutesText);
    String? error;
    if (_titleKk.text.trim().isEmpty && _titleRu.text.trim().isEmpty) {
      error = l10n.lessonError('lesson_invalid');
    } else if ((urlKk.isEmpty && urlRu.isEmpty) ||
        (urlKk.isNotEmpty && !isLessonUrl(urlKk)) ||
        (urlRu.isNotEmpty && !isLessonUrl(urlRu))) {
      error = l10n.lessonError('lesson_url');
    } else if (minutesText.isNotEmpty &&
        (minutes == null || minutes < 1 || minutes > 600)) {
      error = l10n.lessonError('lesson_invalid');
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.pop(
      context,
      _Save(
        LessonDraft(
          topic: _topic,
          titleKk: _titleKk.text.trim(),
          titleRu: _titleRu.text.trim(),
          descriptionKk: _descKk.text.trim(),
          descriptionRu: _descRu.text.trim(),
          urlKk: urlKk,
          urlRu: urlRu,
          minutes: minutes,
          published: _published,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    Widget field(
      String key,
      TextEditingController c,
      String label, {
      int maxLength = 120,
      int maxLines = 1,
      TextInputType? keyboard,
    }) => TextField(
      key: ValueKey(key),
      controller: c,
      maxLength: maxLength,
      maxLines: maxLines,
      keyboardType: keyboard,
      decoration: InputDecoration(labelText: label),
    );
    return AlertDialog(
      title: Text(l == null ? l10n.lessonAdd : l10n.lessonEdit),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                key: const ValueKey('lesson-topic'),
                initialValue: _topic,
                decoration: InputDecoration(labelText: l10n.lessonTopicLabel),
                items: [
                  for (final t in lessonTopics)
                    DropdownMenuItem(
                      value: t,
                      child: Text(l10n.lessonTopic(t)),
                    ),
                ],
                onChanged: (t) => setState(() => _topic = t ?? _topic),
              ),
              field('lesson-title-kk', _titleKk, l10n.lessonTitleKk),
              field('lesson-title-ru', _titleRu, l10n.lessonTitleRu),
              field(
                'lesson-url-kk',
                _urlKk,
                l10n.lessonUrlKk,
                maxLength: 500,
                keyboard: TextInputType.url,
              ),
              field(
                'lesson-url-ru',
                _urlRu,
                l10n.lessonUrlRu,
                maxLength: 500,
                keyboard: TextInputType.url,
              ),
              Text(
                l10n.lessonUrlHint,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              field(
                'lesson-desc-kk',
                _descKk,
                l10n.lessonDescriptionKk,
                maxLength: 600,
                maxLines: 3,
              ),
              field(
                'lesson-desc-ru',
                _descRu,
                l10n.lessonDescriptionRu,
                maxLength: 600,
                maxLines: 3,
              ),
              field(
                'lesson-minutes',
                _minutes,
                l10n.lessonMinutesLabel,
                maxLength: 3,
                keyboard: TextInputType.number,
              ),
              SwitchListTile(
                key: const ValueKey('lesson-published'),
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.lessonShownInApp),
                value: _published,
                onChanged: (v) => setState(() => _published = v),
              ),
              if (_error case final e?)
                Text(
                  e,
                  key: const ValueKey('lesson-error'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        if (l != null)
          TextButton(
            key: const ValueKey('lesson-delete'),
            onPressed: () async {
              final sure = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: Text(l10n.lessonDeleteConfirm),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: Text(l10n.cancel),
                    ),
                    FilledButton(
                      key: const ValueKey('lesson-delete-confirm'),
                      onPressed: () => Navigator.pop(context, true),
                      child: Text(l10n.lessonDelete),
                    ),
                  ],
                ),
              );
              if (sure == true && context.mounted) {
                Navigator.pop(context, const _Delete());
              }
            },
            child: Text(l10n.lessonDelete),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('lesson-save'),
          onPressed: _save,
          child: Text(l10n.lessonSave),
        ),
      ],
    );
  }
}
