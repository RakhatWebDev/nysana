## Ledger
- 2026-09-29 final whole-branch review (opus) of PR #6: needs fix wave — C1, C2 critical; I1–I6 important; minors listed in final-review-findings.md.
- Fix wave 1 (C1, C2, I1, I2, I3): dispatched (sonnet).
- Owner delegated I4/I5 → controller rulings in rulings-i4-i5.md → fix wave 2 after wave 1 review.
- 2026-09-29 owner directive: from now on all subagents on Opus 5.5 (fix wave 1 was dispatched on sonnet before it).
- Wave 1 review (opus): Needs fixes — C2 partial (area widening, chaos test), I3 partial (no retry), C1 time-of-check race; minors. Rulings in wave1-review-rulings.md (incl. C1 post-send identity check). Fix round 1 + wave 2 (I4, I5) dispatched to one opus implementer.
- Fix wave 2 (opus): round-1 items 1–7 + I4 + I5 (e8649c8..cf6b7eb) → review Needs fixes (I4 later sessions survived revocation; receive-side identity race) → fix round 4269976..92f87d9 → re-review (opus) APPROVED — safe to merge PR #6.
- Follow-ups (Minor, non-blocking) → GitHub issue: I6 grace wipe while signed in offline; device-wide local_events visible across authors; session that never called start_work/register_device survives revocation (record it from submit_one); loadScope lacks same-session check; FreshSignInRequired misleading for a user without app_user; drop 2-arg register_device in a contract migration; device_session cleanup.
