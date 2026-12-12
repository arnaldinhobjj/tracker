-- Custom categories: only ciphertext is stored, users only see and change their own categories,
-- writes need an entitlement, deletes do not, ids are the app's `custom-` values, and updated_at
-- (the sync cursor) is set by the server.
begin;
create extension if not exists pgtap with schema extensions;

select plan(25);

-- A: entitled. B: entitled. C: lapsed.
insert into auth.users (id, email, aud, role) values
  ('a1a1a1a1-0000-4000-8000-000000000001', 'cat-a@example.com', 'authenticated', 'authenticated'),
  ('b2b2b2b2-0000-4000-8000-000000000002', 'cat-b@example.com', 'authenticated', 'authenticated'),
  ('c3c3c3c3-0000-4000-8000-000000000003', 'cat-c@example.com', 'authenticated', 'authenticated');

insert into public.subscriptions
  (user_id, original_transaction_id, product_id, status, expires_at, is_trial, auto_renew,
   environment, app_account_token, latest_transaction_id)
values
  ('a1a1a1a1-0000-4000-8000-000000000001', 'otid-cat-a', 'app.dayledger.pro.monthly', 'active',
   now() + interval '30 days', false, true, 'Production', null, 'tx-cat-a'),
  ('b2b2b2b2-0000-4000-8000-000000000002', 'otid-cat-b', 'app.dayledger.pro.yearly', 'trial',
   now() + interval '7 days', true, true, 'Production', null, 'tx-cat-b'),
  ('c3c3c3c3-0000-4000-8000-000000000003', 'otid-cat-c', 'app.dayledger.pro.monthly', 'expired',
   now() - interval '1 day', false, false, 'Production', null, 'tx-cat-c');

-- Rows from before C's subscription lapsed, and one of B's (as the owner, which bypasses RLS).
insert into public.custom_categories (user_id, id, key_id, payload) values
  ('b2b2b2b2-0000-4000-8000-000000000002', 'custom-b', 'ffffffffffffffffffffffffffffffff', 'v1.BBBB'),
  ('c3c3c3c3-0000-4000-8000-000000000003', 'custom-c', 'cccccccccccccccccccccccccccccccc', 'v1.CCCC');

-- Schema ---------------------------------------------------------------------------------------
select has_table('public', 'custom_categories', 'custom_categories exists');

select columns_are(
  'public', 'custom_categories',
  array['user_id', 'id', 'key_id', 'payload', 'updated_at', 'deleted_at'],
  'a category row has no plaintext columns'
);

select ok(
  (select relrowsecurity from pg_class where oid = 'public.custom_categories'::regclass),
  'row level security is on'
);

select is(
  (select count(*)::int from information_schema.role_table_grants
    where grantee = 'anon' and table_schema = 'public' and table_name = 'custom_categories'),
  0,
  'anon has no access to categories'
);

-- Act as user A --------------------------------------------------------------------------------
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"a1a1a1a1-0000-4000-8000-000000000001","role":"authenticated"}', true);

select is((select count(*)::int from public.custom_categories), 0, 'A cannot see anyone else''s categories');

-- What the app sends (PostgREST upsert on user_id,id).
select lives_ok(
  $$insert into public.custom_categories (user_id, id, key_id, payload, deleted_at)
    values ('a1a1a1a1-0000-4000-8000-000000000001', 'custom-1', '0123456789abcdef0123456789abcdef',
            'v1.AAAA', null)
    on conflict (user_id, id) do update set key_id = excluded.key_id, payload = excluded.payload,
      deleted_at = excluded.deleted_at$$,
  'an entitled user can upload an encrypted category'
);

select throws_ok(
  $$insert into public.custom_categories (user_id, id, key_id)
    values ('a1a1a1a1-0000-4000-8000-000000000001', 'custom-nopayload', '0123456789abcdef0123456789abcdef')$$,
  '23502', null,
  'a category without a payload is rejected'
);

select throws_ok(
  $$insert into public.custom_categories (user_id, id, payload)
    values ('a1a1a1a1-0000-4000-8000-000000000001', 'custom-nokey', 'v1.AAAA')$$,
  '23502', null,
  'a payload needs its key id'
);

select throws_ok(
  $$insert into public.custom_categories (user_id, id, key_id, payload)
    values ('a1a1a1a1-0000-4000-8000-000000000001', 'custom-badkey', 'NOT-HEX', 'v1.AAAA')$$,
  '23514', null,
  'key ids are 32 lowercase hex characters'
);

