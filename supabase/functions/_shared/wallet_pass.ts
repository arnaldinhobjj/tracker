// The DayLedger Apple Wallet pass: what it shows, how it is packed and signed, and the parts of
// PassKit's web service that need no database (routes, the ApplePass header).
//
// The pass shows a percentage only, never an amount: either the budget used this month or how
// far one savings goal has got. Goal names never reach the server (goals are end-to-end
// encrypted), so a goal pass says "Savings goal".

import { forge, zipSync } from "./deps.ts";
import { optionalEnv } from "./env.ts";
import { passImages } from "./wallet_pass_images.ts";

export type PassKind = "budget" | "goal";

/** One user's pass, as stored in `public.wallet_passes`. */
export interface PassRow {
  serial_number: string;
  authentication_token: string;
  kind: PassKind;
  percent: number;
  updated_at: string;
}

/** The secrets a signed pass needs. Missing until Arnaldo sets them (see backend-contract.md). */
export interface WalletConfig {
  passTypeIdentifier: string;
  teamIdentifier: string;
  /** The Pass Type ID certificate (PEM). */
  certificatePem: string;
  /** Its private key (PEM, unencrypted). */
  privateKeyPem: string;
  /** Apple's WWDR intermediate certificate (G4, PEM). */
  wwdrPem: string;
  /** Where Wallet reaches this function: `https://<project>.supabase.co/functions/v1/wallet-pass`. */
  webServiceURL: string;
}

/** Nil until every Wallet secret is set: the function then answers 503 `wallet_not_configured`. */
export function walletConfigFromEnv(): WalletConfig | undefined {
  const passTypeIdentifier = optionalEnv("WALLET_PASS_TYPE_ID");
  const teamIdentifier = optionalEnv("WALLET_TEAM_ID");
  const certificatePem = optionalEnv("WALLET_PASS_CERTIFICATE");
  const privateKeyPem = optionalEnv("WALLET_PASS_PRIVATE_KEY");
  const wwdrPem = optionalEnv("WALLET_WWDR_CERTIFICATE");
  const base = optionalEnv("SUPABASE_URL");
  if (
    !passTypeIdentifier || !teamIdentifier || !certificatePem || !privateKeyPem || !wwdrPem || !base
  ) {
    return undefined;
  }
  const webServiceURL = optionalEnv("WALLET_WEB_SERVICE_URL") ??
    `${base.replace(/\/+$/, "")}/functions/v1/wallet-pass`;
  return {
    passTypeIdentifier,
    teamIdentifier,
    certificatePem,
    privateKeyPem,
    wwdrPem,
    webServiceURL,
  };
}

/** Budget used can pass 100% (over budget); a goal stops at 100%. Whole numbers only. */
export function validPercent(kind: PassKind, value: unknown): number | undefined {
  if (typeof value !== "number" || !Number.isInteger(value) || value < 0) return undefined;
  const max = kind === "goal" ? 100 : 999;
  return value > max ? undefined : value;
}

export function validKind(value: unknown): PassKind | undefined {
  return value === "budget" || value === "goal" ? value : undefined;
}

/** pass.json for a row. */
export function passJson(row: PassRow, config: WalletConfig): Record<string, unknown> {
  const label = row.kind === "budget" ? "BUDGET USED THIS MONTH" : "SAVINGS GOAL";
  const change = row.kind === "budget" ? "Budget used this month: %@" : "Savings goal: %@";
  return {
    formatVersion: 1,
    passTypeIdentifier: config.passTypeIdentifier,
    teamIdentifier: config.teamIdentifier,
    serialNumber: row.serial_number,
    authenticationToken: row.authentication_token,
    webServiceURL: config.webServiceURL,
    organizationName: "DayLedger",
    description: row.kind === "budget" ? "DayLedger budget" : "DayLedger savings goal",
    logoText: "DayLedger",
    foregroundColor: "rgb(255, 255, 255)",
    labelColor: "rgb(208, 240, 229)",
    backgroundColor: "rgb(20, 126, 101)",
    sharingProhibited: true,
    generic: {
      primaryFields: [
        { key: "percent", label, value: `${row.percent}%`, changeMessage: change },
      ],
      secondaryFields: [
        {
          key: "updated",
          label: "UPDATED",
          value: row.updated_at,
          dateStyle: "PKDateStyleMedium",
          timeStyle: "PKDateStyleShort",
        },
      ],
      backFields: [
        {
          key: "about",
          label: "About this pass",
          value: "It shows a percentage only, never an amount, and updates after DayLedger " +
            "refreshes your spending. Remove it from Wallet at any time; Settings in DayLedger " +
            "can add it again.",
        },
      ],
    },
  };
}

const encoder = new TextEncoder();

async function sha1Hex(bytes: Uint8Array): Promise<string> {
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-1", bytes.slice()));
  return Array.from(digest, (b) => b.toString(16).padStart(2, "0")).join("");
}

function fromBase64(text: string): Uint8Array {
  return Uint8Array.from(atob(text), (c) => c.charCodeAt(0));
}

/** The pass's files before signing: pass.json and the images. */
export function passFiles(row: PassRow, config: WalletConfig): Record<string, Uint8Array> {
  const files: Record<string, Uint8Array> = {
    "pass.json": encoder.encode(JSON.stringify(passJson(row, config))),
  };
  for (const [name, data] of Object.entries(passImages)) files[name] = fromBase64(data);
  return files;
}

/** manifest.json: each file's SHA-1, as PassKit requires. */
export async function manifest(files: Record<string, Uint8Array>): Promise<Uint8Array> {
  const hashes: Record<string, string> = {};
  for (const name of Object.keys(files).sort()) hashes[name] = await sha1Hex(files[name]);
  return encoder.encode(JSON.stringify(hashes));
}

