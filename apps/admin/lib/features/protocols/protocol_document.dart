import 'dart:convert';
import 'dart:typed_data';

import '../../data/protocol_repository.dart';
import '../../l10n/generated/admin_localizations.dart';

String _date(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

String _section(AdminLocalizations l, PublishedResultRow r) =>
    r.stageSeq == null
    ? l.protocolFinal
    : '${r.stageSeq}. ${switch (r.stageKind) {
        'qualification' => l.consoleQualification,
        'round_robin' => l.consoleLeague,
        'aggregate' => l.protocolAggregate,
        _ => l.protocolStage,
      }}';

String _status(AdminLocalizations l, String status) => switch (status) {
  'active' || 'approved' => l.protocolActive,
  'withdrawn' => l.protocolWithdrawn,
  'dns' => l.protocolDns,
  'dsq' => l.protocolDsq,
  _ => status,
};

List<String> _fields(AdminLocalizations l, PublishedResultRow r) => [
  r.place?.toString() ?? '',
  r.bib ?? r.display.bib ?? '',
  // Never resolve a person's private ID/name; only public entry_display().
  r.display.name(l.localeName) ?? l.protocolHidden,
  r.delegation.resolve(l.localeName),
  r.country ?? '',
  r.total?.toString() ?? '',
  _status(l, r.status),
];

List<String> _headers(AdminLocalizations l) => [
  l.consoleColRank,
  l.protocolBib,
  l.consoleColArcher,
  l.protocolDelegation,
  l.protocolCountry,
  l.consoleColTotal,
  l.protocolStatus,
];

String protocolFileStem(PublishedProgramProtocol p) {
  final safe = p.tournament.slug.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '-');
  final comp = p.program.competitionId.replaceAll(
    RegExp(r'[^a-zA-Z0-9_-]'),
    '-',
  );
  return 'nysana-protocol-$safe-$comp';
}

/// Spreadsheet formula injection guard, in addition to CSV quoting.
String protocolCsvCell(String raw) {
  final dangerous =
      RegExp(r'^[\s\uFEFF\u200B]*[=+@-]').hasMatch(raw) ||
      raw.startsWith('\t') ||
      raw.startsWith('\r') ||
      raw.startsWith('\n');
  final value = dangerous ? "'$raw" : raw;
  return '"${value.replaceAll('"', '""')}"';
}

Uint8List buildProtocolCsv(PublishedProgramProtocol p, AdminLocalizations l) {
  final rows = <List<String>>[
    [
      l.protocolTournament,
      l.protocolProgram,
      l.protocolSnapshot,
      l.protocolStage,
      ..._headers(l),
      l.protocolNote,
    ],
    for (final r in [...p.finalRows, ...p.standings])
      [
        p.tournament.name.resolve(l.localeName),
        p.program.label(l.localeName),
        p.readAt.toUtc().toIso8601String(),
        _section(l, r),
        ..._fields(l, r),
        l.protocolDisclaimer,
      ],
  ];
  return Uint8List.fromList(
    utf8.encode(
      '\uFEFF${rows.map((r) => r.map(protocolCsvCell).join(',')).join('\r\n')}\r\n',
    ),
  );
}

/// Offline A4 portrait print layout; public values are always HTML-escaped.
/// Browser Print → Save as PDF. No remote assets, scripts or signature claim.
Uint8List buildProtocolHtml(PublishedProgramProtocol p, AdminLocalizations l) {
  String e(String s) => htmlEscape.convert(s);
  String table(String heading, Iterable<PublishedResultRow> rows) =>
      '<h2>${e(heading)}</h2><table><thead><tr>'
      '${_headers(l).map((h) => '<th>${e(h)}</th>').join()}'
      '</tr></thead><tbody>${rows.map((r) => '<tr>'
          '${_fields(l, r).map((v) => '<td>${e(v.isEmpty ? '—' : v)}</td>').join()}'
          '</tr>').join()}</tbody></table>';
  final groups = <String, List<PublishedResultRow>>{};
  for (final row in p.standings) {
    (groups[_section(l, row)] ??= []).add(row);
  }
  final lang = switch (l.localeName) {
    'kk' => 'kk',
    'ru' => 'ru',
    _ => 'en',
  };
  final title =
      '${p.tournament.name.resolve(l.localeName)} · ${p.program.label(l.localeName)}';
  final html =
      '''<!doctype html>
<html lang="$lang"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>${e(title)}</title>
<style>
@page{size:A4;margin:12mm}
*{box-sizing:border-box}body{margin:24px auto;padding:0 14px;max-width:900px;color:#182638;font:14px/1.45 Arial,sans-serif}
header{border-top:5px solid #2257c9;padding:12px 0;border-bottom:1px solid #aeb9c8}
.brand{font-size:17px;font-weight:bold;color:#2257c9}h1{font-size:23px;margin:8px 0}h2{font-size:17px;margin:24px 0 8px;break-after:avoid}
p{margin:5px 0}.meta,footer{color:#43536a;font-size:12px}
table{width:100%;border-collapse:collapse;font-size:12px;overflow-wrap:anywhere}
thead{display:table-header-group}tr{break-inside:avoid}th,td{text-align:left;padding:7px 5px;border-bottom:1px solid #d8e0e9;vertical-align:top}
th{background:#edf2f8}td:first-child{font-weight:bold}footer{margin-top:24px;border-top:1px solid #aeb9c8;padding-top:10px}
@media print{body{margin:0;padding:0;max-width:none}th{print-color-adjust:exact}}
</style></head><body>
<header><div class="brand">Nysana Live</div><h1>${e(l.protocolTitle)}</h1>
<p><strong>${e(p.tournament.name.resolve(l.localeName))}</strong></p>
<p>${e(p.program.label(l.localeName))}${p.program.distance == null ? '' : ' · ${e(p.program.distance!)}'}</p>
<p class="meta">${e(_date(p.tournament.startsOn))} — ${e(_date(p.tournament.endsOn))}${p.tournament.venue == null ? '' : ' · ${e(p.tournament.venue!)}'}</p>
</header>
${table(l.protocolFinal, p.finalRows)}
${groups.entries.map((g) => table(g.key, g.value)).join()}
<footer><p>${e(l.protocolSnapshot)}: ${e(p.readAt.toUtc().toIso8601String())}</p><p>${e(l.protocolDisclaimer)}</p></footer>
</body></html>''';
  return Uint8List.fromList(utf8.encode(html));
}
