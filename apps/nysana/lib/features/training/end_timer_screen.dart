import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import '../../shared/preferences.dart';
import 'end_timer.dart';
import 'end_timer_signals.dart';
import 'training_providers.dart';

/// The archer's own shooting time for an end of `arrows` arrows; the
/// target's rule ([endSeconds]) until one is set. Kept on the device.
final endTimerSecondsProvider =
    NotifierProvider.family<EndTimerSecondsNotifier, int, int>(
      EndTimerSecondsNotifier.new,
      name: 'endTimerSecondsProvider',
    );

class EndTimerSecondsNotifier extends Notifier<int> {
  EndTimerSecondsNotifier(this.arrows);

  final int arrows;

  String get _key => 'nysana.training.endSeconds.$arrows';

  @override
  int build() {
    final saved = ref.watch(sharedPreferencesProvider).getInt(_key);
    if (saved != null && saved >= kMinEndSeconds && saved <= kMaxEndSeconds) {
      return saved;
    }
    return endSeconds(arrows);
  }

  /// Sets the time; the target's own time clears the saved one.
  Future<void> select(int seconds) async {
    final s = seconds.clamp(kMinEndSeconds, kMaxEndSeconds);
    state = s;
    final prefs = ref.read(sharedPreferencesProvider);
    try {
      if (s == endSeconds(arrows)) {
        await prefs.remove(_key);
      } else {
        await prefs.setInt(_key, s);
      }
    } catch (_) {
      // Kept for this session.
    }
  }
}

/// «Таймер 100 с» at the current end: a tap opens the timer on the whole
/// screen, a long press sets the archer's own time.
class EndTimerButton extends ConsumerWidget {
  const EndTimerButton({super.key, required this.arrows});

  final int arrows;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final seconds = ref.watch(endTimerSecondsProvider(arrows));
    return Tooltip(
      message: l10n.trainingTimerHint,
      child: TextButton.icon(
        key: const ValueKey('training-timer'),
        icon: const Icon(Icons.timer_outlined),
        label: Text(l10n.trainingTimer(seconds)),
        onPressed: () {
          // Inside the tap: a browser lets a page sound only after one.
          ref.read(endTimerSignalsProvider).prepare();
          final routine = ref.read(trainingShowRoutineProvider)
              ? ref.read(trainingRoutineProvider).value
              : null;
          showEndTimer(
            context,
            shootSeconds: seconds,
            routine: [
              for (final s in routine?.steps ?? const <RoutineStep>[]) s.title,
            ],
          );
        },
        onLongPress: () => _setTime(context, ref, seconds),
      ),
    );
  }

  Future<void> _setTime(BuildContext context, WidgetRef ref, int now) async {
    final picked = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      builder: (_) => _TimeSheet(arrows: arrows, initial: now),
    );
    if (picked == null) return;
    await ref.read(endTimerSecondsProvider(arrows).notifier).select(picked);
  }
}

class _TimeSheet extends StatefulWidget {
  const _TimeSheet({required this.arrows, required this.initial});

  final int arrows;
  final int initial;

  @override
  State<_TimeSheet> createState() => _TimeSheetState();
}

class _TimeSheetState extends State<_TimeSheet> {
  late int _seconds = widget.initial;

