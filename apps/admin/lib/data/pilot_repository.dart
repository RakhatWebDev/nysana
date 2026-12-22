// «Пилот»: the operator functions of migration
// 20261222001400_pilot_feedback.sql — the archers' problem reports, crashes
// grouped by error and the anonymous weekly counter — and of
// 20270113000100_pilot_retention.sql: do the same phones come back.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import 'operator_repository.dart';
import 'supabase_operator_repository.dart';

/// One «Сообщить о проблеме».
@immutable
class PilotReport {
  const PilotReport({
    required this.id,
    required this.text,
    required this.appVersion,
    required this.platform,
    required this.createdAt,
    this.screen,
    this.device,
    this.hasShot = false,
    this.resolvedAt,
    this.email,
    this.nysanaNo,
    this.personId,
  });

  factory PilotReport.fromJson(Map<String, dynamic> json) => PilotReport(
    id: json['id'] as String,
    text: json['text'] as String,
    screen: json['screen'] as String?,
    appVersion: json['app_version'] as String,
    platform: json['platform'] as String,
    device: json['device'] as String?,
    hasShot: json['has_shot'] as bool? ?? false,
    createdAt: DateTime.parse(json['created_at'] as String),
    resolvedAt: json['resolved_at'] == null
        ? null
        : DateTime.parse(json['resolved_at'] as String),
    email: json['email'] as String?,
    nysanaNo: json['nysana_no'] as String?,
    personId: json['person_id'] as String?,
  );

  final String id;
  final String text;
  final String? screen;
  final String appVersion;
  final String platform;
  final String? device;
  final bool hasShot;
  final DateTime createdAt;
  final DateTime? resolvedAt;

  /// The account's email; null for a guest.
  final String? email;

  /// `KZ-10001` when the account has a profile.
  final String? nysanaNo;
  final String? personId;
}

/// Crashes with the same fingerprint, counted.
@immutable
class PilotErrorGroup {
  const PilotErrorGroup({
    required this.fingerprint,
    required this.errorType,
    required this.stack,
    required this.count,
    required this.installs,
    required this.firstAt,
    required this.lastAt,
    this.screens = const [],
    this.versions = const [],
    this.platforms = const [],
  });

  factory PilotErrorGroup.fromJson(
    Map<String, dynamic> json,
  ) => PilotErrorGroup(
    fingerprint: json['fingerprint'] as String,
    errorType: json['error_type'] as String,
    stack: json['stack'] as String? ?? '',
    screens: [for (final s in json['screens'] as List? ?? []) s as String],
    versions: [for (final s in json['versions'] as List? ?? []) s as String],
    platforms: [for (final s in json['platforms'] as List? ?? []) s as String],
    count: (json['count'] as num).toInt(),
    installs: (json['installs'] as num).toInt(),
    firstAt: DateTime.parse(json['first_at'] as String),
    lastAt: DateTime.parse(json['last_at'] as String),
  );

  final String fingerprint;
  final String errorType;
  final String stack;
  final List<String> screens;
  final List<String> versions;
  final List<String> platforms;
  final int count;

  /// Distinct installs it happened on.
  final int installs;
  final DateTime firstAt;
  final DateTime lastAt;
}

/// One week (Monday) of the anonymous counter.
@immutable
class PilotWeek {
  const PilotWeek({
    required this.week,
    required this.active,
    required this.trained,
    this.events = const {},
    this.screens = const [],
  });

  factory PilotWeek.fromJson(Map<String, dynamic> json) => PilotWeek(
    week: DateTime.parse(json['week'] as String),
    active: (json['active'] as num).toInt(),
    trained: (json['trained'] as num).toInt(),
    events: {
      for (final e in (json['events'] as Map? ?? {}).entries)
        e.key as String: (e.value as num).toInt(),
    },
    screens: [
      for (final s in json['screens'] as List? ?? [])
        (
          name: (s as Map)['name'] as String,
          views: (s['views'] as num).toInt(),
          installs: (s['installs'] as num).toInt(),
        ),
    ],
  );

  final DateTime week;

  /// Installs that opened the app.
  final int active;

  /// Installs that finished a training.
  final int trained;
  final Map<String, int> events;
  final List<({String name, int views, int installs})> screens;
}

/// Phones that first opened the app in [week], and how many of the same
/// phones came back 1, 2 and 4 weeks later.
@immutable
class PilotCohort {
  const PilotCohort({
    required this.week,
    required this.size,
    this.back = const {},
  });

  factory PilotCohort.fromJson(Map<String, dynamic> json) => PilotCohort(
    week: DateTime.parse(json['week'] as String),
    size: (json['size'] as num).toInt(),
    back: {
      for (final b in json['back'] as List? ?? [])
        ((b as Map)['after'] as num).toInt(): (
          active: (b['active'] as num).toInt(),
          trained: (b['trained'] as num).toInt(),
        ),
    },
  );

  /// The weeks after the first one that are looked at.
  static const checkpoints = [1, 2, 4];

  final DateTime week;
  final int size;

  /// By [checkpoints]; a week that is not over yet is missing.
  final Map<int, ({int active, int trained})> back;
}

abstract interface class PilotRepository {
  /// Open reports (newest first), or the resolved ones.
  Future<OpResult<List<PilotReport>>> reports({required bool resolved});

  /// The screenshot of [reportId]; null when it has none.
  Future<OpResult<Uint8List?>> shot(String reportId);

  Future<OpResult<void>> resolve(String reportId, {required bool resolved});

  Future<OpResult<List<PilotErrorGroup>>> errors({int days = 7});

  Future<OpResult<List<PilotWeek>>> weekly({int weeks = 8});

