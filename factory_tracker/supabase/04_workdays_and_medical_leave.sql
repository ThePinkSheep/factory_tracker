-- Factory Tracker, step 4: work-day calendar and medical leave (CM).
--
-- Run after 03_excused_without_items.sql (Supabase SQL editor). Safe to
-- re-run.
--
--   * work_days: the days the factory works, chosen in the app's calendar.
--   * submissions.medical_leave: the employee was on medical leave (CM)
--     that day. Such a submission has no items and no excused hours.
--   * Excused hours are only noted from now on; nothing is deducted. (The
--     deduction was only ever calculated in the app and the dashboard, never
--     stored, so no stored data changes.)

-- 1. Medical leave -----------------------------------------------------------

alter table public.submissions
  add column if not exists medical_leave boolean not null default false;

alter table public.submissions drop constraint if exists submissions_medical_leave_check;
alter table public.submissions add  constraint submissions_medical_leave_check
  check (not medical_leave or excused_hours = 0);

-- 2. Work days ---------------------------------------------------------------

create table if not exists public.work_days (
  day date primary key
);

alter table public.work_days enable row level security;

drop policy if exists "admin only" on public.work_days;
create policy "admin only" on public.work_days
  for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));

revoke all on public.work_days from anon;
revoke truncate, references, trigger on public.work_days from authenticated;
grant select, insert, update, delete on public.work_days to authenticated;

-- 3. Submission insert, now with medical leave -------------------------------
--    The old five-argument version is replaced by one with an extra
--    p_medical_leave that defaults to false, so an older app that does not
--    send it keeps working.

drop function if exists public.create_submission(uuid, uuid, date, integer, jsonb);

create or replace function public.create_submission(
  p_id            uuid,
  p_employee_id   uuid,
  p_work_date     date,
  p_excused_hours integer,
  p_lines         jsonb,
  p_medical_leave boolean default false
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

  if v_medical then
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

  insert into public.submissions (id, employee_id, work_date, excused_hours, medical_leave, created_by)
  values (p_id, p_employee_id, p_work_date, v_excused, v_medical, auth.uid());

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

revoke all on function public.create_submission(uuid, uuid, date, integer, jsonb, boolean) from public, anon;
grant execute on function public.create_submission(uuid, uuid, date, integer, jsonb, boolean) to authenticated;