  void _step(int by) => setState(
    () => _seconds = (_seconds + by).clamp(kMinEndSeconds, kMaxEndSeconds),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final rule = endSeconds(widget.arrows);
    return Padding(
      padding: const EdgeInsets.all(NysanaSpacing.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.trainingTimerSetTitle, style: theme.textTheme.titleLarge),
          const SizedBox(height: NysanaSpacing.xs),
          Text(
            l10n.trainingTimerSetHint(widget.arrows, rule),
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: NysanaSpacing.lg),
          Row(
            children: [
              IconButton.filledTonal(
                key: const ValueKey('training-timer-less'),
                tooltip: l10n.trainingLess,
                onPressed: _seconds > kMinEndSeconds
                    ? () => _step(-kEndSecondsStep)
                    : null,
                icon: const Icon(Icons.remove),
              ),
              Expanded(
                child: Text(
                  l10n.trainingTimerSeconds(_seconds),
                  key: const ValueKey('training-timer-value'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineMedium,
                ),
              ),
              IconButton.filledTonal(
                key: const ValueKey('training-timer-more'),
                tooltip: l10n.trainingMore,
                onPressed: _seconds < kMaxEndSeconds
                    ? () => _step(kEndSecondsStep)
                    : null,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          if (_seconds != rule) ...[
            const SizedBox(height: NysanaSpacing.sm),
            NysanaButton(
              key: const ValueKey('training-timer-reset'),
              label: l10n.trainingTimerReset(rule),
              variant: NysanaButtonVariant.text,
              onPressed: () => setState(() => _seconds = rule),
            ),
          ],
          const SizedBox(height: NysanaSpacing.md),
          NysanaButton(
            key: const ValueKey('training-timer-save'),
            label: l10n.trainingSave,
            onPressed: () => Navigator.of(context).pop(_seconds),
          ),
        ],
      ),
    );
  }
}

/// Opens the end timer over the whole screen. It records nothing: the end
/// is entered as usual after it. [routine] — the titles of the archer's
/// routine steps, shown in one line (none — no line).
Future<void> showEndTimer(
  BuildContext context, {
  required int shootSeconds,
  List<String> routine = const [],
}) => Navigator.of(context, rootNavigator: true).push(
  PageRouteBuilder<void>(
    opaque: true,
    pageBuilder: (_, _, _) => EndTimerScreen(
      timer: EndTimer(shootSeconds: shootSeconds),
      routine: routine,
    ),
    transitionsBuilder: (_, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
  ),
);

/// The running timer: the whole screen in the phase's colour with the
/// seconds left in big digits, so it reads from the shooting line. Any tap
/// stops it and goes back.
class EndTimerScreen extends ConsumerStatefulWidget {
  const EndTimerScreen({
    super.key,
    required this.timer,
    this.routine = const [],
  });

  final EndTimer timer;

  /// Titles of the routine steps; empty — the line is not shown.
  final List<String> routine;

  @override
  ConsumerState<EndTimerScreen> createState() => _EndTimerScreenState();
}

class _EndTimerScreenState extends ConsumerState<EndTimerScreen>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  late final EndTimerSignals _signals;
  Duration? _last;
  late EndTimerReading _reading = widget.timer.at(Duration.zero);

  @override
  void initState() {
    super.initState();
    _signals = ref.read(endTimerSignalsProvider);
    _signals.keepScreenOn(true);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _ticker = createTicker(_tick)..start();
    _tick(Duration.zero);
  }

  void _tick(Duration elapsed) {
    final timer = widget.timer;
    // After a pause (the phone asleep, the app hidden) only the latest
    // signal sounds: a burst of every skipped one would mislead.
    final due = timer.signalsBetween(_last, elapsed);
    if (due.isNotEmpty) _signals.play(due.last);
    _last = elapsed;
    final reading = timer.at(elapsed);
    if (reading.phase == EndTimerPhase.over) _ticker.stop();
    if (reading != _reading ||
        (reading.shootFraction - _reading.shootFraction).abs() > 0.002) {
      setState(() => _reading = reading);
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _signals.keepScreenOn(false);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = NysanaColors.of(context);
    final r = _reading;
    // The archery lights: red to wait, green to shoot, yellow for the last
    // 30 seconds, red when time is up.
    final tone = switch (r.phase) {
      EndTimerPhase.prepare => colors.error,
      EndTimerPhase.shoot => colors.success,
      EndTimerPhase.warning => colors.warning,
      EndTimerPhase.over => colors.error,
    };
    final label = switch (r.phase) {
      EndTimerPhase.prepare => l10n.trainingTimerPrepare,
      EndTimerPhase.shoot => l10n.trainingTimerShoot,
      EndTimerPhase.warning => l10n.trainingTimerWarning,
      EndTimerPhase.over => l10n.trainingTimerOver,
    };
    final ink = tone.onFill;
    final over = r.phase == EndTimerPhase.over;
    final routine = widget.routine;
    return Scaffold(
      backgroundColor: tone.fill,
      body: GestureDetector(
        key: const ValueKey('training-timer-screen'),
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(context).pop(),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(NysanaSpacing.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  liveRegion: true,
                  child: Text(
                    label,
                    key: const ValueKey('training-timer-phase'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineLarge?.copyWith(color: ink),
                  ),
                ),
                Expanded(
                  child: FittedBox(
                    child: Text(
                      '${r.secondsLeft}',
                      key: const ValueKey('training-timer-left'),
                      style: theme.textTheme.displayLarge?.copyWith(
                        color: ink,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
                if (r.phase != EndTimerPhase.prepare && !over) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(NysanaRadii.pill),
                    child: LinearProgressIndicator(
                      value: r.shootFraction,
                      minHeight: NysanaSpacing.md,
                      color: ink,
                      backgroundColor: tone.container,
                    ),
                  ),
                  const SizedBox(height: NysanaSpacing.md),
                ],
                Text(
                  l10n.trainingTimerOf(widget.timer.shootSeconds),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium?.copyWith(color: ink),
                ),
                // The archer's routine, one thin line; it does not scroll.
                if (routine.isNotEmpty) ...[
                  const SizedBox(height: NysanaSpacing.sm),
                  Text(
                    routine.join(' · '),
                    key: const ValueKey('training-timer-routine'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(color: ink),
                  ),
                ],
                const SizedBox(height: NysanaSpacing.lg),
                Text(
                  over
                      ? l10n.trainingTimerTapToReturn
                      : l10n.trainingTimerTapToStop,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge?.copyWith(color: ink),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
