# DayLedger backend contract

The single source of truth shared by the Supabase backend (`supabase/`) and the iOS app.
Change it here first, then on both sides.

## Decisions

- **Backend:** Supabase (Postgres, Auth, Edge Functions). EU or UK region recommended.
- **Login:** email + password, Sign in with Apple, Google — all via Supabase Auth (GoTrue).
- **Payments:** App Store auto-renewable subscription, verified by our own Edge Functions
  (App Store Server API + App Store Server Notifications V2). No RevenueCat, no Stripe.
- **Products:** group "DayLedger Pro", both at the same level (one per Apple ID at a time):
  `app.dayledger.pro.monthly` at £4.99/month and `app.dayledger.pro.yearly` at £39.99/year, each
  with a 7-day free trial as the introductory offer (one per Apple ID per group, managed by
  Apple). The yearly plan can also carry a win-back offer (£19.99 for the first year) and the
  group a one-month-free offer code. The backend accepts exactly the IDs in
  `functions/_shared/entitlement.ts` (`PRO_PRODUCT_IDS`); anything else is 400 `unknown_product`.
- **Local-first:** the app works without an account (Today, widgets, bank connections, Places,
  calendar diary). An account and DayLedger Pro unlock cloud sync and AI suggestions.
- **Cloud data:** transactions, savings goals and the user's own categories sync to the user's
  account; visits only when the user turns on visit sync (account-wide setting, off by default);
  settings always. Transactions, visits, savings goals and custom categories are **end-to-end encrypted** on the device (see "Encryption"): the server stores ciphertext only.
  Also protected by TLS, Supabase at-rest encryption and row-level security. **Bank, Google and
  AI tokens/keys never leave the device** (Keychain only) and have no table.
- **Account balances:** the app reads each connected account's and card's balance from
  TrueLayer (`GET /data/v1/accounts/{id}/balance`, `GET /data/v1/cards/{id}/balance`) after a
  bank sync, at most every 15 minutes, and keeps the latest balance plus about 120 days of daily
  history on the device only (UserDefaults, wiped with "Delete all my data"). Balances have **no
  table, are never synced**, and stay out of widgets, exports and AI requests. A card's
  `current` balance is what is owed and counts against the total.
- **TrueLayer client secret:** lives only in the `truelayer-token` function's secrets. Release
  builds of the app never contain it.
- **Gating:** reading your own data needs a signed-in account; *writing* synced data needs an
  active entitlement (trial, active or grace period). Lapsed users can still read and delete.

## Database (schema `public`)

All user tables have `user_id uuid not null references auth.users(id) on delete cascade`,
RLS enabled, and policies using `(select auth.uid()) = user_id`. `updated_at` is always set by
a `before insert or update` trigger to `now()` (clients never set it; it is the sync cursor).
Deletes from the app are soft (`deleted_at`), so other devices learn about them.

### `profiles`
| column | type | notes |
|---|---|---|
| id | uuid pk | = auth.users.id, cascade |
| email | text | copied from auth.users |
| display_name | text null | |
| created_at, updated_at | timestamptz | |

Created by an `after insert on auth.users` trigger (security definer, `search_path = ''`).
Client: select/update own row.

### `transactions` — pk `(user_id, id)`

Current app versions write `id`, `key_id`, `payload` and `deleted_at`, and send every other
column as an explicit null. The plaintext columns are only filled by app versions from before
end-to-end encryption ("legacy rows"); see "Encryption".

| column | type | notes |
|---|---|---|
| id | text | app's transaction id (`<accountID>:<bankTxID>`) |
| key_id | text null | fingerprint of the sealing key, 32 lowercase hex; set iff `payload` is |
| payload | text null | sealed content, `v1.<base64 AES-GCM combined>`, ≤ 16 KiB |
| account_id | text null | legacy only |
| merchant | text null | legacy only |
| raw_description | text null | legacy only |
| amount_minor | bigint null | legacy only; pence, always positive |
| currency | char(3) null | legacy only; e.g. `GBP` |
| direction | text null | legacy only; check in (`debit`, `credit`) |
| bank_category | text null | legacy only |
| category | text null | legacy only; SpendCategory raw value (`groceries`, `eatingOut`, `coffee`, `transport`, `shopping`, `bills`, `entertainment`, `health`, `travel`, `cash`, `transfer`, `income`, `other`) — no check constraint, so new categories don't need a migration |
| occurred_at | timestamptz null | legacy only |
| has_time | boolean null | legacy only |
| is_pending | boolean null | legacy only |
| updated_at | timestamptz | trigger-set |
| deleted_at | timestamptz null | soft delete |

