// The accreditation sheet: an A4 PDF of cut-out cards, one per person
// whose profile is still free. A card carries the Nysana ID, the name,
// region and team, the QR of the claim address and the code in letters
// (for typing in when the camera does not read the QR). Cards run in the
// list's order sorted by region and team, so a team's cards come together.

import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../data/participant_list_types.dart';

/// The texts on a card; the console fills them in kk and ru (the sheet is
/// for people at the accreditation desk, not for the operator's language).
class QrSheetTexts {
  const QrSheetTexts({
    required this.adultHowTo,
    required this.childHowTo,
    required this.codeLabel,
  });

  /// Kazakh and Russian, both on every card.
  static const bilingual = QrSheetTexts(
    adultHowTo:
        'QR-ды телефон камерасымен оқып, Google арқылы кіріңіз — профиль сіздікі.\n'
        'Наведите камеру телефона на QR и войдите через Google — профиль ваш.',
    childHowTo:
        'Баланың профилін ата-анасы не жаттықтырушысы алады: QR → Google арқылы кіру.\n'
        'Профиль ребёнка забирает родитель или тренер: QR → вход через Google.',
    codeLabel: 'Код',
  );

  final String adultHowTo;
  final String childHowTo;
  final String codeLabel;
}

/// The rows that get a card: free profiles with a code, by region, team,
/// name.
List<ParticipantRow> cardRows(ParticipantList list) {
  final rows = [
    for (final r in list.rows)
      if (r.claimCode != null && !r.claimed) r,
  ];
  int cmp(String? a, String? b) =>
      (a ?? '￿').toLowerCase().compareTo((b ?? '￿').toLowerCase());
  rows.sort((a, b) {
    final byRegion = cmp(a.region, b.region);
    if (byRegion != 0) return byRegion;
    final byTeam = cmp(a.team, b.team);
    if (byTeam != 0) return byTeam;
    return cmp(a.person.displayName, b.person.displayName);
  });
  return rows;
}

Future<({pw.Font regular, pw.Font bold})> _fonts() async {
  Future<pw.Font> load(String file) async => pw.Font.ttf(
    await rootBundle.load('packages/nysana_ui/fonts/inter/$file'),
  );
  return (
    regular: await load('Inter-Regular.ttf'),
    bold: await load('Inter-Bold.ttf'),
  );
}

/// The PDF of [list]'s cards; [claimUri] makes the QR address of a code.
Future<Uint8List> buildQrSheet(
  ParticipantList list, {
  required Uri Function(String code) claimUri,
  QrSheetTexts texts = QrSheetTexts.bilingual,
  ({pw.Font regular, pw.Font bold})? fonts,
}) async {
  final f = fonts ?? await _fonts();
  final doc = pw.Document(
    title: list.title,
    theme: pw.ThemeData.withFont(base: f.regular, bold: f.bold),
  );
  final rows = cardRows(list);
  const perPage = 8;
  for (var start = 0; start < rows.length; start += perPage) {
    final page = rows.sublist(
      start,
      start + perPage > rows.length ? rows.length : start + perPage,
    );
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(8 * PdfPageFormat.mm),
        build: (context) => pw.Column(
          children: [
            for (var i = 0; i < perPage; i += 2)
              pw.Expanded(
                child: pw.Row(
                  children: [
                    for (final j in [i, i + 1])
                      pw.Expanded(
                        child: j < page.length
                            ? _card(page[j], list.title, claimUri, texts)
                            : pw.SizedBox(),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
  return doc.save();
}

pw.Widget _card(
  ParticipantRow row,
  String title,
  Uri Function(String code) claimUri,
  QrSheetTexts texts,
) {
  final code = row.claimCode!;
  final place = [row.region, row.team].whereType<String>().join(' · ');
  return pw.Container(
    margin: const pw.EdgeInsets.all(1.5 * PdfPageFormat.mm),
    padding: const pw.EdgeInsets.all(4 * PdfPageFormat.mm),
    decoration: pw.BoxDecoration(
      border: pw.Border.all(color: PdfColors.grey500, width: 0.5),
      borderRadius: pw.BorderRadius.circular(2 * PdfPageFormat.mm),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          title,
          maxLines: 1,
          style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey700),
        ),
        pw.SizedBox(height: 2 * PdfPageFormat.mm),
        pw.Expanded(
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'Nysana ID',
                      style: const pw.TextStyle(
                        fontSize: 7,
                        color: PdfColors.grey700,
                      ),
                    ),
                    pw.Text(
                      row.person.nysanaNo,
                      style: pw.TextStyle(
                        fontSize: 16,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.SizedBox(height: 1.5 * PdfPageFormat.mm),
                    pw.Text(
                      row.person.displayName,
                      maxLines: 2,
                      style: pw.TextStyle(
                        fontSize: 11,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    if (place.isNotEmpty)
                      pw.Text(
                        place,
                        maxLines: 2,
                        style: const pw.TextStyle(fontSize: 8),
                      ),
                    pw.Spacer(),
                    pw.Text(
                      texts.codeLabel,
                      style: const pw.TextStyle(
                        fontSize: 7,
                        color: PdfColors.grey700,
                      ),
                    ),
                    pw.Text(
                      code,
                      style: pw.TextStyle(
                        fontSize: 12,
                        fontWeight: pw.FontWeight.bold,
                        letterSpacing: 1,
                      ),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(width: 3 * PdfPageFormat.mm),
              pw.BarcodeWidget(
                barcode: pw.Barcode.qrCode(),
                drawText: false,
                data: claimUri(code).toString(),
                width: 30 * PdfPageFormat.mm,
                height: 30 * PdfPageFormat.mm,
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 2 * PdfPageFormat.mm),
        pw.Text(
          row.person.isMinor ? texts.childHowTo : texts.adultHowTo,
          style: const pw.TextStyle(fontSize: 6.5),
        ),
      ],
    ),
  );
}
