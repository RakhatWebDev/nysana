import 'dart:async';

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
import 'ward_handover.dart';
import 'ward_tournaments.dart';
import 'wards_screen.dart';

/// `/me/person/:id`: a ward's profile (task 7) with its number and QR code,
/// the public page switch, the details and «Edit», the tournaments it is
/// entered in (T09), and how to hand it over (an adult ward: a one-time
/// code, T19). The server answers `not_authorized` for anyone else's profile.
class WardScreen extends ConsumerStatefulWidget {
  const WardScreen({super.key, required this.personId});

  final String personId;

  @override
  ConsumerState<WardScreen> createState() => _WardScreenState();
}

class _WardScreenState extends ConsumerState<WardScreen> {
  bool _saving = false;

  Future<void> _setPublic(bool published) async {
    setState(() => _saving = true);
    final result = await ref
        .read(profileRepositoryProvider)
        .setPublic(widget.personId, published);
    if (result is RegistryOk) ref.invalidate(personProvider(widget.personId));
    if (!mounted) return;
    setState(() => _saving = false);
    if (result case RegistryFailed(:final error)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            NysanaIdLocalizations.of(context).registryMessage(error),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final id = widget.personId;
    final gap = const SizedBox(height: NysanaSpacing.md);
    final Widget body = switch (ref.watch(personProvider(id))) {
      AsyncData(value: RegistryOk(value: final profile)) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ProfileCard(
            name: profile.names.displayName(languageOf(context)),
            numberText: profile.nysanaNoText,
            isPublic: profile.isPublic,
            isMinor: profile.isMinorOn(DateTime.now()),
            busy: _saving,
            onPublicChanged: (v) => unawaited(_setPublic(v)),
          ),
          gap,
          PersonDetails(
            profile: profile,
            onEdit: () => unawaited(context.push('/me/person/$id/edit')),
          ),
          gap,
          WardTournaments(personId: id),
          gap,
          RecordTitlesCard(
            personId: id,
            onOpenTournament: (slug) => context.go('/tournaments/$slug'),
          ),
          TrophiesCard(
            personId: id,
            onOpenTournament: (slug) => context.go('/tournaments/$slug'),
          ),
          gap,
          if (profile.isMinorOn(DateTime.now()))
            const TransferHint()
          else
            WardHandoverCard(
              personId: id,
              name: profile.names.displayName(languageOf(context)),
            ),
        ],
      ),
      AsyncData(value: RegistryFailed(:final error)) => ErrorBanner(
        message: NysanaIdLocalizations.of(context).registryMessage(error),
        onRetry: () => ref.invalidate(personProvider(id)),
      ),
      AsyncError() => ErrorBanner(
        onRetry: () => ref.invalidate(personProvider(id)),
      ),
      _ => const Padding(
        padding: EdgeInsets.all(NysanaSpacing.xxl),
        child: Center(child: CircularProgressIndicator()),
      ),
    };
    return Scaffold(
      appBar: AppBar(title: Text(l10n.profileWards)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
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
