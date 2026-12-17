import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:nysana_ui/nysana_ui.dart';

/// What the share picture of «Моё выступление» shows, already in the
/// reader's language.
@immutable
final class StoryImageContent {
  const StoryImageContent({
    required this.tournament,
    required this.program,
    required this.name,
    required this.headline,
    required this.stats,
    required this.matches,
    required this.story,
    required this.footer,
  });

  final String tournament;
  final String program;
  final String name;

  /// The big line: «2 место», «Выбыли: 1/4 финала».
  final String headline;

  /// Up to three label/value pairs.
  final List<(String, String)> stats;

  /// One line per match.
  final List<String> matches;
  final String story;

  /// The tournament page's address.
  final String footer;
}

/// The bundled Inter of `nysana_ui`: a package font is registered under
/// `packages/<package>/<family>`, and the plain family would fall back to
/// a system font (on the web, possibly one without Cyrillic).
const _font =
    'packages/${NysanaTypeScale.package}/${NysanaTypeScale.fontFamily}';

/// Width and height of the picture (Instagram portrait).
const storyImageSize = Size(1080, 1350);

/// Draws [c] as a 1080×1350 PNG with `dart:ui` (no widget tree).
Future<Uint8List> renderStoryImage(StoryImageContent c) async {
  const w = 1080.0, h = 1350.0, pad = 88.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, w, h));

  // Background: brand purple with a gold band at the top.
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, w, h),
    Paint()..color = NysanaBrand.purple,
  );
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, w, 16),
    Paint()..color = NysanaBrand.gold,
  );

  var y = 96.0;
  double text(
    String s, {
    required double size,
    Color color = NysanaBrand.cream,
    FontWeight weight = FontWeight.w400,
    int maxLines = 2,
    double width = w - 2 * pad,
    double x = pad,
    double? top,
  }) {
    final b =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(
              fontFamily: _font,
              fontSize: size,
              fontWeight: weight,
              maxLines: maxLines,
              ellipsis: '…',
              height: 1.2,
            ),
          )
          ..pushStyle(ui.TextStyle(color: color))
          ..addText(s);
    final p = b.build()..layout(ui.ParagraphConstraints(width: width));
    canvas.drawParagraph(p, Offset(x, top ?? y));
    return p.height;
  }

  y += text(
    'NYSANA',
    size: 30,
    color: NysanaBrand.gold,
    weight: FontWeight.w700,
  );
  y += 12;
  y += text(c.tournament, size: 38, weight: FontWeight.w600);
  y += 4;
  y += text(
    c.program,
    size: 32,
    color: NysanaBrand.cream.withValues(alpha: 0.75),
  );
  y += 48;
  y += text(c.name, size: 64, weight: FontWeight.w700);
  y += 16;
  y += text(
    c.headline,
    size: 88,
    color: NysanaBrand.gold,
    weight: FontWeight.w700,
  );
  y += 48;

  // Stats in up to three columns.
  if (c.stats.isNotEmpty) {
    final colW = (w - 2 * pad) / c.stats.length;
    var tallest = 0.0;
    for (var i = 0; i < c.stats.length; i++) {
      final (label, value) = c.stats[i];
      final x = pad + i * colW;
      final hv = text(
        value,
        size: 56,
        weight: FontWeight.w700,
        width: colW - 16,
        x: x,
        maxLines: 1,
      );
      final hl = text(
        label,
        size: 26,
        color: NysanaBrand.cream.withValues(alpha: 0.7),
        width: colW - 16,
        x: x,
        top: y + hv + 4,
      );
      if (hv + hl + 4 > tallest) tallest = hv + hl + 4;
    }
    y += tallest + 48;
  }

  for (final line in c.matches.take(6)) {
    y += text(line, size: 32, maxLines: 1);
    y += 10;
  }
  if (c.matches.isNotEmpty) y += 30;

  text(
    c.story,
    size: 32,
    maxLines: 4,
    color: NysanaBrand.cream.withValues(alpha: 0.9),
  );

  text(c.footer, size: 28, color: NysanaBrand.gold, maxLines: 1, top: h - 88);

  final picture = recorder.endRecording();
  final image = await picture.toImage(w.toInt(), h.toInt());
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  picture.dispose();
  image.dispose();
  return bytes!.buffer.asUint8List();
}
