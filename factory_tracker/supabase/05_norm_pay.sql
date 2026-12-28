-- Factory Tracker, step 5: pay by norm (trial) and "Călcat" employees.
--
-- Run after 04_workdays_and_medical_leave.sql (Supabase SQL editor). Safe to
-- re-run.
--
--   * items.average_per_day is the item's daily norm (pieces in a full 8-hour
--     day). It already exists; 0 or empty means "no norm set".
--   * employees.base_salary: what 100% pays in a month.
--   * employees.calcat: work that cannot be counted in pieces. In the app the
--     admin enters a percentage for the day instead of items.
--   * submissions.manual_percent: that percentage (0-200), empty otherwise.
--
-- The pay itself is calculated in the dashboard from the current norms and
-- salaries, so nothing else is stored.

-- 1. Columns -----------------------------------------------------------------

alter table public.items drop constraint if exists items_average_per_day_check;
alter table public.items add  constraint items_average_per_day_check
  check (average_per_day is null or average_per_day >= 0);

alter table public.employees
  add column if not exists base_salary numeric;
alter table public.employees drop constraint if exists employees_base_salary_check;
alter table public.employees add  constraint employees_base_salary_check
  check (base_salary is null or base_salary >= 0);

alter table public.employees
  add column if not exists calcat boolean not null default false;

alter table public.submissions
  add column if not exists manual_percent integer;
alter table public.submissions drop constraint if exists submissions_manual_percent_check;
alter table public.submissions add  constraint submissions_manual_percent_check
  check (manual_percent is null or (manual_percent between 0 and 200 and not medical_leave));

-- 2. Submission insert, now with a manual percentage ---------------------------
--    The six-argument version from step 4 is replaced by one with an extra
--    p_manual_percent that defaults to empty, so an older app that does not
--    send it keeps working.

drop function if exists public.create_submission(uuid, uuid, date, integer, jsonb, boolean);

create or replace function public.create_submission(
  p_id             uuid,
  p_employee_id    uuid,
  p_work_date      date,
  p_excused_hours  integer,
  p_lines          jsonb,
  p_medical_leave  boolean default false,
  p_manual_percent integer default null
)
returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_excused integer := coalesce(p_excused_hours, 0);
  v_medical boolean := coalesce(p_medical_leave, false);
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

  if p_manual_percent is not null then
    if p_manual_percent < 0 or p_manual_percent > 200 then
      raise exception 'Procentul trebuie să fie între 0 și 200.' using errcode = '23514';
    end if;
    if v_medical or jsonb_array_length(p_lines) <> 0 then
      raise exception 'O zi cu procent nu poate avea articole sau concediu medical.' using errcode = '23514';
    end if;
  elsif v_medical then
    if v_excused <> 0 or jsonb_array_length(p_lines) <> 0 then
      raise exception 'O zi de concediu medical nu poate avea articole sau ore învoite.' using errcode = '23514';
    end if;
  elsif jsonb_array_length(p_lines) = 0 and v_excused = 0 then
    -- No items is allowed only for a day with excused hours.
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

  insert into public.submissions
    (id, employee_id, work_date, excused_hours, medical_leave, manual_percent, created_by)
  values
    (p_id, p_employee_id, p_work_date, v_excused, v_medical, p_manual_percent, auth.uid());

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

revoke all on function public.create_submission(uuid, uuid, date, integer, jsonb, boolean, integer) from public, anon;
grant execute on function public.create_submission(uuid, uuid, date, integer, jsonb, boolean, integer) to authenticated;
