import 'package:nysana_club/nysana_club.dart';

import '../../../l10n/generated/nysana_app_localizations.dart';

/// The message for a failed club call.
String clubErrorText(NysanaAppLocalizations l10n, Object error) =>
    switch (error) {
      ClubError.noPerson => l10n.clubNeedId,
      ClubError.notFound => l10n.clubJoinUnknown,
      ClubError.removed => l10n.clubErrorRemoved,
      ClubError.headMustTransfer => l10n.clubErrorTransfer,
      _ => l10n.clubError,
    };

String clubRoleText(NysanaAppLocalizations l10n, ClubRole r) => switch (r) {
  ClubRole.head => l10n.clubRoleHead,
  ClubRole.leader => l10n.clubRoleLeader,
  ClubRole.coach => l10n.clubRoleCoach,
};
