-- Paywall experiment: the variant is a or b, only on paywall_shown and trial_started, optional.
begin;
create extension if not exists pgtap with schema extensions;

select plan(6);

select col_is_null('public', 'usage_events', 'variant', 'variant is optional (older apps and other steps send none)');

-- As the service role (the Edge Function).
insert into public.usage_events (install_id, step, day, app_version, variant) values
  ('0b8f6f0e-1c1d-4f6e-9a57-0d7f3a1c2b3d', 'paywall_shown', '2026-12-11', '1.4', 'b'),
  ('0b8f6f0e-1c1d-4f6e-9a57-0d7f3a1c2b3d', 'trial_started', '2026-12-11', '1.4', 'b'),
  ('0b8f6f0e-1c1d-4f6e-9a57-0d7f3a1c2b3d', 'bank_connected', '2026-12-11', '1.4', null);

select is(
  (select array_agg(variant order by step) from public.usage_events
    where install_id = '0b8f6f0e-1c1d-4f6e-9a57-0d7f3a1c2b3d'),
  array[null, 'b', 'b']::text[],
  'paywall shown and trial started keep their variant'
);

select results_eq(
  $$select variant, count(*)::int from public.usage_events
     where step = 'trial_started' group by variant order by variant$$,
  $$values ('b'::text, 1)$$,
  'trials can be counted per variant'
);

select throws_ok(
  $$insert into public.usage_events (install_id, step, day, app_version, variant)
    values ('11111111-2222-4333-8444-555555555555', 'paywall_shown', '2026-12-11', '1.4', 'c')$$,
  '23514', null,
  'only variants a and b are stored'
);
select throws_ok(
  $$insert into public.usage_events (install_id, step, day, app_version, variant)
    values ('11111111-2222-4333-8444-555555555555', 'bank_connected', '2026-12-11', '1.4', 'a')$$,
  '23514', null,
  'other steps cannot carry a variant'
);

-- With only the anon key.
set local role anon;
select throws_ok(
  $$insert into public.usage_events (install_id, step, day, app_version, variant)
    values ('11111111-2222-4333-8444-555555555555', 'paywall_shown', '2026-12-11', '1.4', 'a')$$,
  '42501', null,
  'the anon key cannot write variants directly'
);
reset role;

select * from finish();
rollback;
