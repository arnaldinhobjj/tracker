// The wallet-pass function's request handling, with its dependencies passed in so the tests can
// run it against an in-memory store. See docs/backend-contract.md, "wallet-pass".

import { HttpError, json, readJsonObject } from "./http.ts";
import {
  applePassToken,
  buildPkpass,
  type PassRow,
  route,
  sameToken,
  validKind,
  validPercent,
  type WalletConfig,
} from "./wallet_pass.ts";
import type { WalletStore } from "./wallet_store.ts";

export interface WalletDeps {
  store: WalletStore;
  config: WalletConfig | undefined;
  /** The signed-in user's id from the request's bearer token (throws a 401 otherwise). */
  userId: (req: Request) => Promise<string>;
  /** Sends the update pushes; returns the push tokens that are gone. */
  push: (tokens: string[], config: WalletConfig) => Promise<string[]>;
  /** Packs and signs a pass. */
  pkpass?: (row: PassRow, config: WalletConfig) => Promise<Uint8Array>;
}

const pkpassType = "application/vnd.apple.pkpass";

function pkpassResponse(bytes: Uint8Array, row: PassRow): Response {
  return new Response(bytes.slice(), {
    headers: {
      "Content-Type": pkpassType,
      "Last-Modified": new Date(row.updated_at).toUTCString(),
    },
  });
}

/** The pass the app asked for: kind and whole-number percent from the JSON body. */
async function readContent(req: Request): Promise<{ kind: "budget" | "goal"; percent: number }> {
  const body = await readJsonObject(req);
  const kind = validKind(body.kind);
  if (!kind) throw new HttpError(400, "invalid_kind", 'kind must be "budget" or "goal".');
  const percent = validPercent(kind, body.percent);
  if (percent === undefined) {
    throw new HttpError(400, "invalid_percent", "percent must be a whole number in range.");
  }
  return { kind, percent };
}

export async function handleWalletRequest(req: Request, deps: WalletDeps): Promise<Response> {
  const config = deps.config;
  const found = route(new URL(req.url).pathname);
  if (!found) throw new HttpError(404, "not_found", "No such Wallet route.");
  if (!config) {
    throw new HttpError(503, "wallet_not_configured", "Apple Wallet passes aren't available yet.");
  }
  const pack = deps.pkpass ?? ((row: PassRow, c: WalletConfig) => buildPkpass(row, c));

  switch (found.kind) {
    // From the app, as the signed-in user.
    case "create": {
      requireMethod(req, "POST");
      const userId = await deps.userId(req);
      const { kind, percent } = await readContent(req);
      const row = await deps.store.savePass(userId, kind, percent);
      return pkpassResponse(await pack(row, config), row);
    }
    case "update": {
      requireMethod(req, "POST");
      const userId = await deps.userId(req);
      const { kind, percent } = await readContent(req);
      const existing = await deps.store.passForUser(userId);
      if (!existing) return json({ updated: false, devices: 0 });
      if (existing.kind === kind && existing.percent === percent) {
        return json({
          updated: false,
          devices: (await deps.store.pushTokens(existing.serial_number)).length,
        });
      }
      const row = await deps.store.savePass(userId, kind, percent);
      const tokens = await deps.store.pushTokens(row.serial_number);
      const gone = await deps.push(tokens, config);
      await deps.store.removePushTokens(gone);
      return json({ updated: true, devices: tokens.length - gone.length });
    }

    // PassKit's web service, called by Wallet.
    case "register": {
      if (found.passType !== config.passTypeIdentifier) return new Response(null, { status: 404 });
      const row = await deps.store.passBySerial(found.serial);
      if (!row || !authorised(req, row)) return new Response(null, { status: 401 });
      if (req.method === "DELETE") {
        await deps.store.unregister(found.device, found.serial);
        return new Response(null, { status: 200 });
      }
      requireMethod(req, "POST");
      const body = await readJsonObject(req);
      if (typeof body.pushToken !== "string" || body.pushToken.length === 0) {
        throw new HttpError(400, "invalid_push_token", "pushToken is required.");
      }
      const created = await deps.store.register(found.device, found.serial, body.pushToken);
      return new Response(null, { status: created ? 201 : 200 });
    }
    case "serials": {
      requireMethod(req, "GET");
      if (found.passType !== config.passTypeIdentifier) return new Response(null, { status: 404 });
      const since = new URL(req.url).searchParams.get("passesUpdatedSince");
      const { serials, lastUpdated } = await deps.store.serialsForDevice(found.device, since);
      if (serials.length === 0) return new Response(null, { status: 204 });
      return json({ serialNumbers: serials, lastUpdated });
    }
    case "latest": {
      requireMethod(req, "GET");
      if (found.passType !== config.passTypeIdentifier) return new Response(null, { status: 404 });
      const row = await deps.store.passBySerial(found.serial);
      if (!row || !authorised(req, row)) return new Response(null, { status: 401 });
      const since = req.headers.get("If-Modified-Since");
      if (since && Date.parse(since) >= Math.floor(Date.parse(row.updated_at) / 1000) * 1000) {
        return new Response(null, { status: 304 });
      }
      return pkpassResponse(await pack(row, config), row);
    }
    case "log": {
      requireMethod(req, "POST");
      const body = await readJsonObject(req);
      const logs = Array.isArray(body.logs) ? body.logs.slice(0, 20) : [];
      for (const line of logs) console.warn("Wallet log:", String(line).slice(0, 500));
      return new Response(null, { status: 200 });
    }
  }
}

function authorised(req: Request, row: PassRow): boolean {
  const token = applePassToken(req);
  return token !== undefined && sameToken(token, row.authentication_token);
}

function requireMethod(req: Request, method: string): void {
  if (req.method !== method) {
    throw new HttpError(405, "method_not_allowed", `Use ${method}.`);
  }
}
