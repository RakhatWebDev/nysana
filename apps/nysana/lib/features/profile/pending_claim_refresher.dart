import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_id/nysana_id.dart';

/// While a profile request waits for the platform administrator, reads the
/// profile again every [interval] and whenever the app comes back to the
/// foreground: an approval links the profile on the server, and it should
/// show without a restart (plan task 8).
///
/// Wrap what is shown while the request is pending; nothing is read while
/// the app is in the background.
class PendingClaimRefresher extends ConsumerStatefulWidget {
  const PendingClaimRefresher({
    super.key,
    required this.child,
    this.interval = const Duration(seconds: 30),
  });

  final Widget child;
  final Duration interval;

  @override
  ConsumerState<PendingClaimRefresher> createState() =>
      _PendingClaimRefresherState();
}

class _PendingClaimRefresherState extends ConsumerState<PendingClaimRefresher>
    with WidgetsBindingObserver {
  Timer? _timer;
  var _refreshing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  void _start() {
    _timer?.cancel();
    _timer = Timer.periodic(widget.interval, (_) => _refresh());
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    _refreshing = true;
    try {
      await ref.read(idRepositoryProvider).refresh();
    } finally {
      _refreshing = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        unawaited(_refresh());
        _start();
      case AppLifecycleState.paused || AppLifecycleState.hidden:
        _timer?.cancel();
        _timer = null;
      case _:
        break;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
