import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:nysana_ui/nysana_ui.dart';

/// «Прогнозисты» (`/tournaments/:slug/predictors`): the table of the
/// tournament's «Кто победит?» votes, by pseudonym. Open to a guest.
class PredictorsScreen extends ConsumerWidget {
  const PredictorsScreen({super.key, required this.slug});

  final String slug;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = NysanaCompetitionsLocalizations.of(context);
    final data = ref.watch(tournamentDataProvider(slug));
    final id = data.value?.tournament.id;
    final table = id == null ? null : ref.watch(predictorTableProvider(id));

    final Widget body;
    if (table?.value case final rows?) {
      body = RefreshIndicator(
        onRefresh: () => ref.refresh(predictorTableProvider(id!).future),
        child: PredictorTableView(rows: rows),
      );
    } else if (data.hasError || (table?.hasError ?? false)) {
      body = Padding(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        child: ErrorBanner(
          onRetry: () {
            ref.invalidate(tournamentDataProvider(slug));
            if (id != null) ref.invalidate(predictorTableProvider(id));
          },
        ),
      );
    } else if (data.hasValue && id == null) {
      body = EmptyState(icon: Icons.search_off, title: c.competitionsNotFound);
    } else {
      body = const Center(child: CircularProgressIndicator());
    }
    return Scaffold(
      appBar: AppBar(title: Text(c.competitionsPredictorsTitle)),
      body: body,
    );
  }
}
