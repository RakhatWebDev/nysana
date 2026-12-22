-- nysana:migration expand
-- «Возвращаются ли»: главный вопрос пилота (2026-12-17-pilot-prep-design.md).
-- operator_pilot_weekly считает активных за каждую неделю отдельно и не
-- видит, те же ли это телефоны. Здесь телефоны собраны по неделе первого
-- запуска, и для 1, 2 и 4 недели после неё видно, сколько из них открывали
-- приложение и сколько записали тренировку. Счётчик по-прежнему анонимный:
-- только случайный номер установки.
--
-- Счётчик живёт 90 дней, поэтому недель не больше 8: первый запуск старше
-- окна ещё виден, и давний телефон не считается новым (кроме молчавшего
-- больше месяца до окна). Незакончившаяся неделя в ответ не попадает.
create function public.operator_pilot_retention(p_weeks int default 8)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_weeks int := least(greatest(coalesce(p_weeks, 8), 1), 8);
  v_this date := date_trunc('week', now() at time zone 'Asia/Almaty')::date;
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return coalesce((
    with seen as (
      select ev.install_id,
             date_trunc('week', ev.at at time zone 'Asia/Almaty')::date as week,
             bool_or(ev.kind = 'event' and ev.name = 'training_finished') as trained
        from nysana_private.pilot_event ev
       group by 1, 2),
    fresh as (
      select s.install_id, min(s.week) as week from seen s group by 1),
    cohort as (
      select f.week, count(*) as size from fresh f
       where f.week > v_this - 7 * v_weeks
       group by f.week)
    select jsonb_agg(jsonb_build_object(
      'week', c.week,
      'size', c.size,
      'back', (
        select coalesce(jsonb_agg(jsonb_build_object(
                 'after', n.n,
                 'active', (select count(*) from fresh f
                              join seen s on s.install_id = f.install_id
                             where f.week = c.week and s.week = c.week + 7 * n.n),
                 'trained', (select count(*) from fresh f
                               join seen s on s.install_id = f.install_id
                              where f.week = c.week and s.week = c.week + 7 * n.n
                                and s.trained))
                 order by n.n), '[]'::jsonb)
          from unnest(array[1, 2, 4]) as n(n)
         where c.week + 7 * n.n < v_this))
      order by c.week desc)
    from cohort c), '[]'::jsonb);
end $$;
revoke execute on function public.operator_pilot_retention(int) from public, anon;
grant execute on function public.operator_pilot_retention(int) to authenticated;

insert into public.platform_setting (key, value) values ('schema_version', '"4.47"')
  on conflict (key) do update set value = excluded.value;
