-- nysana:migration expand
-- A single-snapshot export of the public, published results of ONE programme.
-- It never approves, certifies, publishes or calculates results. Caller rights
-- are retained; the existing public views mask names and private tournaments.
-- No new access to person, entry_member, staff or private event data.
create function public.published_program_protocol(p_tournament uuid, p_competition uuid)
returns jsonb
language sql stable security invoker set search_path = '' as $$
  with tournament_row as (
    select * from public.public_tournament where id = p_tournament
  ), program_row as (
    select * from public.tournament_programs(p_tournament)
    where competition_id = p_competition
  ), stages as (
    select id, kind, seq, lifecycle
    from public.public_stage
    where tournament_id = p_tournament and competition_id = p_competition
  ), final_rows as (
    select f.entry_id, f.place, e.bib, e.display, e.delegation_name, e.country,
           e.status, e.entry_id is not null as entry_found
    from public.public_final_ranking f
    left join public.public_entry e
      on e.entry_id = f.entry_id and e.tournament_id = f.tournament_id
     and e.competition_id = f.competition_id
    where f.tournament_id = p_tournament and f.competition_id = p_competition
  ), standings as (
    select s.seq, s.kind, ps.entry_id, ps.rank, ps.total, e.bib, e.display,
           e.delegation_name, e.country, e.status, e.entry_id is not null as entry_found
    from stages s
    join public.public_standing ps on ps.stage_id = s.id
                                  and ps.tournament_id = p_tournament
    left join public.public_entry e on e.entry_id = ps.entry_id
       and e.tournament_id = ps.tournament_id and e.competition_id = p_competition
    where s.kind in ('qualification', 'round_robin', 'aggregate')
  )
  select jsonb_build_object(
    'schema_version', 1,
    'read_at', statement_timestamp(),
    'tournament', to_jsonb(t),
    'program', to_jsonb(p),
    'stages', (select jsonb_agg(jsonb_build_object(
       'seq', s.seq, 'kind', s.kind, 'lifecycle', s.lifecycle) order by s.seq)
       from stages s),
    'final_rows', (select jsonb_agg(to_jsonb(f) - 'entry_id' - 'entry_found'
       order by f.place, f.bib, f.entry_id) from final_rows f),
    'standings', (select coalesce(jsonb_agg(to_jsonb(s) - 'entry_id' - 'entry_found'
       order by s.seq, s.rank nulls last, s.bib, s.entry_id), '[]'::jsonb)
       from standings s)
  )
  from tournament_row t cross join program_row p
  where exists (select 1 from stages)
    and not exists (select 1 from stages where lifecycle <> 'published')
    and exists (select 1 from final_rows)
    and not exists (select 1 from final_rows where not entry_found)
    and not exists (select 1 from standings where not entry_found)
$$;
revoke execute on function public.published_program_protocol(uuid, uuid) from public, anon;
grant execute on function public.published_program_protocol(uuid, uuid) to authenticated;
comment on function public.published_program_protocol(uuid, uuid) is
  'Public export snapshot of a fully published programme. Null before publication, for private tournaments or absent final places. No signatures or lifecycle mutations.';
