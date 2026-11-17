-- Factory Tracker, step 3: a day with excused hours may have no items.
--
-- Run after 02_admin_only.sql (Supabase SQL editor). Safe to re-run.
-- Only replaces create_submission(); nothing else changes.

create or replace function public.create_submission(
  p_id            uuid,
  p_employee_id   uuid,
  p_work_date     date,
  p_excused_hours integer,
  p_lines         jsonb
)
returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_excused integer := coalesce(p_excused_hours, 0);
  v_count   integer;
begin
  if not public.is_admin() then
    raise exception 'Acest cont nu are voie să trimită înregistrări.' using errcode = '42501';
  end if;

  if p_id is null or p_employee_id is null or p_work_date is null then
    raise exception 'Înregistrarea este incompletă.' using errcode = '22023';
  end if;

  -- An upload that already arrived earlier: nothing to do.
  if exists (select 1 from public.submissions where id = p_id) then
    return p_id;
  end if;

  if not exists (select 1 from public.employees where id = p_employee_id) then
    raise exception 'Acest angajat nu mai există.' using errcode = '23503';
  end if;

  if v_excused < 0 or v_excused > 8 then
    raise exception 'Orele învoite trebuie să fie între 0 și 8.' using errcode = '23514';
  end if;

  if p_lines is null or jsonb_typeof(p_lines) <> 'array' then
    raise exception 'Înregistrarea este incompletă.' using errcode = '22023';
  end if;

  -- No items is allowed only for a day with excused hours.
  if jsonb_array_length(p_lines) = 0 and v_excused = 0 then
    raise exception 'O înregistrare fără ore învoite trebuie să aibă cel puțin un articol.' using errcode = '23514';
  end if;

  if exists (
    select 1 from jsonb_array_elements(p_lines) l
    where coalesce((l ->> 'quantity')::integer, 0) < 1
  ) then
    raise exception 'Fiecare cantitate trebuie să fie cel puțin 1.' using errcode = '23514';
  end if;

  if exists (
    select 1 from public.submissions
    where employee_id = p_employee_id and work_date = p_work_date
  ) then
    raise exception 'Acest angajat are deja o înregistrare pentru %.',
      to_char(p_work_date, 'DD/MM/YYYY') using errcode = '23505';
  end if;

  insert into public.submissions (id, employee_id, work_date, excused_hours, created_by)
  values (p_id, p_employee_id, p_work_date, v_excused, auth.uid());

  -- Copy today's rate onto each line.
  insert into public.submission_lines (submission_id, item_id, quantity, rate)
  select p_id, i.id, (l ->> 'quantity')::integer, i.rate
  from jsonb_array_elements(p_lines) l
  join public.items i on i.id = (l ->> 'item_id')::uuid;

  get diagnostics v_count = row_count;
  if v_count <> jsonb_array_length(p_lines) then
    raise exception 'Unul dintre articole nu mai există.' using errcode = '23503';
  end if;

  return p_id;
end $$;

revoke all on function public.create_submission(uuid, uuid, date, integer, jsonb) from public, anon;
grant execute on function public.create_submission(uuid, uuid, date, integer, jsonb) to authenticated;
