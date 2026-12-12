// AI scheduling suggestions for DayLedger Pro, run on the server with DayLedger's own Anthropic key
// (users no longer paste their own). The app sends only the anonymised routine summary it already
// shows the user ("Preview what would be sent"); this module re-validates it against an allowlist,
// builds the prompt and calls Anthropic. Nothing is stored: neither the summary nor the answer.

import { HttpError } from "./http.ts";
import { optionalEnv, requireEnv } from "./env.ts";

export const ANTHROPIC_URL = "https://api.anthropic.com/v1/messages";
export const ANTHROPIC_VERSION = "2026-10-21";
export const FALLBACK_BETA = "server-side-fallback-2026-07-01";
export const DEFAULT_MODEL = "claude-opus-5-5";
export const DEFAULT_DAILY_LIMIT = 20;
const UPSTREAM_TIMEOUT_MS = 110_000;
const MAX_PERIOD_MINUTES = 366 * 1_440;
const MAX_SUMMARY_BYTES = 32_768;

export interface AIConfig {
  apiKey: string;
  model: string;
  dailyLimit: number;
}

export function aiConfigFromEnv(): AIConfig {
  const limit = Number(optionalEnv("AI_DAILY_LIMIT") ?? DEFAULT_DAILY_LIMIT);
  if (!Number.isSafeInteger(limit) || limit < 1) {
    throw new Error("AI_DAILY_LIMIT must be a positive integer");
  }
  return {
    apiKey: requireEnv("ANTHROPIC_API_KEY"),
    model: optionalEnv("ANTHROPIC_MODEL") ?? DEFAULT_MODEL,
    dailyLimit: limit,
  };
}

export const SYSTEM_PROMPT =
  `You are the scheduling assistant inside DayLedger, a personal app that logs the places a person \
visits and what they spend. You receive an anonymised summary of their recent routine: the named \
places they visit with typical days and hours, average weekly spending by category, and the times \
they are already busy.

Suggest upcoming calendar events that fit the routine you can see, such as a weekly food shop at \
the usual supermarket and time, or a gym session at their usual hour. Only suggest events \
supported by a repeated pattern in the data (at least two visits), and say which pattern in \
\`reason\`, in one short sentence. Use the place name in the title where it helps \
(for example "Food shop at Tesco").

Rules:
- Every event must start after \`today\` and within \`planningWindowDays\` days.
- Never overlap a \`busy\` block.
- Use the user's time zone, given in \`timeZone\`; write \`start\` as ISO 8601 with a UTC offset.
- \`durationMinutes\` between 5 and 480, based on the typical visit duration.
- At most 8 proposals. Return an empty list if no pattern is strong enough; that is a fine answer.
- Use \`confidence\` "high" only for patterns seen most weeks.`;

/** Structured-output schema. Ranges are validated again on the device (`ProposalParser`). */
export const RESPONSE_SCHEMA = {
  type: "object",
  properties: {
    proposals: {
      type: "array",
      items: {
        type: "object",
        properties: {
          title: { type: "string" },
          start: { type: "string", format: "date-time" },
          durationMinutes: { type: "integer" },
          reason: { type: "string" },
          confidence: { type: "string", enum: ["low", "medium", "high"] },
        },
        required: ["title", "start", "durationMinutes", "reason", "confidence"],
        additionalProperties: false,
      },
    },
  },
  required: ["proposals"],
  additionalProperties: false,
};

// ---------------------------------------------------------------------------------------------
// The summary: only the fields the app's RoutineSummary has, with bounded sizes. Anything else is
// dropped, so the endpoint can't be used as a general-purpose prompt proxy.
// ---------------------------------------------------------------------------------------------

export interface RoutineSummary {
  today: string;
  timeZone: string;
  periodDays: number;
  planningWindowDays: number;
  places: {
    name: string;
    category: string | null;
    visitsInPeriod: number;
    typicalDurationMinutes: number;
    typicalSlots: { weekday: string; hour: number; count: number }[];
  }[];
  spending: { category: string; weeklyAverageRoundedGBP: number }[];
  busy: { start: string; end: string }[];
}

