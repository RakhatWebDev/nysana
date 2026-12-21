import 'package:flutter/material.dart';

import '../tokens.dart';

/// The dark blue/graphite presentation surface from the v1.7 redesign.
/// All data, labels and actions are supplied by the caller. No demo scores.
class NysanaHeroCard extends StatelessWidget {
  const NysanaHeroCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(NysanaSpacing.xl),
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme.apply(
      bodyColor: NysanaBrand.heroInk,
      displayColor: NysanaBrand.heroInk,
    );
    final content = Padding(
      padding: padding,
      child: DefaultTextStyle(
        style: text.bodyMedium!,
        child: IconTheme(
          data: const IconThemeData(color: NysanaBrand.heroInk),
          child: child,
        ),
      ),
    );
    return Material(
      color: NysanaBrand.heroEnd,
      borderRadius: BorderRadius.circular(NysanaRadii.xl),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [NysanaBrand.heroStart, NysanaBrand.heroEnd],
          ),
        ),
        child: onTap == null
            ? content
            : InkWell(onTap: onTap, child: content),
      ),
    );
  }
}
