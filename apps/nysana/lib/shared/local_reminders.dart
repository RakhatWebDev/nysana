// Reminders the phone shows by itself (local notifications): no push
// server, no Google or Apple service. Used by club training reminders;
// other features take their own id range.

import 'dart:async';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

/// One notification to show at [fireAt] (local time).
final class ReminderNotice {
  const ReminderNotice({
    required this.id,
    required this.fireAt,
    required this.title,
    required this.body,
    this.payload,
  });

  final int id;
  final DateTime fireAt;
  final String title;
  final String body;

  /// An app path to open on a tap, e.g. `/training/club/<id>`.
  final String? payload;
}

/// Sets and removes notifications on the phone.
abstract interface class ReminderScheduler {
  /// Removes every pending notification with an id from [first] to [last]
  /// and sets [notices] (ids from the same range) in [channel] instead.
  Future<void> replace({
    required int first,
    required int last,
    required List<ReminderNotice> notices,
    required ({String id, String name}) channel,
  });

  /// Asks for permission to show notifications (Android 13+, iOS); `true` if
  /// they may be shown.
  Future<bool> requestPermission();

  /// Payloads of notifications the person tapped while the app runs, and
  /// the one that launched it.
  Stream<String> get taps;
  Future<String?> launchPayload();
}

/// No notifications: the web and builds or tests without them.
final class NoReminders implements ReminderScheduler {
  const NoReminders();

  @override
  Future<void> replace({
    required int first,
    required int last,
    required List<ReminderNotice> notices,
    required ({String id, String name}) channel,
  }) async {}

  @override
  Future<bool> requestPermission() async => false;

  @override
  Stream<String> get taps => const Stream.empty();

  @override
  Future<String?> launchPayload() async => null;
}

/// The phone's own notifications (flutter_local_notifications), Android and
/// iOS.
///
/// Times are handed to the plugin in UTC: the instant is right whatever the
/// phone's zone, and the plan is made again every time the app opens.
/// Reminders are inexact (Android may shift them by a few minutes), which
/// needs no exact-alarm permission.
final class LocalReminderScheduler implements ReminderScheduler {
  LocalReminderScheduler([FlutterLocalNotificationsPlugin? plugin])
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  final _taps = StreamController<String>.broadcast();
  Future<void>? _ready;

  Future<void> _init() => _ready ??= _plugin
      .initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          // Permission is asked by [requestPermission], not at start.
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
        onDidReceiveNotificationResponse: (r) {
          if (r.payload case final p? when p.isNotEmpty) _taps.add(p);
        },
      )
      .then((_) {});

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  IOSFlutterLocalNotificationsPlugin? get _ios => _plugin
      .resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();

  @override
  Future<void> replace({
    required int first,
    required int last,
    required List<ReminderNotice> notices,
    required ({String id, String name}) channel,
  }) async {
    await _init();
    for (final p in await _plugin.pendingNotificationRequests()) {
      if (p.id >= first && p.id <= last) await _plugin.cancel(id: p.id);
    }
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        channel.id,
        channel.name,
        importance: Importance.high,
        priority: Priority.high,
      ),
      iOS: const DarwinNotificationDetails(),
    );
    for (final n in notices) {
      assert(n.id >= first && n.id <= last, 'id outside the range');
      await _plugin.zonedSchedule(
        id: n.id,
        scheduledDate: tz.TZDateTime.from(n.fireAt.toUtc(), tz.UTC),
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: n.title,
        body: n.body,
        payload: n.payload,
      );
    }
  }

  @override
  Future<bool> requestPermission() async {
    await _init();
    if (_ios case final ios?) {
      return await ios.requestPermissions(alert: true, sound: true) ?? false;
    }
    return await _android?.requestNotificationsPermission() ?? true;
  }

  @override
  Stream<String> get taps {
    unawaited(_init());
    return _taps.stream;
  }

  @override
  Future<String?> launchPayload() async {
    await _init();
    final d = await _plugin.getNotificationAppLaunchDetails();
    if (d == null || !d.didNotificationLaunchApp) return null;
    return d.notificationResponse?.payload;
  }
}

/// The phone's notifications; [NoReminders] unless `main()` overrides it.
final reminderSchedulerProvider = Provider<ReminderScheduler>(
  (ref) => const NoReminders(),
  name: 'reminderSchedulerProvider',
);

/// Set once the person was asked for the notification permission (club
/// reminders and the weekly summary share it).
const remindersAskedKey = 'nysana.reminders.asked';

/// Asks for the notification permission the first time anything is about
/// to be set, never again.
Future<void> askRemindersOnce(
  SharedPreferences prefs,
  ReminderScheduler reminders,
) async {
  if (prefs.getBool(remindersAskedKey) ?? false) return;
  await prefs.setBool(remindersAskedKey, true);
  await reminders.requestPermission();
}
