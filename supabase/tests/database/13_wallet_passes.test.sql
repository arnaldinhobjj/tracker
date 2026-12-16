-- Wallet passes: only the service role can reach them, percentages are checked, and they go
-- with the account.
begin;
create extension if not exists pgtap with schema extensions;

select plan(9);

insert into auth.users (id, email, aud, role) values
  ('d4d4d4d4-0000-4000-8000-000000000004', 'wallet-d@example.com', 'authenticated', 'authenticated');

select has_table('public', 'wallet_passes', 'wallet_passes exists');
select has_table('public', 'wallet_pass_registrations', 'wallet_pass_registrations exists');

select ok(
  (select relrowsecurity from pg_class where oid = 'public.wallet_passes'::regclass)
  and (select relrowsecurity from pg_class where oid = 'public.wallet_pass_registrations'::regclass),
  'row level security is on'
);

select is(
  (select count(*)::int from information_schema.role_table_grants
    where grantee in ('anon', 'authenticated') and table_schema = 'public'
      and table_name in ('wallet_passes', 'wallet_pass_registrations')),
  0,
  'signed-in users and anon have no access'
);

insert into public.wallet_passes (user_id, authentication_token, kind, percent) values
  ('d4d4d4d4-0000-4000-8000-000000000004', repeat('ab', 32), 'budget', 120);

select throws_ok(
  $$update public.wallet_passes set kind = 'goal' where user_id = 'd4d4d4d4-0000-4000-8000-000000000004'$$,
  '23514', null,
  'a goal pass can''t pass 100%'
);

select throws_ok(
  $$update public.wallet_passes set percent = -1 where user_id = 'd4d4d4d4-0000-4000-8000-000000000004'$$,
  '23514', null,
  'no negative percentages'
);

insert into public.wallet_pass_registrations (device_library_id, serial_number, push_token)
select 'device-1', serial_number, 'push-1' from public.wallet_passes
  where user_id = 'd4d4d4d4-0000-4000-8000-000000000004';

select is(
  (select count(*)::int from public.wallet_pass_registrations where device_library_id = 'device-1'),
  1,
  'a device registers for the pass'
);

delete from auth.users where id = 'd4d4d4d4-0000-4000-8000-000000000004';

select is((select count(*)::int from public.wallet_passes), 0, 'the pass goes with the account');
select is((select count(*)::int from public.wallet_pass_registrations), 0,
  'and so do its registrations');

select * from finish();
rollback;
