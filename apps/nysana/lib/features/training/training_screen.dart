import 'package:flutter/material.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';

/// Training (`/training`): the training diary. Empty until the section
/// is built.
class TrainingScreen extends StatelessWidget {
  const TrainingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.shellTabTraining)),
      body: EmptyState(
        icon: Icons.fitness_center_outlined,
        title: l10n.trainingEmpty,
      ),
    );
  }
}
