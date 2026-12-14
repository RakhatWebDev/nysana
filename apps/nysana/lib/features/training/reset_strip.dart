import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import 'breathing.dart';
import 'drills.dart';

/// How long the reset between match ends lasts.
const resetSeconds = 30;

/// «Сброс 30 с» after a match end (not the last): a breathing circle
/// (in 4 — hold 4 — out 6), the anchor phrase and a countdown. Closes by
/// itself after [resetSeconds]; «Пропустить» closes it at once.
class ResetStrip extends StatefulWidget {
  const ResetStrip({super.key, required this.anchor, required this.onDone});

  /// The anchor phrase: the archer's own routine line, or the default.
  final String anchor;
  final VoidCallback onDone;

  @override
  State<ResetStrip> createState() => _ResetStripState();
}

class _ResetStripState extends State<ResetStrip> {
  Timer? _timer;
  int _elapsed = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _elapsed++);
      if (_elapsed >= resetSeconds) _done();
    });
  }

  void _done() {
    _timer?.cancel();
    _timer = null;
    widget.onDone();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final b = breathAt(resetBreathing, _elapsed);
    final phase = switch (b.phase) {
      BreathPhase.inhale => l10n.trainingBreathIn,
      BreathPhase.hold => l10n.trainingBreathHold,
      BreathPhase.exhale => l10n.trainingBreathOut,
    };
    return Container(
      key: const ValueKey('training-reset'),
      padding: const EdgeInsets.all(NysanaSpacing.md),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(NysanaRadii.md),
      ),
      child: Row(
        children: [
          BreathingCircle(
            full: b.full,
            seconds: resetBreathing
                .firstWhere((p) => p.phase == b.phase)
                .seconds,
          ),
          const SizedBox(width: NysanaSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.trainingReset(resetSeconds - _elapsed),
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.onSecondaryContainer,
                  ),
                ),
                Text(
                  phase,
                  key: const ValueKey('training-reset-phase'),
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: scheme.onSecondaryContainer,
                  ),
                ),
                Text(
                  widget.anchor,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSecondaryContainer,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            key: const ValueKey('training-reset-skip'),
            onPressed: _done,
            child: Text(l10n.trainingResetSkip),
          ),
        ],
      ),
    );
  }
}
