-- Apple Wallet passes (docs/backend-contract.md, "wallet-pass").
--
-- A user can add one DayLedger pass to Apple Wallet. It shows a percentage only, never an
-- amount: the budget used this month, or one savings goal's progress (without the goal's name,
-- which only exists encrypted). The app sends the percentage; the server keeps it so Wallet can
-- fetch the latest pass. Devices that added the pass register a push token so a change can be
-- pushed to them.
--
-- Only the wallet-pass Edge Function (service role) reads or writes these tables. Both go when
-- the account is deleted.

create table public.wallet_passes (
  user_id uuid primary key references auth.users (id) on delete cascade,
  serial_number uuid not null unique default gen_random_uuid(),
  authentication_token text not null check (authentication_token ~ '^[0-9a-f]{64}$'),
  kind text not null check (kind in ('budget', 'goal')),
  percent integer not null check (
    percent >= 0 and (percent <= 100 or (kind = 'budget' and percent <= 999))
  ),
  updated_at timestamptz not null default now()
);

comment on table public.wallet_passes is
  'Each user''s Apple Wallet pass: what it shows (a percentage only) and its PassKit token.';

create trigger wallet_passes_set_updated_at
  before insert or update on public.wallet_passes
  for each row execute function private.set_updated_at();

create table public.wallet_pass_registrations (
  device_library_id text not null check (length(device_library_id) between 1 and 200),
  serial_number uuid not null references public.wallet_passes (serial_number) on delete cascade,
  push_token text not null check (length(push_token) between 1 and 200),
  created_at timestamptz not null default now(),
  primary key (device_library_id, serial_number)
);

comment on table public.wallet_pass_registrations is
  'Devices that added a Wallet pass, with the push token Wallet gave for updates.';

create index wallet_pass_registrations_serial_number_idx
  on public.wallet_pass_registrations (serial_number);
create index wallet_pass_registrations_push_token_idx
  on public.wallet_pass_registrations (push_token);

alter table public.wallet_passes enable row level security;
alter table public.wallet_pass_registrations enable row level security;

revoke all on table public.wallet_passes from public, anon, authenticated;
revoke all on table public.wallet_pass_registrations from public, anon, authenticated;
grant all on table public.wallet_passes to service_role;
grant all on table public.wallet_pass_registrations to service_role;
