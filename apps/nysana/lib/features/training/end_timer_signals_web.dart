// The web: a sine beep through Web Audio and the Screen Wake Lock API,
// with only dart:js_interop (no package).

import 'dart:js_interop';

@JS('AudioContext')
extension type _AudioContext._(JSObject _) implements JSObject {
  external _AudioContext();
  external double get currentTime;
  external String get state;
  external JSObject get destination;
  external JSPromise<JSAny?> resume();
  external _Oscillator createOscillator();
  external _Gain createGain();
}

extension type _Param._(JSObject _) implements JSObject {
  external void setValueAtTime(double value, double time);
}

extension type _Oscillator._(JSObject _) implements JSObject {
  external _Param get frequency;
  external set type(String value);
  external void connect(JSObject node);
  external void start(double when);
  external void stop(double when);
}

extension type _Gain._(JSObject _) implements JSObject {
  external _Param get gain;
  external void connect(JSObject node);
}

extension type _WakeLock._(JSObject _) implements JSObject {
  external JSPromise<_Sentinel> request(String type);
}

extension type _Sentinel._(JSObject _) implements JSObject {
  external JSPromise<JSAny?> release();
}

@JS('navigator.wakeLock')
external _WakeLock? get _wakeLock;

@JS('AudioContext')
external JSAny? get _audioContextClass;

final class PlatformBeeper {
  _AudioContext? _ctx;
  _Sentinel? _lock;

  _AudioContext? _context() {
    if (_ctx != null) return _ctx;
    if (_audioContextClass == null) return null;
    return _ctx = _AudioContext();
  }

  /// Creates (or wakes) the audio context inside the user's tap.
  void prepare() {
    final ctx = _context();
    if (ctx != null && ctx.state == 'suspended') ctx.resume();
  }

  Future<void> beeps(List<int> pattern) async {
    final ctx = _context();
    if (ctx == null) return;
    if (ctx.state == 'suspended') await ctx.resume().toDart;
    var at = ctx.currentTime + 0.02;
    for (var i = 0; i < pattern.length; i++) {
      final s = pattern[i] / 1000;
      if (i.isEven) {
        final osc = ctx.createOscillator();
        final gain = ctx.createGain();
        osc.type = 'square';
        osc.frequency.setValueAtTime(880, at);
        gain.gain.setValueAtTime(0.25, at);
        gain.gain.setValueAtTime(0, at + s);
        osc.connect(gain);
        gain.connect(ctx.destination);
        osc.start(at);
        osc.stop(at + s + 0.02);
      }
      at += s;
    }
  }

  Future<void> keepScreenOn(bool on) async {
    if (on) {
      final api = _wakeLock;
      if (api == null || _lock != null) return;
      _lock = await api.request('screen').toDart;
    } else {
      final lock = _lock;
      _lock = null;
      if (lock != null) await lock.release().toDart;
    }
  }
}
