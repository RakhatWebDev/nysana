import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:nysana_ui/nysana_ui.dart';

/// «Рекорды Казахстана» (`/records`, open to a guest): country records by
/// target, men and women; a record opens its history.
class RecordsScreen extends ConsumerWidget {
  const RecordsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = NysanaCompetitionsLocalizations.of(context);
    final async = ref.watch(countryRecordsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(c.recordsTitle)),
      body: switch (async) {
        AsyncData(:final value) => CountryRecordsView(
          records: value,
          onOpenTournament: (slug) => context.go('/tournaments/$slug'),
          onOpenPerson: (no) => context.push('/p/$no'),
        ),
        AsyncError() => Padding(
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          child: ErrorBanner(
            onRetry: () => ref.invalidate(countryRecordsProvider),
          ),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}