Index: `(user_id, updated_at)`, `(user_id, occurred_at desc)` (the latter only covers legacy rows).
Constraints: a row is either encrypted (`payload` + `key_id`, every plaintext column null) or a
complete legacy row.

### `visits` — pk `(user_id, id)`

Only written when visit sync is on. Same shape rules as `transactions`.

| column | type |
|---|---|
| id | text (UUID string from the app) |
| key_id, payload | text null (encrypted rows) |
| arrival | timestamptz null (legacy only) |
| departure | timestamptz null (legacy only) |
| latitude, longitude | double precision null (legacy only) |
| place_name, place_category | text null (legacy only) |
| is_named_place, is_resolved | boolean null (legacy only) |
| calendar_event_id, calendar_content_hash | text null (legacy only; never read) |
| calendar_synced_at | timestamptz null (legacy only; never read) |
| updated_at | timestamptz (trigger) |
| deleted_at | timestamptz null |

Index: `(user_id, updated_at)`.

### `savings_goals` — pk `(user_id, id)`

Goals have only ever been encrypted, so there are no plaintext columns and no legacy row shape.

| column | type |
|---|---|
| id | text (UUID string from the app, 1 to 128 characters) |
| key_id | text not null (32 lowercase hex characters) |
| payload | text not null (sealed `GoalSyncContent`, at most 16384 characters) |
| updated_at | timestamptz (trigger) |
| deleted_at | timestamptz null |

Index: `(user_id, updated_at)`. RLS as for `transactions`: select own; insert and update own
with an active entitlement; delete own always. A deleted goal is a row with `deleted_at` set
whose payload is an empty goal (no name, zero amounts), so nothing of it stays in the account.

### `custom_categories` — pk `(user_id, id)`

The categories the user makes. Only ever encrypted, like `savings_goals`.

| column | type |
|---|---|
| id | text (`custom-` and a lowercase UUID: the value payments, budgets and rules store as their category) |
| key_id | text not null (32 lowercase hex characters) |
| payload | text not null (sealed `CustomCategorySyncContent`, at most 4096 characters) |
| updated_at | timestamptz (trigger) |
| deleted_at | timestamptz null |

Index: `(user_id, updated_at)`. RLS as for `transactions`. A deleted category is a row with
`deleted_at` set whose payload is an empty category (no name), so nothing of it stays in the
account.

### `merchant_renames` — pk `user_id`

The names the user gave merchants ("AMZN Mktp" shown as "Amazon"). One row per user, only ever
encrypted, so the server can't read a name or tell which merchants were renamed.

| column | type |
|---|---|
| key_id | text not null (32 lowercase hex characters) |
| payload | text not null (sealed `MerchantRenamesSyncContent`, at most 65536 characters) |
| updated_at | timestamptz (trigger) |

The sealed content maps each merchant's normalised name to its latest change (`name`, or none
when the rename was taken away, and `changedAt`). Each device merges by merchant, the newer
change winning, and upserts the whole row on `user_id`. RLS as for `custom_categories`.

### `sync_keys` — pk `user_id`
| column | type | notes |
|---|---|---|
| key_id | text | fingerprint of the account's sync key (the key itself never reaches the server) |
| created_at | timestamptz | |

