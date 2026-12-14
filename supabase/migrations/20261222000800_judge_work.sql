-- nysana:migration expand
-- T22 часть 3: судейский режим в приложении. Судья видит свои назначения
-- (турнир, программа, мишени) и участников на своих мишенях — для экрана
-- «Мои мишени» и ввода подходов. Сами подходы идут обычными событиями
-- журнала через движок синхронизации (register_device → start_work →
-- submit_events), здесь только чтение.

create function public.judge_work(p_locale text default 'ru')
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_person uuid;
begin
  if auth.uid() is null then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  select u.person_id into v_person from public.app_user u where u.id = auth.uid();
  if v_person is null then
    return '[]'::jsonb;
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'assignment_id', a.id,
      'tournament_id', t.id, 'tournament_slug', t.slug, 'tournament_name', t.name,
      'starts_on', t.starts_on,
      'scope', a.scope,
      'targets', coalesce(a.scope -> 'targets', '[]'::jsonb),
      'competitions', coalesce((
        select jsonb_agg(jsonb_build_object(
          'competition_id', c.id, 'preset_name', d.name, 'category', cat.key,
          'category_name', cat.name,
          'stage_id', q.id, 'lifecycle', q.lifecycle,
          -- Ввод открыт между stage.started и stage.scoring_closed.
          'phase', case when q.id is null or q.started_at is null then 'waiting'
                        when q.scoring_closed_at is not null or q.lifecycle <> 'open' then 'closed'
                        else 'scoring' end,
          'params', coalesce(td.params #> '{stages,0,params}', '{}'::jsonb),
          'entries', coalesce((
            select jsonb_agg(jsonb_build_object(
              'entry_id', e.id, 'nysana_no', p.nysana_no,
              'name', public.person_display_name(p.id, p_locale),
              'target_no', ta.target_no, 'position', ta.position)
              order by ta.target_no, ta.position)
            from public.target_assignment ta
            join public.entry e on e.id = ta.entry_id
            join public.entry_member m on m.entry_id = e.id
            join public.person p on p.id = m.person_id
            where ta.stage_id = q.id
              and (a.scope -> 'targets') @> to_jsonb(ta.target_no)), '[]'::jsonb))
          order by d.key, cat.key)
        from public.competition c
        join public.tournament_discipline td on td.id = c.tournament_discipline_id
        join public.discipline d on d.id = td.discipline_id
        join public.category cat on cat.id = c.category_id
        left join lateral (
          select s.id, s.lifecycle, s.started_at, s.scoring_closed_at from public.stage s
          where s.competition_id = c.id and s.kind = 'qualification'
          order by s.seq limit 1) q on true
        where c.tournament_id = t.id
          and (a.scope -> 'disciplines' is null
               or (a.scope -> 'disciplines') @> to_jsonb(td.id::text))
          and (a.scope -> 'categories' is null
               or (a.scope -> 'categories') @> to_jsonb(c.category_id::text))), '[]'::jsonb))
      order by t.starts_on desc, t.slug, a.id)
    from public.staff_assignment a
    join public.role r on r.id = a.role_id and r.key = 'judge'
    join public.tournament t on t.id = a.tournament_id
    where a.person_id = v_person
      and a.valid_from <= now() and (a.valid_to is null or a.valid_to > now())), '[]'::jsonb);
end $$;
revoke execute on function public.judge_work(text) from public, anon;
grant execute on function public.judge_work(text) to authenticated;

insert into public.platform_setting (key, value) values ('schema_version', '"4.24"')
  on conflict (key) do update set value = excluded.value;
