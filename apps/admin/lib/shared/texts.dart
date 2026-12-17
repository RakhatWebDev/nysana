// Translated texts for values of the operator API.

import 'package:intl/intl.dart';

import '../data/console_types.dart';
import '../data/operator_repository.dart';
import '../data/operator_types.dart';
import '../data/participant_list_types.dart';
import '../data/setup_types.dart';
import '../features/lists/sheet_files.dart';
import '../features/lists/sheet_parser.dart';
import '../l10n/generated/admin_localizations.dart';

extension AdminTexts on AdminLocalizations {
  String opError(OpError error) => switch (error) {
    OpError.network => opErrorNetwork,
    OpError.notAuthorized => opErrorNotAuthorized,
    OpError.unknownPerson => opErrorUnknownPerson,
    OpError.unknownRequest => opErrorUnknownRequest,
    OpError.requestNotPending => opErrorRequestNotPending,
    OpError.profileConflict => opErrorProfileConflict,
    OpError.mergeInvalid => opErrorMergeInvalid,
    OpError.mergeSourceMerged => opErrorMergeSourceMerged,
    OpError.mergeTargetMerged => opErrorMergeTargetMerged,
    OpError.mergeAnonymized => opErrorMergeAnonymized,
    OpError.notMerged => opErrorNotMerged,
    OpError.listExists => opErrorListExists,
    OpError.listInvalid => opErrorListInvalid,
    OpError.rowsInvalid => opErrorRowsInvalid,
    OpError.rowInvalid => opErrorRowInvalid,
    OpError.rowNamesInvalid => opErrorRowNamesInvalid,
    OpError.rowPersonInvalid => opErrorRowPersonInvalid,
    OpError.rowDuplicate => opErrorRowDuplicate,
    OpError.unknownList => opErrorUnknownList,
    OpError.profileOwned => opErrorProfileOwned,
    OpError.hideInvalid => opErrorHideInvalid,
    OpError.anonymizeInvalid => opErrorAnonymizeInvalid,
    OpError.anonymizeConfirm => opErrorAnonymizeConfirm,
    OpError.anonymizeStaff => opErrorAnonymizeStaff,
    OpError.unknownTournament => opErrorUnknownTournament,
    OpError.slugTaken => opErrorSlugTaken,
    OpError.badSlug => opErrorBadSlug,
    OpError.badDates => opErrorBadDates,
    OpError.badProgram => opErrorBadProgram,
    OpError.programExists => opErrorProgramExists,
    OpError.hasEntries => opErrorHasEntries,
    OpError.entryExists => opErrorEntryExists,
    OpError.alreadyStarted => opErrorAlreadyStarted,
    OpError.badTargets => opErrorBadTargets,
    OpError.badRole => opErrorBadRole,
    OpError.judgeScopeRequired => opErrorJudgeScopeRequired,
    OpError.notFound => opErrorNotFound,
    OpError.prizePoolEmpty => opErrorPrizePoolEmpty,
    OpError.invalidPrize => opErrorInvalidPrize,
    OpError.unknown => opErrorUnknown,
  };

  String status(RequestStatus status) => switch (status) {
    RequestStatus.pending => statusPending,
    RequestStatus.approved => statusApproved,
    RequestStatus.rejected => statusRejected,
  };

  String kind(RequestKind kind) => switch (kind) {
    RequestKind.claimProfile => requestKindClaim,
    RequestKind.merge => requestKindMerge,
    RequestKind.numberDispute => requestKindNumberDispute,
  };

  String relation(ManagerRelation relation) => switch (relation) {
    ManagerRelation.creator => relationCreator,
    ManagerRelation.parent => relationParent,
    ManagerRelation.coach => relationCoach,
    ManagerRelation.organizer => relationOrganizer,
  };

  String setupCategory(SetupCategory category) {
    final sex = category.isWomen ? setupCategoryWomen : setupCategoryMen;
    final league = category.league;
    if (league == null) return sex;
    return '$sex — ${setupLeague(league)}';
  }

  /// A league key: «Высшая лига», «Лига A» ….
  String setupLeague(String league) => league == 'top'
      ? setupLeagueTop
      : setupLeagueLetter(league.toUpperCase());

  /// A staff role key (`setupRoles`); an unknown key as is.
  String setupRole(String role) => switch (role) {
    'director' => setupRoleDirector,
    'head_judge' => setupRoleHeadJudge,
    'judge' => setupRoleJudge,
    'secretary' => setupRoleSecretary,
    'technical_delegate' => setupRoleTechnicalDelegate,
    'chief_secretary' => consoleRoleChiefSecretary,
    _ => role,
  };

  /// A tournament status; an unknown one as is.
  String setupStatus(String status) => switch (status) {
    'draft' => setupStatusDraft,
    'entries_open' => setupStatusEntriesOpen,
    'running' => setupStatusRunning,
    'closed' => setupStatusClosed,
    'archived' => setupStatusArchived,
    _ => status,
  };

