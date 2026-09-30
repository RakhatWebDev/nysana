/// Reads a `backup_firestore.mjs --full` export directory.
///
/// Layout (from the script): one `<collection>.json` per collection, one
/// `<parent>__<sub>.json` per subcollection (`{parentId: {docId: data}}`), and
/// `manifest.json` with the SHA-256 of every file and the document counts.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'model.dart';

/// The manifest disagrees with the files (missing, altered, miscounted).
class ManifestException implements Exception {
  const ManifestException(this.file, this.message);

  /// The file the problem is about (`manifest.json` for the manifest itself).
  final String file;
  final String message;

  @override
  String toString() => '$file: $message';
}

/// A collection entry of the manifest.
class ManifestCollection {
  const ManifestCollection({required this.documents, this.error});

  final int documents;

  /// Firestore error code when the collection could not be read.
  final String? error;
}

/// A subcollection entry of the manifest.
class ManifestSubcollection {
  const ManifestSubcollection({
    required this.documents,
    required this.parentsWithDocuments,
    required this.errors,
    required this.errorKinds,
  });

  final int documents;
  final int parentsWithDocuments;

  /// Number of parents whose subcollection could not be read.
  final int errors;
  final List<String> errorKinds;
}

class ExportManifest {
  const ExportManifest({
    required this.project,
    required this.createdAt,
    required this.mode,
    required this.collections,
    required this.subcollections,
    required this.files,
  });

  final String? project;
  final String? createdAt;
  final String? mode;
  final Map<String, ManifestCollection> collections;
  final Map<String, ManifestSubcollection> subcollections;

  /// File name to SHA-256 hex.
  final Map<String, String> files;
}

/// Everything in an export, typed.
class FirestoreExport {
  const FirestoreExport({
    required this.manifest,
    required this.athletes,
    required this.athleteSeries,
    required this.matches,
    required this.judges,
    required this.bracketConfigs,
    required this.protests,
    required this.targets,
    required this.archives,
    required this.archiveResults,
    required this.broadcastCount,
    required this.judgeFeedbackCount,
    required this.warnings,
    required this.issues,
  });

  final ExportManifest manifest;

  /// `athletes`, by document id.
  final Map<String, AthleteDoc> athletes;

  /// `athletes/*/results`: athlete id to series id to series.
  final Map<String, Map<String, LegacySeriesDoc>> athleteSeries;
  final Map<String, MatchDoc> matches;

  /// `judges`, by document id (an email; use [JudgeDoc.label] for output).
  final Map<String, JudgeDoc> judges;
  final Map<String, BracketConfigDoc> bracketConfigs;
  final Map<String, ProtestDoc> protests;

  /// `settings/targets`, null when the export has no such document.
  final TargetsSettings? targets;
  final Map<String, ArchiveDoc> archives;

  /// `archives/*/results`: archive id to athlete id to the archived athlete
  /// (parsed leniently: archives are only listed, not imported).
  final Map<String, Map<String, ArchivedAthlete>> archiveResults;

  /// Documents in `broadcast` (live overlay control): counted, not parsed.
  final int broadcastCount;

  /// Documents in `judge_feedback` (UX notes): counted, not parsed.
  final int judgeFeedbackCount;

  /// Unknown files and fields found while reading.
  final List<ExportWarning> warnings;

  /// Unknown values in documents that parsed with that field null. Precheck
  /// lists them as unresolved; import refuses when an affected document is in
  /// scope.
  final List<ExportIssue> issues;
}

const _collections = [
  'athletes',
  'matches',
  'judges',
  'bracket_config',
  'protests',
  'settings',
  'broadcast',
  'judge_feedback',
  'archives',
];

const _subcollections = [('archives', 'results'), ('athletes', 'results')];

String _subFile(String parent, String name) => '${parent}__$name.json';
String _subKey(String parent, String name) => '$parent/*/$name';

String _sha256(List<int> bytes) => sha256.convert(bytes).toString();

Map<String, dynamic> _object(String file, Object? v, String what) {
  if (v is Map<String, dynamic>) return v;
  throw ManifestException(file, '$what is not a JSON object');
}

int _manifestInt(String file, Map<String, dynamic> m, String key) {
  final v = m[key];
  if (v is int) return v;
  throw ManifestException(file, 'manifest field $key is not an integer');
}

String? _manifestStringOrNull(
  String file,
  Map<String, dynamic> m,
  String key,
  String where,
) {
  final v = m[key];
  if (v == null) return null;
  if (v is String) return v;
  throw ManifestException(file, 'manifest field $where is not a string');
}

