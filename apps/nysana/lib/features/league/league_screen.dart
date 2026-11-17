import 'package:flutter/material.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';

/// League (`/league`): regular round-robin tournaments. Empty until the
/// section is built.
class LeagueScreen extends StatelessWidget {
  const LeagueScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.shellTabLeague)),
      body: EmptyState(
        icon: Icons.leaderboard_outlined,
        title: l10n.leagueEmpty,
      ),
    );
  }
}
