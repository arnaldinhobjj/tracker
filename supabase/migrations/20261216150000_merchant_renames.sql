-- Merchant renames in cloud sync (docs/backend-contract.md, "Encryption" and "Tables").
--
-- The names a user gives merchants ("AMZN Mktp" shown as "Amazon") sync between their devices.
-- One row per user holds all of them, only ever encrypted: the owner's id, an AES-GCM `payload`
-- sealed on the user's devices and the fingerprint of the key that sealed it. The server can't
-- read a name, or tell which merchants were renamed. Each device merges by merchant, newest
-- change first, and writes the whole row back.
--
-- Access is the same as for custom categories: read your own row with an account, insert and
-- update with an active entitlement, delete your own row always.

create table public.merchant_renames (
  user_id uuid primary key default auth.uid() references auth.users (id) on delete cascade,
  key_id text not null check (key_id ~ '^[0-9a-f]{32}$'),
  payload text not null check (length(payload) between 1 and 65536),
  updated_at timestamptz not null default now()
);

comment on table public.merchant_renames is
  'The names the user gave merchants, end-to-end encrypted: the server only stores ciphertext.';
comment on column public.merchant_renames.payload is
  'AES-256-GCM sealed row content (v1.<base64>), readable only on the user''s devices.';
comment on column public.merchant_renames.key_id is
  'Fingerprint of the key that sealed payload (see public.sync_keys).';

create trigger merchant_renames_set_updated_at
  before insert or update on public.merchant_renames
  for each row execute function private.set_updated_at();

revoke all on table public.merchant_renames from public, anon, authenticated;
grant select, insert, update, delete on table public.merchant_renames to authenticated;
grant all on table public.merchant_renames to service_role;

alter table public.merchant_renames enable row level security;

create policy "merchant_renames: select own"
  on public.merchant_renames for select
  to authenticated
  using ((select auth.uid()) = user_id);

create policy "merchant_renames: insert own when entitled"
  on public.merchant_renames for insert
  to authenticated
  with check ((select auth.uid()) = user_id and (select public.has_active_entitlement()));

create policy "merchant_renames: update own when entitled"
  on public.merchant_renames for update
  to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id and (select public.has_active_entitlement()));

create policy "merchant_renames: delete own"
  on public.merchant_renames for delete
  to authenticated
  using ((select auth.uid()) = user_id);
