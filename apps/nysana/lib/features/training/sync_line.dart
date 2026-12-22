import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import 'training_providers.dart';

/// Whether the diary is on the server. The Training tab shows it only while
/// something waits; a training shows it [always], «Отправлено» included, so
/// the archer sees that an end is safe. Nothing in a build without a server.
class TrainingSyncLine extends ConsumerWidget {
  const TrainingSyncLine({super.key, this.always = false});

  final bool always;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(trainingSyncStateProvider).value;
    if (s == null || !s.known) return const SizedBox.shrink();
    final problem =
        s.pending > 0 && (s.needsLogin || s.needsProfile || s.rejected > 0);
    if (always && !problem) return _Quiet(state: s);
    if (s.pending == 0) return const SizedBox.shrink();
    return _Card(state: s, problem: problem);
  }
}

/// One small line: «Отправлено» or «Сохранено на телефоне…».
class _Quiet extends StatelessWidget {
  const _Quiet({required this.state});

  final TrainingSyncState state;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final (icon, text) = state.allSent
        ? (Icons.cloud_done_outlined, l10n.trainingSyncSent)
        : state.offline
        ? (Icons.smartphone_outlined, l10n.trainingSyncSavedOffline)
        : (Icons.cloud_upload_outlined, l10n.trainingSyncSaved);
    return Padding(
      key: const ValueKey('training-sync'),
      padding: const EdgeInsets.only(bottom: NysanaSpacing.sm),
      child: Row(
        children: [
          Icon(
            icon,
            size: NysanaSizes.iconSm,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: NysanaSpacing.sm),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Card extends ConsumerWidget {
  const _Card({required this.state, required this.problem});

  final TrainingSyncState state;
  final bool problem;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final colors = NysanaColors.of(context);
    // Nothing is wrong when only the profile is missing.
    final c = problem && (state.needsLogin || !state.needsProfile)
        ? colors.error
        : colors.warning;
    final profile = !state.needsLogin && state.needsProfile;
    final retry = !state.needsLogin && !profile && state.rejected > 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: NysanaSpacing.md),
      child: DecoratedBox(
        key: const ValueKey('training-sync'),
        decoration: BoxDecoration(
          color: c.container,
          borderRadius: BorderRadius.circular(NysanaRadii.md),
        ),
        child: Padding(
          padding: const EdgeInsets.all(NysanaSpacing.md),
          child: Row(
            children: [
              Icon(Icons.cloud_upload_outlined, color: c.onContainer),
              const SizedBox(width: NysanaSpacing.md),
              Expanded(
                child: Text(
                  state.needsLogin
                      ? l10n.trainingSyncLogin
                      : profile
                      ? l10n.trainingSyncProfile
                      : retry
                      ? l10n.trainingSyncRejected
                      : l10n.trainingSyncPending,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(color: c.onContainer),
                ),
              ),
              if (profile)
                TextButton(
                  key: const ValueKey('training-sync-profile'),
                  style: TextButton.styleFrom(foregroundColor: c.onContainer),
                  onPressed: () => context.go('/me/find'),
                  child: Text(l10n.trainingSyncProfileButton),
                ),
              if (retry)
                TextButton(
                  key: const ValueKey('training-sync-retry'),
                  style: TextButton.styleFrom(foregroundColor: c.onContainer),
                  onPressed: state.syncing
                      ? null
                      : () => unawaited(
                          ref
                              .read(trainingDiaryProvider)
                              .value
                              ?.retryRejected(),
                        ),
                  child: Text(l10n.trainingRetry),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
