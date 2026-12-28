-- Factory Tracker, step 6: any employee can be deleted.
--
-- Run after 05_norm_pay.sql (Supabase SQL editor). Safe to re-run.
--
-- Until now an employee with submissions could not be deleted (only set
-- inactive). From now on deleting an employee also deletes all of their
-- submissions and those submissions' lines: their pay history is gone from
-- every report. The dashboard says how many submissions will go and asks
-- first. Setting an employee "Inactiv" still keeps the history.
--
-- Items are unchanged: an item used in submissions still cannot be deleted.

alter table public.submissions drop constraint if exists submissions_employee_id_fkey;
alter table public.submissions add  constraint submissions_employee_id_fkey
  foreign key (employee_id) references public.employees(id) on delete cascade;
