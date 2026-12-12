import { assertEquals, assertThrows } from "../_shared/test_deps.ts";
import { HttpError } from "../_shared/http.ts";
import { parseUsageRequest } from "./usage.ts";

const NOW = new Date("2026-12-11T20:00:00Z");
const ID = "0b8f6f0e-1c1d-4f6e-9a57-0d7f3a1c2b3d";

function withEvents(...events: Record<string, unknown>[]): Record<string, unknown> {
  return { install_id: ID, app_version: "1.4", events };
}

function refused(body: Record<string, unknown>) {
  const error = assertThrows(() => parseUsageRequest(body, NOW), HttpError);
  assertEquals(error.status, 400);
  assertEquals(error.code, "invalid_usage");
}

Deno.test("paywall shown and trial started can carry the paywall variant", () => {
  const request = parseUsageRequest(
    withEvents(
      { step: "paywall_shown", day: "2026-12-10", variant: "b" },
      { step: "trial_started", day: "2026-12-11", variant: "a" },
      { step: "bank_connected", day: "2026-12-11" },
    ),
    NOW,
  );
  assertEquals(request.kind === "events" && request.rows, [
    { install_id: ID, step: "paywall_shown", day: "2026-12-10", app_version: "1.4", variant: "b" },
    { install_id: ID, step: "trial_started", day: "2026-12-11", app_version: "1.4", variant: "a" },
    { install_id: ID, step: "bank_connected", day: "2026-12-11", app_version: "1.4" },
  ]);
});

Deno.test("a step without a variant stores none", () => {
  const request = parseUsageRequest(withEvents({ step: "paywall_shown", day: "2026-12-11" }), NOW);
  assertEquals(request.kind === "events" && "variant" in request.rows[0], false);
});

Deno.test("other steps can't carry a variant", () => {
  for (const step of ["onboarding_reached", "bank_connected", "subscription_started"]) {
    refused(withEvents({ step, day: "2026-12-11", variant: "a" }));
  }
});

Deno.test("only variants a and b are accepted", () => {
  for (const variant of ["c", "A", "", null, 1, ["a"], "a someone@example.com"]) {
    refused(withEvents({ step: "paywall_shown", day: "2026-12-11", variant }));
  }
});
