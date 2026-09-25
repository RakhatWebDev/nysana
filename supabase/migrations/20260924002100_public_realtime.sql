-- nysana:migration expand
-- Публичные снимки (§3.8), согласие (§3.9), каналы Realtime (§3.8,
-- дополнение §8.2).

create function nysana_private.is_public_tournament(p_t uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select t.visibility = 'public' from public.tournament t where t.id = p_t), false)
$$;
revoke execute on function nysana_private.is_public_tournament(uuid) from public;
grant execute on function nysana_private.is_public_tournament(uuid) to anon, authenticated;

create function nysana_private.person_publishable(p_person uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.person p
    join public.entry_member m on m.person_id = p.id
    where p.id = p_person and p.consent_status = 'granted'
      and 'results_publication' = any (p.consent_scope)
      and nysana_private.is_public_tournament(m.tournament_id))
$$;
revoke execute on function nysana_private.person_publishable(uuid) from public;
grant execute on function nysana_private.person_publishable(uuid) to anon;

-- Колонки для anon
grant select (id, org_id, slug, name, starts_on, ends_on, venue, timezone, visibility, status)
  on public.tournament to anon;
grant select (id, tournament_id, key, name, sex, age_class) on public.category to anon;
grant select (id, tournament_id, tournament_discipline_id, category_id, kind) on public.competition to anon;
grant select (id, competition_id, tournament_id, kind, seq, lifecycle, started_at) on public.stage to anon;
grant select (id, stage_id, tournament_id, kind, round, position) on public.match to anon;
grant select (id, tournament_id, name, country) on public.delegation to anon;
grant select (id, tournament_id, competition_id, delegation_id, kind, name, bib, status) on public.entry to anon;
grant select (entry_id, tournament_id, person_id, role, seq) on public.entry_member to anon;
grant select (id, family_name, given_name, latin_name, name_order, consent_status, consent_scope)
  on public.person to anon;
grant select on public.live_timer, public.proj_standing, public.proj_match,
  public.proj_bracket_slot, public.proj_final_ranking, public.proj_team_standing to anon;

create policy public_read on public.tournament for select to anon, authenticated
  using (visibility = 'public');
do $$
declare t text;
begin
  foreach t in array array[
    'category', 'competition', 'stage', 'match', 'delegation', 'entry', 'entry_member',
    'live_timer', 'proj_standing', 'proj_match', 'proj_bracket_slot',
    'proj_final_ranking', 'proj_team_standing'
  ] loop
    execute format('create policy public_read on public.%I for select to anon, authenticated
                    using (nysana_private.is_public_tournament(tournament_id))', t);
  end loop;
end $$;
create policy public_read on public.person for select to anon
  using (nysana_private.person_publishable(id));

create view public.public_tournament with (security_invoker = true) as
  select t.id, t.slug, t.name, t.starts_on, t.ends_on, t.venue, t.timezone, t.status
  from public.tournament t
  where t.visibility = 'public';

create view public.public_stage with (security_invoker = true) as
  select s.id, s.tournament_id, s.competition_id, s.kind, s.seq, s.lifecycle, s.started_at
  from public.stage s
  where nysana_private.is_public_tournament(s.tournament_id);

create view public.public_entry with (security_invoker = true) as
  select e.id as entry_id, e.tournament_id, e.competition_id, e.bib, e.status,
         d.name as delegation_name, d.country,
         case
           when e.kind = 'team' then e.name
           when p.consent_status = 'granted' and 'results_publication' = any (p.consent_scope)
             then jsonb_build_object('family_name', p.family_name, 'given_name', p.given_name,
                                     'latin_name', p.latin_name)
           else jsonb_build_object('placeholder', true, 'bib', e.bib)
         end as display
  from public.entry e
  join public.delegation d on d.id = e.delegation_id
  left join public.entry_member m on m.entry_id = e.id and e.kind = 'individual'
  left join public.person p on p.id = m.person_id
  where nysana_private.is_public_tournament(e.tournament_id);

create view public.public_standing with (security_invoker = true) as
  select ps.stage_id, ps.entry_id, ps.tournament_id, ps.rank, ps.total, ps.tiebreak,
         ps.tie_group, ps.qualified, ps.seed, ps.computed_at_seq
  from public.proj_standing ps
  where nysana_private.is_public_tournament(ps.tournament_id);

create view public.public_match with (security_invoker = true) as
  select pm.match_id, pm.tournament_id, pm.entry1, pm.entry2, pm.state, pm.status,
         pm.winner_entry, pm.live, pm.computed_at_seq
  from public.proj_match pm
  where nysana_private.is_public_tournament(pm.tournament_id);

create view public.public_bracket_slot with (security_invoker = true) as
  select b.stage_id, b.kind, b.round, b.position, b.tournament_id, b.entry_id, b.source,
         b.conflict, b.computed_at_seq
  from public.proj_bracket_slot b
  where nysana_private.is_public_tournament(b.tournament_id);

create view public.public_final_ranking with (security_invoker = true) as
  select f.competition_id, f.entry_id, f.tournament_id, f.place, f.computed_at_seq
  from public.proj_final_ranking f
  where nysana_private.is_public_tournament(f.tournament_id);

create view public.public_team_standing with (security_invoker = true) as
  select ts.stage_id, ts.group_key, ts.tournament_id, ts.rank, ts.points, ts.breakdown,
         ts.computed_at_seq
  from public.proj_team_standing ts
  where nysana_private.is_public_tournament(ts.tournament_id);

create view public.public_live_timer with (security_invoker = true) as
  select lt.stage_id, lt.tournament_id, lt.state, lt.updated_at
  from public.live_timer lt
  where nysana_private.is_public_tournament(lt.tournament_id);

grant select on public.public_tournament, public.public_stage, public.public_entry,
  public.public_standing, public.public_match, public.public_bracket_slot,
  public.public_final_ranking, public.public_team_standing, public.public_live_timer
  to anon, authenticated;

-- Каналы Realtime: приватные, доступ — политиками на realtime.messages.
grant select on realtime.messages to anon, authenticated;
create policy nysana_public_channel on realtime.messages for select to anon, authenticated
using (
  realtime.topic() ~ '^t:[0-9a-f-]{36}:public$'
  and nysana_private.is_public_tournament(split_part(realtime.topic(), ':', 2)::uuid));
create policy nysana_staff_channel on realtime.messages for select to authenticated
using (
  realtime.topic() ~ '^t:[0-9a-f-]{36}:staff$'
  and nysana_private.is_staff(split_part(realtime.topic(), ':', 2)::uuid));

create or replace function nysana_private.after_broadcast(e public.event_log) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform realtime.send(
    jsonb_build_object('kind', 'event', 'event_id', e.event_id, 'type', e.type,
      'status', e.ingest_status, 'reason', e.ingest_reason, 'stage_id', e.stage_id,
      'unit_id', e.unit_id, 'side', e.side, 'device_id', e.device_id, 'seq', e.seq),
    'event', 't:' || e.tournament_id || ':staff', true);
end $$;
