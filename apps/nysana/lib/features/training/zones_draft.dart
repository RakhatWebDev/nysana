import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/preferences.dart';

/// Arrows of an end that is not finished yet, kept on the device: a call, a
/// closed sheet or a killed app does not lose them. One draft per pad (the
/// block of a training, the cell of a board); the newest [_max] are kept.
final zonesDraftsProvider = Provider<ZonesDrafts>(
  ZonesDrafts._,
  name: 'zonesDraftsProvider',
);

final class ZonesDrafts {
  ZonesDrafts._(this._ref);

  static const storageKey = 'nysana.training.zonesDrafts';
  static const _max = 20;

  final Ref _ref;
  late final Map<String, List<int>> _all = _load();

  Map<String, List<int>> _load() {
    final saved = _ref.read(sharedPreferencesProvider).getString(storageKey);
    if (saved == null) return {};
    try {
      return {
        for (final e in (jsonDecode(saved) as Map).entries)
          e.key as String: (e.value as List).cast<int>().toList(),
      };
    } catch (_) {
      // Damaged: the arrows are entered again.
      return {};
    }
  }

  /// The arrows entered on pad [key]; empty when they no longer fit it.
  List<int> read(String key, {required int arrows, required List<int> zones}) {
    final s = _all[key] ?? const [];
    return s.length < arrows && s.every(zones.contains) ? [...s] : [];
  }

  void write(String key, List<int> scores) {
    if (_all.remove(key) == null && scores.isEmpty) return;
    if (scores.isNotEmpty) _all[key] = [...scores];
    while (_all.length > _max) {
      _all.remove(_all.keys.first);
    }
    unawaited(_save());
  }

  Future<void> _save() async {
    try {
      await _ref
          .read(sharedPreferencesProvider)
          .setString(storageKey, jsonEncode(_all));
    } catch (_) {
      // Kept until the app is closed.
    }
  }
}
