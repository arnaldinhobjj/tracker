// Third-party dependencies, pinned to exact versions in one place.
// (No deno.lock is committed: Supabase's deploy bundler can lag behind the local Deno's
// lockfile format, so versions are pinned here instead.)
export * as x509 from "npm:@peculiar/x509@1.14.3";
export { createClient } from "npm:@supabase/supabase-js@2.119.0";
export type { SupabaseClient, User } from "npm:@supabase/supabase-js@2.119.0";
// Apple Wallet passes: PKCS #7 signing and the .pkpass zip.
// @deno-types="npm:@types/node-forge@1.3.11"
export { default as forge } from "npm:node-forge@1.3.1";
export { unzipSync, zipSync } from "npm:fflate@0.8.2";
