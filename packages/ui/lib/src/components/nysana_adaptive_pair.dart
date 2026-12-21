import 'package:flutter/material.dart';

import '../tokens.dart';

/// Equal-width related controls or facts. On narrow screens or with larger
/// text, stack them without changing order or the supplied callbacks.
class NysanaAdaptivePair extends StatelessWidget {
  const NysanaAdaptivePair({
    super.key,
    required this.first,
    required this.second,
    this.minWidth = 360,
    this.gap = NysanaSpacing.md,
  });

  final Widget first;
  final Widget second;
  final double minWidth;
  final double gap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final stack =
          constraints.maxWidth < minWidth ||
          MediaQuery.textScalerOf(context).scale(14) > 19;
      if (stack || !constraints.hasBoundedWidth) {
        return Column(
          crossAxisAlignment: constraints.hasBoundedWidth
              ? CrossAxisAlignment.stretch
              : CrossAxisAlignment.start,
          children: [
            first,
            SizedBox(height: gap),
            second,
          ],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: first),
          SizedBox(width: gap),
          Expanded(child: second),
        ],
      );
    },
  );
}
