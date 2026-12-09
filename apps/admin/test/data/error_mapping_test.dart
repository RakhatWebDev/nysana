import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_admin/data/operator_repository.dart';
import 'package:nysana_admin/data/supabase_operator_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  PostgrestException raised(String message, String code) =>
      PostgrestException(message: message, code: code);

  test('server codes map to their errors', () {
    expect(
      opErrorOf(raised('request_not_pending', 'P0001')),
      OpError.requestNotPending,
    );
    expect(
      opErrorOf(raised('profile_conflict', 'P0001')),
      OpError.profileConflict,
    );
    expect(
      opErrorOf(raised('merge_target_merged', 'P0001')),
      OpError.mergeTargetMerged,
    );
    expect(opErrorOf(raised('not_merged', 'P0001')), OpError.notMerged);
  });

  test(
    'a bare 42501 is not authorized, anything else from the server unknown',
    () {
      expect(
        opErrorOf(raised('permission denied for function x', '42501')),
        OpError.notAuthorized,
      );
      expect(opErrorOf(raised('boom', 'XX000')), OpError.unknown);
    },
  );

  test('a parse failure is unknown, a client failure is network', () {
    expect(opErrorOf(const FormatException('x')), OpError.unknown);
    expect(opErrorOf(Exception('Failed host lookup')), OpError.network);
  });
}
