import { assertEquals, assertRejects, assertThrows } from "../_shared/test_deps.ts";
import { HttpError } from "../_shared/http.ts";
import { handleUsage, parseUsageRequest, type UsageRow, type UsageStore } from "./usage.ts";

const NOW = new Date("2026-12-11T20:00:00Z");
const ID = "0b8f6f0e-1c1d-4f6e-9a57-0d7f3a1c2b3d";

class MemoryUsageStore implements UsageStore {
  rows: UsageRow[] = [];

  save(rows: UsageRow[]): Promise<void> {
    for (const row of rows) {
      const exists = this.rows.some((r) => r.install_id === row.install_id && r.step === row.step);
      if (!exists) this.rows.push(row);
    }
    return Promise.resolve();
  }

  forget(installId: string): Promise<void> {
    this.rows = this.rows.filter((row) => row.install_id !== installId);
    return Promise.resolve();
  }
}

function events(...items: [string, string][]): Record<string, unknown> {
  return {
    install_id: ID,
    app_version: "1.4",
    events: items.map(([step, day]) => ({ step, day })),
  };
}

function refused(body: Record<string, unknown>) {
  const error = assertThrows(() => parseUsageRequest(body, NOW), HttpError);
  assertEquals(error.status, 400);
  assertEquals(error.code, "invalid_usage");
}

Deno.test("stores a step name, a day, the app version and the install number, nothing else", async () => {
  const store = new MemoryUsageStore();
  const result = await handleUsage(
    events(["onboarding_reached", "2026-12-01"], ["bank_connected", "2026-12-11"]),
    store,
    NOW,
  );
  assertEquals(result, { stored: true });
  assertEquals(store.rows, [
    { install_id: ID, step: "onboarding_reached", day: "2026-12-01", app_version: "1.4" },
    { install_id: ID, step: "bank_connected", day: "2026-12-11", app_version: "1.4" },
  ]);
});

Deno.test("all five steps are accepted and a repeat keeps the first day", async () => {
  const store = new MemoryUsageStore();
  await handleUsage(
    events(
      ["onboarding_reached", "2026-12-01"],
      ["bank_connected", "2026-12-02"],
      ["paywall_shown", "2026-12-03"],
      ["trial_started", "2026-12-03"],
      ["subscription_started", "2026-12-10"],
    ),
    store,
    NOW,
  );
  await handleUsage(events(["paywall_shown", "2026-12-09"]), store, NOW);
  assertEquals(store.rows.length, 5);
  assertEquals(store.rows.find((row) => row.step === "paywall_shown")?.day, "2026-12-03");
});

Deno.test("the install number is stored in lower case", () => {
  const request = parseUsageRequest(
    { ...events(["paywall_shown", "2026-12-11"]), install_id: ID.toUpperCase() },
    NOW,
  );
  assertEquals(request.kind === "events" && request.rows[0].install_id, ID);
});

Deno.test("anything beyond the documented fields is refused", () => {
  refused({ ...events(["paywall_shown", "2026-12-11"]), amount: 12.5 });
  refused({ ...events(["paywall_shown", "2026-12-11"]), user_id: ID });
  refused({
    install_id: ID,
    app_version: "1.4",
    events: [{ step: "paywall_shown", day: "2026-12-11", merchant: "Tesco" }],
  });
  refused({
    install_id: ID,
    app_version: "1.4",
    events: [{ step: "paywall_shown", day: "2026-12-11T20:15:00Z" }],
  });
});

Deno.test("unknown steps, repeats, bad days and bad versions are refused", () => {
  refused(events(["opened_insights", "2026-12-11"]));
  refused(events(["paywall_shown", "2026-12-10"], ["paywall_shown", "2026-12-11"]));
  refused(events(["paywall_shown", "2026-02-30"]));
  refused(events(["paywall_shown", "2026-12-13"]));
  refused(events(["paywall_shown", "2025-12-31"]));
  refused(events());
  refused({ ...events(["paywall_shown", "2026-12-11"]), app_version: "1.4 (iPhone15,2)" });
  refused({ ...events(["paywall_shown", "2026-12-11"]), install_id: "someone@example.com" });
  refused({ app_version: "1.4", events: [{ step: "paywall_shown", day: "2026-12-11" }] });
  refused({ install_id: ID, app_version: "1.4", events: ["paywall_shown"] });
});

Deno.test("tomorrow is accepted for a phone whose clock is ahead", () => {
  assertEquals(parseUsageRequest(events(["paywall_shown", "2026-12-12"]), NOW).kind, "events");
});

Deno.test("forget deletes every row of that install and leaves the others", async () => {
  const store = new MemoryUsageStore();
  const other = "11111111-2222-4333-8444-555555555555";
  await handleUsage(events(["paywall_shown", "2026-12-11"]), store, NOW);
  await handleUsage(
    { ...events(["paywall_shown", "2026-12-11"]), install_id: other },
    store,
    NOW,
  );

  assertEquals(await handleUsage({ install_id: ID, forget: true }, store, NOW), {
    forgotten: true,
  });
  assertEquals(store.rows.map((row) => row.install_id), [other]);
});

Deno.test("a forget request with anything else in it is refused", async () => {
  refused({ install_id: ID, forget: false });
  refused({ install_id: ID, forget: true, app_version: "1.4" });
  await assertRejects(
    () => handleUsage({ forget: true }, new MemoryUsageStore(), NOW),
    HttpError,
  );
});
