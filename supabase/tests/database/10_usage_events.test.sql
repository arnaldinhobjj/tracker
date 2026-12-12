-- Opt-in usage counts: only the five steps, one row per install and step, nothing that could
-- identify a user, and no client access.
begin;
create extension if not exists pgtap with schema extensions;

select plan(9);

select has_table('public', 'usage_events', 'usage_events exists');

select is(
  (select array_agg(column_name::text order by column_name)
     from information_schema.columns
    where table_schema = 'public' and table_name = 'usage_events'),
  array['app_version', 'day', 'install_id', 'step', 'variant'],
  'usage_events holds an install number, a step, a day, the app version and the paywall variant, and nothing else'
);

select is(
  (select count(*)::int from pg_constraint
    where conrelid = 'public.usage_events'::regclass and contype = 'f'),
  0,
  'usage_events is not linked to any other table (no account)'
);

-- As the service role (the Edge Function).
insert into public.usage_events (install_id, step, day, app_version) values
  ('0b8f6f0e-1c1d-4f6e-9a57-0d7f3a1c2b3d', 'bank_connected', '2026-12-11', '1.4');

select throws_ok(
  $$insert into public.usage_events (install_id, step, day, app_version)
    values ('0b8f6f0e-1c1d-4f6e-9a57-0d7f3a1c2b3d', 'bank_connected', '2026-12-12', '1.4')$$,
  '23505', null,
  'a step is stored once per install'
);
select throws_ok(
  $$insert into public.usage_events (install_id, step, day, app_version)
    values ('0b8f6f0e-1c1d-4f6e-9a57-0d7f3a1c2b3d', 'opened_insights', '2026-12-11', '1.4')$$,
  '23514', null,
  'unknown steps are refused'
);
select throws_ok(
  $$insert into public.usage_events (install_id, step, day, app_version)
    values ('0b8f6f0e-1c1d-4f6e-9a57-0d7f3a1c2b3d', 'paywall_shown', '2026-12-11', '1.4 someone@example.com')$$,
  '23514', null,
  'the app version can only be a version number'
);

select is(
  (select count(*)::int from pg_policies where schemaname = 'public' and tablename = 'usage_events'),
  0,
  'usage_events has no client policies'
);

-- As a signed-in client.
set local role authenticated;
select throws_ok(
  $$select * from public.usage_events$$,
  '42501', null,
  'signed-in clients cannot read usage counts'
);
reset role;

-- With only the anon key.
set local role anon;
select throws_ok(
  $$insert into public.usage_events (install_id, step, day, app_version)
    values ('11111111-2222-4333-8444-555555555555', 'paywall_shown', '2026-12-11', '1.4')$$,
  '42501', null,
  'the anon key cannot write usage counts directly'
);
reset role;

select * from finish();
rollback;
