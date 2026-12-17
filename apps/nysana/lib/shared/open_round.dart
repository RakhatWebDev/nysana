import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_club/nysana_club.dart';

import '../l10n/generated/nysana_app_localizations.dart';

/// A build without server settings: every call is «no connection».
final class UnconfiguredOpenRoundRepository implements OpenRoundRepository {
  const UnconfiguredOpenRoundRepository();

  @override
  Future<OpenRoundWeek> week([DateTime? week]) async => throw ClubError.network;

  @override
  Future<OpenRoundSeason> season([String? seasonId]) async =>
      throw ClubError.network;

  @override
  Future<RegionCup> regionCup([DateTime? month]) async =>
      throw ClubError.network;

  @override
  Future<void> setRegion(String clubId, String? region) async =>
      throw ClubError.network;
}

/// The weekly open round and the regions cup
/// (`20261231000100_open_round.sql`): on the server only.
final openRoundRepositoryProvider = Provider<OpenRoundRepository>(
  (ref) => const UnconfiguredOpenRoundRepository(),
  name: 'openRoundRepositoryProvider',
);

/// The week table of the week holding [week] (`null` — this week).
final openRoundWeekProvider = FutureProvider.autoDispose
    .family<OpenRoundWeek, DateTime?>(
      (ref, week) => ref.watch(openRoundRepositoryProvider).week(week),
      name: 'openRoundWeekProvider',
    );

/// The season table (`null` — the running season).
final openRoundSeasonProvider = FutureProvider.autoDispose
    .family<OpenRoundSeason, String?>(
      (ref, id) => ref.watch(openRoundRepositoryProvider).season(id),
      name: 'openRoundSeasonProvider',
    );

/// The regions cup of the month holding [month] (`null` — this month).
final regionCupProvider = FutureProvider.autoDispose
    .family<RegionCup, DateTime?>(
      (ref, month) => ref.watch(openRoundRepositoryProvider).regionCup(month),
      name: 'regionCupProvider',
    );

/// Why the first attempt of the week did not count.
String openRoundReasonText(NysanaAppLocalizations l10n, OpenRoundReason r) =>
    switch (r) {
      OpenRoundReason.notFinished => l10n.openRoundReasonNotFinished,
      OpenRoundReason.notFull => l10n.openRoundReasonNotFull,
      OpenRoundReason.fewWitnesses => l10n.openRoundReasonFewWitnesses,
      OpenRoundReason.excluded => l10n.openRoundReasonExcluded,
      OpenRoundReason.noSex => l10n.openRoundReasonNoSex,
      OpenRoundReason.unknown => '',
    };

/// The line about my week: counted with place, or not counted and why.
String? openRoundMineText(NysanaAppLocalizations l10n, OpenRoundMine? m) {
  if (m == null) return null;
  if (m.counted && m.place != null && m.of != null) {
    return l10n.openRoundMine(m.hits, m.place!, m.of!);
  }
  return l10n.openRoundMineNotCounted(m.hits);
}

/// Whole days left until [endsAt]; 0 on the last day.
int openRoundDaysLeft(DateTime endsAt, DateTime now) {
  final left = endsAt.difference(now);
  if (left.isNegative) return 0;
  return left.inDays;
}