Insert-once (`ON CONFLICT DO NOTHING`; no update policy) so two devices can't register
competing keys. Select/insert/delete own row; no entitlement needed. Deleting it (with the
user's transactions, visits, savings goals and custom categories) is how a user starts encryption over.

### `sync_key_recovery` — pk `user_id`
| column | type | notes |
|---|---|---|
| key_id | text | the key this copy unlocks; `(user_id, key_id)` references `sync_keys` (cascade) |
| wrapped_key | text | the sync key sealed with the user's recovery key: `v1.<base64>` |
| updated_at | timestamptz | set on every replace |

One row per user, replaced (upsert `merge-duplicates`) when the user makes a new recovery key.
Select/insert/update/delete own row; no entitlement needed. Starting over (deleting the
`sync_keys` row) deletes it too, so a copy always belongs to the account's current key.

### `user_settings` — pk `user_id`
| column | type | notes |
|---|---|---|
| settings | jsonb | `{"locationLogging":bool,"calendarWriting":bool,"onlyNamedPlaces":bool,"minimumVisitMinutes":int,"aiAssistant":bool,"visitSync":bool,"retentionDays":int?}` — a missing `visitSync` (older app versions) means off; a missing or non-positive `retentionDays` means keep everything |
| updated_at | timestamptz | trigger |

### `subscriptions` — pk `user_id`
| column | type | notes |
|---|---|---|
| original_transaction_id | text unique | |
| product_id | text | |
| status | text | check in (`trial`,`active`,`grace_period`,`billing_retry`,`expired`,`revoked`,`refunded`) |
| expires_at | timestamptz | for `grace_period`: the grace period expiry |
| is_trial | boolean | |
| auto_renew | boolean | |
| environment | text | `Sandbox` / `Production` |
| app_account_token | uuid null | = user id |
| latest_transaction_id | text | |
| updated_at | timestamptz | trigger |

Client: **select own row only**. All writes by Edge Functions with the service role.

### `app_store_notifications` — pk `notification_uuid`
Audit + idempotency log of every verified notification (`notification_type`, `subtype`,
`original_transaction_id`, `signed_date`, `received_at`, `payload jsonb`). No client access.

### `ai_usage` — pk `(user_id, day)`
| column | type | notes |
|---|---|---|
| day | date | UTC day |
| requests | integer | DayLedger AI requests that day (all kinds) |

Service role only (RLS on, no policies, no client grants). Erased with the account (cascade).
`public.consume_ai_quota(p_user_id uuid, p_limit int) returns boolean` atomically counts one
request and returns true, or returns false (counting nothing) when the limit is reached. Execute
granted to `service_role` only.

### `app_attest_keys` — pk `key_id`; `app_attest_challenges` — pk `challenge`
App Attest keys of DayLedger installs (`public_key` base64 SPKI, `sign_count`, `environment`
production/development) and one-time registration challenges (`expires_at`, 5 minutes). No user
data. Service role only (RLS on, no policies, no client grants).
`public.consume_app_attest_challenge(p_challenge text) returns boolean` deletes the challenge and
returns true once if it hadn't expired. `public.advance_app_attest_counter(p_key_id text,
p_counter bigint) returns boolean` stores a higher counter atomically (false for a replay).

### `usage_events` — pk `(install_id, step)`
Opt-in anonymous usage counts (off by default in the app).
| column | type | notes |
|---|---|---|
| install_id | uuid | random, made by the app when the user opts in; not an account or device id |
| step | text | `onboarding_reached`, `bank_connected`, `paywall_shown`, `trial_started` or `subscription_started` |
| day | date | UTC day the step was first reached |
| app_version | text | e.g. `1.4` |

No user id, IP address or time of day, and no link to any other table. Service role only (RLS on,
no policies, no client grants); written by the `usage` function.

### `wallet_passes` — pk `user_id`; `wallet_pass_registrations` — pk `(device_library_id, serial_number)`
One Apple Wallet pass per user (opt-in, added from Settings in the app). It shows a percentage
only, never an amount.
| column | type | notes |
|---|---|---|
| user_id | uuid | the owner; the pass goes when the account is deleted |
| serial_number | uuid | the pass's PassKit serial, unique |
| authentication_token | text | 64 hex characters; Wallet sends it as `Authorization: ApplePass <token>` |
| kind | text | `budget` (budget used this month) or `goal` (one savings goal's progress, without its name) |
| percent | integer | whole number, 0 to 100 (a budget can go to 999) |
| updated_at | timestamptz | set by the server; the pass's "last modified" and update tag |

`wallet_pass_registrations` holds each device that added the pass, with the `push_token` Wallet
gave it (removed when Apple says the token is gone). Both tables are service role only (RLS on,
no policies, no client grants); written by the `wallet-pass` function.

### `public.has_active_entitlement() returns boolean`
`security definer`, stable, `search_path = ''`. True when the caller's `subscriptions` row
has status in (`trial`,`active`,`grace_period`) and `expires_at > now()`. Used by the insert/
update RLS policies on `transactions`, `visits`, `savings_goals`, `custom_categories`, `merchant_renames`, `user_settings`, and callable by the app via
`POST /rest/v1/rpc/has_active_entitlement`.

## Edge Functions (`/functions/v1/...`)

All responses are JSON. Errors: `{"error": "<code>", "message": "<human text>"}` with a 4xx/5xx.

### `POST verify-subscription` (requires user JWT)
Request: `{"signedTransaction": "<JWS from StoreKit 2 Transaction.jwsRepresentation>"}`

1. Verify the JWS: `x5c` chain to Apple Root CA - G3 (bundled), ES256 signature.
2. Check `bundleId == APPLE_BUNDLE_ID` (else 403 `bundle_mismatch`), that it is an
   auto-renewable subscription (else 400 `not_a_subscription`) for a Pro product (else 400
   `unknown_product`), and that `appAccountToken`, when present, is the auth user id (the app
   always buys with `appAccountToken = user id`). Mismatch → 403 `account_mismatch`.
   A subscription with **no** `appAccountToken` (started outside the app, e.g. an offer code
   redeemed in the App Store) is linked to the signed-in caller. `original_transaction_id` is
   unique, so once one account holds it, another account sending it gets 409
   `subscription_in_use`.
3. Ask the App Store Server API for the latest status of `originalTransactionId`
   (`GET /inApps/v1/subscriptions/{transactionId}`, production then sandbox on 404), when the
   API key secrets are configured; otherwise trust the verified transaction alone.
4. Upsert `subscriptions`; return the entitlement:

Response 200: `{"active":true,"status":"trial","expiresAt":"2026-11-25T10:00:00Z","isTrial":true,"productId":"app.dayledger.pro.monthly"}`

### `GET entitlement` (requires user JWT)
Returns the same entitlement shape from the caller's `subscriptions` row
(`{"active":false,"status":"none",...}` when there is none).

### `POST app-store-notifications` (no JWT; called by Apple)
Body: `{"signedPayload": "<JWS>"}` (App Store Server Notifications V2). Verify, dedupe by
`notificationUUID`, decode `signedTransactionInfo`/`signedRenewalInfo`, map to `status`, find
the user by `appAccountToken` (fallback: `original_transaction_id`), upsert. Always 200 once
verified and stored (also for unknown users, so Apple stops retrying); 400 on bad signature.

Status mapping: `SUBSCRIBED`/`DID_RENEW` → `active` (or `trial` when `offerType == 1`);
`DID_FAIL_TO_RENEW` + `GRACE_PERIOD` → `grace_period`, else `billing_retry`;
`EXPIRED`/`GRACE_PERIOD_EXPIRED` → `expired`; `REVOKE` → `revoked`; `REFUND` → `refunded`;
`DID_CHANGE_RENEWAL_STATUS` → update `auto_renew` only.

### `POST delete-account` (requires user JWT)
Deletes the auth user with the admin API (cascades to every table). 200 `{"deleted":true}`.
The app then wipes local data and signs out. (Apple requires in-app account deletion; the
App Store subscription itself must be cancelled by the user in Settings — the app says so.)

### `POST truelayer-token` (anon key or user JWT, checked by the gateway)
Exchanges or refreshes TrueLayer tokens with the client secret, which only this function has.
No DayLedger account needed (bank connections are free and local). Tokens pass through; they
are never stored or logged.

Request: `{"grant_type":"authorization_code","code":"..."}` or
`{"grant_type":"refresh_token","refresh_token":"..."}`.

- 200: `{"access_token","refresh_token","expires_in","token_type","scope"}` (only these fields).
- 4xx from TrueLayer: same status with TrueLayer's OAuth error, e.g. 400 `{"error":"invalid_grant"}`
  (the app asks the user to reconnect). TrueLayer's 401 (our client credentials rejected) is
  returned as 400 so the app never mistakes it for an expired DayLedger session.
- 400 `invalid_request` / `unsupported_grant_type` for a bad body; 502 `upstream_unavailable`
  when TrueLayer can't be reached or fails.

### `POST ai-suggest` (requires user JWT; DayLedger Pro)
Request (≤ 32 KiB), by `kind`:

| `kind` | Body | Answer JSON (`text`) |
| --- | --- | --- |
| `routine` (or absent: app versions before DayLedger AI for spending) | `{"summary": <RoutineSummary>}` | `{"proposals":[{title,start,durationMinutes,reason,confidence}]}` |
| `question` | `{"summary": <SpendingSummary>, "question": "<1–300 chars>"}` | `{"answer": "…"}` |
| `monthlyReview` | `{"summary": <SpendingSummary>, "month": "YYYY-MM"}` (a month in the summary) | `{"headline": "…", "points": ["…"]}` |
| `budgets` | `{"summary": <SpendingSummary>}` | `{"budgets":[{category, monthlyGBP, reason}]}` |
| `categories` | `{"merchants": [≤ 40 names], "categories": [≤ 20 allowed names]}` | `{"suggestions":[{merchant, category}]}` (category limited to the allowed names) |

`SpendingSummary` is `{today, currency, months: [≤ 13 {month: "YYYY-MM", isPartial, totalGBP,
categories: [≤ 20 {category, amountGBP}]}], budgets: [≤ 20 {category, monthlyGBP}]}` (whole
pounds). The function keeps only each kind's known fields, with bounded sizes, so it can't be used
as a general prompt proxy; builds that kind's prompt and JSON schema; and calls Anthropic with
`ANTHROPIC_API_KEY`. Every kind counts against the same daily limit. Nothing is stored except the
per-day count.

- 200: `{"text": "<the model's JSON, as above>"}`. The app validates everything in it.
- 400 `invalid_summary` (routine) / `invalid_request` (other kinds, or an unknown `kind`),
  413 `summary_too_large`
- 403 `not_entitled` (no active subscription)
- 429 `daily_limit` (`AI_DAILY_LIMIT` requests per user per UTC day; the request is counted
  before calling Anthropic)
- 422 `refused` (the model declined), 502 `truncated` / `provider_invalid` / `provider_error`,
  503 `provider_busy` (Anthropic rate-limited, overloaded or unreachable; Anthropic's own 401/403
  never reach the app as such)

### `POST app-attest` (anon key or user JWT, checked by the gateway)
- `{"action":"challenge"}` → 200 `{"challenge":"<base64url>"}` (one use, 5 minutes).
- `{"action":"register","keyId":"<base64>","attestation":"<base64 CBOR>","challenge":"..."}` →
  200 `{"registered":true}`. The attestation (from `DCAppAttestService.attestKey` with
  clientDataHash = SHA-256 of the challenge) must chain to Apple's App Attestation root (bundled,
  pinned by fingerprint), carry the nonce SHA-256(authData ‖ clientDataHash), be for
  `APP_ATTEST_APP_ID` with counter 0 and the production environment (development too with
  `APP_ATTEST_ALLOW_DEVELOPMENT=true`), and its key must hash to `keyId`.
- 400 `invalid_challenge` (unknown, used or expired), 400 `attestation_invalid`,
  503 `attestation_disabled` (`APP_ATTEST_MODE=off` or no `APP_ATTEST_APP_ID`).

**Attested requests** (`truelayer-token`, `ai-suggest`): headers `X-DayLedger-Attest-Key`
(the key ID) and `X-DayLedger-Attest-Assertion` (base64 CBOR from
`DCAppAttestService.generateAssertion` with clientDataHash = SHA-256 of the exact request body).
The signature must verify with the stored key and the counter must be higher than the stored one.
With `APP_ATTEST_MODE=enforce` anything else is refused with 401 `attestation_required` (no
headers), `attest_key_unknown` (the app registers a new key and retries once) or
`attestation_invalid`. In `report` mode the request goes ahead; when the key is unknown or the
signature invalid the response carries `X-DayLedger-Attest: register`, and the app registers a
new key for the next request.

### `POST usage` (anon key, checked by the gateway; the app never sends a user session)
Opt-in anonymous usage counts. Called only when the user has switched them on.
- `{"install_id":"<uuid>","app_version":"1.4","events":[{"step":"bank_connected","day":"2026-12-11"}]}`
  → 200 `{"stored":true}`. 1 to 5 events, each one of the five steps (once per request) with the
  UTC day it was first reached (not in the future). A step already stored for the install keeps
  its first day.
- `{"install_id":"<uuid>","forget":true}` → 200 `{"forgotten":true}`: deletes every row of that
  install (sent when the user switches the counts off or deletes all their data).
- 400 `invalid_usage` for anything else, including any extra field.

### `wallet-pass` (no gateway JWT check: Wallet uses the pass's own token)
The app's routes need the user's access token (`Authorization: Bearer`), checked in the function:
- `POST /functions/v1/wallet-pass/pass` `{"kind":"budget"|"goal","percent":64}` → 200 with the
  signed pass (`application/vnd.apple.pkpass`). Creates the user's pass, or changes what it shows
  and keeps its serial and token.
- `POST /functions/v1/wallet-pass/update` with the same body → 200 `{"updated":bool,"devices":n}`.
  When the percentage or kind changed, it stores it and sends an empty APNs push (topic: the pass
  type ID, sent with the pass certificate) to every registered device. `updated` is false when
  nothing changed or the user has no pass.
- 400 `invalid_kind` or `invalid_percent`; 401 without a valid user.

PassKit's web service (the pass's `webServiceURL` is `<SUPABASE_URL>/functions/v1/wallet-pass`):
- `POST /v1/devices/<device>/registrations/<passType>/<serial>` `{"pushToken":"…"}` → 201 new,
  200 already registered. `DELETE` on the same path → 200.
- `GET /v1/devices/<device>/registrations/<passType>?passesUpdatedSince=<tag>` → 200
  `{"serialNumbers":[…],"lastUpdated":"<tag>"}`, or 204 when nothing changed.
- `GET /v1/passes/<passType>/<serial>` → 200 the latest pass, 304 when `If-Modified-Since` is
  current.
- `POST /v1/log` `{"logs":[…]}` → 200 (logged).
- 401 when the `ApplePass` token doesn't match the pass, 404 for another pass type.

Every route answers 503 `wallet_not_configured` until the `WALLET_*` secrets are set.

### Function secrets
`APPLE_BUNDLE_ID`, `APPLE_ISSUER_ID`, `APPLE_KEY_ID`, `APPLE_PRIVATE_KEY` (App Store Connect
API key, .p8 contents), `APPLE_APP_APPLE_ID` (numeric, production only).
`ANTHROPIC_API_KEY` (required by `ai-suggest`), `ANTHROPIC_MODEL` (default `claude-opus-5-5`),
`AI_DAILY_LIMIT` (default 20).
`APP_ATTEST_APP_ID` (`<Team ID>.<bundle id>`; App Attest is off without it), `APP_ATTEST_MODE`
(`off`, `report` (default) or `enforce`), `APP_ATTEST_ALLOW_DEVELOPMENT` (`true` to accept
development keys).
`TRUELAYER_CLIENT_ID`, `TRUELAYER_CLIENT_SECRET`, `TRUELAYER_ENVIRONMENT` (`sandbox` or `live`,
default `sandbox`), `TRUELAYER_REDIRECT_URI` (default `dayledger://truelayer-callback`). The
client ID must match the app's `TRUELAYER_CLIENT_ID`. Supabase provides `SUPABASE_URL`,
`SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`.
`WALLET_PASS_TYPE_ID` (e.g. `pass.app.dayledger`), `WALLET_TEAM_ID`, `WALLET_PASS_CERTIFICATE`
(the Pass Type ID certificate, PEM), `WALLET_PASS_PRIVATE_KEY` (its key, unencrypted PEM),
`WALLET_WWDR_CERTIFICATE` (Apple WWDR G4 intermediate, PEM), `WALLET_WEB_SERVICE_URL` (optional,
default `<SUPABASE_URL>/functions/v1/wallet-pass`). Without them `wallet-pass` answers 503 and the
app's Wallet row says passes aren't available yet. None of these are in the repo.

