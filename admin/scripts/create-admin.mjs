import process from "node:process";
import { createClient } from "@supabase/supabase-js";

const requiredEnv = (name) => {
  const value = process.env[name];
  if (!value) {
    console.error(`${name} is required.`);
    process.exit(1);
  }
  return value;
};

const email = requiredEnv("ADMIN_EMAIL");
const password = requiredEnv("ADMIN_PASSWORD");
const client = createClient(
  requiredEnv("NEXT_PUBLIC_SUPABASE_URL"),
  requiredEnv("SUPABASE_SERVICE_ROLE_KEY"),
  { auth: { autoRefreshToken: false, persistSession: false } }
);

const { data, error } = await client.auth.admin.createUser({
  email,
  password,
  email_confirm: true
});

if (error) {
  console.error(error.message);
  process.exit(1);
}

const { error: membershipError } = await client.from("admin_users").upsert({
  user_id: data.user.id,
  email,
  created_at: new Date().toISOString()
});

if (membershipError) {
  console.error(membershipError.message);
  process.exit(1);
}

console.log(`Admin user created: ${email}`);