  String consoleStepTitle(ConsoleStep step) => switch (step) {
    ConsoleStep.rules => consoleStepRules,
    ConsoleStep.start => consoleStepStart,
    ConsoleStep.close => consoleStepClose,
    ConsoleStep.validate => consoleStepValidate,
    ConsoleStep.certify => consoleStepCertify,
    ConsoleStep.publish => consoleStepPublish,
    ConsoleStep.done => consolePublished,
  };

  String consoleStepHint(ConsoleStep step) => switch (step) {
    ConsoleStep.rules => consoleHintRules,
    ConsoleStep.start => consoleHintStart,
    ConsoleStep.close => consoleHintClose,
    ConsoleStep.validate => consoleHintValidate,
    ConsoleStep.certify => consoleHintCertify,
    ConsoleStep.publish => consoleHintPublish,
    ConsoleStep.done => consoleHintDone,
  };

  String consoleAction(ConsoleStep step) => switch (step) {
    ConsoleStep.rules => consoleActionRules,
    ConsoleStep.start => consoleActionStart,
    ConsoleStep.close => consoleActionClose,
    ConsoleStep.validate => consoleActionValidate,
    ConsoleStep.certify => consoleActionCertify,
    ConsoleStep.publish => consoleActionPublish,
    ConsoleStep.done => consolePublished,
  };

  String consoleConfirm(ConsoleStep step) => switch (step) {
    ConsoleStep.start => consoleConfirmStart,
    ConsoleStep.close => consoleConfirmClose,
    ConsoleStep.certify => consoleConfirmCertify,
    ConsoleStep.publish => consoleConfirmPublish,
    _ => consoleConfirmPlain,
  };

  String consoleDone(ConsoleStep step) => consoleSent(consoleStepTitle(step));

  /// Who may press [step]: the role that holds its permission.
  String consoleNotYours(ConsoleStep step) => consoleOnlyRole(switch (step) {
    ConsoleStep.rules => setupRoleTechnicalDelegate,
    ConsoleStep.publish => setupRoleDirector,
    _ => setupRoleHeadJudge,
  });

  String consoleBlock(ConsoleBlock block) => switch (block) {
    ConsoleBlock.rulesNotChecked => consoleBlockRulesNotChecked,
    ConsoleBlock.rulesInvalid => consoleBlockRulesInvalid,
    ConsoleBlock.noEntries => consoleBlockNoEntries,
    ConsoleBlock.unplaced => consoleBlockUnplaced,
    ConsoleBlock.protestWindow => consoleReasonProtestWindow,
  };

  /// A rejection reason of the journal, in words where we know it.
  String consoleReason(String reason) => switch (reason) {
    'not_authorized' => consoleReasonNotAuthorized,
    'rules_not_approved' => consoleReasonRulesNotApproved,
    'previous_stage_not_certified' => consoleReasonPreviousStage,
    'snapshot_invalid' => consoleReasonSnapshot,
    'stage_already_started' => consoleReasonAlreadyStarted,
    'stage_not_open' => consoleReasonNotOpen,
    'protest_window_open' => consoleReasonProtestWindow,
    'stale' || 'stale_projection' => consoleReasonStale,
    _ => consoleReasonOther(reason),
  };

  /// A worker flag: `tie_unresolved:…` in words, others as they are.
  String consoleFlag(String flag) => flag.startsWith('tie_unresolved')
      ? consoleFlagTie
      : consoleFlagOther(flag);

  String email(String? email) =>
      email == null || email.isEmpty ? requestFromUnknown : email;

  /// `09.12.2026 14:05` in local time.
  String dateTime(DateTime value) =>
      DateFormat('dd.MM.yyyy HH:mm', localeName).format(value.toLocal());

  /// `09.12.2026`.
  String date(DateTime value) =>
      DateFormat('dd.MM.yyyy', localeName).format(value.toLocal());

  String sheetFileError(SheetFileError error) => switch (error) {
    SheetFileError.unsupported => sheetFileUnsupported,
    SheetFileError.unreadable => sheetFileUnreadable,
    SheetFileError.noHeader => sheetFileNoHeader,
  };

  String rowIssue(RowIssue issue) => switch (issue) {
    RowIssue.missingName => issueMissingName,
    RowIssue.missingBirth => issueMissingBirth,
    RowIssue.badBirth => issueBadBirth,
    RowIssue.badSex => issueBadSex,
    RowIssue.badConsent => issueBadConsent,
    RowIssue.duplicateInFile => issueDuplicateInFile,
  };

  /// `m` | `f` → «м» | «ж».
  String sexShort(String sex) => sex == 'f' ? sexFemale : sexMale;

  String listConsent(ListConsent consent) => switch (consent) {
    ListConsent.granted => listConsentGranted,
    ListConsent.refused => listConsentRefused,
    ListConsent.unknown => listConsentUnknown,
  };
}

extension BracketTexts on AdminLocalizations {
  /// The qualification step a bracket step looks like.
  ConsoleStep _like(BracketStep s) => switch (s) {
    BracketStep.start => ConsoleStep.start,
    BracketStep.close => ConsoleStep.close,
    BracketStep.validate => ConsoleStep.validate,
    BracketStep.certify => ConsoleStep.certify,
    BracketStep.publish => ConsoleStep.publish,
    BracketStep.done => ConsoleStep.done,
  };

