import { assert, assertEquals } from "./test_deps.ts";
import { forge, unzipSync } from "./deps.ts";
import { HttpError } from "./http.ts";
import {
  applePassToken,
  buildPkpass,
  manifest,
  passJson,
  type PassRow,
  route,
  sameToken,
  sign,
  validPercent,
  type WalletConfig,
} from "./wallet_pass.ts";
import { handleWalletRequest, type WalletDeps } from "./wallet_service.ts";
import { MemoryWalletStore } from "./testing/memory_wallet_store.ts";

/** A throwaway RSA certificate standing in for the Pass Type ID certificate and the WWDR one. */
function testConfig(): WalletConfig {
  const keys = forge.pki.rsa.generateKeyPair(1024);
  const cert = forge.pki.createCertificate();
  cert.publicKey = keys.publicKey;
  cert.serialNumber = "01";
  cert.validity.notBefore = new Date(Date.now() - 86_400_000);
  cert.validity.notAfter = new Date(Date.now() + 86_400_000);
  const attrs = [{ name: "commonName", value: "Pass Type ID: pass.app.dayledger.test" }];
  cert.setSubject(attrs);
  cert.setIssuer(attrs);
  cert.sign(keys.privateKey, forge.md.sha256.create());
  const pem = forge.pki.certificateToPem(cert);
  return {
    passTypeIdentifier: "pass.app.dayledger.test",
    teamIdentifier: "TEAM123456",
    certificatePem: pem,
    privateKeyPem: forge.pki.privateKeyToPem(keys.privateKey),
    wwdrPem: pem,
    webServiceURL: "https://example.supabase.co/functions/v1/wallet-pass",
  };
}

const config = testConfig();
const row: PassRow = {
  serial_number: "serial-1",
  authentication_token: "t".repeat(64),
  kind: "budget",
  percent: 64,
  updated_at: "2026-12-16T09:00:00.000Z",
};

Deno.test("the pass shows a percentage and no amount", () => {
  const pass = passJson(row, config) as {
    generic: { primaryFields: { label: string; value: string }[] };
    webServiceURL: string;
    authenticationToken: string;
  };
  assertEquals(pass.generic.primaryFields[0].value, "64%");
  assertEquals(pass.generic.primaryFields[0].label, "BUDGET USED THIS MONTH");
  assertEquals(pass.authenticationToken, row.authentication_token);
  assert(!JSON.stringify(pass).includes("£"));
  const goal = passJson({ ...row, kind: "goal", percent: 30 }, config) as typeof pass;
  assertEquals(goal.generic.primaryFields[0].label, "SAVINGS GOAL");
});

Deno.test("percentages: whole numbers, budgets can pass 100, goals can't", () => {
  assertEquals(validPercent("budget", 120), 120);
  assertEquals(validPercent("goal", 120), undefined);
  assertEquals(validPercent("goal", 12.5), undefined);
  assertEquals(validPercent("budget", -1), undefined);
  assertEquals(validPercent("budget", "50"), undefined);
});

Deno.test("the .pkpass holds the files, a manifest of their SHA-1s and a signature over it", async () => {
  const bytes = await buildPkpass(row, config);
  const files = unzipSync(bytes);
  for (
    const name of ["pass.json", "icon.png", "icon@2x.png", "logo.png", "manifest.json", "signature"]
  ) {
    assert(files[name], `missing ${name}`);
  }
  const listed = JSON.parse(new TextDecoder().decode(files["manifest.json"]));
  const { "manifest.json": _m, signature: _s, ...content } = files;
  assertEquals(JSON.parse(new TextDecoder().decode(await manifest(content))), listed);
  // The signature parses as PKCS #7 signed data carrying the certificate.
  let der = "";
  for (const b of files.signature) der += String.fromCharCode(b);
  const p7 = forge.pkcs7.messageFromAsn1(forge.asn1.fromDer(der)) as { certificates: unknown[] };
  assert(p7.certificates.length >= 1);
});

