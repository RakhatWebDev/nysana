// Drawings of the training targets (T20): where each arrow landed is marked
// on them. The colours are the targets' own physical colours, the same in
// light and dark themes; only the marks take the theme's colours.
//
// Coordinates are in thousandths of half the face from its centre, x to the
// right and y up: the face spans −1000…1000 and the view shows up to
// ±[targetFaceView], so a mark just off the face still fits.

import 'package:flutter/material.dart';

/// The view half-size in face units: a little beyond the face.
const targetFaceView = 1300.0;

/// Which drawing.
enum TargetFaceKind {
  /// Жамбы: a golden disc on a string.
  jamby,

  /// Kazakh Қалқан: red disc, yellow-orange ring, grey dome.
  qalqanKazakh,

  /// Turkish Қалқан: a shield with a centre worth 2.
  qalqanTurkish,

  /// Пута: a felt figure; the centre is its lower circle («кіндік»).
  puta,

  /// «Орта Азия»: five equal rings, 1 to 5.
  ortaAsia,

  /// Any other target: plain rings and a cross.
  plain,
}

abstract final class _TargetColors {
  static const goldLight = Color(0xFFFFF3B0);
  static const gold = Color(0xFFF2C744);
  static const goldDeep = Color(0xFFC9962A);
  static const goldEdge = Color(0xFF8F6514);
  static const string = Color(0xFFB8AE97);
  static const qalqanRed = Color(0xFFE32B20);
  static const ringYellow = Color(0xFFFFD23A);
  static const ringOrange = Color(0xFFF0851C);
  static const domeLight = Color(0xFFD9DDE1);
  static const domeMid = Color(0xFF6E767E);
  static const domeEdge = Color(0xFF30363D);
  static const shield = Color(0xFFEDE3C8);
  static const shieldEdge = Color(0xFF6B5A3A);
  static const shieldCentre = Color(0xFFB3261E);
  static const felt = Color(0xFFD8C3A0);
  static const feltEdge = Color(0xFF7A6446);
  static const navel = Color(0xFF8C1D18);
  static const ortaRed = Color(0xFFD9694A);
  static const ortaBlue = Color(0xFFA9DDF7);
  static const ortaYellow = Color(0xFFFFF95A);
  static const line = Color(0xFF111111);
  static const plainFace = Color(0xFFFFFFFF);
  static const plainRing = Color(0xFF9E9AA6);
}

/// A target drawing with numbered marks; [onTap] gets the tapped point in
/// face units (clamped to the view).
class TargetFace extends StatelessWidget {
  const TargetFace({
    super.key,
    required this.kind,
    this.marks = const [],
    this.numbered = true,
    this.centre,
    this.onTap,
  });

  final TargetFaceKind kind;

  /// Points in face units, in order.
  final List<Offset> marks;

  /// Numbers on the marks (one end); off — small dots (many ends).
  final bool numbered;

  /// The group's average point, drawn as a cross.
  final Offset? centre;

  final ValueChanged<Offset>? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AspectRatio(
      aspectRatio: 1,
      child: LayoutBuilder(
        builder: (context, box) {
          final size = box.biggest.shortestSide;
          final paint = CustomPaint(
            size: Size.square(size),
            painter: _TargetPainter(
              kind: kind,
              marks: marks,
              numbered: numbered,
              centre: centre,
              mark: scheme.primary,
              onMark: scheme.onPrimary,
              cross: scheme.onSurface,
              onCross: scheme.surface,
              textStyle: Theme.of(context).textTheme.labelSmall,
            ),
          );
          if (onTap == null) return paint;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) {
              final k = targetFaceView * 2 / size;
              onTap!(
                Offset(
                  ((d.localPosition.dx - size / 2) * k).clamp(
                    -targetFaceView,
                    targetFaceView,
                  ),
                  ((size / 2 - d.localPosition.dy) * k).clamp(
                    -targetFaceView,
                    targetFaceView,
                  ),
                ),
              );
            },
            child: paint,
          );
        },
      ),
    );
  }
}

class _TargetPainter extends CustomPainter {
  _TargetPainter({
    required this.kind,
    required this.marks,
    required this.numbered,
    required this.centre,
    required this.mark,
    required this.onMark,
    required this.cross,
    required this.onCross,
    required this.textStyle,
  });

  final TargetFaceKind kind;
  final List<Offset> marks;
  final bool numbered;
  final Offset? centre;
  final Color mark;
  final Color onMark;
  final Color cross;
  final Color onCross;
  final TextStyle? textStyle;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / (targetFaceView * 2);
    canvas.save();
    // Face units, y up, origin in the middle.
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(s, -s);
    _face(canvas);
    canvas.restore();