  String bracketStepTitle(BracketStep s) =>
      s == BracketStep.start ? bracketStepStart : consoleStepTitle(_like(s));

  String bracketStepHint(BracketStep s) => switch (s) {
    BracketStep.start => bracketHintStart,
    BracketStep.close => bracketHintClose,
    _ => consoleStepHint(_like(s)),
  };

  String bracketAction(BracketStep s) =>
      s == BracketStep.start ? bracketStepStart : consoleAction(_like(s));

  String bracketConfirm(BracketStep s, int size) => s == BracketStep.start
      ? bracketConfirmStart(size)
      : consoleConfirm(_like(s));

  String bracketDone(BracketStep s) => consoleSent(bracketStepTitle(s));

  String bracketNotYours(BracketStep s) => consoleNotYours(_like(s));

  String bracketBlock(BracketBlock b, ConsoleBracket bracket) => switch (b) {
    BracketBlock.qualificationNotCertified => bracketBlockQualification,
    BracketBlock.noSeeds => bracketBlockSeeds,
    BracketBlock.matchesOpen => bracketBlockOpen(bracket.open),
    BracketBlock.protestWindow => consoleProtestWindow(
      dateTime(bracket.protestDeadline!),
    ),
  };

  /// «Финал», «1/2», «1/4», … or «За 3 место».
  String bracketRound(BracketMatchView m, int rounds) {
    if (m.kind == 'third') return bracketThird;
    final fromEnd = rounds - m.round;
    return fromEnd == 0 ? bracketFinal : bracketRoundOf(1 << fromEnd);
  }

  String bracketStatus(BracketMatchView m) => switch (m.status) {
    'in_progress' => bracketStatusInProgress,
    'decided' => switch (m.method) {
      'shootoff' || 'measured' => '$bracketStatusDecided · $bracketByShootoff',
      'judged' => '$bracketStatusDecided · $bracketByJudged',
      _ => bracketStatusDecided,
    },
    'void' => bracketStatusVoid,
    _ => bracketStatusPending,
  };
}

extension QueueTexts on AdminLocalizations {
  /// «подход 3», «раунд 2», «перестрелка 1».
  String queueWhat(QueueSubject s) => switch (s.kind) {
    'round' => queueRound(s.number ?? 0),
    'shootoff' => queueShootoff(s.number ?? 0),
    _ => queueEnd(s.number ?? 0),
  };

  String queueReason(String? reason) => switch (reason) {
    'outside_assignment' => queueReasonOutsideAssignment,
    'authority_required' => queueReasonAuthority,
    'device_revoked' || 'lease_revoked' => queueReasonDevice,
    null => '',
    final r => r,
  };
}

extension LeagueTexts on AdminLocalizations {
  ConsoleStep _likeQ(LeagueStep s) => switch (s) {
    LeagueStep.start => ConsoleStep.start,
    LeagueStep.close => ConsoleStep.close,
    LeagueStep.validate => ConsoleStep.validate,
    LeagueStep.certify => ConsoleStep.certify,
    LeagueStep.publish => ConsoleStep.publish,
    LeagueStep.done => ConsoleStep.done,
  };

  String leagueStepTitle(LeagueStep s) =>
      s == LeagueStep.start ? leagueStepStart : consoleStepTitle(_likeQ(s));

  String leagueStepHint(LeagueStep s) => switch (s) {
    LeagueStep.start => leagueHintStart,
    LeagueStep.close => leagueHintClose,
    _ => consoleStepHint(_likeQ(s)),
  };

  String leagueAction(LeagueStep s) =>
      s == LeagueStep.start ? leagueStepStart : consoleAction(_likeQ(s));

  String leagueConfirm(LeagueStep s, int archers) => s == LeagueStep.start
      ? leagueConfirmStart(archers, archers * (archers - 1) ~/ 2)
      : consoleConfirm(_likeQ(s));

  String leagueDone(LeagueStep s) => consoleSent(leagueStepTitle(s));

  String leagueNotYours(LeagueStep s) => consoleNotYours(_likeQ(s));

  String leagueBlock(LeagueBlock b, ConsoleLeague league) => switch (b) {
    LeagueBlock.rulesNotApproved => leagueBlockRules,
    LeagueBlock.tooFew => leagueBlockFew,
    LeagueBlock.matchesOpen => bracketBlockOpen(league.open),
    LeagueBlock.protestWindow => consoleProtestWindow(
      dateTime(league.protestDeadline!),
    ),
  };

  String leagueStatus(LeagueMatchView m) {
    final base = switch (m.status) {
      'in_progress' => bracketStatusInProgress,
      'decided' when m.winnerEntry == null => leagueStatusDraw,
      'decided' => bracketStatusDecided,
      'void' => bracketStatusVoid,
      _ => bracketStatusPending,
    };
    return m.needsCompletion ? '$base · $leagueStatusUnconfirmed' : base;
  }
}