function bad(field: string): never {
  throw new HttpError(400, "invalid_summary", `The routine summary has an invalid ${field}.`);
}

function str(value: unknown, field: string, max: number): string {
  if (typeof value !== "string" || value.length === 0 || value.length > max) bad(field);
  return value;
}

function int(value: unknown, field: string, min: number, max: number): number {
  if (typeof value !== "number" || !Number.isInteger(value) || value < min || value > max) {
    bad(field);
  }
  return value;
}

function list(value: unknown, field: string, max: number): unknown[] {
  if (!Array.isArray(value) || value.length > max) bad(field);
  return value;
}

function obj(value: unknown, field: string): Record<string, unknown> {
  if (typeof value !== "object" || value === null || Array.isArray(value)) bad(field);
  return value as Record<string, unknown>;
}

export function parseSummary(body: Record<string, unknown>): RoutineSummary {
  if (JSON.stringify(body).length > MAX_SUMMARY_BYTES) {
    throw new HttpError(413, "summary_too_large", "The routine summary is too large.");
  }
  const s = obj(body.summary, "summary");
  return {
    today: str(s.today, "today", 40),
    timeZone: str(s.timeZone, "timeZone", 64),
    periodDays: int(s.periodDays, "periodDays", 1, 366),
    planningWindowDays: int(s.planningWindowDays, "planningWindowDays", 1, 60),
    places: list(s.places, "places", 30).map((raw) => {
      const p = obj(raw, "place");
      return {
        name: str(p.name, "place name", 120),
        category: p.category === null || p.category === undefined
          ? null
          : str(p.category, "place category", 80),
        visitsInPeriod: int(p.visitsInPeriod, "visitsInPeriod", 0, 10_000),
        // Multi-day stays (hotels) are real visits; none can outlast the 366-day period.
        typicalDurationMinutes: int(
          p.typicalDurationMinutes,
          "typicalDurationMinutes",
          0,
          MAX_PERIOD_MINUTES,
        ),
        typicalSlots: list(p.typicalSlots, "typicalSlots", 10).map((rawSlot) => {
          const slot = obj(rawSlot, "slot");
          return {
            weekday: str(slot.weekday, "weekday", 12),
            hour: int(slot.hour, "hour", 0, 23),
            count: int(slot.count, "slot count", 0, 10_000),
          };
        }),
      };
    }),
    spending: list(s.spending, "spending", 20).map((raw) => {
      const item = obj(raw, "spending item");
      return {
        category: str(item.category, "spending category", 60),
        weeklyAverageRoundedGBP: int(item.weeklyAverageRoundedGBP, "weekly average", 0, 1_000_000),
      };
    }),
    busy: list(s.busy, "busy", 300).map((raw) => {
      const block = obj(raw, "busy block");
      return { start: str(block.start, "busy start", 40), end: str(block.end, "busy end", 40) };
    }),
  };
}

/** JSON with sorted keys and two-space indentation (what the app's preview shows). */
export function stableStringify(value: unknown): string {
  const sort = (v: unknown): unknown => {
    if (Array.isArray(v)) return v.map(sort);
    if (v && typeof v === "object") {
      return Object.fromEntries(
        Object.keys(v as Record<string, unknown>).sort().map((
          k,
        ) => [k, sort((v as Record<string, unknown>)[k])]),
      );
    }
    return v;
  };
  return JSON.stringify(sort(value), null, 2);
}

export function userMessage(summary: RoutineSummary): string {
  return `Here is my routine summary. Suggest events for the planning window.\n\n${
    stableStringify(summary)
  }`;
}

export function anthropicRequest(summary: RoutineSummary, config: AIConfig): RequestInit {
  return taskRequest(routineTask(summary), config);
}

/** One kind of request: its prompt, the user message and the JSON schema of the answer. */
export interface AITask {
  system: string;
  user: string;
  schema: Record<string, unknown>;
  effort: "low" | "medium";
}

export function routineTask(summary: RoutineSummary): AITask {
  return {
    system: SYSTEM_PROMPT,
    user: userMessage(summary),
    schema: RESPONSE_SCHEMA,
    effort: "medium",
  };
}

