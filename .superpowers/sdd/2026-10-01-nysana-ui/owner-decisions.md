# Subproject 6 (interfaces) — owner decisions

2026-09-30:
- Order: 6a admin (Flutter Web) → 6b judge app (Android/iOS) → 6c public site → 6d TV/OBS. Separate spec/plan cycles.
- Next real tournament: January 2027 → app release no later than T−7 (late December 2026).
- Design: new design, Figma mockups first, owner approves (file https://www.figma.com/design/RuMEv67psz1IfNcZcfo1RT). Brand colours from the old app (deep purple #3A1B6B, gold #E7BE5A, cream #FAF5EA). Figma Starter: one mode per variable collection → light and dark are two collections.
- Languages: kk, ru, en (default ru).
- One device — one judge in v1 (shared tablet UI off; engine supports it).
- Admin in Flutter Web.

2026-10-01 (after reviewing the first mockups, checked against the old app code):
- Qualification (all three disciplines): the judge enters only the END TOTAL (number of hits), no hit/miss per arrow — as in the old app (scoring_puta_screen number pad).
- Bracket (all rounds, from 1/16 to the final): both modes, chosen by the judge before each round starts — "Итог раунда" (round total) or "По выстрелу" (hit/miss per arrow, for live spectators). In the old app the toggle existed only in finals (duel_scoring_screen.dart:66-73, _buildModeToggle); the owner wants it on every bracket stage.
- Consequences for the core (to be planned):
  - ALTYN ORDA presets: qualification `input: end_total` for Puta, Qalqan and Jamby (matches the Atyrau import ruling).
  - Match params: new input mode allowing per-round choice (arrows or total per round) — today the core accepts exactly one form per match params (`input_mode_mismatch`). New core version.

2026-10-02 (after the old-admin inventory):
- Late entrant after qualification has started: ALLOWED while the stage is running, as a separate event marked by the head judge (option a). Needs core/DB support (today the stage field is frozen at stage.started).
- Field layout at tournament level (per discipline), no place shared by two programmes of one discipline — APPROVED (2026-10-02).