    Offset at(Offset p) =>
        Offset(size.width / 2 + p.dx * s, size.height / 2 - p.dy * s);
    final r = numbered ? size.shortestSide / 26 : size.shortestSide / 70;
    for (final (i, p) in marks.indexed) {
      final c = at(p);
      canvas.drawCircle(c, r + r / 4, Paint()..color = onMark);
      canvas.drawCircle(c, r, Paint()..color = mark);
      if (numbered) {
        final tp = TextPainter(
          text: TextSpan(
            text: '${i + 1}',
            style: (textStyle ?? const TextStyle()).copyWith(
              color: onMark,
              fontSize: r * 1.2,
              height: 1,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
      }
    }
    if (centre case final m?) {
      final c = at(m);
      final len = size.shortestSide / 18;
      for (final (paint, w) in [(onCross, 7.0), (cross, 4.0)]) {
        final p = Paint()
          ..color = paint
          ..strokeWidth = w
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(c - Offset(len, 0), c + Offset(len, 0), p);
        canvas.drawLine(c - Offset(0, len), c + Offset(0, len), p);
      }
    }
  }

  void _face(Canvas canvas) {
    final o = Offset.zero;
    Paint fill(Color c) => Paint()..color = c;
    Paint stroke(Color c, double w) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = w;
    Paint radial(
      List<Color> colors,
      List<double> stops,
      double r, {
      Offset c = Offset.zero,
    }) => Paint()
      ..shader = RadialGradient(
        colors: colors,
        stops: stops,
      ).createShader(Rect.fromCircle(center: c, radius: r));

    switch (kind) {
      case TargetFaceKind.jamby:
        canvas.drawLine(
          const Offset(0, 1000),
          const Offset(0, targetFaceView),
          stroke(_TargetColors.string, 16),
        );
        canvas.drawCircle(
          o,
          1000,
          radial(
            const [
              _TargetColors.goldLight,
              _TargetColors.gold,
              _TargetColors.goldDeep,
              _TargetColors.goldEdge,
            ],
            const [0, 0.35, 0.75, 1],
            1300,
            c: const Offset(-250, 350),
          ),
        );
        canvas.drawCircle(o, 1000, stroke(_TargetColors.goldEdge, 24));
      case TargetFaceKind.qalqanKazakh:
        canvas.drawCircle(o, 1000, fill(_TargetColors.qalqanRed));
        canvas.drawCircle(
          o,
          580,
          radial(
            const [
              _TargetColors.ringYellow,
              _TargetColors.ringYellow,
              _TargetColors.ringOrange,
            ],
            const [0, 0.7, 1],
            580,
          ),
        );
        canvas.drawCircle(
          o,
          390,
          radial(
            const [
              _TargetColors.domeLight,
              _TargetColors.domeMid,
              _TargetColors.domeEdge,
            ],
            const [0, 0.62, 1],
            390,
          ),
        );
      case TargetFaceKind.qalqanTurkish:
        canvas.drawCircle(o, 1000, fill(_TargetColors.shield));
        canvas.drawCircle(o, 1000, stroke(_TargetColors.shieldEdge, 40));
        canvas.drawCircle(o, 700, stroke(_TargetColors.shieldEdge, 12));
        canvas.drawCircle(o, 300, fill(_TargetColors.shieldCentre));
      case TargetFaceKind.puta:
        // 77 × 110 cm; the lower circle is the centre.
        final body = RRect.fromRectAndCorners(
          const Rect.fromLTRB(-700, -750, 700, 1250),
          topLeft: const Radius.circular(700),
          topRight: const Radius.circular(700),
          bottomLeft: const Radius.circular(120),
          bottomRight: const Radius.circular(120),
        );
        canvas.drawRRect(body, fill(_TargetColors.felt));
        canvas.drawRRect(body, stroke(_TargetColors.feltEdge, 24));
        canvas.drawCircle(o, 200, fill(_TargetColors.navel));
      case TargetFaceKind.ortaAsia:
        const rings = [
          _TargetColors.ortaRed,
          _TargetColors.ortaBlue,
          _TargetColors.ortaYellow,
          _TargetColors.ortaYellow,
          _TargetColors.ortaRed,
        ];
        for (final (i, c) in rings.indexed) {
          final r = 1000.0 - i * 200;
          canvas.drawCircle(o, r, fill(c));
          canvas.drawCircle(o, r, stroke(_TargetColors.line, 12));
        }
      case TargetFaceKind.plain:
        canvas.drawCircle(o, 1000, fill(_TargetColors.plainFace));
        for (var r = 1000.0; r > 0; r -= 250) {
          canvas.drawCircle(o, r, stroke(_TargetColors.plainRing, 10));
        }
        final p = stroke(_TargetColors.plainRing, 8);
        canvas.drawLine(const Offset(-1000, 0), const Offset(1000, 0), p);
        canvas.drawLine(const Offset(0, -1000), const Offset(0, 1000), p);
    }
  }

  @override
  bool shouldRepaint(_TargetPainter old) =>
      old.kind != kind ||
      old.marks != marks ||
      old.numbered != numbered ||
      old.centre != centre ||
      old.mark != mark;
}