export function taskRequest(task: AITask, config: AIConfig): RequestInit {
  return {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "x-api-key": config.apiKey,
      "anthropic-version": ANTHROPIC_VERSION,
      "anthropic-beta": FALLBACK_BETA,
    },
    body: JSON.stringify({
      model: config.model,
      max_tokens: 16_000,
      system: task.system,
      messages: [{ role: "user", content: task.user }],
      output_config: { effort: task.effort, format: { type: "json_schema", schema: task.schema } },
      // If a safety classifier declines, Anthropic retries on a fallback model in the same call.
      fallbacks: "default",
    }),
  };
}

/** Maps Anthropic's answer to the JSON text for the app, or an error the app understands. */
export function interpretAnthropicResponse(status: number, payload: unknown): string {
  if (status === 429) {
    throw new HttpError(503, "provider_busy", "The AI service is busy. Try again shortly.");
  }
  if (status === 529 || status === 503) {
    throw new HttpError(503, "provider_busy", "The AI service is overloaded. Try again shortly.");
  }
  if (status < 200 || status >= 300) {
    // Includes 401/403 (our key): never reported to the app as a sign-in problem.
    throw new HttpError(
      502,
      "provider_error",
      "The AI service returned an error. Try again later.",
    );
  }
  const body = payload as { content?: { type?: string; text?: string }[]; stop_reason?: string };
  if (body?.stop_reason === "refusal") {
    throw new HttpError(422, "refused", "The AI declined this request.");
  }
  if (body?.stop_reason === "max_tokens") {
    throw new HttpError(502, "truncated", "The AI's answer was incomplete. Try again.");
  }
  // Thinking and fallback blocks are skipped; the JSON is in the text block(s).
  const text = (body?.content ?? []).filter((block) => block?.type === "text")
    .map((block) => block.text ?? "").join("");
  if (!text) {
    throw new HttpError(502, "provider_invalid", "The AI service returned no text.");
  }
  return text;
}

// ---------------------------------------------------------------------------------------------
// Spending: questions, the monthly review, budget suggestions and categories for unsorted
// merchants. The app sends an anonymised spending summary (whole pounds per category per month,
// never transactions, accounts or balances) or, for categories, just the merchant names the user
// has seen and chosen to send. Every field is re-validated here, as for the routine.
// ---------------------------------------------------------------------------------------------

export type AIKind = "routine" | "question" | "monthlyReview" | "budgets" | "categories";

export interface SpendingSummary {
  today: string;
  currency: string;
  months: {
    month: string;
    isPartial: boolean;
    totalGBP: number;
    categories: { category: string; amountGBP: number }[];
  }[];
  budgets: { category: string; monthlyGBP: number }[];
}

const MAX_GBP = 10_000_000;
export const MAX_QUESTION_LENGTH = 300;
export const MAX_MERCHANTS = 40;

function badField(field: string): never {
  throw new HttpError(400, "invalid_request", `The request has an invalid ${field}.`);
}

function bool(value: unknown, field: string): boolean {
  if (typeof value !== "boolean") badField(field);
  return value;
}

function monthKey(value: unknown, field: string): string {
  const text = str(value, field, 7);
  if (!/^\d{4}-(0[1-9]|1[0-2])$/.test(text)) badField(field);
  return text;
}

export function parseSpendingSummary(raw: unknown): SpendingSummary {
  const s = obj(raw, "summary");
  return {
    today: str(s.today, "today", 40),
    currency: str(s.currency, "currency", 3),
    months: list(s.months, "months", 13).map((rawMonth) => {
      const m = obj(rawMonth, "month");
      return {
        month: monthKey(m.month, "month"),
        isPartial: bool(m.isPartial, "isPartial"),
        totalGBP: int(m.totalGBP, "month total", 0, MAX_GBP),
        categories: list(m.categories, "categories", 20).map((rawCategory) => {
          const c = obj(rawCategory, "category");
          return {
            category: str(c.category, "category name", 40),
            amountGBP: int(c.amountGBP, "category amount", 0, MAX_GBP),
          };
        }),
      };
    }),
    budgets: list(s.budgets, "budgets", 20).map((rawBudget) => {
      const b = obj(rawBudget, "budget");
      return {
        category: str(b.category, "budget category", 40),
        monthlyGBP: int(b.monthlyGBP, "budget amount", 0, MAX_GBP),
      };
    }),
  };
}

