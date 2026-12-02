import { createClient, type SupabaseClient } from "@supabase/supabase-js";

/**
 * The Supabase client. Phase 0 connects straight to the LOCAL database, from .env.local
 * (VITE_SUPABASE_URL, VITE_SUPABASE_ANON_KEY; `npm run env:local` writes it). Slice (c) replaces
 * this with the address and public key that directory_lookup(email) returns.
 *
 * Only the public "anon" key is ever here. The service key never goes in the web app.
 */

const url = import.meta.env.VITE_SUPABASE_URL as string | undefined;
const anonKey = import.meta.env.VITE_SUPABASE_ANON_KEY as string | undefined;

export const supabaseConfigured = Boolean(url && anonKey);

export const supabase: SupabaseClient = createClient(
  url ?? "http://127.0.0.1:54321",
  anonKey ?? "missing-anon-key",
  {
    auth: {
      // Invite and reset links come back with the session in the address (#access_token=...).
      flowType: "implicit",
      detectSessionInUrl: true,
      persistSession: true,
      autoRefreshToken: true,
    },
  },
);
