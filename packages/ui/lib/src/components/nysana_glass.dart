import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../tokens.dart';

/// A pane of frosted glass (the Liquid Glass look of iOS 26) behind
/// [child]: the content under it is blurred and its colours lifted, a
/// tinted fill keeps the text on top readable, and a light rim and a soft
/// highlight give the pane its edge.
///
/// Glass is for the layer that floats above content (the bottom bar, bars
/// and buttons over a scrolling page), never for cards with numbers: the
/// content layer stays solid, as Apple's guidelines and the app's «calm
/// scoreboard on the line» principle both ask.
///
/// Falls back to a solid surface with a hairline border when the theme's
/// [NysanaGlassStyle.enabled] is off or the system asks for more contrast
/// (`MediaQuery.highContrastOf`, iOS «Increase Contrast»).
///
/// Only the glass is clipped to [borderRadius]; [child] is not, so a part
/// of it may stand out over the edge.
class NysanaGlass extends StatelessWidget {
  const NysanaGlass({
    super.key,
    required this.child,
    this.borderRadius = BorderRadius.zero,
  });

  final Widget child;
  final BorderRadius borderRadius;

  /// Whether glass is drawn as glass here, rather than as a solid surface.
  static bool isOn(BuildContext context) {
    final style = Theme.of(context).extension<NysanaGlassStyle>();
    return style != null &&
        style.enabled &&
        !MediaQuery.highContrastOf(context);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).extension<NysanaGlassStyle>();
    final Widget pane;
    if (style == null || !isOn(context)) {
      pane = DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: borderRadius,
          border: Border.all(
            color: scheme.outlineVariant,
            width: NysanaSizes.borderWidth,
          ),
        ),
      );
    } else {
      pane = ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ui.ImageFilter.compose(
            outer: ui.ImageFilter.blur(sigmaX: style.blur, sigmaY: style.blur),
            inner: ColorFilter.matrix(_saturation(style.saturation)),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(color: style.fill),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: borderRadius,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.center,
                  colors: [style.highlight, style.highlight.withAlpha(0)],
                ),
                border: Border.all(
                  color: style.rim,
                  width: NysanaSizes.borderWidth,
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(child: ExcludeSemantics(child: pane)),
        child,
      ],
    );
  }
}

/// A colour matrix that scales saturation by [s] (1 keeps colours as they
/// are), with Rec. 709 luminance weights.
List<double> _saturation(double s) {
  const r = 0.2126, g = 0.7152, b = 0.0722;
  final i = 1 - s;
  return [
    r * i + s, g * i, b * i, 0, 0, //
    r * i, g * i + s, b * i, 0, 0, //
    r * i, g * i, b * i + s, 0, 0, //
    0, 0, 0, 1, 0,
  ];
}
