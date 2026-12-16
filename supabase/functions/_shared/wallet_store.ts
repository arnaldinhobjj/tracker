// Where Wallet passes and their device registrations are kept (`public.wallet_passes` and
// `public.wallet_pass_registrations`). The function uses the service role; tests use
// `testing/memory_wallet_store.ts`.

import type { SupabaseClient } from "./deps.ts";
import type { PassKind, PassRow } from "./wallet_pass.ts";
import { newAuthenticationToken } from "./wallet_pass.ts";

export interface WalletStore {
  passForUser(userId: string): Promise<PassRow | null>;
  passBySerial(serial: string): Promise<PassRow | null>;
  /** Creates the user's pass, or changes what it shows (keeping its serial and token). */
  savePass(userId: string, kind: PassKind, percent: number): Promise<PassRow>;
  /** True when the device wasn't registered for the pass before. */
  register(device: string, serial: string, pushToken: string): Promise<boolean>;
  unregister(device: string, serial: string): Promise<void>;
  /** The device's passes changed after `since` (an `updated_at` tag), and the newest tag. */
  serialsForDevice(
    device: string,
    since: string | null,
  ): Promise<{ serials: string[]; lastUpdated: string | null }>;
  pushTokens(serial: string): Promise<string[]>;
  removePushTokens(tokens: string[]): Promise<void>;
}

export class SupabaseWalletStore implements WalletStore {
  constructor(private readonly client: SupabaseClient) {}

  async passForUser(userId: string): Promise<PassRow | null> {
    const { data, error } = await this.client.from("wallet_passes").select(
      "serial_number, authentication_token, kind, percent, updated_at",
    ).eq("user_id", userId).maybeSingle();
    if (error) throw error;
    return data as PassRow | null;
  }

  async passBySerial(serial: string): Promise<PassRow | null> {
    const { data, error } = await this.client.from("wallet_passes").select(
      "serial_number, authentication_token, kind, percent, updated_at",
    ).eq("serial_number", serial).maybeSingle();
    if (error) throw error;
    return data as PassRow | null;
  }

  async savePass(userId: string, kind: PassKind, percent: number): Promise<PassRow> {
    const existing = await this.passForUser(userId);
    const { data, error } = await this.client.from("wallet_passes").upsert({
      user_id: userId,
      authentication_token: existing?.authentication_token ?? newAuthenticationToken(),
      kind,
      percent,
    }, { onConflict: "user_id" }).select(
      "serial_number, authentication_token, kind, percent, updated_at",
    ).single();
    if (error) throw error;
    return data as PassRow;
  }

  async register(device: string, serial: string, pushToken: string): Promise<boolean> {
    const { data: existing, error: readError } = await this.client.from(
      "wallet_pass_registrations",
    ).select("serial_number").eq("device_library_id", device).eq("serial_number", serial)
      .maybeSingle();
    if (readError) throw readError;
    const { error } = await this.client.from("wallet_pass_registrations").upsert({
      device_library_id: device,
      serial_number: serial,
      push_token: pushToken,
    }, { onConflict: "device_library_id,serial_number" });
    if (error) throw error;
    return existing === null;
  }

  async unregister(device: string, serial: string): Promise<void> {
    const { error } = await this.client.from("wallet_pass_registrations").delete()
      .eq("device_library_id", device).eq("serial_number", serial);
    if (error) throw error;
  }

  async serialsForDevice(
    device: string,
    since: string | null,
  ): Promise<{ serials: string[]; lastUpdated: string | null }> {
    const { data, error } = await this.client.from("wallet_pass_registrations").select(
      "wallet_passes(serial_number, updated_at)",
    ).eq("device_library_id", device);
    if (error) throw error;
    const passes = (data ?? []).flatMap((row) => {
      const pass = (row as { wallet_passes: unknown }).wallet_passes;
      return (Array.isArray(pass) ? pass : pass ? [pass] : []) as {
        serial_number: string;
        updated_at: string;
      }[];
    });
    return changedSince(passes, since);
  }

  async pushTokens(serial: string): Promise<string[]> {
    const { data, error } = await this.client.from("wallet_pass_registrations").select(
      "push_token",
    ).eq("serial_number", serial);
    if (error) throw error;
    return [...new Set((data ?? []).map((row) => (row as { push_token: string }).push_token))];
  }

  async removePushTokens(tokens: string[]): Promise<void> {
    if (tokens.length === 0) return;
    const { error } = await this.client.from("wallet_pass_registrations").delete().in(
      "push_token",
      tokens,
    );
    if (error) throw error;
  }
}

/** The passes updated after `since` (all of them without one), and the newest update time. */
export function changedSince(
  passes: { serial_number: string; updated_at: string }[],
  since: string | null,
): { serials: string[]; lastUpdated: string | null } {
  const sinceTime = since ? Date.parse(since) : NaN;
  const changed = passes.filter((p) =>
    Number.isNaN(sinceTime) || Date.parse(p.updated_at) > sinceTime
  );
  const newest = passes.map((p) => p.updated_at).sort((a, b) => Date.parse(b) - Date.parse(a))[0];
  return { serials: changed.map((p) => p.serial_number), lastUpdated: newest ?? null };
}
