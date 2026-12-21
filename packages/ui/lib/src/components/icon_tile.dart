import 'package:flutter/material.dart';

import '../tokens.dart';

/// An icon on a tinted rounded square (design pack): leads action cards,
/// list rows and empty states. Decorative: the text beside it says what
/// it is, so it is hidden from screen readers.
class NysanaIconTile extends StatelessWidget {
  const NysanaIconTile(
    this.icon, {
    super.key,
    this.size = NysanaSizes.iconTile,
  });

  final IconData icon;

  /// Side of the square; the icon is half of it.
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: scheme.primaryContainer,
          borderRadius: BorderRadius.circular(
            size >= NysanaSizes.iconTileLarge ? NysanaRadii.xl : NysanaRadii.md,
          ),
        ),
        child: Icon(icon, size: size / 2, color: scheme.primary),
      ),
    );
  }
}
