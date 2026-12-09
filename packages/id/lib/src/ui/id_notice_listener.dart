import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/generated/nysana_id_localizations.dart';
import '../id_error.dart';
import '../id_error_messages.dart';
import '../providers.dart';
import '../session.dart';

/// Shows [GuestSession.reason] once per new value, as a SnackBar: the
/// session ended elsewhere, or a sign-in that no call started failed (the
/// Google-rendered button on the web, the return from Google's page).
///
/// Put it where a [ScaffoldMessenger] is above it, around the app's routes:
///
/// ```dart
/// MaterialApp.router(
///   builder: (context, child) => IdNoticeListener(child: child!),
/// );
/// ```
class IdNoticeListener extends ConsumerWidget {
  const IdNoticeListener({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(sessionProvider, (previous, next) {
      if (next case AsyncData(
        value: GuestSession(:final reason?),
      ) when reason != IdError.cancelled && next != previous) {
        final messenger = ScaffoldMessenger.maybeOf(context);
        if (messenger == null) return;
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(NysanaIdLocalizations.of(context).message(reason)),
            ),
          );
      }
    });
    return child;
  }
}