/// A manifest file name must be a plain name inside the export directory.
bool _isPlainFileName(String name) =>
    name.isNotEmpty &&
    !name.contains('/') &&
    !name.contains(r'\') &&
    !name.contains('..');

ExportManifest _parseManifest(Object? raw) {
  const file = 'manifest.json';
  final m = _object(file, raw, 'manifest');
  final files = <String, String>{};
  for (final e in _object(file, m['files'], 'manifest.files').entries) {
    if (!_isPlainFileName(e.key)) {
      throw ManifestException(
        file,
        'file name "${e.key}" is not a plain name in the export directory',
      );
    }
    final v = e.value;
    if (v is! String) {
      throw ManifestException(file, 'hash of ${e.key} is not a string');
    }
    files[e.key] = v;
  }
  final collections = <String, ManifestCollection>{};
  for (final e in _object(
    file,
    m['collections'],
    'manifest.collections',
  ).entries) {
    final c = _object(file, e.value, 'manifest.collections.${e.key}');
    collections[e.key] = ManifestCollection(
      documents: _manifestInt(file, c, 'documents'),
      error: _manifestStringOrNull(
        file,
        c,
        'error',
        'collections.${e.key}.error',
      ),
    );
  }
  final subs = <String, ManifestSubcollection>{};
  for (final e in _object(
    file,
    m['subcollections'],
    'manifest.subcollections',
  ).entries) {
    final c = _object(file, e.value, 'manifest.subcollections.${e.key}');
    final kinds = c['error_kinds'];
    final kindsWhere = 'subcollections.${e.key}.error_kinds';
    if (kinds != null && kinds is! List<dynamic>) {
      throw ManifestException(file, 'manifest field $kindsWhere is not a list');
    }
    subs[e.key] = ManifestSubcollection(
      documents: _manifestInt(file, c, 'documents'),
      parentsWithDocuments: _manifestInt(file, c, 'parents_with_documents'),
      errors: _manifestInt(file, c, 'errors'),
      errorKinds: [
        for (final k in (kinds as List<dynamic>?) ?? const <Object?>[])
          k is String
              ? k
              : throw ManifestException(
                  file,
                  'manifest field $kindsWhere has a non-string entry',
                ),
      ],
    );
  }
  return ExportManifest(
    project: _manifestStringOrNull(file, m, 'project', 'project'),
    createdAt: _manifestStringOrNull(file, m, 'created_at', 'created_at'),
    mode: _manifestStringOrNull(file, m, 'mode', 'mode'),
    collections: collections,
    subcollections: subs,
    files: files,
  );
}

Map<String, dynamic> _readJsonFile(File f, String name) {
  final Object? decoded;
  try {
    decoded = jsonDecode(utf8.decode(f.readAsBytesSync()));
  } on FormatException catch (e) {
    throw ManifestException(name, 'not valid JSON: ${e.message}');
  }
  return _object(name, decoded, 'file content');
}

/// Reads and verifies the export in [dir]. Throws [ManifestException] when the
/// manifest and the files disagree (naming the file) and
/// [FirestoreFormatException] for a document of the wrong shape (naming its
/// path). Unknown files and fields are returned in [FirestoreExport.warnings],
/// unknown enum values in [FirestoreExport.issues].
FirestoreExport readExport(String dir) {
  final root = Directory(dir);
  if (!root.existsSync()) {
    throw ManifestException(dir, 'export directory does not exist');
  }
  final manifestFile = File('$dir/manifest.json');
  if (!manifestFile.existsSync()) {
    throw const ManifestException('manifest.json', 'file is missing');
  }
  final Object? manifestJson;
  try {
    manifestJson = jsonDecode(utf8.decode(manifestFile.readAsBytesSync()));
  } on FormatException catch (e) {
    throw ManifestException('manifest.json', 'not valid JSON: ${e.message}');
  }
  final manifest = _parseManifest(manifestJson);
  final warnings = WarningSink();

  // Every file the full export writes must be listed, present and unaltered.
  final expectedFiles = [
    for (final c in _collections) '$c.json',
    for (final (p, n) in _subcollections) _subFile(p, n),
  ];
  for (final name in expectedFiles) {
    if (!manifest.files.containsKey(name)) {
      throw ManifestException(name, 'not listed in manifest.json');
    }
  }
  for (final entry in manifest.files.entries) {
    final f = File('$dir/${entry.key}');
    if (!f.existsSync()) {
      throw ManifestException(entry.key, 'listed in the manifest but missing');
    }
    final actual = _sha256(f.readAsBytesSync());
    if (actual != entry.value) {
      throw ManifestException(
        entry.key,
        'SHA-256 mismatch: manifest ${entry.value}, file $actual',
      );
    }
    if (!expectedFiles.contains(entry.key)) {
      warnings.add(entry.key, 'unknown file in the manifest, not read');
    }
  }
  for (final e in root.listSync()) {
    if (e is! File) continue;
    final name = e.uri.pathSegments.last;
    if (name.endsWith('.json') &&
        name != 'manifest.json' &&
        !manifest.files.containsKey(name)) {
      warnings.add(name, 'file is not listed in the manifest, not read');
    }
  }

  // The export must not have hidden a read failure behind an empty file.
  for (final c in _collections) {
    final entry = manifest.collections[c];
    if (entry == null) {
      throw ManifestException(
        '$c.json',
        'collection is missing from manifest.collections',
      );
    }
    if (entry.error != null) {
      throw ManifestException(
        '$c.json',
        'the export could not read this collection: ${entry.error}',
      );
    }
  }
  for (final (p, n) in _subcollections) {
    final entry = manifest.subcollections[_subKey(p, n)];
    if (entry == null) {
      throw ManifestException(
        _subFile(p, n),
        'subcollection is missing from manifest.subcollections',
      );
    }
    if (entry.errors > 0 &&
        _subKey(p, n) == 'athletes/*/results' &&
        entry.errorKinds.isNotEmpty &&
        entry.errorKinds.every((k) => k == 'permission-denied')) {
      // The old app's firestore.rules have no read rule for this
      // subcollection, and the old app never writes it (only the retired
      // generic scoring screen did), so every real export reports this:
      // info level, expected, no action.
      warnings.info(
        _subFile(p, n),
        'the export could not read ${entry.errors} parent(s): '
        'permission-denied — the old firestore.rules have no read rule for '
        'athletes/{id}/results (a subcollection the old app no longer '
        'writes); read as empty',
      );
    } else if (entry.errors > 0) {
      throw ManifestException(
        _subFile(p, n),
        'the export could not read ${entry.errors} parent(s): '
        '${entry.errorKinds.join(', ')}',
      );
    }
  }
  for (final k in manifest.collections.keys) {
    if (!_collections.contains(k)) {
      warnings.add('manifest.json', 'unknown collection "$k" in the manifest');
    }
  }

  // Load and count.
  final collections = <String, Map<String, dynamic>>{};
  for (final c in _collections) {
    final name = '$c.json';
    final docs = _readJsonFile(File('$dir/$name'), name);
    final expected = manifest.collections[c]!.documents;
    if (docs.length != expected) {
      throw ManifestException(
        name,
        'has ${docs.length} documents, the manifest says $expected',
      );
    }
    collections[c] = docs;
  }
  final subs = <String, Map<String, dynamic>>{};
  for (final (p, n) in _subcollections) {
    final name = _subFile(p, n);
    final content = _readJsonFile(File('$dir/$name'), name);
    var total = 0;
    for (final e in content.entries) {
      total += _object(name, e.value, 'entry ${e.key}').length;
    }
    final entry = manifest.subcollections[_subKey(p, n)]!;
    if (total != entry.documents) {
      throw ManifestException(
        name,
        'has $total documents, the manifest says ${entry.documents}',
      );
    }
    if (content.length != entry.parentsWithDocuments) {
      throw ManifestException(
        name,
        'has ${content.length} parents, the manifest says '
        '${entry.parentsWithDocuments}',
      );
    }
    subs[name] = content;
  }

  // Parse documents.
  Map<String, T> each<T>(
    String collection,
    T Function(String path, Object? raw) parse,
  ) => {
    for (final e in collections[collection]!.entries)
      e.key: parse('$collection/${e.key}', e.value),
  };

  Map<String, Map<String, T>> eachSub<T>(
    String parent,
    String name,
    T Function(String path, Object? raw) parse,
  ) {
    final content = subs[_subFile(parent, name)]!;
    return {
      for (final e in content.entries)
        e.key: {
          for (final d in _object(
            _subFile(parent, name),
            e.value,
            e.key,
          ).entries)
            d.key: parse('$parent/${e.key}/$name/${d.key}', d.value),
        },
    };
  }

  final athletes = each(
    'athletes',
    (p, raw) => AthleteDoc.parse(p, raw, warnings),
  );
  final athleteSeries = eachSub(
    'athletes',
    'results',
    (p, raw) => LegacySeriesDoc.parse(p, raw, warnings),
  );
  final matches = each('matches', (p, raw) => MatchDoc.parse(p, raw, warnings));
  final judges = {
    for (final e in collections['judges']!.entries)
      e.key: JudgeDoc.parse(e.key, e.value, warnings),
  };
  final brackets = each(
    'bracket_config',
    (p, raw) => BracketConfigDoc.parse(p, raw, warnings),
  );
  final protests = each(
    'protests',
    (p, raw) => ProtestDoc.parse(p, raw, warnings),
  );
  final archives = each(
    'archives',
    (p, raw) => ArchiveDoc.parse(p, raw, warnings),
  );
  final archiveResults = eachSub(
    'archives',
    'results',
    (p, raw) => ArchivedAthlete.parse(p, raw, warnings),
  );

  TargetsSettings? targets;
  for (final e in collections['settings']!.entries) {
    if (e.key == 'targets') {
      targets = TargetsSettings.parse('settings/targets', e.value, warnings);
    } else {
      warnings.add('settings/${e.key}', 'unknown settings document, not read');
    }
  }

  return FirestoreExport(
    manifest: manifest,
    athletes: athletes,
    athleteSeries: athleteSeries,
    matches: matches,
    judges: judges,
    bracketConfigs: brackets,
    protests: protests,
    targets: targets,
    archives: archives,
    archiveResults: archiveResults,
    broadcastCount: collections['broadcast']!.length,
    judgeFeedbackCount: collections['judge_feedback']!.length,
    warnings: List.unmodifiable(warnings.items),
    issues: List.unmodifiable(warnings.issues),
  );
}
