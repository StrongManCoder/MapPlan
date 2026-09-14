import { redirect } from "next/navigation";

import { getAuthenticatedAdmin } from "@/lib/admin";

export const dynamic = "force-dynamic";

export default async function DashboardLayout({
  children
}: Readonly<{
  children: React.ReactNode;
}>) {
  const admin = await getAuthenticatedAdmin();
  if (!admin) {
    redirect("/login");
  }

  return children;
}
