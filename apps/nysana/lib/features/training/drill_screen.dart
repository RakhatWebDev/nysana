import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import '../../shared/pilot.dart';
import 'breathing.dart';
import 'drills.dart';
import 'drills_screen.dart';
import 'training_providers.dart';

/// One drill (`/training/drills/:id`): its steps; breathing drills breathe
/// with a counted animation, the others run a timer over the whole
/// exercise. «Сделал» marks it in the diary; a technique drill adds a
/// technique block to the training that goes on, or starts one.
class DrillScreen extends ConsumerStatefulWidget {
  const DrillScreen({super.key, required this.drillId});

  final String drillId;

  @override
  ConsumerState<DrillScreen> createState() => _DrillScreenState();
}

class _DrillScreenState extends ConsumerState<DrillScreen> {
  Timer? _timer;
  int _elapsed = 0;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _start(Drill d) {
    _timer?.cancel();
    setState(() => _elapsed = 0);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _elapsed++);
      if (_elapsed >= d.minutes * 60) _stop();
    });
  }

  void _stop() {
    _timer?.cancel();
    setState(() => _timer = null);
  }

  Future<void> _done(Drill d) async {
    final l10n = NysanaAppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final diary = ref.read(trainingDiaryProvider).value;
    if (diary == null) return;
    try {
      final active = await diary.activeSession();
      await diary.logDrill(d.id, sessionId: active?.id);
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.trainingDrillDoneSaved)),
      );
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.trainingSaveError)));
    }
  }

  Future<void> _toTraining(Drill d) async {
    final l10n = NysanaAppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final diary = ref.read(trainingDiaryProvider).value;
    if (diary == null) return;
    final purpose = BlockPurpose.fromWire(d.blockPurpose);
    final setup = BlockSetup(
      kind: BlockKind.count,
      purpose: purpose ?? BlockPurpose.technique,
    );
    try {
      final active = await diary.activeSession();
      final String id;
      if (active == null) {
        id = await diary.startSession(first: setup);
        ref.read(pilotProvider).event(PilotEvents.trainingStarted);
      } else {
        id = active.id;
        await diary.addBlock(id, setup);
      }
      router.go('/training/s/$id');
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.trainingSaveError)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    final drills = ref.watch(drillsProvider).value;
    final d = drills?.where((x) => x.id == widget.drillId).firstOrNull;
    if (d == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.trainingDrills)),
        body: drills == null
            ? const Center(child: CircularProgressIndicator())
            : EmptyState(
                icon: Icons.search_off,
                title: l10n.trainingNotFound,
                actionLabel: l10n.trainingDrills,
                onAction: () => context.go('/training/drills'),
              ),
      );
    }
    final done = [
      for (final e
          in ref.watch(trainingDrillLogProvider).value ??
              const <DrillLogEntry>[])
        if (e.drillId == d.id) e,
    ].length;
    final running = _timer != null;
    final breathing = d.breathing;
    final source = d.source == 'apps-review'
        ? l10n.trainingDrillSourceApps
        : Uri.tryParse(d.source)?.host ?? d.source;

    return Scaffold(
      appBar: AppBar(title: Text(d.titleIn(lang))),
      body: ListView(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        children: [
          NysanaHeroCard(
            padding: const EdgeInsets.all(NysanaSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(breathing != null ? Icons.air : Icons.timer_outlined),
                    const SizedBox(width: NysanaSpacing.md),
                    Expanded(
                      child: Text(
                        l10n.trainingDrillMinutes(d.minutes),
                        style: theme.textTheme.headlineSmall?.copyWith(
                          color: NysanaBrand.heroInk,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: NysanaSpacing.sm),
                Text(
                  [
                    l10n.trainingDrillLevel(d.level),
                    for (final s in d.situations) situationName(l10n, s),
                  ].join(' · '),
                ),
                if (done > 0) ...[
                  const SizedBox(height: NysanaSpacing.xs),
                  Text(
                    l10n.trainingDrillDoneTimes(done),
                    key: const ValueKey('drill-done-times'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: NysanaBrand.heroMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: NysanaSpacing.md),
          for (final (i, step) in d.stepsIn(lang).indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: NysanaSpacing.sm),
              child: Text('${i + 1}. $step', style: theme.textTheme.bodyLarge),
            ),
          const SizedBox(height: NysanaSpacing.md),
          NysanaCard(
            child: running
                ? Column(
                    children: [
                      if (breathing != null)
                        _Breath(pattern: breathing, elapsed: _elapsed)
                      else
                        Text(
                          _clock(d.minutes * 60 - _elapsed),
                          key: const ValueKey('drill-timer'),
                          style: theme.textTheme.displaySmall,
                        ),
                      const SizedBox(height: NysanaSpacing.md),
                      NysanaButton(
                        key: const ValueKey('drill-stop'),
                        label: l10n.trainingDrillStop,
                        variant: NysanaButtonVariant.secondary,
                        onPressed: _stop,
                      ),
                    ],
                  )
                : NysanaButton(
                    key: const ValueKey('drill-start'),
                    label: l10n.trainingDrillStart,
                    icon: breathing != null ? Icons.air : Icons.timer_outlined,
                    expanded: true,
                    variant: NysanaButtonVariant.secondary,
                    onPressed: () => _start(d),
                  ),
          ),
          const SizedBox(height: NysanaSpacing.md),
          Text(
            l10n.trainingDrillSource(source),
            style: theme.textTheme.bodySmall,
          ),
          Text(l10n.trainingDrillsUnverified, style: theme.textTheme.bodySmall),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          child: Row(
            children: [
              if (d.blockPurpose != null) ...[
                Expanded(
                  child: NysanaButton(
                    key: const ValueKey('drill-to-training'),
                    label: l10n.trainingDrillToTraining,
                    variant: NysanaButtonVariant.secondary,
                    onPressed: () => _toTraining(d),
                  ),
                ),
                const SizedBox(width: NysanaSpacing.md),
              ],
              Expanded(
                child: NysanaButton(
                  key: const ValueKey('drill-done'),
                  label: l10n.trainingDrillDone,
                  icon: Icons.check,
                  onPressed: () => _done(d),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// `4:05`.
String _clock(int seconds) {
  final s = seconds < 0 ? 0 : seconds;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

class _Breath extends StatelessWidget {
  const _Breath({required this.pattern, required this.elapsed});

  final List<({BreathPhase phase, int seconds})> pattern;
  final int elapsed;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final b = breathAt(pattern, elapsed);
    final label = switch (b.phase) {
      BreathPhase.inhale => l10n.trainingBreathInhale,
      BreathPhase.hold => l10n.trainingBreathPause,
      BreathPhase.exhale => l10n.trainingBreathExhale,
    };
    return Column(
      children: [
        BreathingCircle(
          full: b.full,
          seconds: b.left,
          size: NysanaSpacing.xxxl * 3,
        ),
        const SizedBox(height: NysanaSpacing.md),
        Text(
          '$label · ${b.left}',
          key: const ValueKey('drill-breath'),
          style: theme.textTheme.headlineSmall,
        ),
      ],
    );
  }
}