Deno.test("signing gives DER bytes", () => {
  const signature = sign(new TextEncoder().encode("{}"), config);
  assertEquals(signature[0], 0x30);
});

Deno.test("routes", () => {
  assertEquals(route("/wallet-pass/pass"), { kind: "create" });
  assertEquals(route("/functions/v1/wallet-pass/update"), { kind: "update" });
  assertEquals(route("/wallet-pass/v1/devices/dev1/registrations/pass.x/s1"), {
    kind: "register",
    device: "dev1",
    passType: "pass.x",
    serial: "s1",
  });
  assertEquals(route("/wallet-pass/v1/devices/dev1/registrations/pass.x"), {
    kind: "serials",
    device: "dev1",
    passType: "pass.x",
  });
  assertEquals(route("/wallet-pass/v1/passes/pass.x/s1"), {
    kind: "latest",
    passType: "pass.x",
    serial: "s1",
  });
  assertEquals(route("/wallet-pass/v1/log"), { kind: "log" });
  assertEquals(route("/wallet-pass/other"), undefined);
});

Deno.test("ApplePass tokens", () => {
  const req = new Request("https://x/", { headers: { Authorization: "ApplePass abc123" } });
  assertEquals(applePassToken(req), "abc123");
  assertEquals(applePassToken(new Request("https://x/")), undefined);
  assert(sameToken("abc", "abc"));
  assert(!sameToken("abc", "abd"));
  assert(!sameToken("abc", "abcd"));
});

// MARK: - The web service

function deps(store: MemoryWalletStore, pushed: string[][] = [], gone: string[] = []): WalletDeps {
  return {
    store,
    config,
    userId: (req) => {
      const auth = req.headers.get("Authorization") ?? "";
      if (!auth.startsWith("Bearer ")) throw new HttpError(401, "unauthorized", "Sign in.");
      return Promise.resolve(auth.slice(7));
    },
    push: (tokens) => {
      pushed.push(tokens);
      return Promise.resolve(gone);
    },
    pkpass: (r) => Promise.resolve(new TextEncoder().encode(`${r.kind}:${r.percent}`)),
  };
}

const base = "https://example.supabase.co/functions/v1/wallet-pass";

function appRequest(path: string, body: unknown, user = "user-1"): Request {
  return new Request(base + path, {
    method: "POST",
    headers: { Authorization: `Bearer ${user}`, "Content-Type": "application/json" },
    body: JSON.stringify(body),
  });
}

