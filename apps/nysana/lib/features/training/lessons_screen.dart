import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import '../../shared/lessons.dart';
import '../../shared/pilot.dart';

/// «Уроки» (`/lessons`, open to a guest): video lessons by topic. A tap
/// opens the video on its site (YouTube, Instagram, TikTok); the app has no
/// player of its own.
class LessonsScreen extends ConsumerWidget {
  const LessonsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final async = ref.watch(lessonsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.lessonsTitle)),
      body: switch (async) {
        AsyncData(:final value) when value.isEmpty => EmptyState(
          icon: Icons.ondemand_video_outlined,
          title: l10n.lessonsEmpty,
        ),
        AsyncData(:final value) => RefreshIndicator(
          onRefresh: () => ref.refresh(lessonsProvider.future),
          child: _LessonsList(lessons: value),
        ),
        AsyncError() => Padding(
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          child: ErrorBanner(onRetry: () => ref.invalidate(lessonsProvider)),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

class _LessonsList extends StatelessWidget {
  const _LessonsList({required this.lessons});

  final List<Lesson> lessons;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final byTopic = <LessonTopic, List<Lesson>>{};
    for (final l in lessons) {
      (byTopic[l.topic] ??= []).add(l);
    }
    return ListView(
      padding: const EdgeInsets.all(NysanaSpacing.lg),
      children: [
        for (final topic in LessonTopic.values)
          if (byTopic[topic] case final list?) ...[
            Padding(
              padding: const EdgeInsets.only(
                top: NysanaSpacing.sm,
                bottom: NysanaSpacing.sm,
              ),
              child: Text(
                lessonTopicText(l10n, topic),
                style: theme.textTheme.titleMedium,
              ),
            ),
            for (final lesson in list)
              Padding(
                padding: const EdgeInsets.only(bottom: NysanaSpacing.md),
                child: _LessonCard(lesson: lesson),
              ),
          ],
      ],
    );
  }
}

String lessonTopicText(NysanaAppLocalizations l10n, LessonTopic t) =>
    switch (t) {
      LessonTopic.beginner => l10n.lessonsTopicBeginner,
      LessonTopic.technique => l10n.lessonsTopicTechnique,
      LessonTopic.gear => l10n.lessonsTopicGear,
      LessonTopic.rules => l10n.lessonsTopicRules,
      LessonTopic.other => l10n.lessonsTopicOther,
    };

class _LessonCard extends ConsumerWidget {
  const _LessonCard({required this.lesson});

  final Lesson lesson;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final view = lesson.viewFor(l10n.localeName);
    final meta = [
      if (view.minutes case final m?) l10n.lessonsMinutes(m),
      if (view.videoLanguage != l10n.localeName)
        view.videoLanguage == 'kk' ? l10n.lessonsVideoKk : l10n.lessonsVideoRu,
    ];
    return NysanaCard(
      key: ValueKey('lesson-${lesson.id}'),
      onTap: () => unawaited(_open(context, ref, view)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Thumbnail(url: view.thumbnailUrl),
          const SizedBox(width: NysanaSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(view.title, style: theme.textTheme.titleMedium),
                if (view.description case final d?)
                  Text(
                    d,
                    style: theme.textTheme.bodySmall,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                if (meta.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: NysanaSpacing.xs),
                    child: Text(
                      meta.join(' · '),
                      style: theme.textTheme.labelSmall,
                    ),
                  ),
              ],
            ),
          ),
          const Icon(Icons.open_in_new),
        ],
      ),
    );
  }

  Future<void> _open(
    BuildContext context,
    WidgetRef ref,
    LessonView view,
  ) async {
    ref.read(pilotProvider).event('lesson_open_${lesson.id}');
    final messenger = ScaffoldMessenger.of(context);
    final failed = NysanaAppLocalizations.of(context).lessonsOpenFailed;
    var ok = false;
    try {
      ok = await ref.read(linkOpenerProvider)(Uri.parse(view.url));
    } on Object {
      ok = false;
    }
    if (!ok) messenger.showSnackBar(SnackBar(content: Text(failed)));
  }
}

/// A 16:9 preview for a YouTube link, a play icon otherwise.
class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.url});

  final String? url;

  static const _width = 112.0;
  static const _height = 63.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final placeholder = Container(
      width: _width,
      height: _height,
      color: scheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Icon(Icons.play_circle_outline, color: scheme.onSurfaceVariant),
    );
    final u = url;
    return ClipRRect(
      borderRadius: BorderRadius.circular(NysanaRadii.sm),
      child: u == null
          ? placeholder
          : Image.network(
              u,
              width: _width,
              height: _height,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => placeholder,
            ),
    );
  }
}
