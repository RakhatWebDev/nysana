import 'package:flutter/material.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';

/// Tournaments (`/tournaments`): official events. Empty until the section is
/// built.
class TournamentsScreen extends StatelessWidget {
  const TournamentsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.shellTabTournaments)),
      body: EmptyState(
        icon: Icons.emoji_events_outlined,
        title: l10n.tournamentsEmpty,
      ),
    );
  }
}
