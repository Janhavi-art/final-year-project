import { createClient, type SupabaseClient } from '@supabase/supabase-js';

// Keep the environment variable names already used by the backend branch.
// The legacy ANON_KEY alias remains supported for existing local setups.
const supabaseUrl = import.meta.env.VITE_SUPABASE_URL;
const supabasePublishableKey =
  import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY ||
  import.meta.env.VITE_SUPABASE_ANON_KEY;

let client: SupabaseClient | null = null;

/** Lazily creates a single browser Supabase client for V1 service modules. */
export function getSupabaseClient(): SupabaseClient {
  if (client) return client;

  if (!supabaseUrl || !supabasePublishableKey) {
    throw new Error(
      'Supabase is not configured. Set VITE_SUPABASE_URL and VITE_SUPABASE_PUBLISHABLE_KEY in your local environment.'
    );
  }

  client = createClient(supabaseUrl, supabasePublishableKey, {
    auth: {
      persistSession: true,
      autoRefreshToken: true,
      detectSessionInUrl: true,
    },
  });

  return client;
}

export function isSupabaseConfigured(): boolean {
  return Boolean(supabaseUrl?.trim() && supabasePublishableKey?.trim());
}

// Preserve the supabase export used by the pre-existing backend code.
export const supabase = getSupabaseClient();
