import 'package:atyrau/src/announce.dart';
import 'package:atyrau/src/cli.dart';
import 'package:atyrau/src/commands.dart';
import 'package:atyrau/src/firestore/model.dart';
import 'package:test/test.dart';

const _yaml = '''
slug: altyn-orda-2027-01
name: {kk: "Қаңтар", ru: "Январь", en: "January"}
starts_on: "2027-01-28"
ends_on: "2027-01-30"
venue: Алматы
timezone: Asia/Almaty
visibility: public
programs:
  - {discipline: Puta, category: Mens}
  - {discipline: Jamby, category: Womens, bracket_size: 16}
''';

Matcher _fails(String text) => throwsA(
  isA<AnnounceFormatException>().having((e) => '$e', 'message', contains(text)),
);

void main() {
  group('tournament.yaml', () {
    test('reads the tournament and its programmes', () {
      final s = TournamentSpec.parse(_yaml);
      expect(s.slug, 'altyn-orda-2027-01');
      expect(s.name['ru'], 'Январь');
      expect(s.visibility, 'public');
      expect(s.venue, 'Алматы');
      expect(
        [for (final p in s.programs) '${p.key}:${p.bracketSize}'],
        ['Puta/Mens:32', 'Jamby/Womens:16'],
      );
    });

    test('visibility is private unless said', () {
      final s = TournamentSpec.parse(
        _yaml.replaceFirst('visibility: public\n', ''),
      );
      expect(s.visibility, 'private');
    });

    test('refuses what the database would refuse later', () {
      expect(
        () => TournamentSpec.parse(
          _yaml.replaceFirst('altyn-orda', 'Altyn Orda'),
        ),
        _fails('slug'),
      );
      expect(
        () => TournamentSpec.parse(
          _yaml.replaceFirst('"2027-01-30"', '"2027-01-01"'),
        ),
        _fails('ends_on is before starts_on'),
      );
      expect(
        () => TournamentSpec.parse(
          _yaml.replaceFirst('bracket_size: 16', 'bracket_size: 12'),
        ),
        _fails('power of two'),
      );
      expect(
        () => TournamentSpec.parse(
          _yaml.replaceFirst(
            'Jamby, category: Womens',
            'Orta Azia, category: Womens',
          ),
        ),
        _fails('discipline must be one of'),
      );
      expect(
        () => TournamentSpec.parse(
          '$_yaml  - {discipline: Puta, category: Mens}\n',
        ),
        _fails('Puta/Mens twice'),
      );
      expect(
        () => TournamentSpec.parse('${_yaml}organizer: x\n'),
        _fails('unknown key "organizer"'),
      );
    });
  });

  group('registration.csv', () {
    test('reads the ALTYN ORDA import format plus NysanaId', () {
      final rows = parseRegistration(
        '﻿FullName,Country,Category,Disciplines,NysanaId\r\n'
        'Testov Arman,KZ,Mens,Puta|Jamby,KZ-10004\r\n'
        'Testova Aru,KZ,жен,Jamby,10005\r\n'
        '\r\n',
      );
      expect(rows, hasLength(2));
      expect(rows[0].line, 2);
      expect(rows[0].disciplines, [Discipline.puta, Discipline.jamby]);
      expect(rows[0].nysanaNo, 10004);
      expect(rows[1].category, Category.womens);
      expect(rows[1].nysanaId, 'KZ-10005');
    });

    test('NysanaId is optional per row (late registrations)', () {
      final rows = parseRegistration(
        'FullName,Country,Category,Disciplines,NysanaId\nA B,KZ,Mens,Puta,\n',
      );
      expect(rows.single.nysanaNo, isNull);
    });

    test('errors name the line, never the name', () {
      expect(
        () => parseRegistration(
          'FullName,Country,Category,Disciplines\nSecret Name,KZ,X,Puta\n',
        ),
        throwsA(
          isA<AnnounceFormatException>().having(
            (e) => '$e',
            'message',
            allOf(contains('line 2'), isNot(contains('Secret'))),
          ),
        ),
      );
      expect(
        () => parseRegistration(
          'FullName,Country,Category,Disciplines\n"Secret, Name",KZ,Mens,Puta\n',
        ),
        _fails('a comma inside a name?'),
      );
      expect(
        () => parseRegistration(
          'FullName,Country,Category,Disciplines\nA,KZ,Mens,Archery\n',
        ),
        _fails('unknown discipline'),
      );
      expect(
        () => parseRegistration('Name,Country\nA,KZ\n'),
        _fails('the header must have'),
      );
    });
  });

  test('Nysana IDs and names as people retype them', () {
    expect(parseNysanaId('KZ-10004'), 10004);
    expect(parseNysanaId('kz10004'), 10004);
    expect(parseNysanaId(' 0010004 '), 10004);
    expect(parseNysanaId('KZ-'), isNull);
    expect(parseNysanaId('AB-1'), isNull);
    expect(nysanaIdText(42), 'KZ-0042');
    expect(normalizeName('  Сейтқали   Ерлан '), 'СЕЙТҚАЛИ ЕРЛАН');
    expect(normalizeName('Пётр'), normalizeName('ПЕТР'));
  });

  test('import: --final and --registration need --live', () async {
    final out = StringBuffer();
    final err = StringBuffer();
    final code = await runCli(
      [
        'import',
        '/tmp/x',
        '--db',
        defaultDbUrl,
        '--operator',
        '00000000-0000-4000-8000-000000000000',
        '--final',
      ],
      out: out,
      err: err,
      handlers: commandHandlers,
    );
    expect(code, ExitCodes.error);
    expect('$err', contains('need --live'));
  });
}