Deno.test("the app gets a pass, Wallet registers, and an update pushes to it", async () => {
  const store = new MemoryWalletStore();
  const pushed: string[][] = [];
  const d = deps(store, pushed);

  const created = await handleWalletRequest(
    appRequest("/pass", { kind: "budget", percent: 40 }),
    d,
  );
  assertEquals(created.headers.get("Content-Type"), "application/vnd.apple.pkpass");
  assertEquals(await created.text(), "budget:40");
  const pass = (await store.passForUser("user-1"))!;

  const wallet = { Authorization: `ApplePass ${pass.authentication_token}` };
  const registerPath =
    `/v1/devices/dev1/registrations/${config.passTypeIdentifier}/${pass.serial_number}`;
  const registered = await handleWalletRequest(
    new Request(base + registerPath, {
      method: "POST",
      headers: wallet,
      body: JSON.stringify({ pushToken: "push1" }),
    }),
    d,
  );
  assertEquals(registered.status, 201);
  const again = await handleWalletRequest(
    new Request(base + registerPath, {
      method: "POST",
      headers: wallet,
      body: JSON.stringify({ pushToken: "push1" }),
    }),
    d,
  );
  assertEquals(again.status, 200);

  // The same figure again: nothing pushed.
  const same = await handleWalletRequest(appRequest("/update", { kind: "budget", percent: 40 }), d);
  assertEquals(await same.json(), { updated: false, devices: 1 });
  assertEquals(pushed.length, 0);

  const changed = await handleWalletRequest(
    appRequest("/update", { kind: "budget", percent: 55 }),
    d,
  );
  assertEquals(await changed.json(), { updated: true, devices: 1 });
  assertEquals(pushed, [["push1"]]);

  // Wallet asks what changed, then fetches the pass.
  const serials = await handleWalletRequest(
    new Request(
      `${base}/v1/devices/dev1/registrations/${config.passTypeIdentifier}?passesUpdatedSince=${
        encodeURIComponent(pass.updated_at)
      }`,
    ),
    d,
  );
  const listed = await serials.json();
  assertEquals(listed.serialNumbers, [pass.serial_number]);
  const latest = await handleWalletRequest(
    new Request(`${base}/v1/passes/${config.passTypeIdentifier}/${pass.serial_number}`, {
      headers: wallet,
    }),
    d,
  );
  assertEquals(await latest.text(), "budget:55");

  // Nothing newer than the last tag: 204.
  const none = await handleWalletRequest(
    new Request(
      `${base}/v1/devices/dev1/registrations/${config.passTypeIdentifier}?passesUpdatedSince=${
        encodeURIComponent(listed.lastUpdated)
      }`,
    ),
    d,
  );
  assertEquals(none.status, 204);

  // Removed from Wallet.
  const removed = await handleWalletRequest(
    new Request(base + registerPath, { method: "DELETE", headers: wallet }),
    d,
  );
  assertEquals(removed.status, 200);
  assertEquals(store.registrations.length, 0);
});

Deno.test("Wallet calls without the pass's token are refused", async () => {
  const store = new MemoryWalletStore();
  const d = deps(store);
  await handleWalletRequest(appRequest("/pass", { kind: "goal", percent: 10 }), d);
  const pass = (await store.passForUser("user-1"))!;
  const wrong = await handleWalletRequest(
    new Request(`${base}/v1/passes/${config.passTypeIdentifier}/${pass.serial_number}`, {
      headers: { Authorization: "ApplePass wrong" },
    }),
    d,
  );
  assertEquals(wrong.status, 401);
  const otherType = await handleWalletRequest(
    new Request(`${base}/v1/passes/pass.someone.else/${pass.serial_number}`, {
      headers: { Authorization: `ApplePass ${pass.authentication_token}` },
    }),
    d,
  );
  assertEquals(otherType.status, 404);
});

Deno.test("gone push tokens are removed", async () => {
  const store = new MemoryWalletStore();
  const d = deps(store, [], ["push1"]);
  await handleWalletRequest(appRequest("/pass", { kind: "budget", percent: 10 }), d);
  const pass = (await store.passForUser("user-1"))!;
  await store.register("dev1", pass.serial_number, "push1");
  const response = await handleWalletRequest(
    appRequest("/update", { kind: "budget", percent: 20 }),
    d,
  );
  assertEquals(await response.json(), { updated: true, devices: 0 });
  assertEquals(store.registrations.length, 0);
});

Deno.test("bad app requests and a missing configuration", async () => {
  const store = new MemoryWalletStore();
  const d = deps(store);
  let error: unknown;
  try {
    await handleWalletRequest(appRequest("/pass", { kind: "goal", percent: 150 }), d);
  } catch (e) {
    error = e;
  }
  assertEquals((error as HttpError).code, "invalid_percent");
  try {
    await handleWalletRequest(appRequest("/pass", { kind: "budget", percent: 10 }), {
      ...d,
      config: undefined,
    });
  } catch (e) {
    error = e;
  }
  assertEquals((error as HttpError).status, 503);
  // Without a pass yet, an update does nothing.
  const update = await handleWalletRequest(
    appRequest("/update", { kind: "budget", percent: 10 }),
    d,
  );
  assertEquals(await update.json(), { updated: false, devices: 0 });
});
