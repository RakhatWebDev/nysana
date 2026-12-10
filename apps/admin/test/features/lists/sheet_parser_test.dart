import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_admin/data/operator_types.dart';
import 'package:nysana_admin/data/participant_list_types.dart';
import 'package:nysana_admin/features/lists/sheet_files.dart';
import 'package:nysana_admin/features/lists/sheet_parser.dart';

final _today = DateTime(2026, 12, 10);

void main() {
  group('parseParticipantSheet', () {
    test('finds the header under a title and reads the template columns', () {
      final sheet = parseParticipantSheet([
        ['Чемпионат РК по стрельбе из лука', null],
        [],
        templateHeaders['ru']!,
        [
          1,
          'ТЕСТОВ',
          'арман',
          'Ерланович',
          '05.03.1990',
          'м',
          'Атырау',
          'Атырау-1',
          'да',
        ],
        [2, 'Тестова', 'Әйгерім', null, 2014, 'Ж', 'Алматы', null, null],
        [null, null, null, null, null, null, null, null, null],
      ], today: _today);
      expect(sheet.hasHeader, isTrue);
      expect(sheet.rows, hasLength(2));
      final a = sheet.rows[0];
      expect(a.rowNo, 4);
      expect(a.names, {
        'ru': {
          'family_name': 'Тестов',
          'given_name': 'Арман',
          'patronymic': 'Ерланович',
        },
      });
      expect(a.birthDate, DateTime(1990, 3, 5));
      expect(a.birthYear, 1990);
      expect(a.sex, 'm');
      expect(a.region, 'Атырау');
      expect(a.team, 'Атырау-1');
      expect(a.consent, isTrue);
      expect(a.isValid, isTrue);
      final b = sheet.rows[1];
      expect(b.names.keys, ['kk'], reason: 'a Kazakh letter means kk');
      expect(b.birthDate, isNull);
      expect(b.birthYear, 2014);
      expect(b.sex, 'f');
      expect(b.consent, isNull);
    });

    test('a single full-name column, Kazakh headers, Latin column', () {
      final sheet = parseParticipantSheet([
        [
          '№',
          'Аты-жөні',
          'Латынша',
          'Туған жылы',
          'Жынысы',
          'Облыс',
          'Келісім',
        ],
        [
          1,
          'Тестов Ерлан Болатұлы',
          'TESTOV Erlan',
          '2001 ж.',
          'ер',
          'Ақтөбе',
          'иә',
        ],
      ], today: _today);
      final r = sheet.rows.single;
      expect(r.names['kk'], {
        'family_name': 'Тестов',
        'given_name': 'Ерлан',
        'patronymic': 'Болатұлы',
      });
      expect(r.names['latin'], {
        'family_name': 'Testov',
        'given_name': 'Erlan',
      });
      expect(r.birthYear, 2001);
      expect(r.sex, 'm');
      expect(r.region, 'Ақтөбе');
      expect(r.consent, isTrue);
    });

    test('row problems are named, not guessed', () {
      final sheet = parseParticipantSheet([
        ['Фамилия', 'Имя', 'Дата рождения', 'Пол', 'Согласие'],
        ['Тестов', null, '01.01.2000', 'м', 'да'],
        ['Тестов', 'Бек', null, 'м', 'да'],
        ['Тестов', 'Дос', '31.02.2000', 'м', 'да'],
        ['Тестов', 'Нур', '01.01.2030', 'м', 'да'],
        ['Тестов', 'Сая', '2000', 'x', 'может'],
        ['Тестов', 'Аян', '2005', null, null],
        ['ТЕСТОВ', 'АЯН', 2005, null, null],
      ], today: _today);
      expect(sheet.rows.map((r) => r.issues).toList(), [
        [RowIssue.missingName],
        [RowIssue.missingBirth],
        [RowIssue.badBirth],
        [RowIssue.badBirth],
        [RowIssue.badSex, RowIssue.badConsent],
        [RowIssue.duplicateInFile],
        [RowIssue.duplicateInFile],
      ]);
      expect(sheet.valid, isEmpty);
    });

    test('Excel day numbers and date cells', () {
      final sheet = parseParticipantSheet([
        ['ФИО', 'Год рождения'],
        ['Тестов Арман', 32937.0],
        ['Тестов Бек', DateTime(2012, 6, 1)],
        ['Тестов Дос', 2012.0],
      ], today: _today);
      expect(sheet.rows[0].birthDate, DateTime(1990, 3, 5));
      expect(sheet.rows[1].birthDate, DateTime(2012, 6, 1));
      expect(sheet.rows[2].birthYear, 2012);
      expect(sheet.rows[2].birthDate, isNull);
    });

    test('no header: nothing is read', () {
      final sheet = parseParticipantSheet([
        ['a', 'b'],
        ['Тестов', 'Арман'],
      ], today: _today);
      expect(sheet.hasHeader, isFalse);
    });

    test('import rows carry what the server takes', () {
      final r = parseParticipantSheet([
        ['Фамилия', 'Имя', 'Дата рождения', 'Страна'],
        ['Тестов', 'Арман', '05.03.1990', 'Казахстан'],
      ], today: _today).rows.single;
      expect(r.toImportJson(), {
        'row_no': 2,
        'action': 'create',
        'names': {
          'ru': {'family_name': 'Тестов', 'given_name': 'Арман'},
        },
        'birth_date': '1990-03-05',
        'birth_year': 1990,
        'sex': null,
        'country': 'KZ',
        'region': null,
        'team': null,
        'consent': null,
      });
      expect(r.toImportJson(personId: 'p1')['action'], 'link');
      expect(r.toImportJson(personId: 'p1').containsKey('names'), isFalse);
    });
  });

  group('files', () {
    test('csv with semicolons and quotes, cp1251', () {
      const text =
          'Фамилия;Имя;Год рождения;Команда\r\n'
          'Тестов;Арман;1990;"Атырау; сборная"\r\n';
      final utf = readParticipantFile(
        'list.csv',
        Uint8List.fromList(utf8.encode(text)),
        today: _today,
      );
      expect((utf as SheetFileOk).sheet.rows.single.team, 'Атырау; сборная');
      // the same in Windows-1251
      const cp = {
        'Ф': 0xD4,
        'а': 0xE0,
        'м': 0xEC,
        'и': 0xE8,
        'л': 0xEB,
        'я': 0xFF,
        'И': 0xC8,
        'Г': 0xC3,
        'о': 0xEE,
        'д': 0xE4,
        'р': 0xF0,
        'ж': 0xE6,
        'е': 0xE5,
        'н': 0xED,
        'К': 0xCA,
        'T': 0x54,
        'Т': 0xD2,
        'с': 0xF1,
        'т': 0xF2,
        'в': 0xE2,
        'А': 0xC0,
        'у': 0xF3,
        'ы': 0xFB,
        'б': 0xE1,
        'ч': 0xF7,
        'к': 0xEA,
        'п': 0xEF,
        'ц': 0xF6,
      };
      final bytes = Uint8List.fromList([
        for (final ch in text.split('')) cp[ch] ?? ch.codeUnitAt(0),
      ]);
      final ansi = readParticipantFile('list.csv', bytes, today: _today);
      expect(
        (ansi as SheetFileOk).sheet.rows.single.displayName,
        'Тестов Арман',
      );
    });

    test('the template reads back as an empty list with every column', () {
      for (final lang in ['ru', 'kk', 'en']) {
        final read = readParticipantFile(
          't.xlsx',
          participantTemplate(lang),
          today: _today,
        );
        final sheet = (read as SheetFileOk).sheet;
        expect(sheet.rows, isEmpty, reason: lang);
        expect(sheet.columns.keys.toSet(), {
          SheetColumn.number,
          SheetColumn.family,
          SheetColumn.given,
          SheetColumn.patronymic,
          SheetColumn.birth,
          SheetColumn.sex,
          SheetColumn.region,
          SheetColumn.team,
          SheetColumn.consent,
        }, reason: lang);
      }
    });

    test('an xlsx with a date cell', () {
      final book = Excel.createExcel();
      final name = book.getDefaultSheet()!;
      book
        ..appendRow(name, [
          TextCellValue('ФИО'),
          TextCellValue('Дата рождения'),
          TextCellValue('Пол'),
        ])
        ..appendRow(name, [
          TextCellValue('Тестов Арман'),
          DateCellValue(year: 1990, month: 3, day: 5),
          TextCellValue('М'),
        ]);
      final read = readParticipantFile(
        'list.xlsx',
        Uint8List.fromList(book.encode()!),
        today: _today,
      );
      final r = (read as SheetFileOk).sheet.rows.single;
      expect(r.birthDate, DateTime(1990, 3, 5));
      expect(r.sex, 'm');
    });

    test('other files and broken files', () {
      expect(
        (readParticipantFile('a.xls', Uint8List(3)) as SheetFileFailed).error,
        SheetFileError.unsupported,
      );
      expect(
        (readParticipantFile('a.xlsx', Uint8List(3)) as SheetFileFailed).error,
        SheetFileError.unreadable,
      );
    });

    test('csv export for ALTYN ORDA', () {
      final csv = participantListCsv(
        ParticipantList(
          id: 'l',
          title: 'T',
          createdAt: DateTime.utc(2026),
          rows: const [
            ParticipantRow(
              rowNo: 4,
              created: true,
              person: PersonBrief(
                id: 'p',
                nysanaNo: 'KZ-10002',
                displayName: 'Тестов Арман',
                latinName: 'Testov Arman',
              ),
              birthYear: 1990,
              region: 'Атырау',
              team: 'A; B',
              consent: ListConsent.granted,
            ),
          ],
        ),
        ['Row', 'ID', 'Name', 'Latin', 'Year', 'Region', 'Team', 'Consent'],
      );
      expect(
        csv,
        '﻿Row;ID;Name;Latin;Year;Region;Team;Consent\r\n'
        '4;KZ-10002;Тестов Арман;Testov Arman;1990;Атырау;"A; B";+\r\n',
      );
    });
  });
}
