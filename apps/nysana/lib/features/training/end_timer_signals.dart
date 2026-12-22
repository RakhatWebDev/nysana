// Sound and a screen that stays on while the end timer runs (T25), without
// extra packages: on Android a small channel in MainActivity (ToneGenerator,
// FLAG_KEEP_SCREEN_ON), on iOS the same channel in AppDelegate, on the web the Web Audio and Screen Wake Lock APIs.
// A failure is never shown: the timer works silently.

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'end_timer.dart';
import 'end_timer_signals_io.dart'
    if (dart.library.js_interop) 'end_timer_signals_web.dart';

/// Beeps as on/off lengths in ms: on, off, on, …
const Map<EndTimerSignal, List<int>> kSignalPattern = {
  EndTimerSignal.toLine: [250, 200, 250],
  EndTimerSignal.start: [700],
  EndTimerSignal.warning: [250],
  EndTimerSignal.stop: [300, 200, 300, 200, 300],
};

/// The device side of the timer.
abstract interface class EndTimerSignals {
  /// Called from the tap that opens the timer: a browser lets a page make
  /// sound only after a gesture.
  void prepare();

  /// Plays [signal] and vibrates.
  Future<void> play(EndTimerSignal signal);

  /// Keeps the screen on while [on].
  Future<void> keepScreenOn(bool on);
}

/// The device's signals; tests override it with a recorder.
final endTimerSignalsProvider = Provider<EndTimerSignals>(
  (ref) => DeviceEndTimerSignals(),
  name: 'endTimerSignalsProvider',
);

/// Sound by the platform beeper, vibration by [HapticFeedback].
final class DeviceEndTimerSignals implements EndTimerSignals {
  final _beeper = PlatformBeeper();

  @override
  void prepare() => _quiet(_beeper.prepare);

  @override
  Future<void> play(EndTimerSignal signal) async {
    await _quietAsync(() => _beeper.beeps(kSignalPattern[signal]!));
    await _quietAsync(
      signal == EndTimerSignal.warning
          ? HapticFeedback.mediumImpact
          : HapticFeedback.heavyImpact,
    );
  }

  @override
  Future<void> keepScreenOn(bool on) =>
      _quietAsync(() => _beeper.keepScreenOn(on));
}

void _quiet(void Function() f) {
  try {
    f();
  } catch (_) {}
}

Future<void> _quietAsync(Future<void> Function() f) async {
  try {
    await f();
  } catch (_) {}
}
