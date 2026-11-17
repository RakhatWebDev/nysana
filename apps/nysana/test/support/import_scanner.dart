// The module guard's scanner (platform spec §2: «модуль не импортирует
// другой модуль»). A small Dart lexer finds every URI of the `import`,
// `export`, `part` and `part of` directives, comments skipped; then
// [checkModuleBoundaries] applies the app's import rules.

/// One URI named by a directive.
final class DirectiveUri {
  const DirectiveUri(this.keyword, this.uri, this.line);

  /// `import`, `export`, `part` or `part of`.
  final String keyword;
  final String uri;

  /// One-based line of the URI's string literal.
  final int line;

  @override
  String toString() => '$line: $keyword $uri';
}

/// Every URI in the directives of [source], in order. A directive reads
/// across lines up to its `;`, and every `if (…) 'uri'` alternative of a
/// conditional import or export counts. `//`, `///` and (nested) `/* */`
/// comments are skipped; comment markers inside strings are not comments.
List<DirectiveUri> scanDirectives(String source) {
  final tokens = _Lexer(source).run();
  final found = <DirectiveUri>[];
  var depth = 0;
  for (var i = 0; i < tokens.length; i++) {
    final token = tokens[i];
    if (token.isPunct('{')) depth++;
    if (token.isPunct('}')) depth--;
    if (depth != 0 || token.kind != _Kind.word) continue;
    if (!const {'import', 'export', 'part'}.contains(token.text)) continue;
    var keyword = token.text;
    var j = i + 1;
    if (keyword == 'part' && j < tokens.length && tokens[j].isWord('of')) {
      keyword = 'part of';
      j++;
    }
    // A directive names a string next; anything else (`part of a.b;`, a
    // variable called `part`) is not a URI.
    if (j >= tokens.length || tokens[j].kind != _Kind.string) continue;
    for (; j < tokens.length && !tokens[j].isPunct(';'); j++) {
      final t = tokens[j];
      if (t.kind == _Kind.string && t.text.isNotEmpty) {
        found.add(DirectiveUri(keyword, t.text, t.line));
      }
    }
    i = j;
  }
  return found;
}

/// `path:line: uri` for every directive of [source] that breaks the app's
/// import rules. [libPath] is the file's path under `lib/`, with forward
/// slashes (`features/home/home_screen.dart`).
///
/// * `lib/features/X/**` may import `dart:`, any package but `nysana`,
///   `package:nysana/l10n/**`, `package:nysana/shared/**` and its own
///   module (by package URI or a relative URI inside `features/X`); never
///   another feature, `app/`, `main.dart` or any other `nysana` path.
/// * `lib/shared` and `lib/l10n` never import features, `app/` or
///   `main.dart`.
/// * Nothing in `lib/` imports `package:nysana_id/testing.dart`.
/// * A relative URI never leaves `lib/`.
List<String> checkModuleBoundaries(String libPath, String source) => [
  for (final d in scanDirectives(source))
    if (!_allowed(libPath, d.uri)) '$libPath:${d.line}: ${d.uri}',
];

final _featurePath = RegExp(r'^features/([^/]+)/');

bool _allowed(String from, String uri) {
  if (uri == 'package:nysana_id/testing.dart' ||
      uri.startsWith('package:nysana_id/src/testing/')) {
    return false;
  }
  final target = _resolve(from, uri);
  if (target is _External) return true;
  if (target is! _Lib) return false;
  final path = target.path;
  final module = _featurePath.firstMatch(from)?.group(1);
  if (module != null) {
    return path.startsWith('features/$module/') ||
        path.startsWith('l10n/') ||
        path.startsWith('shared/');
  }
  if (from.startsWith('shared/') || from.startsWith('l10n/')) {
    return !(path.startsWith('features/') ||
        path.startsWith('app/') ||
        path == 'main.dart');
  }
  return true;
}

sealed class _Target {
  const _Target();
}

/// `dart:` or another package.
final class _External extends _Target {
  const _External();
}

/// A file of this package, by its path under `lib/`.
final class _Lib extends _Target {
  const _Lib(this.path);
  final String path;
}

/// A relative URI that leaves `lib/`, or an unexpected scheme.
final class _Outside extends _Target {
  const _Outside();
}

