import { createSupabaseServerClient, createSupabaseServiceClient } from "@/lib/supabase-server";

export async function getAuthenticatedAdmin() {
  const authClient = await createSupabaseServerClient();
  const {
    data: { user }
  } = await authClient.auth.getUser();

  if (!user) {
    return null;
  }

  const serviceClient = createSupabaseServiceClient();
  const { data: membership, error } = await serviceClient
    .from("admin_users")
    .select("user_id, email")
    .eq("user_id", user.id)
    .maybeSingle();

  if (error || !membership) {
    return null;
  }

  return { user, membership, serviceClient };
}
