import 'dart:typed_data';

import 'package:nysana_admin/data/operator_repository.dart';
import 'package:nysana_admin/data/pilot_repository.dart';

/// Reports, crashes and weeks in memory; resolve moves a report.
class FakePilotRepository implements PilotRepository {
  FakePilotRepository({
    List<PilotReport>? reports,
    this.groups = const [],
    this.weeks = const [],
    this.cohorts = const [],
    this.shots = const {},
  }) : _reports = [...?reports];

  final List<PilotReport> _reports;
  final List<PilotErrorGroup> groups;
  final List<PilotWeek> weeks;
  final List<PilotCohort> cohorts;
  final Map<String, Uint8List> shots;
  final resolved = <String>{};

  @override
  Future<OpResult<List<PilotReport>>> reports({required bool resolved}) async =>
      OpOk([
        for (final r in _reports)
          if (this.resolved.contains(r.id) == resolved)
            resolved ? _resolvedCopy(r) : r,
      ]);

  static PilotReport _resolvedCopy(PilotReport r) => PilotReport(
    id: r.id,
    text: r.text,
    screen: r.screen,
    appVersion: r.appVersion,
    platform: r.platform,
    device: r.device,
    hasShot: r.hasShot,
    createdAt: r.createdAt,
    resolvedAt: r.createdAt,
    email: r.email,
    nysanaNo: r.nysanaNo,
    personId: r.personId,
  );

  @override
  Future<OpResult<Uint8List?>> shot(String reportId) async =>
      OpOk(shots[reportId]);

  @override
  Future<OpResult<void>> resolve(
    String reportId, {
    required bool resolved,
  }) async {
    resolved ? this.resolved.add(reportId) : this.resolved.remove(reportId);
    return const OpOk(null);
  }

  @override
  Future<OpResult<List<PilotErrorGroup>>> errors({int days = 7}) async =>
      OpOk(groups);

  @override
  Future<OpResult<List<PilotWeek>>> weekly({int weeks = 8}) async =>
      OpOk(this.weeks);

  @override
  Future<OpResult<List<PilotCohort>>> retention() async => OpOk(cohorts);

  @override
  Future<OpResult<int>> openCount() async =>
      OpOk(_reports.where((r) => !resolved.contains(r.id)).length);
}
