// POST /functions/v1/ai-suggest  (requires the user's JWT; DayLedger Pro only)
// Body: {"kind"?: "routine" | "question" | "monthlyReview" | "budgets" | "categories", ...}
//   routine (or no kind, older apps): {"summary": <anonymised RoutineSummary>}
//   question: {"summary": <anonymised SpendingSummary>, "question": "<at most 300 characters>"}
//   monthlyReview: {"summary": <SpendingSummary>, "month": "YYYY-MM"}
//   budgets: {"summary": <SpendingSummary>}
//   categories: {"merchants": [<at most 40 names>], "categories": [<allowed category names>]}
// Returns {"text": "<the model's JSON answer>"}; the app validates everything that comes back.
//   For a question the JSON is {"answer": "...", "chart": {"kind": "none" | "breakdown" | "trend",
//   "month": "YYYY-MM" or "", "category": "<name>" or ""}}: the chart names what to draw and the
//   app draws it from its own summary. Older apps read only "answer".
// Uses DayLedger's Anthropic key (ANTHROPIC_API_KEY), limited per user per day (AI_DAILY_LIMIT).
// Nothing is stored except the per-day request count.
// App Attest (APP_ATTEST_MODE): requests carry an assertion over the body from a genuine install.

import { aiConfigFromEnv, suggest } from "../_shared/ai.ts";
import {
  appAttestConfigFromEnv,
  type AttestOutcome,
  checkRequestAttestation,
  withAttestStatus,
} from "../_shared/app_attest.ts";
import { SupabaseAppAttestStore } from "../_shared/app_attest_store.ts";
import { entitlementFromRow } from "../_shared/entitlement.ts";
import { handler, json, readJsonObjectWithRaw } from "../_shared/http.ts";
import { SupabaseSubscriptionStore } from "../_shared/subscription_store.ts";
import { adminClient, requireUser } from "../_shared/supabase.ts";

Deno.serve(handler(["POST"], async (req) => {
  const user = await requireUser(req);
  const { body, raw } = await readJsonObjectWithRaw(req);
  const admin = adminClient();
  const attest = appAttestConfigFromEnv();
  let outcome: AttestOutcome = "disabled";
  if (attest.mode !== "off") {
    // Before the quota is used: an unattested request costs nothing in "enforce" mode.
    outcome = await checkRequestAttestation(req, raw, attest, new SupabaseAppAttestStore(admin));
  }
  const text = await suggest(user.id, body, aiConfigFromEnv(), {
    isEntitled: async (userId) => {
      const row = await new SupabaseSubscriptionStore(admin).getSubscription(userId);
      return entitlementFromRow(row, new Date()).active;
    },
    consumeQuota: async (userId, limit) => {
      const { data, error } = await admin.rpc("consume_ai_quota", {
        p_user_id: userId,
        p_limit: limit,
      });
      if (error) throw error;
      return data === true;
    },
    fetch,
  });
  const response = json({ text });
  response.headers.set("Cache-Control", "no-store");
  return withAttestStatus(response, outcome);
}));
