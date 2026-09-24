# SDD ledger — plan: docs/superpowers/plans/2026-09-23-nysana-core.md

Spec: docs/superpowers/specs/2026-09-23-nysanalive-core-design.md (approved, rev 4)
Worktree: C:\Users\rzhus\nysana-wt\core, branch feat/nysana-core, merge base 4c23c32
Tooling: bash unavailable on this machine — PowerShell port of task-brief/review-package at scratchpad\sdd.ps1

## Pre-flight scan

| Pair / task | Produces → consumes | Finding |
|---|---|---|
| T1 → all | lib/nysana_core.dart exports; stableSorted, checkedInt | each task appends its own export lines; no conflict |
| T2 → T4,T5,T15 | canonicalJson, digestOf | consistent |
| T3 → T4,T5 | FieldSpec DSL (ObjectSpec required/optional, UnionSpec) | payload/params specs use only these classes; consistent |
| T4 → T7,T8,T11,T14 | Event fields; subject/value payload shapes; tie.resolved groups incl. shootoff_scores | EventBuilder (T7) emits exactly these shapes (round subject carries entry_id) |
| T4 ↔ T5 | tool/export_schemas.dart, schema_snapshot_test.dart | T5 extends both; T4 golden regenerated in T5 step 7 |
| T5 → T6,T8,T10,T11,T15 | QualificationParams, MatchCumulativeParams, BracketParams, parseDisciplineParams | presets (T6) and scenario (T15) parse via parseDisciplineParams |
| T7 → T8,T10,T11,T14,T15 | orderEvents, SubjectLedger, ValueValidator, StageFlag/FlagCode incl. tieOrderContradictsScore, EventBuilder | consistent |
| T8 → T12,T14,T15 | QualificationSnapshot(dsqEffect default annul_all), QualificationState.seeds, qualificationValueValidator | T12 uses default dsqEffect; T15 passes bracket dsqEffect |
| T9 → T11 | BracketStructure, MatchSlot.thirdPlace, Feed | consistent |
| T10 → T11 | MatchInputs(sidePending), decideMatch, matchValueValidator | T11 computes sidePending from source match status |
| T11 → T12,T15 | EliminationState.bySlot/statuses/structure, BracketMatch.winner/loser | consistent |
| T12 → T13,T15 | FinalPlace | consistent |
| T14 | validateEvent uses T8 validator | consistent |
| T15 ↔ lib (all) | source_rules_test forbids double/.sort(/DateTime.now/Random/dart:io/hashCode in lib code | plan lib code checked: only string literals/comments mention "double"/"sort" — stripped by the test |
| each task self-consistency | tests vs code in same task | T3,T5,T8,T10,T11,T12,T13 expectations hand-traced against the code when writing/amending the plan; no mismatch found |

Scan result: clean, no rulings needed.

## Progress
User directive (mid-run): tasks 7-13 and ALL reviews use the strongest model (opus).
Task 1: complete (commits 4c23c32..c34c736, review clean; dart analyze clean verified by controller)
Task 1: minor (deferred): no VM test that checkedInt(maxSafeInt+1) asserts (brief gap)
Task 1: minor (deferred): checkedInt is assert-only (by design, brief) — no effect in release/JS
Task 1: minor (deferred): lints ^5.0.0 older than current major (brief-mandated)
Task 2: complete (commits c34c736..19c25e4, review clean; ⚠️ repo location = worktree by design, merged at finish)
Task 2: minor (deferred): canonicalJson(1.0) returns "1" on JS but throws on VM (unreachable: double banned in lib)
Task 2: minor (deferred): no 2^53 guard at canonical_json int serialization
Task 2: minor (deferred): no tests for non-String map keys / non-BMP strings
Task 3: complete (commits 19c25e4..3e6ff8e, review clean)
Task 3: minor (deferred): ObjectSpec/UnionSpec reject maps whose runtime key type isn't String (jsonDecode maps pass)
Task 3: minor (deferred): StringSpec length counts UTF-16 units vs JSON Schema code points
Task 3: minor (deferred): NullableSpec(NullableSpec) oneOf / union variant redeclaring discriminator disagree with Dart check
Task 3: minor (deferred): RegExp recompiled per check; thin test coverage (StringSpec lengths, BoolSpec, minItems, non-map input)
Task 4: complete (commits 3e6ff8e..a868e64, review clean; ⚠️ double-entry/match.sets not-in-v1 lands in Task 5 params — controller-verified in plan)
Task 4: minor (deferred): version-bump guard defeatable by regenerating golden (plan-mandated test design)
Task 4: minor (deferred): Event.fromJson bare TypeError on malformed input; payload copied one level only
Task 4: minor (deferred): cross-field invariants unchecked (quarantine.resolved needs ids|filter; seq_from<=to; filter key 'reason' vs reason_code; to_version>from_version) — trigger/handlers must check
Task 4: minor (deferred): no isStageEvent=true test; no boundary negative tests in catalog_test
Task 5: review — Important (plan-mandated): match.sets absent from params instead of present+not_enabled_in_v1.
Task 5: Ruling: make bracket 'match' a UnionSpec on 'format' with variants match.cumulative@1 (params=matchCumulativeSpec) and match.sets@1 (params=empty ObjectSpec); BracketParams.parse emits not_enabled_in_v1 at \.match.format for sets; add test — Global Constraints + spec §11 say deferred features exist in the model and are rejected with not_enabled_in_v1 — cost if wrong: small schema churn when match.sets is designed (its params schema will be replaced, bumping param golden).
Task 5: fix round 1/5 (1 addressed, 0 open — match.sets gated not_enabled_in_v1; commits c074a78..8f3323e)
Task 5: complete (commits a868e64..8f3323e, review clean after fix round 1)
Task 5: minor (deferred): ParamError.fromSchema splits at first ': ' (keys containing ': ' misparse)
Task 5: minor (deferred): param golden test compares raw string, not canonicalJson(jsonDecode) (CRLF/newline fragility)
Task 5: minor (deferred): tiebreak entries after marker accepted; total may repeat; count_end_value not bounded by maxEndTotal
Task 5: minor (deferred): size rules not checked for increasing thresholds/reachability
Task 5: minor (deferred): untested error paths (arrows_per_member, match-level double, rule size non-pow2, lt/lte both/neither, advance w/o bracket, wrong stage formats, medals+best_n, protest_window parsing)
Task 5: minor (deferred): public DisciplineParams.parse can return placeholder when called directly
Task 5: minor (deferred): match.sets@1 params is closed empty object — a shaped sets config gets 'schema' error before not_enabled_in_v1
Task 6: complete (commits 8f3323e..5832820, review clean; ⚠️ '10.2 only on jamby' verified by controller — spec §10 q2 is Jamby-specific)
Task 6: minor (deferred): preset drafts are mutable global data (list/params maps; only jamby openQuestions mutable)
Task 6: minor (deferred): preset tests don't assert input mode per discipline, match end_time_s, qalqan arrowsPerRound, phase counts/values, openQuestions contents
SESSION PAUSED by user after Task 6. Resume at Task 7 (implementer: opus per user directive; reviews: opus). BASE for Task 7 = 5832820.
SESSION RESUMED (user: continue plan).
Task 7: review — Important (plan-mandated): score.voided not recorded in _eventSubject → void/correction of a void becomes a permanent orphan (blocking invalid_value).
Task 7: Ruling: record score.voided in _eventSubject; void-of-void is a no-op (removes nothing); score.corrected targeting a void replaces candidates with the corrected value (way to undo a mistaken void); add ledger tests — spec §2.6 does not forbid superseding a void and a permanent unclearable flag contradicts §2.8 — cost if wrong: if federation wants void-of-void to restore the voided value, semantics change in ledger + test.
Task 7: fix round 1/5 (1 addressed, 0 open — voided recorded in _eventSubject; commits 7b31b15..56dd7c8)
Task 7: complete (commits 5832820..56dd7c8, review clean after fix round 1)
Task 7: minor (deferred): corrected-of-submit takes entryId from first-seen RoundSubject (edge case for Task 11 bracket_conflict) — pointer for Task 11
Task 7: minor (deferred): candidates/orphanEventIds public mutable lists
Task 7: minor (deferred): untested sortedFlags dedupe/order, EntryStatus.parse, total_out_of_range, sameValue arrows vs total, corrected-of-submit
Task 7: minor (deferred): re-entry by original judge after head-judge correction revives conflict (per §2.6; confirm with protests design)
Task 7: minor (deferred): parse* fall back to total/shootoff for unknown tags — relies on payload validation upstream; trigger must keep supersedes within the same unit
Task 8: Ruling: accept implementer's change to brief test 'conflicts, invalid values…' adding expected tie_unresolved:tb:0 — two eligible entries with no usable values tie at 0 inside top-N; brief's rules text requires the flag, the brief test was a plan error — cost if wrong: none (test-only expectation).
Task 8: Ruling: live-scoring noise (unscored entries tie at 0 → tie_unresolved) accepted as-is — flags only gate validation, which needs complete scores anyway — cost if wrong: noisy flag list on staff screens mid-qualification (UI can hide tie flags until scoring_closed).
Task 8: complete (commits 56dd7c8..7129cf8, review clean; reviewer independently confirmed the tb:0 ruling)
Task 8: Ruling: eventId-keyed invalid_value flags (tie.resolved with order not a permutation of members / bad shootoff_scores; status for unknown entry) cannot be cleared since events are immutable — requirement recorded for subproject 2: the ingest trigger MUST reject these structurally (permutation check, shootoff_scores method+people check, entry existence) — cost if wrong: one malformed persisted event blocks stage validation permanently until an operator repair path exists.
Task 8: minor (deferred): untested: order-not-permutation, contradicted on not-needed group, stale on not-needed group ignored, resolved group incl. withdrawn member, toJson snake_case
Task 8: minor (deferred): later invalid tie.resolved group leaves earlier valid resolution in effect (undocumented choice)
Task 8: minor (deferred): dsqEffect free string — non-'forfeit_remaining' treated as annul_all
Task 8: minor (deferred): live scoring: unscored entries tie at 0 → tie_unresolved noise (ruled acceptable)
Task 9: complete (commits 7129cf8..4c5e886, review clean; ⚠️ 32/64 tables verified by implementer against jamby_bracket_screen.dart; controller transcribed 64 from that file)
Task 9: minor (deferred): feed()/promotion accept invalid slot/side silently (assert-only guards); feed(third) answers when thirdPlace=false
Task 9: minor (deferred): MatchSlot.parse crashes on bad key, untested; no feed/promotion inverse test; no size-2 test; MatchSlot has no == (compare by key)
Task 10: complete (commits 4c5e886..10922f4, review clean; ⚠️ ledger flags for match subjects aggregated in Task 11 elimination fold — per plan)
Task 10: minor (deferred): loop exit via i = p.shootoff.length (plan-mandated) — prefer labelled break
Task 10: minor (deferred): completion-flag exemptions (void not flagged invalid; walkover/bye/legacy not flagged missing) are code-deliberate but not stated in spec §2.5 — document
Task 10: minor (deferred): matchValueValidator untested directly; untested branches (judged over mm, measure 'judged', judged ignored while earlier phase pending, mid-match walkover, toJson keys)
Task 10: minor (deferred): 'touched' counts subjects with only voided candidates → in_progress label instead of pending
Task 11: Ruling: accept implementer's code change — bracket_conflict compares a side's scored entries against the LAWFUL occupant (override ?? computed), not the sticky occupant (brief compared with itself → flag never fired, contradicting brief test + spec §2.6) — sticky display kept; side effect: scores for a side whose source match is pending are flagged (appropriate anomaly) — cost if wrong: extra conflict flags in that anomaly case. Spec §2.6 wording to be aligned at finish.
Task 11: Ruling: accept seed.swapped rejecting seed < 1 (brief rules say 1..size; brief code only checked > size) — cost if wrong: none.
Task 11: review — Important (plan-mandated): repeated void / void-of-void of match.completed/measured/judged falls to ledger → permanent orphan invalid_value.
Task 11: Ruling: look up (not remove) in matchEventOf and register the void event itself (matchEventOf[e.eventId]=m) so repeat voids and void-of-void are no-ops, mirroring the ledger (Task 7 ruling); add 2 tests — cost if wrong: none material.
Task 11: Ruling: score.voided targeting stage-class events (bracket.override, seed.swapped, entry.status_changed, match.legacy_result, tie.resolved) is not a supported correction path — requirement for subproject 2: ingest trigger MUST reject score.voided whose target is not a score/match-level event; overrides are withdrawn by a new override — cost if wrong: permanent orphan flag if trigger misses it.
Task 11: fix round 1/5 (1 addressed, 0 open — match-event void idempotent; commits 208f002..c53cefb)
Task 11: complete (commits 10922f4..c53cefb, review clean after fix round 1)
Task 11: minor (deferred): 'keep' override leaves same entry in final and third-place (no duplicate-occupant flag)
Task 11: minor (deferred): match.completed ignores supersedes; second shootoff.measured overwrites first (void of newer does not restore older)
Task 11: minor (deferred): untested: override entry null, unknown-entry override/status, void measured/judged, pending third side, deviation-1 pending-source case, two entries scored on one side, dsq-after-win walkover
Task 11: minor (deferred): spec §2.6/plan text for bracket_conflict still says 'not exactly the resulting occupant' — align to 'override ?? computed' at finish; void-of-void semantics should be stated in spec
Task 11: minor (deferred): three earlier files not dart-format clean (field_spec.dart, field_spec_test.dart, stable_sort_test.dart)
Task 12: review — Important (plan-mandated): void final/third → absent entries get 1st (or 3rd) because empty winner group is skipped; §4.2 says walkover loser takes the loser's place.
Task 12: Ruling: when the final or third-place match is void, its vacant winner slot still consumes one place (losers get 2 / 4); annul_all removals still shift; add tests incl. a size-8 bracket covering earlier-round shared places, walkover loser place, void match — spec §4.2 — cost if wrong: if organizers want no 1st place awarded differently, only numbering of that edge case changes.
Task 12: Ruling: void final → finalists share 2, third-place results 4 and 5 (standard competition ranking: vacant 1 + two at 2 consume places 1-3); controller's '3 and 4' in the fix message was an arithmetic slip — cost if wrong: numbering of a rare edge case.
Task 12: Ruling: accept final/third loser groups ordered by qualification position (brief says display order within group follows qualification) — display only.
Task 12: fix round 1/5 (2 addressed, 0 open — void final/third vacancy + size-8 coverage; commits 5a11a40..ed6ee5f)
Task 12: complete (commits c53cefb..ed6ee5f, review clean after fix round 1)
Task 12: minor (deferred): both finalists annul_all-dsq + void final → vacancy still consumes place 1 (should annul cancel vacancy? decide with federation)
Task 12: minor (deferred): status merge lets elimination 'active' override a qualification-stage dsq (routing: bracket-phase status changes must target elimination stage)
Task 12: minor (deferred): dsqEffect passed as free string separately from params
Task 13: complete (commits ed6ee5f..34b1b3e, review clean)
Task 13: open question for owner (not a ruling): void final → places start at 2 → no gold awarded, both finalists get silver in medals mode — confirm ALTYN ORDA intent together with §10 q5 (team standing rule)
Task 13: minor (deferred): place <= 0 unguarded (RangeError); non-medals mode relies on parsed params (points!); sum not via checkedInt; TeamRow.medals mutable
Task 13: minor (deferred): untested bestN null, void-final places, groups only outside table, toJson keys, tie with non-alphabetical insertion order
Task 14: review — Important (plan-mandated, crosses Task 4): §2.7 paper entry requires reason, but score.entered/submitted payload schemas have no reason field → spec-compliant paper events rejected, reasonless ones pass.
Task 14: Ruling: add optional 'reason_code' (reasonCodeSpec) to score.entered and score.submitted payloads; validateEvent adds 'paper_requires_reason' (source paper without payload reason_code) and 'on_behalf_requires_paper' (onBehalfOf set with source != paper); schema version stays 1 and goldens regenerated — pre-release, v1 not frozen, no events persisted anywhere — cost if wrong: if some external copy of the v1 schema existed it would be stale (none exists).
Task 14: fix round 1/5 (1 addressed, 0 open — paper reason_code + on_behalf_requires_paper; commits 22ae5a9..00ad74b)
Task 14: complete (commits 34b1b3e..00ad74b, review clean after fix round 1)
Task 14: minor (deferred): paper/on-behalf rules not limited to score.entered/submitted (trigger enforces score.enter_on_behalf); consider paper_not_allowed_for_type
Task 14: minor (deferred): no positive legacy_import tests; no multi-reason tests; draw check gated on reasons.isEmpty implicitly
Task 15: complete (commits 00ad74b..1b54847, review clean; VM golden generated once, chrome matched on first run)
Task 15: minor (deferred): gen_golden_digests emits unformatted file (needs dart format after regen)
Task 15: minor (deferred): source_rules only catches word 'double' (not '/', toDouble, dart:math, HashMap/HashSet)
Task 15: minor (deferred): scenario test doesn't assert all elimination matches resolved; README lost trailing newline
FINAL REVIEW (opus, 4c23c32..1b54847): Ready after fixes — 4 Important + doc must-fixes.
Final: Ruling #1 (duplicate/vanishing bracket occupant): elimination flags bracket_conflict ref 'entry:<id>' when an entry occupies >1 live slot among the same round or final+third; finalRanking returns null when any non-annulled bracket entry is missing or duplicated; 'keep' test expects the flag — cost if wrong: extra conflict flag after an override until the head judge also overrides the third-place slot.
Final: Ruling #2 (ordering of events without unit_event_no): add optional Event.seq (event_log.seq, JSON 'seq'); orderEvents final keys = seq (null last) then eventId — fully input-order independent; spec gets a subproject-2 requirement: match-level events (match.completed, shootoff.measured/judged) get a dedicated match-level result_unit with unit_event_no; add property case with match-level events and voids — cost if wrong: none (extra deterministic tiebreak).
Final: Ruling #3: validateEvent adds supersedes_required (score.corrected/score.voided) and supersedes_not_allowed (all other types); spec gets one consolidated 'ingest trigger MUST reject' list (T4 cross-field, T8, T11, final #3 items, #2 match-unit contract) — cost if wrong: none.
Final: Ruling #4: qualification flags submitted-but-incomplete ends with new blocking flag 'incomplete_value' (ref subject key); spec §2.8 flag list updated — cost if wrong: none (only blocks validation of genuinely incomplete ends).
Final: Ruling (cheap extras included in the fix wave): group_key pattern ^tb:[0-9,]*$ (golden regenerated, v1 pre-release); equal mm measurement without judged raises shootoff_exhausted; final-ranking status merge lets dsq win; dart format hygiene + README newline; spec docs: §2.6 bracket_conflict = override ?? computed + void-of-void no-op, §4.4 API shape, effective_at_ms naming note, §10 owner question 'void final → no gold'.
Final: Ruling: remaining deferred minors not fixed pre-merge per final triage (listed as 'No') — cost if wrong: minor polish debt.
Final fix wave: commits 1b54847..fcdecfb (605d49f code, fcdecfb docs); 240 tests vm+chrome, analyze clean, golden digests unchanged.
Final: Ruling: accept F1 also flagging entry:a in the 'conflicted' case (implied by the rule) and qualification dsq beating any bracket status (dsq intent dominates) — cost if wrong: none material.
Final fix wave re-review: all 6 findings ADDRESSED; golden digests unchanged; schemas changed only by group_key pattern.
Final: residual Important — spec §2.5 (line ~206) says fix match_completion_invalid with a new match.completed WITH supersedes_event_id, but F3 validateEvent rejects supersedes on non-score types. Ruling: code stands (fold treats completed as a set; a new match.completed without supersedes works); the spec text must drop 'с supersedes_event_id' in §2.5 and in the §2.6 intro (certification.revoked/bracket.override don't carry supersedes) — surfaced to owner, no second fix wave per process — cost if wrong: a client following the old §2.5 text gets supersedes_not_allowed.
Final: minor (deferred): bracket.override with entry_id null on a seeded seat makes finalRanking null with no flag explaining it
Final: minor (deferred): submitted end with too many arrows gets both invalid_value and incomplete_value (noise)
Final: minor (deferred): qualification dsq cannot be reversed via elimination-stage status change (only by voiding the qualification event) — note in spec if reversal needed
OWNER (2026-09-24): option 2 (private remote, push main+branch, PR). Pre-merge conditions: (1) invariant — every blocking flag clearable by a human event, table test; §2.9 stays first line of defence; (2) §2.5: last match.completed in core order is in force, protest window from it, same rule trigger+core. Polish minors → separate debt task linking progress.md.
Premerge: Ruling: score.voided of stage-class events (override, seed.swapped, status, tie.resolved, legacy_result) annuls them (set-based, order-independent pre-pass) — supersedes earlier 'not allowed' ruling per owner; void of event with event-keyed invalid_value clears it; MatchInputs.completed → completedEventId/At from last non-voided completion; MatchResult gains completed_event_id/completed_at_ms (intentional golden digest change) — cost if wrong: digest regen + schema field churn.
Premerge: review found 2 Important (repeat void of same orphan/event-keyed target → spurious orphan; §2.6 says corrected-of-void undoes stage annulment — false).
Premerge: Ruling: remember cleared target ids so repeat voids are absorbed (ledger + EventKeyedFlags) with tests; spec option (a): stage-level annulment undone only by a new decision, §2.9 rejects score.corrected aimed at an annulling void; plus cheap: FlagCode.all meta-test, §2.8 lock for stage-level void (stage FOR UPDATE), §2.9 item 4 wording for void-of-annulling-void, §2.5 wording (new match.completed moves the anchor) — cost if wrong: none.
Premerge: fix round 1/5 (2 addressed + extras; commits 1487b96..3d5766d); pre-merge conditions complete (commits fcdecfb..3d5766d, review clean). 312 tests vm+chrome.
Debt: deferred polish minors moved to docs/superpowers/debt/2026-09-24-nysana-core-polish.md; this ledger copied to docs/superpowers/sdd/2026-09-23-nysana-core-progress.md.
