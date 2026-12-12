// POST /functions/v1/usage  (anon key, checked by the gateway; never a user session)
// Opt-in anonymous usage counts, sent only by installs whose user switched them on.
// Body: {"install_id": "<random uuid>", "app_version": "1.4",
//        "events": [{"step": "bank_connected", "day": "2026-12-11"}]}  ->  {"stored": true}
//    ("paywall_shown" and "trial_started" may add "variant": "a" or "b", the paywall the install saw)
//    or {"install_id": "<random uuid>", "forget": true}                ->  {"forgotten": true}
// Stores exactly those fields (see usage.ts): no user, no IP address, no time of day.

import type { SupabaseClient } from "../_shared/deps.ts";
import { handler, json, readJsonObject } from "../_shared/http.ts";
import { adminClient } from "../_shared/supabase.ts";
import { handleUsage, type UsageRow, type UsageStore } from "./usage.ts";

class SupabaseUsageStore implements UsageStore {
  constructor(private readonly db: SupabaseClient) {}

  async save(rows: UsageRow[]): Promise<void> {
    const { error } = await this.db
      .from("usage_events")
      .upsert(rows, { onConflict: "install_id,step", ignoreDuplicates: true });
    if (error) throw error;
  }

  async forget(installId: string): Promise<void> {
    const { error } = await this.db.from("usage_events").delete().eq("install_id", installId);
    if (error) throw error;
  }
}

Deno.serve(handler(["POST"], async (req) => {
  const body = await readJsonObject(req);
  const response = json(await handleUsage(body, new SupabaseUsageStore(adminClient())));
  response.headers.set("Cache-Control", "no-store");
  return response;
}));
