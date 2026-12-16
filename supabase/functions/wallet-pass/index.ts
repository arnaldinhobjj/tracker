// /functions/v1/wallet-pass  (no gateway JWT check: Wallet calls it with its own ApplePass token)
//
// The DayLedger Apple Wallet pass (opt-in, from Settings in the app). It shows a percentage only:
// the budget used this month or one savings goal's progress.
//   POST /pass    (user JWT)  {kind, percent} -> the signed .pkpass
//   POST /update  (user JWT)  {kind, percent} -> stores it and pushes the change to Wallet
//   PassKit's web service: /v1/devices/..., /v1/passes/..., /v1/log
// Needs the WALLET_* secrets (docs/backend-contract.md); until then every route answers 503.

import { handler } from "../_shared/http.ts";
import { adminClient, requireUser } from "../_shared/supabase.ts";
import { pushUpdates, walletConfigFromEnv } from "../_shared/wallet_pass.ts";
import { handleWalletRequest } from "../_shared/wallet_service.ts";
import { SupabaseWalletStore } from "../_shared/wallet_store.ts";

const config = walletConfigFromEnv();

Deno.serve(handler(["GET", "POST", "DELETE"], (req) =>
  handleWalletRequest(req, {
    store: new SupabaseWalletStore(adminClient()),
    config,
    userId: async (request) => (await requireUser(request)).id,
    push: pushUpdates,
  })));
