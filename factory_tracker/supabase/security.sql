-- Factory Tracker: role-based access.
--
-- Run once in the Supabase SQL editor. Idempotent: safe to re-run.
--
-- Model:
--   admin  = accounts with app_metadata.app_role = 'admin' (owner, manager).
--            Full access to everything; used by the web dashboard.
--   anyone else authenticated (the tablet) =
--            read employees + items, manage employee_items,
--            create submissions ONLY through create_submission().
--            Cannot read submissions, submission_lines or payroll.
--   anon   = nothing.
--
-- app_metadata cannot be changed by the user themselves (unlike
-- user_metadata), so a leaked tablet password cannot escalate to admin.
-- After running, admins must sign out and back in on the dashboard so their
-- JWT picks up the new claim.

begin;

-- 1. Mark admin accounts. EDIT THESE EMAILS before running.
update auth.users
set raw_app_meta_data = coalesce(raw_app_meta_data, '{}'::jsonb) || '{"app_role":"admin"}'
where email in ('OWNER_EMAIL_HERE', 'MANAGER_EMAIL_HERE');

-- 2. Helper.
create or replace function public.is_admin()
returns boolean
language sql
stable
set search_path = ''
as $$
  select coalesce((auth.jwt() -> 'app_metadata' ->> 'app_role') = 'admin', false)
$$;

-- 3. Drop every existing policy on our tables so we start from a known state.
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

revoke all on public.employees, public.items, public.employee_items,
              public.submissions, public.submission_lines
  from anon;

-- 4. Policies.
create policy "authenticated read" on public.employees
  for select to authenticated using (true);
create policy "admin write" on public.employees
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

create policy "authenticated read" on public.items
  for select to authenticated using (true);
create policy "admin write" on public.items
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- Tablet replaces an employee's usual items on every submit.
create policy "authenticated all" on public.employee_items
  for all to authenticated using (true) with check (true);

create policy "admin only" on public.submissions
  for all to authenticated using (public.is_admin()) with check (public.is_admin());
create policy "admin only" on public.submission_lines
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- 5. Views run with their owner's rights by default and would bypass RLS.
--    Also report the real work_date, not the day it was typed in.
create or replace view public.payroll
with (security_invoker = true) as
select e.name as employee,
       i.name as item,
       sl.quantity,
       sl.quantity::numeric * i.rate as earned,
       s.work_date
from submission_lines sl
join submissions s on s.id = sl.submission_id
join employees e on e.id = s.employee_id
join items i on i.id = sl.item_id;
revoke all on public.payroll from anon;

-- 6. Atomic, idempotent submission insert used by the tablet.
--    The client generates p_id, so a retry after a lost response is a no-op
--    instead of a duplicate payroll entry.
create or replace function public.create_submission(
  p_id            uuid,
  p_employee_id   uuid,
  p_work_date     date,
  p_excused_hours integer,
  p_lines         jsonb
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'not authenticated';
  end if;

  insert into submissions (id, employee_id, work_date, excused_hours)
  values (p_id, p_employee_id, p_work_date, coalesce(p_excused_hours, 0))
  on conflict (id) do nothing;

  -- Already inserted by an earlier attempt.
  if not found then
    return p_id;
  end if;

  insert into submission_lines (submission_id, item_id, quantity)
  select p_id, (l ->> 'item_id')::uuid, (l ->> 'quantity')::integer
  from jsonb_array_elements(coalesce(p_lines, '[]'::jsonb)) as l;

  return p_id;
end $$;

revoke all on function public.create_submission(uuid, uuid, date, integer, jsonb) from public, anon;
grant execute on function public.create_submission(uuid, uuid, date, integer, jsonb) to authenticated;

commit;

-- Sanity check: should list exactly your admin accounts.
select email, raw_app_meta_data ->> 'app_role' as app_role
from auth.users
order by app_role nulls last, email;
