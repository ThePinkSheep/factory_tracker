-- Factory Tracker, step 2: admin-only access and safer submissions.
--
-- Run after security.sql (Supabase SQL editor). Idempotent: safe to re-run.
--
-- Model from here on:
--   Only accounts with app_metadata.app_role = 'admin' can read or write
--   anything. The phone app and the web dashboard both sign in as an admin.
--   Every other account can do nothing, including one somebody creates
--   through the public sign-up endpoint. There is no shared "tablet"
--   account any more.
--
-- Also in this step:
--   * one submission per employee per day
--   * each submission line stores the rate it was paid at, so changing an
--     item's rate later does not change past pay
--   * employees can be set inactive instead of deleted
--   * deleting a submission deletes its lines

-- 1. Columns ---------------------------------------------------------------

alter table public.employees
  add column if not exists active boolean not null default true;

-- Which account sent the submission.
alter table public.submissions
  add column if not exists created_by uuid default auth.uid();

alter table public.submissions      alter column employee_id   set not null;
alter table public.submission_lines alter column submission_id set not null;
alter table public.submission_lines alter column item_id       set not null;

-- Rate at the time of submission. Existing lines get the current rate.
alter table public.submission_lines
  add column if not exists rate numeric;
update public.submission_lines sl
   set rate = i.rate
  from public.items i
 where i.id = sl.item_id and sl.rate is null;
alter table public.submission_lines alter column rate set not null;

-- 2. Constraints -----------------------------------------------------------

alter table public.submissions drop constraint if exists submissions_excused_hours_check;
alter table public.submissions add  constraint submissions_excused_hours_check
  check (excused_hours between 0 and 8);

alter table public.submission_lines drop constraint if exists submission_lines_quantity_check;
alter table public.submission_lines add  constraint submission_lines_quantity_check
  check (quantity > 0);

alter table public.submission_lines drop constraint if exists submission_lines_rate_check;
alter table public.submission_lines add  constraint submission_lines_rate_check
  check (rate >= 0);

-- One submission per employee per day. create_submission() below refuses new
-- duplicates in any case. The database-level guarantee can only be added when
-- no old duplicates exist; if some do, it is skipped: delete them and re-run
-- this file to add it.
alter table public.submissions drop constraint if exists submissions_employee_day_key;
do $$
begin
  if exists (
    select 1 from public.submissions group by employee_id, work_date having count(*) > 1
  ) then
    create index if not exists submissions_employee_day_idx
      on public.submissions (employee_id, work_date);
    raise notice 'Old duplicate submissions exist: unique rule not added yet.';
  else
    drop index if exists public.submissions_employee_day_idx;
    alter table public.submissions add constraint submissions_employee_day_key
      unique (employee_id, work_date);
  end if;
end $$;

alter table public.submission_lines drop constraint if exists submission_lines_submission_item_key;
alter table public.submission_lines add  constraint submission_lines_submission_item_key
  unique (submission_id, item_id);

-- Deleting a submission deletes its lines.
alter table public.submission_lines drop constraint if exists submission_lines_submission_id_fkey;
alter table public.submission_lines add  constraint submission_lines_submission_id_fkey
  foreign key (submission_id) references public.submissions(id) on delete cascade;

-- "Usual items" rows go away with their employee or item. An item that has
-- submissions still cannot be deleted (that protects payroll); set it
-- inactive instead. (Employees: since 06_delete_employees.sql, deleting one
-- also deletes their submissions.)
alter table public.employee_items drop constraint if exists employee_items_employee_id_fkey;
alter table public.employee_items add  constraint employee_items_employee_id_fkey
  foreign key (employee_id) references public.employees(id) on delete cascade;

alter table public.employee_items drop constraint if exists employee_items_item_id_fkey;
alter table public.employee_items add  constraint employee_items_item_id_fkey
  foreign key (item_id) references public.items(id) on delete cascade;

create index if not exists submissions_work_date_idx    on public.submissions (work_date);
create index if not exists submission_lines_item_id_idx on public.submission_lines (item_id);
create index if not exists employee_items_item_id_idx   on public.employee_items (item_id);

-- 3. Access rules: admins only ----------------------------------------------

create or replace function public.is_admin()
returns boolean
language sql
stable
set search_path = ''
as $$
  select coalesce((auth.jwt() -> 'app_metadata' ->> 'app_role') = 'admin', false)
$$;

revoke all on function public.is_admin() from public, anon;
grant execute on function public.is_admin() to authenticated;

do $$
declare r record;
begin
  for r in
    select policyname, tablename from pg_policies
    where schemaname = 'public'
      and tablename in ('employees', 'items', 'employee_items', 'submissions', 'submission_lines')
  loop
    execute format('drop policy %I on public.%I', r.policyname, r.tablename);
  end loop;
end $$;

alter table public.employees        enable row level security;
alter table public.items            enable row level security;
alter table public.employee_items   enable row level security;
alter table public.submissions      enable row level security;
alter table public.submission_lines enable row level security;

create policy "admin only" on public.employees
  for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
create policy "admin only" on public.items
  for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
create policy "admin only" on public.employee_items
  for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
create policy "admin only" on public.submissions
  for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
create policy "admin only" on public.submission_lines
  for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));

revoke all on public.employees, public.items, public.employee_items,
              public.submissions, public.submission_lines
  from anon;
revoke truncate, references, trigger
  on public.employees, public.items, public.employee_items,
     public.submissions, public.submission_lines
  from authenticated;

-- 4. Payroll view uses the stored rate ---------------------------------------

create or replace view public.payroll
with (security_invoker = true) as
select e.name as employee,
       i.name as item,
       sl.quantity,
       sl.quantity::numeric * sl.rate as earned,
       s.work_date
from public.submission_lines sl
join public.submissions s on s.id = sl.submission_id
join public.employees e on e.id = s.employee_id
join public.items i on i.id = sl.item_id;

revoke all on public.payroll from anon, authenticated;
grant select on public.payroll to authenticated;

-- 5. Submission insert used by the phone app ---------------------------------
--    Atomic and idempotent: the app generates p_id, so repeating an upload
--    whose answer was lost is a no-op. Runs with the caller's own rights
--    (security invoker), so the admin-only rules above apply to it too.
--    The messages are in Romanian because the app shows them as they are.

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

  if p_lines is null or jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) = 0 then
    raise exception 'O înregistrare trebuie să aibă cel puțin un articol.' using errcode = '23514';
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

-- 6. Optional one-time cleanup -----------------------------------------------
--    Not run automatically. Remove the leading "--" from the lines you want
--    and run them once.
--
--    a) The old shared tablet account. Its password is in the public Git
--       history. After this file it can no longer read or change anything,
--       so deleting it is tidying up, not a fix.
-- delete from auth.users where email = 'tablet@marecom.com';
--
--    b) All submissions entered so far (test data). After deleting them,
--       run this whole file again to add the one-per-day rule to the
--       database itself.
-- delete from public.submissions where true;
