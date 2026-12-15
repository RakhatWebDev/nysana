import 'package:flutter/material.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import '../../shared/judge_work.dart';

/// The programme's state for the judge: the bracket's once it is built,
/// else the qualification's.
Widget stageChip(NysanaAppLocalizations l10n, JudgeProgram p) =>
    switch (_phaseOf(p)) {
      JudgePhase.scoring => StatusChip(
        label: l10n.judgeStageStarted,
        kind: StatusKind.success,
      ),
      JudgePhase.waiting => StatusChip(label: l10n.judgeStageWaiting),
      JudgePhase.closed => StatusChip(
        label: l10n.judgeStageClosed,
        kind: StatusKind.info,
      ),
    };

String endStatusText(NysanaAppLocalizations l10n, ScreenStatus s) =>
    switch (s) {
      ScreenStatus.notSent => l10n.judgeEndNotSent,
      ScreenStatus.unofficial => l10n.judgeEndSent,
      ScreenStatus.serverConfirmed => l10n.judgeEndConfirmed,
      ScreenStatus.published => l10n.judgeEndPublished,
      ScreenStatus.quarantined => l10n.judgeEndQuarantined,
      ScreenStatus.rejected => l10n.judgeEndRejected,
      ScreenStatus.conflict => l10n.judgeEndConflict,
      ScreenStatus.needsHeadJudge => l10n.judgeEndHeadJudge,
      ScreenStatus.diverged => l10n.judgeEndDiverged,
    };

StatusKind endStatusKind(ScreenStatus s) => switch (s) {
  ScreenStatus.notSent => StatusKind.warning,
  ScreenStatus.unofficial => StatusKind.neutral,
  ScreenStatus.serverConfirmed || ScreenStatus.published => StatusKind.success,
  ScreenStatus.quarantined ||
  ScreenStatus.needsHeadJudge ||
  ScreenStatus.diverged => StatusKind.info,
  ScreenStatus.rejected || ScreenStatus.conflict => StatusKind.error,
};

/// Why work could not start or input is closed.
String judgeErrorText(NysanaAppLocalizations l10n, String code) =>
    switch (code) {
      'offline' => l10n.judgeErrOffline,
      'not_enabled_in_v1' => l10n.judgeErrWeb,
      'scope_not_assigned' || 'not_authorized' => l10n.judgeErrNotAssigned,
      'tournament_ended' => l10n.judgeErrEnded,
      'core_version_too_old' => l10n.judgeErrUpdate,
      'device_revoked' => l10n.judgeErrDeviceRevoked,
      'lease_revoked' => l10n.judgeErrLeaseRevoked,
      'signed_out' => l10n.judgeErrSignedOut,
      _ => l10n.judgeErrOther(code),
    };

JudgePhase _phaseOf(JudgeProgram p) {
  final b = p.bracket;
  return b != null && b.phase != JudgePhase.waiting ? b.phase : p.phase;
}

/// «Финал», «1/2», «1/4», … or «За 3 место».
String judgeRoundName(
  NysanaAppLocalizations l10n,
  JudgeBracket b,
  JudgeBracketMatch m,
) {
  if (b.isLeague) {
    return m.target == null
        ? l10n.judgeTour(m.round)
        : '${l10n.judgeTour(m.round)} · ${l10n.judgeTarget(m.target!)}';
  }
  if (m.kind == 'third') return l10n.judgeRoundThird;
  final fromEnd = b.bracketRounds - m.round;
  return fromEnd <= 0 ? l10n.judgeRoundFinal : l10n.judgeRoundOf(1 << fromEnd);
}

String judgeMatchStatus(NysanaAppLocalizations l10n, String status) =>
    switch (status) {
      'in_progress' => l10n.judgeMatchInProgress,
      'decided' => l10n.judgeMatchDecided,
      _ => l10n.judgeMatchPending,
    };
