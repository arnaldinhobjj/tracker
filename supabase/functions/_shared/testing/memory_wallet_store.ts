// In-memory WalletStore for unit tests.

import type { PassKind, PassRow } from "../wallet_pass.ts";
import { changedSince, type WalletStore } from "../wallet_store.ts";

export class MemoryWalletStore implements WalletStore {
  passes = new Map<string, PassRow>(); // by user id
  registrations: { device: string; serial: string; pushToken: string }[] = [];
  private clock = Date.parse("2026-12-16T09:00:00Z");
  private nextSerial = 1;

  passForUser(userId: string): Promise<PassRow | null> {
    return Promise.resolve(this.passes.get(userId) ?? null);
  }

  passBySerial(serial: string): Promise<PassRow | null> {
    return Promise.resolve(
      [...this.passes.values()].find((p) => p.serial_number === serial) ?? null,
    );
  }

  savePass(userId: string, kind: PassKind, percent: number): Promise<PassRow> {
    const existing = this.passes.get(userId);
    this.clock += 60_000;
    const row: PassRow = {
      serial_number: existing?.serial_number ?? `serial-${this.nextSerial++}`,
      authentication_token: existing?.authentication_token ?? "a".repeat(32) + userId,
      kind,
      percent,
      updated_at: new Date(this.clock).toISOString(),
    };
    this.passes.set(userId, row);
    return Promise.resolve(row);
  }

  register(device: string, serial: string, pushToken: string): Promise<boolean> {
    const existing = this.registrations.find((r) => r.device === device && r.serial === serial);
    if (existing) {
      existing.pushToken = pushToken;
      return Promise.resolve(false);
    }
    this.registrations.push({ device, serial, pushToken });
    return Promise.resolve(true);
  }

  unregister(device: string, serial: string): Promise<void> {
    this.registrations = this.registrations.filter((r) =>
      !(r.device === device && r.serial === serial)
    );
    return Promise.resolve();
  }

  async serialsForDevice(device: string, since: string | null) {
    const serials = this.registrations.filter((r) => r.device === device).map((r) => r.serial);
    const passes = [];
    for (const serial of serials) {
      const pass = await this.passBySerial(serial);
      if (pass) passes.push(pass);
    }
    return changedSince(passes, since);
  }

  pushTokens(serial: string): Promise<string[]> {
    return Promise.resolve(
      this.registrations.filter((r) => r.serial === serial).map((r) => r.pushToken),
    );
  }

  removePushTokens(tokens: string[]): Promise<void> {
    this.registrations = this.registrations.filter((r) => !tokens.includes(r.pushToken));
    return Promise.resolve();
  }
}
