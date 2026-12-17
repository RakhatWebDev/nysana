import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_competitions/nysana_competitions.dart'
    show RecordTitlesCard, TrophiesCard;
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import 'person_details.dart';
import 'person_text.dart';
import 'profile_card.dart';
import 'profile_providers.dart';

/// `/p/KZ-10001`: a person's public page by Nysana ID number, outside the
/// shell and open to a guest. Shows only what `person_public` gives: the
/// name, the number, the country (none for a child), the QR code to pass it
/// on, and the results (empty until tournaments exist). Never the birth
/// date, sex or identifiers.
///
/// [number] is null when the address holds no valid number. A number with
/// no page (unknown, merged, or not published) reads as not found.
class PublicPersonScreen extends ConsumerWidget {
  const PublicPersonScreen({super.key, required this.number});

  final int? number;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final number = this.number;
    final notFound = EmptyState(
      icon: Icons.person_off_outlined,
      title: l10n.profilePublicNotFound,
    );
    final Widget body = number == null
        ? notFound
        : switch (ref.watch(publicPersonProvider(number))) {
            AsyncData(value: RegistryOk(value: final PublicPerson person)) =>
              _Page(person: person),
            AsyncData(value: RegistryOk()) => notFound,
            AsyncData(value: RegistryFailed(:final error)) => Padding(
              padding: const EdgeInsets.all(NysanaSpacing.lg),
              child: ErrorBanner(
                message: NysanaIdLocalizations.of(
                  context,
                ).registryMessage(error),
                onRetry: () => ref.invalidate(publicPersonProvider(number)),
              ),
            ),
            AsyncError() => Padding(
              padding: const EdgeInsets.all(NysanaSpacing.lg),
              child: ErrorBanner(
                onRetry: () => ref.invalidate(publicPersonProvider(number)),
              ),
            ),
            _ => const Padding(
              padding: EdgeInsets.all(NysanaSpacing.xxl),
              child: Center(child: CircularProgressIndicator()),
            ),
          };
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(
          onPressed: () => context.canPop() ? context.pop() : context.go('/'),
        ),
      ),
      body: SingleChildScrollView(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: NysanaSizes.contentMaxWidth,
            ),
            child: body,
          ),
        ),
      ),
    );
  }
}

class _Page extends StatelessWidget {
  const _Page({required this.person});

  final PublicPerson person;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final country = person.country;
    return Padding(
      padding: const EdgeInsets.all(NysanaSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ProfileCard(
            name: person.displayName(languageOf(context)),
            numberText: person.nysanaNoText,
            isPublic: true,
            isMinor: person.isMinor,
            showOpen: false,
            onPublicChanged: null,
          ),
          if (country != null) ...[
            const SizedBox(height: NysanaSpacing.md),
            NysanaCard(
              child: Row(
                children: [
                  Expanded(child: Text(l10n.profileCountry)),
                  Text(country),
                ],
              ),
            ),
          ],
          const SizedBox(height: NysanaSpacing.md),
          RecordTitlesCard(
            nysanaNo: person.nysanaNo,
            onOpenTournament: (slug) => context.go('/tournaments/$slug'),
          ),
          TrophiesCard(
            nysanaNo: person.nysanaNo,
            showEmpty: false,
            onOpenTournament: (slug) => context.go('/tournaments/$slug'),
          ),
          const SizedBox(height: NysanaSpacing.md),
          HistoryBlock(
            icon: Icons.emoji_events_outlined,
            title: l10n.shellTabTournaments,
            message: l10n.publicResultsEmpty,
          ),
        ],
      ),
    );
  }
}
