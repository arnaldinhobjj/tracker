// Opt-in anonymous usage counts: the whole of what the `usage` function accepts and stores.
// A request is refused unless it is exactly an install number with either a list of the five
// known steps and the day each was reached plus the app version, or a request to forget that
// install number. "paywall_shown" and "trial_started" may also carry the paywall variant the
// install saw ("a" or "b"), so the two paywalls can be compared; no other step can. Unknown fields are refused rather than ignored, so the app can never start
// sending more than this by accident.

import { HttpError } from "../_shared/http.ts";

export const USAGE_STEPS = [
  "onboarding_reached",
  "bank_connected",
  "paywall_shown",
  "trial_started",
  "subscription_started",
] as const;

export type UsageStep = typeof USAGE_STEPS[number];

export const PAYWALL_VARIANTS = ["a", "b"] as const;

export type PaywallVariant = typeof PAYWALL_VARIANTS[number];

/** The only steps that can carry a paywall variant. */
export const VARIANT_STEPS: readonly UsageStep[] = ["paywall_shown", "trial_started"];

export interface UsageRow {
  install_id: string;
  step: UsageStep;
  /** UTC calendar day, yyyy-mm-dd. */
  day: string;
  app_version: string;
  /** The paywall variant, only on the steps in VARIANT_STEPS and only when the app sent one. */
  variant?: PaywallVariant;
}

export interface UsageStore {
  /** Stores each row unless the install already has that step (the first day wins). */
  save(rows: UsageRow[]): Promise<void>;
  /** Deletes every row of the install. */
  forget(installId: string): Promise<void>;
}

export type UsageRequest =
  | { kind: "events"; rows: UsageRow[] }
  | { kind: "forget"; installId: string };

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const VERSION = /^[0-9]{1,4}(\.[0-9]{1,4}){0,3}$/;
const DAY = /^[0-9]{4}-[0-9]{2}-[0-9]{2}$/;
const EARLIEST_DAY = "2026-01-01";

function invalid(message: string): HttpError {
  return new HttpError(400, "invalid_usage", message);
}

function onlyKeys(object: Record<string, unknown>, allowed: string[]): boolean {
  return Object.keys(object).every((key) => allowed.includes(key));
}

function isRealDay(day: string): boolean {
  if (!DAY.test(day)) return false;
  const date = new Date(`${day}T00:00:00Z`);
  return !Number.isNaN(date.getTime()) && date.toISOString().slice(0, 10) === day;
}

/** Validates a request body. Throws a 400 `invalid_usage` for anything unexpected. */
export function parseUsageRequest(body: Record<string, unknown>, now: Date): UsageRequest {
  const rawId = body.install_id;
  if (typeof rawId !== "string" || !UUID.test(rawId.toLowerCase())) {
    throw invalid("install_id must be a UUID.");
  }
  const installId = rawId.toLowerCase();

  if ("forget" in body) {
    if (body.forget !== true || !onlyKeys(body, ["install_id", "forget"])) {
      throw invalid("A forget request carries only install_id and forget: true.");
    }
    return { kind: "forget", installId };
  }

  if (!onlyKeys(body, ["install_id", "app_version", "events"])) {
    throw invalid("Only install_id, app_version and events are accepted.");
  }
  const appVersion = body.app_version;
  if (typeof appVersion !== "string" || !VERSION.test(appVersion)) {
    throw invalid("app_version must look like 1.4 or 1.4.2.");
  }
  const events = body.events;
  if (!Array.isArray(events) || events.length < 1 || events.length > USAGE_STEPS.length) {
    throw invalid(`events must hold 1 to ${USAGE_STEPS.length} items.`);
  }

  // A day can't be in the future; allow one day for clocks ahead of the server.
  const latestDay = new Date(now.getTime() + 24 * 3600_000).toISOString().slice(0, 10);
  const seen = new Set<string>();
  const rows = events.map((event): UsageRow => {
    if (typeof event !== "object" || event === null || Array.isArray(event)) {
      throw invalid("Each event must be an object.");
    }
    const item = event as Record<string, unknown>;
    if (!onlyKeys(item, ["step", "day", "variant"])) {
      throw invalid("An event carries only step, day and variant.");
    }
    const step = item.step;
    if (typeof step !== "string" || !(USAGE_STEPS as readonly string[]).includes(step)) {
      throw invalid("Unknown step.");
    }
    if (seen.has(step)) {
      throw invalid("A step can appear once.");
    }
    seen.add(step);
    const day = item.day;
    if (typeof day !== "string" || !isRealDay(day) || day < EARLIEST_DAY || day > latestDay) {
      throw invalid("day must be a calendar day (yyyy-mm-dd) that isn't in the future.");
    }
    const row: UsageRow = {
      install_id: installId,
      step: step as UsageStep,
      day,
      app_version: appVersion,
    };
    if ("variant" in item) {
      const variant = item.variant;
      if (!VARIANT_STEPS.includes(row.step)) {
        throw invalid("Only paywall_shown and trial_started carry a variant.");
      }
      if (
        typeof variant !== "string" || !(PAYWALL_VARIANTS as readonly string[]).includes(variant)
      ) {
        throw invalid("variant must be a or b.");
      }
      row.variant = variant as PaywallVariant;
    }
    return row;
  });
  return { kind: "events", rows };
}

export async function handleUsage(
  body: Record<string, unknown>,
  store: UsageStore,
  now: Date = new Date(),
): Promise<Record<string, unknown>> {
  const request = parseUsageRequest(body, now);
  if (request.kind === "forget") {
    await store.forget(request.installId);
    return { forgotten: true };
  }
  await store.save(request.rows);
  return { stored: true };
}
