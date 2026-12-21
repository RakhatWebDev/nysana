import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_competitions/nysana_competitions.dart';

import '../../shared/visible_route.dart';

/// How often a live tournament's page reads its results again. Results of
/// the day arrive by stage, so half a minute is plenty.
const liveRefreshPeriod = Duration(seconds: 30);

/// Reads the tournament [slug] again every [refreshPeriod] while it is
/// live and the page is shown.
mixin LiveRefresh<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  Timer? _timer;

  String get slug;

  /// How often to read again; [liveRefreshPeriod] unless a page needs it
  /// sooner (the commentator's match card).
  Duration get refreshPeriod => liveRefreshPeriod;

  /// Starts or stops the timer for the tournament's current status; call
  /// from build with the data on screen.
  void keepFresh(TournamentData? data) {
    final live = data?.tournament.isLive ?? false;
    if (live && _timer == null) {
      _timer = Timer.periodic(refreshPeriod, (_) {
        if (mounted && visibleForRefresh(context)) {
          ref.invalidate(tournamentDataProvider(slug));
        }
      });
    } else if (!live && _timer != null) {
      _timer!.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

/// «12 марта 2027» or «28 янв. – 30 янв. 2027».
String formatDates(BuildContext context, DateTime start, DateTime end) {
  final m = MaterialLocalizations.of(context);
  if (start == end) return m.formatMediumDate(start);
  return '${m.formatShortMonthDay(start)} – ${m.formatShortMonthDay(end)} '
      '${end.year}';
}