_Target _resolve(String from, String uri) {
  final parsed = Uri.tryParse(uri);
  if (parsed == null) return const _Outside();
  switch (parsed.scheme) {
    case 'dart':
      return const _External();
    case 'package':
      final segments = parsed.pathSegments;
      if (segments.isEmpty) return const _Outside();
      if (segments.first != 'nysana') return const _External();
      return _Lib(segments.skip(1).join('/'));
    case '':
      final path = Uri.parse('file:///lib/$from').resolveUri(parsed).path;
      return path.startsWith('/lib/')
          ? _Lib(path.substring('/lib/'.length))
          : const _Outside();
    default:
      return const _Outside();
  }
}

enum _Kind { word, string, punct }

final class _Token {
  const _Token(this.kind, this.text, this.line);

  final _Kind kind;

  /// The word, the punctuation character, or a string literal's content
  /// (empty for a string with interpolation: never a URI).
  final String text;
  final int line;

  bool isWord(String word) => kind == _Kind.word && text == word;
  bool isPunct(String char) => kind == _Kind.punct && text == char;
}

final _wordStart = RegExp(r'[A-Za-z_$]');
final _wordPart = RegExp(r'[A-Za-z0-9_$]');

final class _Lexer {
  _Lexer(this._s);

  final String _s;
  var _i = 0;
  var _line = 1;

  List<_Token> run() {
    final tokens = <_Token>[];
    _code(tokens, inInterpolation: false);
    return tokens;
  }

  bool _at(String text) => _s.startsWith(text, _i);

  /// Lexes code into [tokens]. In an interpolation `${…}`, stops after the
  /// `}` that closes it.
  void _code(List<_Token> tokens, {required bool inInterpolation}) {
    var braces = 0;
    while (_i < _s.length) {
      final c = _s[_i];
      if (c == '\n') {
        _line++;
        _i++;
      } else if (c.trim().isEmpty) {
        _i++;
      } else if (_at('//')) {
        while (_i < _s.length && _s[_i] != '\n') {
          _i++;
        }
      } else if (_at('/*')) {
        _blockComment();
      } else if (c == "'" || c == '"') {
        tokens.add(_string(raw: false));
      } else if (_wordStart.hasMatch(c)) {
        final start = _i;
        while (_i < _s.length && _wordPart.hasMatch(_s[_i])) {
          _i++;
        }
        final word = _s.substring(start, _i);
        if (word == 'r' && _i < _s.length && (_s[_i] == "'" || _s[_i] == '"')) {
          tokens.add(_string(raw: true));
        } else {
          tokens.add(_Token(_Kind.word, word, _line));
        }
      } else {
        if (inInterpolation && c == '{') braces++;
        if (inInterpolation && c == '}') {
          if (braces == 0) {
            _i++;
            return;
          }
          braces--;
        }
        tokens.add(_Token(_Kind.punct, c, _line));
        _i++;
      }
    }
  }

  /// Dart block comments nest.
  void _blockComment() {
    var depth = 0;
    while (_i < _s.length) {
      if (_at('/*')) {
        depth++;
        _i += 2;
      } else if (_at('*/')) {
        depth--;
        _i += 2;
        if (depth == 0) return;
      } else {
        if (_s[_i] == '\n') _line++;
        _i++;
      }
    }
  }

  /// A string literal starting at its opening quote: single or triple,
  /// either quote, raw or not.
  _Token _string({required bool raw}) {
    final quote = _s[_i];
    final delimiter = _at(quote * 3) ? quote * 3 : quote;
    final line = _line;
    _i += delimiter.length;
    final content = StringBuffer();
    var interpolated = false;
    while (_i < _s.length) {
      if (_at(delimiter)) {
        _i += delimiter.length;
        break;
      }
      final c = _s[_i];
      if (c == '\n') _line++;
      if (!raw && c == r'\' && _i + 1 < _s.length) {
        if (_s[_i + 1] == '\n') _line++;
        content.write(_s.substring(_i, _i + 2));
        _i += 2;
        continue;
      }
      if (!raw && c == r'$' && _i + 1 < _s.length) {
        if (_s[_i + 1] == '{') {
          interpolated = true;
          _i += 2;
          _code([], inInterpolation: true);
          continue;
        }
        if (_wordStart.hasMatch(_s[_i + 1])) {
          interpolated = true;
          _i++;
          while (_i < _s.length && _wordPart.hasMatch(_s[_i])) {
            _i++;
          }
          continue;
        }
      }
      content.write(c);
      _i++;
    }
    return _Token(_Kind.string, interpolated ? '' : content.toString(), line);
  }
}
