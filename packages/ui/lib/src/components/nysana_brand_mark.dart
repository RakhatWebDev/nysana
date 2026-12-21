import 'package:flutter/material.dart';

import '../tokens.dart';

/// Uses the supplied identity artwork, with precisely the same crop as
/// the approved v1.7 HTML. The composite source image stays unchanged.
class NysanaBrandMark extends StatelessWidget {
  const NysanaBrandMark({super.key, this.size = 32});

  final double size;

  @override
  Widget build(BuildContext context) {
    // v1.7: background-size: 391% auto; background-position: 97% 83%.
    final width = size * 3.91;
    final height = width * 910 / 1368;
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(NysanaRadii.sm),
        child: SizedBox.square(
          dimension: size,
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned(
                left: (size - width) * .97,
                top: (size - height) * .83,
                width: width,
                height: height,
                child: Image.asset(
                  'assets/brand/identity.webp',
                  package: 'nysana_ui',
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.medium,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