## Auth (Supabase GoTrue REST, called directly from iOS with `URLSession`)

Headers on every call: `apikey: <anon key>`; authenticated calls add
`Authorization: Bearer <access_token>`.

| Flow | Call |
|---|---|
| Register (email) | `POST /auth/v1/signup` `{"email","password"}` (+ `redirect_to=dayledger://auth-callback` query). Returns a session, or no session if email confirmation is on. |
| Login (email) | `POST /auth/v1/token?grant_type=password` `{"email","password"}` |
| Forgot password | `POST /auth/v1/recover` `{"email"}` |
| Apple | Native `ASAuthorizationAppleIDProvider`, nonce = SHA256(raw) → `POST /auth/v1/token?grant_type=id_token` `{"provider":"apple","id_token","nonce":"<raw>"}` |
| Google | `ASWebAuthenticationSession` to `/auth/v1/authorize?provider=google&redirect_to=dayledger://auth-callback&code_challenge=<S256>&code_challenge_method=s256` → callback `?code=` → `POST /auth/v1/token?grant_type=pkce` `{"auth_code","code_verifier"}` |
| Email-link callback | `dayledger://auth-callback?code=...` → same `grant_type=pkce` exchange |
| Refresh | `POST /auth/v1/token?grant_type=refresh_token` `{"refresh_token"}` |
| Sign out | `POST /auth/v1/logout` |

