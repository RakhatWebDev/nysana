import 'dart:convert';

import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'support/db.dart';

/// Nysana ID (спецификация платформы §3.3): номер выдаёт только сервер, в
/// том числе при одновременных регистрациях. 50 соединений от имени 50
/// разных пользователей одновременно вызывают register_self в открытых
/// транзакциях; фиксируются они только после того, как ответили все.
void main() {
  const count = 50;
  late Connection admin;
  final users = <String>[];
  final sessions = <Connection>[];

  TypedValue<Object> ids() => TypedValue(Type.textArray, users);

  setUpAll(() async {
    admin = await open();
    for (var i = 0; i < count; i++) {
      final id = uuid();
      await admin.execute(
        Sql.named(
          'insert into auth.users (id, email, aud, role) '
          "values (@id::uuid, @email, 'authenticated', 'authenticated')",
        ),
        parameters: {'id': id, 'email': 'nysana-id-it-$id@test.local'},
      );
      users.add(id);
    }
    for (final u in users) {
      final c = await open();
      await actAs(c, u);
      sessions.add(c);
    }
  });

  // Убирает всё, что создал тест: прогон повторяется без db reset.
  tearDownAll(() async {
    for (final c in sessions) {
      await c.close();
    }
    final persons = await admin.execute(
      Sql.named(
        'select coalesce(array_agg(person_id::text), array[]::text[]) '
        'from public.app_user '
        'where id = any(@ids::uuid[]) and person_id is not null',
      ),
      parameters: {'ids': ids()},
    );
    final personIds = TypedValue<Object>(
      Type.textArray,
      persons.first.first! as List<Object?>,
    );
    await admin.execute(
      Sql.named(
        'delete from public.person_name where person_id = any(@p::uuid[])',
      ),
      parameters: {'p': personIds},
    );
    await admin.execute(
      Sql.named('delete from auth.users where id = any(@ids::uuid[])'),
      parameters: {'ids': ids()},
    );
    await admin.execute(
      Sql.named('delete from public.person where id = any(@p::uuid[])'),
      parameters: {'p': personIds},
    );
    await admin.close();
  });

  test('50 concurrent self-registrations get 50 distinct numbers', () async {
    await Future.wait(sessions.map((c) => c.execute('begin')));
    final replies = await Future.wait([
      for (var i = 0; i < count; i++)
        sessions[i].execute(
          Sql.named(
            'select public.register_self(@names::jsonb, @born::date, '
            "'m', 'KZ', p_confirm_new => true)::text",
          ),
          parameters: {
            'names': jsonEncode({
              'ru': {'family_name': 'Тестов', 'given_name': 'Параллель-$i'},
              'latin': {'family_name': 'Testov', 'given_name': 'Parallel-$i'},
            }),
            'born': '1990-01-01',
          },
        ),
    ]);
    await Future.wait(sessions.map((c) => c.execute('commit')));

    final created = [
      for (final r in replies)
        jsonDecode(r.first.first! as String) as Map<String, Object?>,
    ];
    expect(created.map((r) => r['status']).toSet(), {'created'});
    final numbers = created.map((r) => r['nysana_no']! as int).toList();
    expect(numbers.toSet(), hasLength(count), reason: 'numbers are distinct');
    expect(numbers.every((n) => n >= 10001), isTrue, reason: '$numbers');
    for (final r in created) {
      expect(
        r['nysana_no_text'],
        'KZ-${(r['nysana_no']! as int).toString().padLeft(4, '0')}',
      );
    }

    final linked = await admin.execute(
      Sql.named(
        'select count(*)::int from public.app_user u '
        'join public.person p on p.id = u.person_id '
        'where u.id = any(@ids::uuid[])',
      ),
      parameters: {'ids': ids()},
    );
    expect(linked.first.first, count, reason: 'every caller is linked');
  });
}