const SPENDING_CONTEXT =
  `You are the money assistant inside DayLedger, a UK personal spending app. \
You receive an anonymised summary of the user's spending: net spend in whole pounds per category \
for each month (the current month has "isPartial": true and is only month-to-date), plus any \
monthly budgets they have set. Transfers between their own accounts and income are not spending \
and are not included. You cannot see individual transactions, merchants, accounts or balances.

Write in plain, friendly British English, use £ amounts, and keep it short. Only state figures \
you can work out from the summary; never invent merchants, dates or transactions. You give \
general information about the user's own spending, not regulated financial advice.`;

export const QUESTION_PROMPT = `${SPENDING_CONTEXT}

Answer the user's question from the summary in at most four sentences. If the summary can't \
answer it (for example it asks about a specific shop, a single day, or anything other than their \
spending), say briefly what you can't see and what you can tell them instead.

\`chart\` picks a small chart the app draws next to your answer from the same summary (you never \
give its numbers). Use "breakdown" when the answer is about how one month's spending splits \
across categories, with \`month\` set to that month ("YYYY-MM"). Use "trend" when the answer is \
about how spending changed over several months, with \`category\` set to the category's name \
exactly as in the summary, or "" for total spending. Otherwise use "none". Leave \`month\` and \
\`category\` as "" when they don't apply.`;

export const REVIEW_PROMPT = `${SPENDING_CONTEXT}

Write a review of the month named in the request, comparing it with the months before it. \
\`headline\` is one sentence with the month's total and how it compares with their usual month. \
\`points\` are two to five short sentences: the biggest changes by category (up or down, with \
amounts), any budget that was exceeded or nearly reached, and one practical, specific suggestion. \
If there are no earlier months to compare with, say so and describe the month on its own.`;

export const BUDGETS_PROMPT = `${SPENDING_CONTEXT}

Suggest a monthly budget for each category with regular spending, based on the finished months \
(ignore the partial month). Make each budget realistic: close to their typical month, rounded to \
a sensible whole number of pounds, slightly below it where spending looks discretionary and has \
been rising. Leave out categories with little or occasional spending. \`reason\` is one short \
sentence based on the figures.`;

export const CATEGORIES_PROMPT = `You sort bank transaction merchant names into spending \
categories for DayLedger, a UK personal spending app. For each merchant name, choose the most \
likely category from the allowed list. If a name is ambiguous, looks like a person's name, or you \
don't recognise it, leave it out rather than guess. Use each merchant name exactly as given.`;

const QUESTION_SCHEMA = {
  type: "object",
  properties: {
    answer: { type: "string" },
    // Only which chart to draw: the app takes its figures from its own summary.
    chart: {
      type: "object",
      properties: {
        kind: { type: "string", enum: ["none", "breakdown", "trend"] },
        month: { type: "string" },
        category: { type: "string" },
      },
      required: ["kind", "month", "category"],
      additionalProperties: false,
    },
  },
  required: ["answer", "chart"],
  additionalProperties: false,
};

const REVIEW_SCHEMA = {
  type: "object",
  properties: {
    headline: { type: "string" },
    points: { type: "array", items: { type: "string" } },
  },
  required: ["headline", "points"],
  additionalProperties: false,
};

const BUDGETS_SCHEMA = {
  type: "object",
  properties: {
    budgets: {
      type: "array",
      items: {
        type: "object",
        properties: {
          category: { type: "string" },
          monthlyGBP: { type: "integer" },
          reason: { type: "string" },
        },
        required: ["category", "monthlyGBP", "reason"],
        additionalProperties: false,
      },
    },
  },
  required: ["budgets"],
  additionalProperties: false,
};

