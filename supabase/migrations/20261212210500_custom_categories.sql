-- Custom categories in cloud sync (docs/backend-contract.md, "Encryption" and "Tables").
--
-- The categories a user makes (a name, an SF Symbol and a colour) sync between their devices so
-- payments, budgets and rules filed under one read the same everywhere. Like savings goals they
-- only ever existed encrypted: every row is the owner's id, the category's id (`custom-` and a
-- UUID, the value payments store as their category), an AES-GCM `payload` sealed on the user's
-- devices and the fingerprint of the key that sealed it. The server cannot read a category's
-- name. A deleted category is a row with `deleted_at` set whose payload holds an empty category.
--
-- Access is the same as for transactions: read your own rows with an account, insert and update
-- with an active entitlement, delete your own rows always.

create table public.custom_categories (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  id text not null check (id ~ '^custom-[0-9a-z-]{1,64}$'),
  key_id text not null check (key_id ~ '^[0-9a-f]{32}$'),
  payload text not null check (length(payload) between 1 and 4096),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  primary key (user_id, id)
);

comment on table public.custom_categories is
  'The user''s own spending categories, end-to-end encrypted: the server only stores ciphertext.';
comment on column public.custom_categories.payload is
  'AES-256-GCM sealed row content (v1.<base64>), readable only on the user''s devices.';
comment on column public.custom_categories.key_id is
  'Fingerprint of the key that sealed payload (see public.sync_keys).';

-- The sync cursor (updated_at, id) per user.
create index custom_categories_user_id_updated_at_idx on public.custom_categories (user_id, updated_at);

create trigger custom_categories_set_updated_at
  before insert or update on public.custom_categories
  for each row execute function private.set_updated_at();

revoke all on table public.custom_categories from public, anon, authenticated;
grant select, insert, update, delete on table public.custom_categories to authenticated;
grant all on table public.custom_categories to service_role;

alter table public.custom_categories enable row level security;

create policy "custom_categories: select own"
  on public.custom_categories for select
  to authenticated
  using ((select auth.uid()) = user_id);

create policy "custom_categories: insert own when entitled"
  on public.custom_categories for insert
  to authenticated
  with check ((select auth.uid()) = user_id and (select public.has_active_entitlement()));

create policy "custom_categories: update own when entitled"
  on public.custom_categories for update
  to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id and (select public.has_active_entitlement()));

create policy "custom_categories: delete own"
  on public.custom_categories for delete
  to authenticated
  using ((select auth.uid()) = user_id);