Session (access token, refresh token, expiry, user id, email) is stored in the **Keychain**.

## Sync (PostgREST)

- Push: `POST /rest/v1/<table>?on_conflict=user_id,id` with
  `Prefer: resolution=merge-duplicates,return=minimal`, batches of ≤ 500, `user_id` set to the
  signed-in user (RLS rejects anything else).
- Pull: keyset paging on `(updated_at, id)` so rows sharing a timestamp are never skipped:
  `GET /rest/v1/<table>?select=*&or=(updated_at.gt."<ts>",and(updated_at.eq."<ts>",id.gt."<id>"))&order=updated_at.asc,id.asc&limit=500`,
  repeat until fewer than 500. Cursor `(ts, id)` per user and table stored on device.
- Local deletes push `deleted_at = now()` while entitled; without an entitlement (updates are
  refused) they hard-`DELETE` own rows instead. Pulled rows with `deleted_at` are removed locally.
- Order: settings, then the key (see "Encryption"), then custom categories, then pull, then push. Savings goals are
  pulled and pushed after transactions and visits, so a backend that doesn't have the
  `savings_goals` table yet only fails the goals step.
- Custom categories are pulled and pushed right after the key and before transactions, so a
  payment pulled in a category made on another device keeps it (an unknown `custom-` value reads
  as Other). They sync like goals: pull always; push and soft deletes while entitled; hard deletes
  otherwise; a deletion is queued by id until it reaches the account. A backend without the
  `custom_categories` table (404) fails only that step: everything else still syncs and the error
  is reported at the end. Any other failure there stops the run before transactions are pulled. Deleting a category also moves its payments to Other on the device that
  deleted it (synced like any edit), so other devices agree even before the deletion arrives.