select throws_ok(
  $$insert into public.custom_categories (user_id, id, key_id, payload)
    values ('a1a1a1a1-0000-4000-8000-000000000001', 'groceries', '0123456789abcdef0123456789abcdef',
            'v1.AAAA')$$,
  '23514', null,
  'only the user''s own categories (custom- ids) are stored'
);

select throws_ok(
  $$insert into public.custom_categories (user_id, id, key_id, payload)
    values ('a1a1a1a1-0000-4000-8000-000000000001', 'custom-big', '0123456789abcdef0123456789abcdef',
            repeat('x', 4097))$$,
  '23514', null,
  'an oversized payload is rejected'
);

select throws_ok(
  $$insert into public.custom_categories (user_id, id, key_id, payload)
    values ('b2b2b2b2-0000-4000-8000-000000000002', 'custom-forged', '0123456789abcdef0123456789abcdef',
            'v1.AAAA')$$,
  '42501', null,
  'A cannot create a category for B'
);

-- The server owns updated_at: whatever the client sends is replaced.
select lives_ok(
  $$insert into public.custom_categories (user_id, id, key_id, payload, updated_at)
    values ('a1a1a1a1-0000-4000-8000-000000000001', 'custom-2', '0123456789abcdef0123456789abcdef',
            'v1.AAAA', '2001-01-01T00:00:00Z')$$,
  'a second category is accepted'
);

select ok(
  (select updated_at > now() - interval '1 hour' from public.custom_categories where id = 'custom-2'),
  'updated_at is set by the server on insert'
);

-- Deleting a category on one device: a tombstone the other devices pull.
update public.custom_categories set updated_at = '2001-01-01T00:00:00Z' where id = 'custom-1';
select lives_ok(
  $$insert into public.custom_categories (user_id, id, key_id, payload, deleted_at)
    values ('a1a1a1a1-0000-4000-8000-000000000001', 'custom-1', '0123456789abcdef0123456789abcdef',
            'v1.EMPTY', now())
    on conflict (user_id, id) do update set key_id = excluded.key_id, payload = excluded.payload,
      deleted_at = excluded.deleted_at$$,
  'a category can be soft-deleted by upserting it with deleted_at'
);

select ok(
  (select deleted_at is not null and payload = 'v1.EMPTY' and updated_at > now() - interval '1 hour'
     from public.custom_categories where id = 'custom-1'),
  'the tombstone replaces the category and moves the sync cursor'
);

update public.custom_categories set payload = 'v1.HACK' where id = 'custom-b';
delete from public.custom_categories where id = 'custom-b';
reset role;
select is(
  (select payload from public.custom_categories where id = 'custom-b'),
  'v1.BBBB',
  'A can neither change nor delete B''s category'
);

-- Act as user B --------------------------------------------------------------------------------
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"b2b2b2b2-0000-4000-8000-000000000002","role":"authenticated"}', true);

select is((select count(*)::int from public.custom_categories), 1, 'B sees only their own category');

select lives_ok(
  $$update public.custom_categories set payload = 'v1.BBB2' where id = 'custom-b'$$,
  'a user on trial can update their category'
);

-- Act as user C (lapsed) -----------------------------------------------------------------------
select set_config('request.jwt.claims',
  '{"sub":"c3c3c3c3-0000-4000-8000-000000000003","role":"authenticated"}', true);

select is((select count(*)::int from public.custom_categories), 1, 'a lapsed user can still read their categories');

select throws_ok(
  $$insert into public.custom_categories (user_id, id, key_id, payload)
    values ('c3c3c3c3-0000-4000-8000-000000000003', 'custom-new', 'cccccccccccccccccccccccccccccccc',
            'v1.CCCC')$$,
  '42501', null,
  'a lapsed user cannot add categories'
);

select throws_ok(
  $$update public.custom_categories set payload = 'v1.CCC2' where id = 'custom-c'$$,
  '42501', null,
  'a lapsed user cannot change categories'
);

select lives_ok(
  $$delete from public.custom_categories where id = 'custom-c'$$,
  'a lapsed user can still delete their categories'
);

select is((select count(*)::int from public.custom_categories), 0, 'the deleted category is gone');

reset role;

-- Deleting the account removes its categories.
delete from auth.users where id = 'a1a1a1a1-0000-4000-8000-000000000001';
select is(
  (select count(*)::int from public.custom_categories
    where user_id = 'a1a1a1a1-0000-4000-8000-000000000001'),
  0,
  'deleting the account deletes its categories'
);

select * from finish();
rollback;
