-- Savings goals in cloud sync (docs/backend-contract.md, "Encryption" and "Tables").
--
-- Goals only ever existed encrypted, so unlike transactions and visits there are no plaintext
-- columns and no legacy row shape: every row is the owner's id, the goal's id, an AES-GCM
-- `payload` sealed on the user's devices and the fingerprint of the key that sealed it. The
-- server cannot read a goal's name, amounts or target date. A deleted goal is a row with
-- `deleted_at` set whose payload holds an empty goal.
--
-- Access is the same as for transactions: read your own rows with an account, insert and update
-- with an active entitlement, delete your own rows always.

create table public.savings_goals (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  id text not null check (length(id) between 1 and 128),
  key_id text not null check (key_id ~ '^[0-9a-f]{32}$'),
  payload text not null check (length(payload) between 1 and 16384),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  primary key (user_id, id)
);

comment on table public.savings_goals is
  'Savings goals, end-to-end encrypted: the server only stores ciphertext.';
comment on column public.savings_goals.payload is
  'AES-256-GCM sealed row content (v1.<base64>), readable only on the user''s devices.';
comment on column public.savings_goals.key_id is
  'Fingerprint of the key that sealed payload (see public.sync_keys).';

-- The sync cursor (updated_at, id) per user.
create index savings_goals_user_id_updated_at_idx on public.savings_goals (user_id, updated_at);

create trigger savings_goals_set_updated_at
  before insert or update on public.savings_goals
  for each row execute function private.set_updated_at();

revoke all on table public.savings_goals from public, anon, authenticated;
grant select, insert, update, delete on table public.savings_goals to authenticated;
grant all on table public.savings_goals to service_role;

alter table public.savings_goals enable row level security;

create policy "savings_goals: select own"
  on public.savings_goals for select
  to authenticated
  using ((select auth.uid()) = user_id);

create policy "savings_goals: insert own when entitled"
  on public.savings_goals for insert
  to authenticated
  with check ((select auth.uid()) = user_id and (select public.has_active_entitlement()));

create policy "savings_goals: update own when entitled"
  on public.savings_goals for update
  to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id and (select public.has_active_entitlement()));

create policy "savings_goals: delete own"
  on public.savings_goals for delete
  to authenticated
  using ((select auth.uid()) = user_id);
