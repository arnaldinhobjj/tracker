-- Paywall experiment (two paywalls, A and B): the opt-in usage counts record which paywall an
-- install saw with its "paywall shown" and "trial started" steps, so the two can be compared.
-- The variant is a single letter drawn at random on the device; it says nothing about the user.
-- Every other step has no variant, and rows sent by older app versions have none either.

alter table public.usage_events
  add column variant text check (variant in ('a', 'b')),
  add constraint usage_events_variant_step_check
    check (variant is null or step in ('paywall_shown', 'trial_started'));

comment on column public.usage_events.variant is
  'Paywall experiment variant (a or b) on paywall_shown and trial_started only; null otherwise.';