  /// Do the same phones come back, newest first week first.
  Future<OpResult<List<PilotCohort>>> retention();

  Future<OpResult<int>> openCount();
}

final pilotRepositoryProvider = Provider<PilotRepository>(
  (ref) => throw UnimplementedError(
    'pilotRepositoryProvider is not set: override it in the ProviderScope.',
  ),
  name: 'pilotRepositoryProvider',
);

/// [PilotRepository] over Supabase RPC.
final class SupabasePilotRepository implements PilotRepository {
  SupabasePilotRepository(
    SupabaseClient client, {
    void Function(Object error, StackTrace stackTrace)? onError,
  }) : _client = client,
       _onError = onError;

  final SupabaseClient _client;
  final void Function(Object error, StackTrace stackTrace)? _onError;

  @override
  Future<OpResult<List<PilotReport>>> reports({required bool resolved}) =>
      _guard(() async {
        final rows = await _client.rpc<List<dynamic>>(
          'operator_pilot_reports',
          params: {'p_resolved': resolved},
        );
        return [
          for (final r in rows) PilotReport.fromJson(r as Map<String, dynamic>),
        ];
      });

  @override
  Future<OpResult<Uint8List?>> shot(String reportId) => _guard(() async {
    final b64 = await _client.rpc<String?>(
      'operator_pilot_report_shot',
      params: {'p_report': reportId},
    );
    // Postgres' base64 breaks lines every 76 characters.
    return b64 == null ? null : base64Decode(b64.replaceAll('\n', ''));
  });

  @override
  Future<OpResult<void>> resolve(String reportId, {required bool resolved}) =>
      _guard(
        () => _client.rpc<void>(
          'operator_pilot_resolve',
          params: {'p_report': reportId, 'p_resolved': resolved},
        ),
      );

  @override
  Future<OpResult<List<PilotErrorGroup>>> errors({int days = 7}) =>
      _guard(() async {
        final rows = await _client.rpc<List<dynamic>>(
          'operator_pilot_errors',
          params: {'p_days': days},
        );
        return [
          for (final r in rows)
            PilotErrorGroup.fromJson(r as Map<String, dynamic>),
        ];
      });

  @override
  Future<OpResult<List<PilotWeek>>> weekly({int weeks = 8}) => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>(
      'operator_pilot_weekly',
      params: {'p_weeks': weeks},
    );
    return [
      for (final r in rows) PilotWeek.fromJson(r as Map<String, dynamic>),
    ];
  });

  @override
  Future<OpResult<List<PilotCohort>>> retention() => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>('operator_pilot_retention');
    return [
      for (final r in rows) PilotCohort.fromJson(r as Map<String, dynamic>),
    ];
  });

  @override
  Future<OpResult<int>> openCount() =>
      _guard(() => _client.rpc<int>('operator_pilot_open_count'));

  Future<OpResult<T>> _guard<T>(Future<T> Function() call) async {
    try {
      return OpOk(await call());
    } on Object catch (e, st) {
      _onError?.call(e, st);
      return OpFailed(opErrorOf(e));
    }
  }
}

/// A build without server settings: every call fails as not authorized.
final class UnconfiguredPilotRepository implements PilotRepository {
  const UnconfiguredPilotRepository();

  static const _no = OpError.notAuthorized;

  @override
  Future<OpResult<List<PilotReport>>> reports({required bool resolved}) async =>
      const OpFailed(_no);

  @override
  Future<OpResult<Uint8List?>> shot(String reportId) async =>
      const OpFailed(_no);

  @override
  Future<OpResult<void>> resolve(
    String reportId, {
    required bool resolved,
  }) async => const OpFailed(_no);

  @override
  Future<OpResult<List<PilotErrorGroup>>> errors({int days = 7}) async =>
      const OpFailed(_no);

  @override
  Future<OpResult<List<PilotWeek>>> weekly({int weeks = 8}) async =>
      const OpFailed(_no);

  @override
  Future<OpResult<List<PilotCohort>>> retention() async => const OpFailed(_no);

  @override
  Future<OpResult<int>> openCount() async => const OpFailed(_no);
}

final pilotReportsProvider = FutureProvider.autoDispose
    .family<OpResult<List<PilotReport>>, bool>(
      (ref, resolved) =>
          ref.watch(pilotRepositoryProvider).reports(resolved: resolved),
      name: 'pilotReportsProvider',
    );

final pilotErrorsProvider =
    FutureProvider.autoDispose<OpResult<List<PilotErrorGroup>>>(
      (ref) => ref.watch(pilotRepositoryProvider).errors(),
      name: 'pilotErrorsProvider',
    );

final pilotWeeklyProvider =
    FutureProvider.autoDispose<OpResult<List<PilotWeek>>>(
      (ref) => ref.watch(pilotRepositoryProvider).weekly(),
      name: 'pilotWeeklyProvider',
    );

final pilotRetentionProvider =
    FutureProvider.autoDispose<OpResult<List<PilotCohort>>>(
      (ref) => ref.watch(pilotRepositoryProvider).retention(),
      name: 'pilotRetentionProvider',
    );

final pilotOpenCountProvider = FutureProvider.autoDispose<int?>((ref) async {
  final result = await ref.watch(pilotRepositoryProvider).openCount();
  return switch (result) {
    OpOk(:final value) => value,
    OpFailed() => null,
  };
}, name: 'pilotOpenCountProvider');

final pilotShotProvider = FutureProvider.autoDispose
    .family<OpResult<Uint8List?>, String>(
      (ref, id) => ref.watch(pilotRepositoryProvider).shot(id),
      name: 'pilotShotProvider',
    );
