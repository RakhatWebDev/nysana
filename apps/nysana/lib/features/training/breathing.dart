import 'package:flutter/material.dart';
import 'package:nysana_ui/nysana_ui.dart';

import 'drills.dart';

/// The breathing reset between match ends: in 4 — hold 4 — out 6.
const resetBreathing = [
  (phase: BreathPhase.inhale, seconds: 4),
  (phase: BreathPhase.hold, seconds: 4),
  (phase: BreathPhase.exhale, seconds: 6),
];

/// Where [pattern] is after [elapsed] whole seconds: the phase, whether the
/// lungs are full (in and the hold after it) and the seconds left in it.
({BreathPhase phase, bool full, int left}) breathAt(
  List<({BreathPhase phase, int seconds})> pattern,
  int elapsed,
) {
  final cycle = pattern.fold(0, (a, p) => a + p.seconds);
  var t = elapsed % cycle;
  var full = false;
  for (final p in pattern) {
    if (t < p.seconds) {
      if (p.phase == BreathPhase.inhale) full = true;
      return (phase: p.phase, full: full, left: p.seconds - t);
    }
    t -= p.seconds;
    full = switch (p.phase) {
      BreathPhase.inhale => true,
      BreathPhase.exhale => false,
      BreathPhase.hold => full,
    };
  }
  return (phase: pattern.first.phase, full: false, left: pattern.first.seconds);
}

/// A circle that grows while breathing in and shrinks while breathing out,
/// over the phase's [seconds].
class BreathingCircle extends StatelessWidget {
  const BreathingCircle({
    super.key,
    required this.full,
    required this.seconds,
    this.size = NysanaSpacing.xxxl + NysanaSpacing.md,
  });

  final bool full;
  final int seconds;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final small = size / 2.5;
    return SizedBox.square(
      dimension: size,
      child: Center(
        child: AnimatedContainer(
          duration: Duration(seconds: seconds),
          curve: Curves.easeInOut,
          width: full ? size : small,
          height: full ? size : small,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: scheme.secondary,
          ),
        ),
      ),
    );
  }
}
