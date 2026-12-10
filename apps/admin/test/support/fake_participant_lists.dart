import 'dart:typed_data';

import 'package:nysana_admin/data/operator_repository.dart';
import 'package:nysana_admin/data/participant_list_types.dart';
import 'package:nysana_admin/data/participant_lists_repository.dart';
import 'package:nysana_admin/shared/files/file_access.dart';

/// An in-memory [ParticipantListsRepository] that records its calls.
final class FakeParticipantListsRepository
    implements ParticipantListsRepository {
  FakeParticipantListsRepository({
    this.stored = const [],
    Map<String, ParticipantList>? lists,
    this.matches = const {},
  }) : byId = lists ?? {};

  List<ParticipantListSummary> stored;
  final Map<String, ParticipantList> byId;
  Map<int, List<MatchCandidate>> matches;
  final List<String> calls = [];
  List<Map<String, Object?>>? importedRows;
  OpResult<ParticipantList>? importResult;

  @override
  Future<OpResult<List<ParticipantListSummary>>> lists() async => OpOk(stored);

  @override
  Future<OpResult<ParticipantList>> list(
    String listId, {
    required String languageCode,
  }) async {
    final l = byId[listId];
    return l == null ? const OpFailed(OpError.unknownList) : OpOk(l);
  }

  @override
  Future<OpResult<Map<int, List<MatchCandidate>>>> match(
    List<Map<String, Object?>> rows, {
    required String languageCode,
  }) async {
    calls.add('match(${rows.length})');
    return OpOk(matches);
  }

  @override
  Future<OpResult<ParticipantList>> import({
    required String listId,
    required String title,
    required List<Map<String, Object?>> rows,
    required String languageCode,
  }) async {
    calls.add('import($title, ${rows.length})');
    importedRows = rows;
    final result =
        importResult ??
        OpOk(
          ParticipantList(
            id: 'new-list',
            title: title,
            createdAt: DateTime.utc(2026, 12, 10),
            rows: const [],
          ),
        );
    if (result case OpOk(:final value)) byId[value.id] = value;
    return result;
  }

  @override
  Future<OpResult<String>> reissueCode(String personId) async {
    calls.add('reissue($personId)');
    return const OpOk('ZZZZZ-ZZZZZ');
  }

  @override
  Future<OpResult<void>> recordConsent(
    String personId, {
    required bool granted,
  }) async {
    calls.add('consent($personId, $granted)');
    return const OpOk(null);
  }
}

/// Hands out [picked] and keeps what was saved.
final class FakeFileAccess implements FileAccess {
  FakeFileAccess({this.picked});

  PickedFile? picked;
  final Map<String, Uint8List> saved = {};

  @override
  Future<PickedFile?> pick({required String accept}) async => picked;

  @override
  void save(String name, Uint8List bytes, {required String mimeType}) =>
      saved[name] = bytes;
}
