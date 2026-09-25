### Task 17b: Owner decision — no redraw without authority (follow-up to Task 17)

**Files:**
- Create: `supabase/migrations/20260924001850_redraw_guard.sql` (label `-- nysana:migration expand` as first line)
- Create: `supabase/tests/redraw_guard.test.sql`

**Owner decision (2026-09-25):** a `tie.resolved` group with `method: draw` whose `group_key` already has an in-force draw in the same stage is rejected with reason `redraw_requires_authority`, unless the event carries a non-null `authority_ref`. "In-force draw" = an admitted (`nysana_private.admitted`) `tie.resolved` of the same stage containing a group with that `group_key` and `method = 'draw'`, that is not annulled by an admitted stage-level `score.voided` (target = that tie.resolved). If the earlier draw was annulled, a new draw is allowed like a first one. Non-draw methods are unaffected. The check runs under the stage lock (it belongs in the stage-decisions condition step).

**Implementation:**
- `create or replace` the stage-decisions condition function (the latest definition is in `20260924001400_ingest_stage_decisions.sql`; check no later migration redefined it) adding the check for `tie.resolved`; everything else byte-identical; keep its `revoke … from public` and grants.
- `draw_lots` then returns `{status: rejected, reason: redraw_requires_authority}` for a redraw (no raise) — verify.
- Folded minor from Task 18 review: in `public.events_since` / the cursor cast block (`20260924001800_devices_leases.sql`), an out-of-range `p_after_tx` must also raise 22023 (catch `numeric_value_out_of_range` besides `invalid_text_representation`) — `create or replace` with otherwise byte-identical body, keep revokes/grants.

**Tests (pgTAP):** first draw of group G accepted; second draw of G via draw_lots → rejected redraw_requires_authority; a draw of G submitted with authority_ref (as head judge through the ingest path — note draw method requires the draw ticket, so test via a direct call of the condition function or via draw_lots if it accepts an authority_ref parameter; if draw_lots has no authority parameter, add optional `p_authority_ref uuid default null` to draw_lots and pass it into the event, keeping the old signature callable) → accepted; after a stage-level score.voided of the first draw (with authority_ref, head judge), a new draw of G → accepted; a protocol-method tie.resolved of an already drawn G is unaffected; events_since with p_after_tx '99999999999999999999999' → 22023.

**Commit:** `feat(db): owner decision — redraw of a drawn tie group requires authority`