- Merchant renames sync after goals: pull the one row, merge by merchant (newer change wins),
  apply locally, and upsert the merged row when it differs and the user is entitled. A backend
  without the `merchant_renames` table (404) skips the step silently.
- Savings goals sync like transactions (pull always; push and soft deletes while entitled; hard
  deletes otherwise). They have no retention period. A goal deleted on a device is queued by id
  until its deletion reaches the account, and a pulled copy never brings it back meanwhile.
- Conflict rule: last write wins by server `updated_at`.
- Visits are only pushed while `visitSync` is on. Turning it off (or "Remove from account")
  hard-deletes all of the user's visit rows; local copies stay on the device.

## Retention

Rows are end-to-end encrypted, so the server can't tell how old they are: the app enforces the
user's retention period (`retentionDays`). Each device deletes transactions (by date) and
finished visits (by arrival) older than the period, without tombstones (a tombstone keeps the
row's encrypted content), and hard-deletes the same ids from the account
(`DELETE /rest/v1/<table>?user_id=eq.<uid>&id=in.(…)`, allowed without a subscription). Rows
pulled from another device that are already too old are deleted and purged the same way. The
queue of ids to purge is kept per user until the delete succeeds.

## Encryption

- **Key:** one random 256-bit key per account, created by the first device that syncs and kept
  in iCloud Keychain (synchronizable item, service `app.dayledger.synckeys`, account
  `sync.key.<user id>.<key id>`), so the user's other devices receive it and Apple can't read it.
  Its fingerprint (`key_id`, first 16 bytes of SHA-256 over a label and the key, hex) is
  registered in `sync_keys`; the key never leaves the user's devices and iCloud Keychain.
- **Finding the key:** read `sync_keys`. Registered and on this device → use it. Registered but
  not on this device → wait (the app explains iCloud Keychain) and sync nothing. None registered
  → generate, save locally, register with `ON CONFLICT DO NOTHING`, read back; if another device
  won the race, discard ours and wait for theirs.
- **Recovery key (optional):** 256 random bits the user keeps, shown as 55 Crockford base32
  characters in groups of five (the last are a 16-bit checksum over the label
  `DayLedger recovery key v1` and the secret, so typos are told apart from a wrong key). The sync
  key is sealed with AES-256-GCM under HKDF-SHA256(recovery secret, salt `dayledger.recovery.v1`,
  info `dayledger.recovery.v1|<user id>`), associated data
  `dayledger.recovery.v1|<user id>|<key id>`, and stored in `sync_key_recovery` as
  `v1.` + base64(nonce ‖ ciphertext ‖ tag). The app shows the recovery key once and uploads the
  wrapped key only after the user confirms they kept it. A device waiting for the key can unwrap
  it with the recovery key and save it locally; the server never sees either key.
- **Rows:** AES-256-GCM over the row's JSON content (`TransactionSyncContent` /
  `VisitSyncContent` / `GoalSyncContent` / `CustomCategorySyncContent`, dates as milliseconds since 1970). Associated data
  `dayledger.sync.v1|<table>|<user id>|<row id>` binds each payload to its row and user. Stored as
  `v1.` + base64(nonce ‖ ciphertext ‖ tag). Tombstones are encrypted too. A transaction's content
  may carry `userCategory` (a category the user chose; `category` is then the same). It is absent
  in content written by earlier versions, which read as "automatic" and which ignore it. It may
  also carry `note` (the user's note) and `excludedFromSpending: true` (left out of spending
  totals; omitted when false). Both are absent in earlier content (no note, counted) and ignored
  by earlier versions. A split payment's content also carries `split`: `parts` (each `amountMinor`
  and `category`, adding up to the payment) and, once a bank update changed the amount,
  `removedFromAmountMinor` with no parts; absent when not split, and ignored by earlier versions. A goal's content is `name`, `targetMinor`, `savedMinor` (pence) and an
  optional `targetDate`. A custom category's content is `name`, `symbolName` (an SF Symbol) and
  `colorHex` (0xRRGGBB as a number).
