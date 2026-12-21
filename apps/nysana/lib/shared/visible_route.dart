import 'package:flutter/material.dart';

/// A persistent shell tab may still be mounted when it is offstage.
/// Never refresh a hidden route or poll while the app is backgrounded.
bool visibleForRefresh(BuildContext context) {
  final lifecycle = WidgetsBinding.instance.lifecycleState;
  return (lifecycle == null || lifecycle == AppLifecycleState.resumed) &&
      TickerMode.of(context) &&
      (ModalRoute.of(context)?.isCurrent ?? true);
}
