import { NextRequest, NextResponse } from "next/server";

import { getAuthenticatedAdmin } from "@/lib/admin";
import { errorResponse } from "@/lib/http";

const writableFields = [
  "external_id",
  "name",
  "longitude",
  "latitude",
  "direction",
  "type",
  "data_source",
  "use_status",
  "zone",
  "permit_zone",
  "district",
  "confidence",
  "pano_id",
  "has_pano"
] as const;

function pickFields(input: Record<string, unknown>) {
  const values: Record<string, unknown> = {};
  for (const field of writableFields) {
    if (field in input) values[field] = input[field];
  }
  if ("name" in values) values.name = String(values.name ?? "").trim();
  if ("longitude" in values) values.longitude = Number(values.longitude);
  if ("latitude" in values) values.latitude = Number(values.latitude);
  if ("has_pano" in values) values.has_pano = Boolean(values.has_pano);
  return values;
}

function validateFields(values: Record<string, unknown>) {
  if ("name" in values && !String(values.name).trim()) return "name cannot be empty.";
  if (
    "longitude" in values &&
    (!Number.isFinite(Number(values.longitude)) ||
      Number(values.longitude) < -180 ||
      Number(values.longitude) > 180)
  ) {
    return "longitude must be between -180 and 180.";
  }
  if (
    "latitude" in values &&
    (!Number.isFinite(Number(values.latitude)) ||
      Number(values.latitude) < -90 ||
      Number(values.latitude) > 90)
  ) {
    return "latitude must be between -90 and 90.";
  }
  return null;
}

type RouteContext = { params: Promise<{ sourceId: string }> };

export async function PATCH(request: NextRequest, context: RouteContext) {
  const admin = await getAuthenticatedAdmin();
  if (!admin) return errorResponse("管理员登录已失效。", 401);

  try {
    const { sourceId } = await context.params;
    const body = (await request.json()) as Record<string, unknown>;
    const values = pickFields(body);
    const validationError = validateFields(values);
    if (validationError) return errorResponse(validationError);
    if (Object.keys(values).length === 0) return errorResponse("没有可更新的字段。");

    const { data, error } = await admin.serviceClient
      .from("camera_positions")
      .update({ ...values, updated_at: new Date().toISOString() })
      .eq("source_id", decodeURIComponent(sourceId))
      .select()
      .single();
    if (error) return errorResponse(error.code === "PGRST116" ? "摄像头不存在。" : error.message, 400);
    return NextResponse.json(data);
  } catch (error) {
    return errorResponse(error instanceof Error ? error.message : "更新摄像头失败。", 400);
  }
}

export async function DELETE(_request: NextRequest, context: RouteContext) {
  const admin = await getAuthenticatedAdmin();
  if (!admin) return errorResponse("管理员登录已失效。", 401);

  try {
    const { sourceId } = await context.params;
    const now = new Date().toISOString();
    const { data, error } = await admin.serviceClient
      .from("camera_positions")
      .update({
        deleted_at: now,
        updated_at: now,
        use_status: "discarded"
      })
      .eq("source_id", decodeURIComponent(sourceId))
      .select()
      .single();
    if (error) return errorResponse(error.code === "PGRST116" ? "摄像头不存在。" : error.message, 400);
    return NextResponse.json(data);
  } catch (error) {
    return errorResponse(error instanceof Error ? error.message : "删除摄像头失败。", 400);
  }
}