- **Upgrade from plaintext:** the first time a device syncs with a key (or when the account's key
  changes) it pulls from the start. Legacy plaintext rows are applied locally and marked dirty, so
  they are uploaded again encrypted, which nulls the plaintext columns. Legacy tombstones are
  re-sent as encrypted tombstones (or hard-deleted without an entitlement). Legacy *visits* wait
  for the user to choose: keep (visit sync on, re-uploaded encrypted) or remove from the account.
  Rows of lapsed users stay plaintext until they subscribe again (RLS blocks their writes).
- **Older app versions** keep writing plaintext. When one updates an encrypted row, a trigger
  drops the stale ciphertext, so the row becomes a legacy row and newer devices re-encrypt it.
- **Start over** (key lost everywhere): delete the user's `transactions`, `visits`,
  `savings_goals`, `custom_categories`, `merchant_renames` and `sync_keys` rows, then sync, which creates a new key and uploads this device's data.

## iOS configuration

`Config/Local.xcconfig` (gitignored): `SUPABASE_URL` (write `https:/$()/xyz.supabase.co`,
because `//` starts an xcconfig comment) and `SUPABASE_ANON_KEY` (public by design; RLS protects
data). Exposed in Info.plist as `DLSupabaseURL` and `DLSupabaseAnonKey`.
Launch argument `-UITestMockData` runs without accounts, in memory, with a mock bank (UI tests
and the no-credentials demo). The app never requires signing in: sign-in and the paywall are
sheets opened from Settings or from a Pro feature.
