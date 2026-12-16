-- Merchant renames: one encrypted row per user, users only see and change their own, writes
-- need an entitlement, deletes do not, and updated_at is set by the server.
begin;
create extension if not exists pgtap with schema extensions;

select plan(14);

-- A: entitled. B: entitled. C: lapsed.
insert into auth.users (id, email, aud, role) values
  ('a1a1a1a1-0000-4000-8000-000000000011', 'ren-a@example.com', 'authenticated', 'authenticated'),
  ('b2b2b2b2-0000-4000-8000-000000000012', 'ren-b@example.com', 'authenticated', 'authenticated'),
  ('c3c3c3c3-0000-4000-8000-000000000013', 'ren-c@example.com', 'authenticated', 'authenticated');

insert into public.subscriptions
  (user_id, original_transaction_id, product_id, status, expires_at, is_trial, auto_renew,
   environment, app_account_token, latest_transaction_id)
values
  ('a1a1a1a1-0000-4000-8000-000000000011', 'otid-ren-a', 'app.dayledger.pro.monthly', 'active',
   now() + interval '30 days', false, true, 'Production', null, 'tx-ren-a'),
  ('b2b2b2b2-0000-4000-8000-000000000012', 'otid-ren-b', 'app.dayledger.pro.yearly', 'trial',
   now() + interval '7 days', true, true, 'Production', null, 'tx-ren-b'),
  ('c3c3c3c3-0000-4000-8000-000000000013', 'otid-ren-c', 'app.dayledger.pro.monthly', 'expired',
   now() - interval '1 day', false, false, 'Production', null, 'tx-ren-c');

insert into public.merchant_renames (user_id, key_id, payload) values
  ('b2b2b2b2-0000-4000-8000-000000000012', 'ffffffffffffffffffffffffffffffff', 'v1.BBBB'),
  ('c3c3c3c3-0000-4000-8000-000000000013', 'cccccccccccccccccccccccccccccccc', 'v1.CCCC');

-- Schema ---------------------------------------------------------------------------------------
select has_table('public', 'merchant_renames', 'merchant_renames exists');

select columns_are(
  'public', 'merchant_renames',
  array['user_id', 'key_id', 'payload', 'updated_at'],
  'the renames row has no plaintext columns'
);

select ok(
  (select relrowsecurity from pg_class where oid = 'public.merchant_renames'::regclass),
  'row level security is on'
);

-- Act as user A --------------------------------------------------------------------------------
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"a1a1a1a1-0000-4000-8000-000000000011","role":"authenticated"}', true);

select is((select count(*)::int from public.merchant_renames), 0, 'A cannot see anyone else''s renames');

-- What the app sends (PostgREST upsert on user_id).
select lives_ok(
  $$insert into public.merchant_renames (user_id, key_id, payload)
    values ('a1a1a1a1-0000-4000-8000-000000000011', '0123456789abcdef0123456789abcdef', 'v1.AAAA')
    on conflict (user_id) do update set key_id = excluded.key_id, payload = excluded.payload$$,
  'an entitled user can upload their encrypted renames'
);

select lives_ok(
  $$insert into public.merchant_renames (user_id, key_id, payload, updated_at)
    values ('a1a1a1a1-0000-4000-8000-000000000011', '0123456789abcdef0123456789abcdef', 'v1.AAA2',
            '2001-01-01T00:00:00Z')
    on conflict (user_id) do update set key_id = excluded.key_id, payload = excluded.payload$$,
  'and replace them'
);

select ok(
  (select payload = 'v1.AAA2' and updated_at > now() - interval '1 hour' from public.merchant_renames),
  'one row per user, updated_at set by the server'
);

select throws_ok(
  $$insert into public.merchant_renames (user_id, key_id, payload)
    values ('b2b2b2b2-0000-4000-8000-000000000012', '0123456789abcdef0123456789abcdef', 'v1.FORGED')
    on conflict (user_id) do update set payload = excluded.payload$$,
  '42501', null,
  'A cannot write B''s renames'
);

select throws_ok(
  $$update public.merchant_renames set key_id = 'NOT-HEX'$$,
  '23514', null,
  'key ids are 32 lowercase hex characters'
);

-- Act as user C (lapsed) -----------------------------------------------------------------------
select set_config('request.jwt.claims',
  '{"sub":"c3c3c3c3-0000-4000-8000-000000000013","role":"authenticated"}', true);

select is((select payload from public.merchant_renames), 'v1.CCCC', 'a lapsed user can still read their renames');

select throws_ok(
  $$update public.merchant_renames set payload = 'v1.CCC2'$$,
  '42501', null,
  'a lapsed user cannot change their renames'
);

select lives_ok(
  $$delete from public.merchant_renames$$,
  'a lapsed user can still delete their renames'
);

reset role;

select is(
  (select payload from public.merchant_renames where user_id = 'b2b2b2b2-0000-4000-8000-000000000012'),
  'v1.BBBB',
  'B''s renames were untouched'
);

-- Deleting the account removes its renames.
delete from auth.users where id = 'a1a1a1a1-0000-4000-8000-000000000011';
select is(
  (select count(*)::int from public.merchant_renames where user_id = 'a1a1a1a1-0000-4000-8000-000000000011'),
  0,
  'deleting the account deletes its renames'
);

select * from finish();
rollback;
