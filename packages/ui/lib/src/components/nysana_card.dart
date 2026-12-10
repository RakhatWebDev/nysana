import 'package:flutter/material.dart';

import '../tokens.dart';

/// A flat, outlined card on the low surface. Tappable when [onTap] is set.
class NysanaCard extends StatelessWidget {
  const NysanaCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(NysanaSpacing.lg),
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final content = Padding(padding: padding, child: child);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: onTap == null ? content : InkWell(onTap: onTap, child: content),
    );
  }
}
