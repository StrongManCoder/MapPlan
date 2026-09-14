import { NextRequest, NextResponse } from "next/server";

import { getAuthenticatedAdmin } from "@/lib/admin";
import { errorResponse } from "@/lib/http";

type RouteContext = { params: Promise<{ sourceId: string }> };

export async function POST(_request: NextRequest, context: RouteContext) {
  const admin = await getAuthenticatedAdmin();
  if (!admin) return errorResponse("管理员登录已失效。", 401);
  const { sourceId } = await context.params;
  const now = new Date().toISOString();
  const { data, error } = await admin.serviceClient
    .from("camera_positions")
    .update({ use_status: "discarded", updated_at: now, deleted_at: null })
    .eq("source_id", decodeURIComponent(sourceId))
    .select()
    .single();
  if (error) return errorResponse(error.code === "PGRST116" ? "摄像头不存在。" : error.message, 400);
  return NextResponse.json(data);
}
