// Phones: the channel in Android's MainActivity and iOS's AppDelegate.
// A build without the handler gets MissingPluginException, which the
// caller ignores.

import 'package:flutter/services.dart';

const _channel = MethodChannel('kz.nysana.live/end_timer');

final class PlatformBeeper {
  void prepare() {}

  Future<void> beeps(List<int> pattern) =>
      _channel.invokeMethod<void>('beeps', pattern);

  Future<void> keepScreenOn(bool on) =>
      _channel.invokeMethod<void>('keepScreenOn', on);
}