/** A detached PKCS #7 signature of the manifest, with the WWDR certificate in the chain. */
export function sign(
  manifestBytes: Uint8Array,
  config: WalletConfig,
  now = new Date(),
): Uint8Array {
  const certificate = forge.pki.certificateFromPem(config.certificatePem);
  const wwdr = forge.pki.certificateFromPem(config.wwdrPem);
  const key = forge.pki.privateKeyFromPem(config.privateKeyPem);
  const p7 = forge.pkcs7.createSignedData();
  p7.content = forge.util.createBuffer(binaryString(manifestBytes));
  p7.addCertificate(certificate);
  p7.addCertificate(wwdr);
  p7.addSigner({
    key,
    certificate,
    digestAlgorithm: forge.pki.oids.sha256,
    authenticatedAttributes: [
      { type: forge.pki.oids.contentType, value: forge.pki.oids.data },
      { type: forge.pki.oids.messageDigest },
      // forge's types say string; it accepts and needs a Date here.
      { type: forge.pki.oids.signingTime, value: now as unknown as string },
    ],
  });
  p7.sign({ detached: true });
  const der = forge.asn1.toDer(p7.toAsn1()).getBytes();
  return Uint8Array.from(der, (c: string) => c.charCodeAt(0));
}

function binaryString(bytes: Uint8Array): string {
  let out = "";
  for (const b of bytes) out += String.fromCharCode(b);
  return out;
}

/** The signed .pkpass (a zip of the files, manifest.json and signature). */
export async function buildPkpass(
  row: PassRow,
  config: WalletConfig,
  signer: (manifest: Uint8Array) => Uint8Array = (m) => sign(m, config),
): Promise<Uint8Array> {
  const files = passFiles(row, config);
  const manifestBytes = await manifest(files);
  return zipSync({
    ...files,
    "manifest.json": manifestBytes,
    "signature": signer(manifestBytes),
  });
}

// MARK: - Routes

export type Route =
  | { kind: "create" }
  | { kind: "update" }
  | { kind: "register"; device: string; passType: string; serial: string }
  | { kind: "serials"; device: string; passType: string }
  | { kind: "latest"; passType: string; serial: string }
  | { kind: "log" };

/**
 * The route for a request path. Supabase passes the whole path
 * (`/wallet-pass/v1/devices/...`, or with `/functions/v1` in front when called directly), so
 * everything up to and including `wallet-pass` is dropped.
 */
export function route(pathname: string): Route | undefined {
  const at = pathname.indexOf("/wallet-pass");
  if (at < 0) return undefined;
  const parts = pathname.slice(at + "/wallet-pass".length).split("/").filter((p) => p.length > 0)
    .map(decodeURIComponent);
  if (parts.length === 1 && parts[0] === "pass") return { kind: "create" };
  if (parts.length === 1 && parts[0] === "update") return { kind: "update" };
  if (parts[0] !== "v1") return undefined;
  if (parts.length === 6 && parts[1] === "devices" && parts[3] === "registrations") {
    return { kind: "register", device: parts[2], passType: parts[4], serial: parts[5] };
  }
  if (parts.length === 5 && parts[1] === "devices" && parts[3] === "registrations") {
    return { kind: "serials", device: parts[2], passType: parts[4] };
  }
  if (parts.length === 4 && parts[1] === "passes") {
    return { kind: "latest", passType: parts[2], serial: parts[3] };
  }
  if (parts.length === 2 && parts[1] === "log") return { kind: "log" };
  return undefined;
}

/** The token in `Authorization: ApplePass <token>`, which Wallet sends for one pass. */
export function applePassToken(req: Request): string | undefined {
  const match = /^ApplePass\s+(\S+)$/.exec((req.headers.get("Authorization") ?? "").trim());
  return match?.[1];
}

/** A new authentication token: 32 random bytes as hex (PassKit asks for at least 16 characters). */
export function newAuthenticationToken(): string {
  const bytes = crypto.getRandomValues(new Uint8Array(32));
  return Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
}

/** Equal-time comparison, so a wrong token can't be guessed a character at a time. */
export function sameToken(a: string, b: string): boolean {
  const x = encoder.encode(a);
  const y = encoder.encode(b);
  if (x.length !== y.length) return false;
  let diff = 0;
  for (let i = 0; i < x.length; i++) diff |= x[i] ^ y[i];
  return diff === 0;
}

/**
 * Tells Wallet on each device that a pass changed (an empty APNs push with the pass type as the
 * topic, sent with the pass certificate). Returns the push tokens Apple says are gone (410), so
 * their registrations can be removed. Best-effort: a failure is logged, never thrown.
 */
export async function pushUpdates(
  pushTokens: string[],
  config: WalletConfig,
): Promise<string[]> {
  if (pushTokens.length === 0) return [];
  let client: Deno.HttpClient;
  try {
    client = Deno.createHttpClient({ cert: config.certificatePem, key: config.privateKeyPem });
  } catch (error) {
    console.error("Wallet push: no client certificate support", error);
    return [];
  }
  const gone: string[] = [];
  try {
    for (const token of pushTokens) {
      try {
        const response = await fetch(`https://api.push.apple.com/3/device/${token}`, {
          method: "POST",
          headers: { "apns-topic": config.passTypeIdentifier },
          body: "{}",
          client,
        });
        if (response.status === 410) gone.push(token);
        else if (!response.ok) {
          console.error("Wallet push failed", response.status, await response.text());
        } else await response.body?.cancel();
      } catch (error) {
        console.error("Wallet push failed", error);
      }
    }
  } finally {
    client.close();
  }
  return gone;
}
