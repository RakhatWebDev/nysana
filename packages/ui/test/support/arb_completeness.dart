import 'dart:convert';
import 'dart:io';

import 'repo_root.dart';

/// The languages of Nysana Live (spec §1). Every ARB directory has exactly
/// these.
const requiredLocales = {'kk', 'ru', 'en'};

final _localeInName = RegExp(r'_([a-z]{2,3}(?:_[A-Za-z]+)?)\.arb$');

/// Problems with one directory of ARB files ([files]: file name → JSON
/// text). Empty when the directory is complete: exactly [requiredLocales],
/// the same message keys in each (`@`-metadata and `@@locale` aside), no
/// blank or non-string message.
List<String> checkArbGroup(Map<String, String> files) {
  final problems = <String>[];
  final messagesByLocale = <String, Map<String, Object?>>{};
  final names = files.keys.toList()..sort();
  for (final name in names) {
    final Object? decoded;
    try {
      decoded = jsonDecode(files[name]!);
    } on FormatException catch (e) {
      problems.add('$name is not valid JSON: ${e.message}');
      continue;
    }
    if (decoded is! Map<String, Object?>) {
      problems.add('$name is not a JSON object');
      continue;
    }
    final declared = decoded['@@locale'];
    final locale = declared is String
        ? declared
        : _localeInName.firstMatch(name)?.group(1);
    if (locale == null) {
      problems.add('$name has no @@locale and no _<locale>.arb suffix');
      continue;
    }
    if (messagesByLocale.containsKey(locale)) {
      problems.add('locale $locale appears twice (second: $name)');
      continue;
    }
    messagesByLocale[locale] = {
      for (final e in decoded.entries)
        if (!e.key.startsWith('@')) e.key: e.value,
    };
  }

  final locales = messagesByLocale.keys.toSet();
  for (final missing in requiredLocales.difference(locales)) {
    problems.add('missing locale $missing');
  }
  for (final extra in locales.difference(requiredLocales)) {
    problems.add('unexpected locale $extra (only kk, ru, en)');
  }

  final allKeys = {for (final m in messagesByLocale.values) ...m.keys};
  final sortedLocales = locales.toList()..sort();
  for (final locale in sortedLocales) {
    final messages = messagesByLocale[locale]!;
    final missing = allKeys.difference(messages.keys.toSet()).toList()..sort();
    if (missing.isNotEmpty) {
      problems.add('$locale lacks ${missing.join(', ')}');
    }
    for (final MapEntry(:key, :value) in messages.entries) {
      if (value is! String) {
        problems.add('$locale: $key is not a string');
      } else if (value.trim().isEmpty) {
        problems.add('$locale: $key is blank');
      }
    }
  }
  return problems;
}

/// Every directory under [root] holding `*.arb` files, keyed by its path
/// relative to [root] with forward slashes. Skips [skippedDirectories].
Map<String, Map<String, String>> collectArbGroups(Directory root) {
  final groups = <String, Map<String, String>>{};
  final rootPath = root.absolute.path;

  void walk(Directory dir) {
    final arbs = <String, String>{};
    for (final entity in dir.listSync(followLinks: false)) {
      final name = entity.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      if (entity is Directory) {
        if (!skippedDirectories.contains(name)) walk(entity);
      } else if (entity is File && name.endsWith('.arb')) {
        arbs[name] = entity.readAsStringSync();
      }
    }
    if (arbs.isNotEmpty) {
      final relative = dir.absolute.path
          .substring(rootPath.length)
          .replaceAll(r'\', '/')
          .replaceFirst(RegExp('^/'), '');
      groups[relative] = arbs;
    }
  }

  walk(root.absolute);
  return groups;
}
