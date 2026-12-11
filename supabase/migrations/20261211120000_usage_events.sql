-- Opt-in anonymous usage counts, written only by the `usage` Edge Function for installs whose
-- user switched "Share anonymous usage counts" on (off by default).
-- One row per install and step: which of five steps was reached, on which UTC day, with the app
-- version. install_id is a random number the app makes for this purpose only; there is no user
-- id, no device id, no IP address and no time of day, and no column to hold one.
-- Service role only: clients have no access to the table.

create table public.usage_events (
  install_id uuid not null,
  step text not null check (step in (
    'onboarding_reached', 'bank_connected', 'paywall_shown', 'trial_started', 'subscription_started'
  )),
  day date not null,
  app_version text not null check (app_version ~ '^[0-9]{1,4}(\.[0-9]{1,4}){0,3}$'),
  primary key (install_id, step)
);

comment on table public.usage_events is
  'Opt-in anonymous usage counts: step and day per random install number. Not linked to accounts.';

create index usage_events_step_day_idx on public.usage_events (step, day);

revoke all on table public.usage_events from public, anon, authenticated;
grant all on table public.usage_events to service_role;

alter table public.usage_events enable row level security;
-- No policies: only the service role (bypassrls) touches it.