function categoriesSchema(categories: string[]): Record<string, unknown> {
  return {
    type: "object",
    properties: {
      suggestions: {
        type: "array",
        items: {
          type: "object",
          properties: {
            merchant: { type: "string" },
            category: { type: "string", enum: categories },
          },
          required: ["merchant", "category"],
          additionalProperties: false,
        },
      },
    },
    required: ["suggestions"],
    additionalProperties: false,
  };
}

function summaryText(summary: SpendingSummary): string {
  return `My spending summary:\n\n${stableStringify(summary)}`;
}

/** Validates the request body and builds the task for its kind. Throws 400 for anything else. */
export function buildTask(body: Record<string, unknown>): AITask {
  const kind = body.kind ?? "routine";
  switch (kind) {
    case "routine":
      return routineTask(parseSummary(body));
    case "question": {
      const summary = parseSpendingSummary(body.summary);
      const question = str(body.question, "question", MAX_QUESTION_LENGTH).trim();
      if (!question) badField("question");
      return {
        system: QUESTION_PROMPT,
        user: `${summaryText(summary)}\n\nMy question: ${question}`,
        schema: QUESTION_SCHEMA,
        effort: "low",
      };
    }
    case "monthlyReview": {
      const summary = parseSpendingSummary(body.summary);
      const month = monthKey(body.month, "month");
      if (!summary.months.some((m) => m.month === month)) badField("month");
      return {
        system: REVIEW_PROMPT,
        user: `${summaryText(summary)}\n\nReview ${month}.`,
        schema: REVIEW_SCHEMA,
        effort: "low",
      };
    }
    case "budgets": {
      const summary = parseSpendingSummary(body.summary);
      return {
        system: BUDGETS_PROMPT,
        user: `${summaryText(summary)}\n\nSuggest monthly budgets.`,
        schema: BUDGETS_SCHEMA,
        effort: "low",
      };
    }
    case "categories": {
      const merchants = list(body.merchants, "merchants", MAX_MERCHANTS)
        .map((m) => str(m, "merchant", 80));
      const categories = list(body.categories, "categories", 20)
        .map((c) => str(c, "category", 40));
      if (merchants.length === 0) badField("merchants");
      if (categories.length === 0) badField("categories");
      return {
        system: CATEGORIES_PROMPT,
        user: `Allowed categories: ${categories.join(", ")}\n\nMerchant names:\n${
          stableStringify(merchants)
        }`,
        schema: categoriesSchema(categories),
        effort: "low",
      };
    }
    default:
      badField("kind");
  }
}

export interface SuggestDeps {
  isEntitled(userId: string): Promise<boolean>;
  /** Counts one request for today; false when the daily limit is already reached. */
  consumeQuota(userId: string, limit: number): Promise<boolean>;
  fetch: typeof fetch;
}

/** The whole request: entitlement, quota, then the model. Returns the model's JSON text. */
export async function suggest(
  userId: string,
  body: Record<string, unknown>,
  config: AIConfig,
  deps: SuggestDeps,
): Promise<string> {
  // Validated before anything is counted or sent.
  const task = buildTask(body);
  if (!(await deps.isEntitled(userId))) {
    throw new HttpError(403, "not_entitled", "DayLedger AI is part of DayLedger Pro.");
  }
  if (!(await deps.consumeQuota(userId, config.dailyLimit))) {
    throw new HttpError(
      429,
      "daily_limit",
      `You've reached today's limit of ${config.dailyLimit} AI requests. Try again tomorrow.`,
    );
  }
  let response: Response;
  try {
    response = await deps.fetch(ANTHROPIC_URL, {
      ...taskRequest(task, config),
      signal: AbortSignal.timeout(UPSTREAM_TIMEOUT_MS),
    });
  } catch {
    throw new HttpError(503, "provider_busy", "Couldn't reach the AI service. Try again shortly.");
  }
  let payload: unknown = undefined;
  try {
    payload = await response.json();
  } catch {
    // Handled by interpretAnthropicResponse.
  }
  return interpretAnthropicResponse(response.status, payload);
}
