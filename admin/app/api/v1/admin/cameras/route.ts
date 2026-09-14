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

function validateFields(input: Record<string, unknown>) {
  const name = typeof input.name === "string" ? input.name.trim() : "";
  const longitude = Number(input.longitude);
  const latitude = Number(input.latitude);
  if (!name) return "name is required.";
  if (!Number.isFinite(longitude) || longitude < -180 || longitude > 180) {
    return "longitude must be between -180 and 180.";
  }
  if (!Number.isFinite(latitude) || latitude < -90 || latitude > 90) {
    return "latitude must be between -90 and 90.";
  }
  return null;
}

function pickWritableFields(input: Record<string, unknown>) {
  const values: Record<string, unknown> = {};
  for (const field of writableFields) {
    if (field in input) values[field] = input[field];
  }
  values.name = String(values.name ?? "").trim();
  values.longitude = Number(values.longitude);
  values.latitude = Number(values.latitude);
  values.has_pano = Boolean(values.has_pano);
  return values;
}

export async function POST(request: NextRequest) {
  const admin = await getAuthenticatedAdmin();
  if (!admin) return errorResponse("管理员登录已失效。", 401);

  try {
    const body = (await request.json()) as Record<string, unknown>;
    const sourceId = typeof body.source_id === "string" ? body.source_id.trim() : "";
    if (!sourceId) return errorResponse("source_id is required.");

    const values = pickWritableFields(body);
    const validationError = validateFields(values);
    if (validationError) return errorResponse(validationError);

    const now = new Date().toISOString();
    const { data, error } = await admin.serviceClient
      .from("camera_positions")
      .insert({
        source_id: sourceId,
        ...values,
        created_at: now,
        updated_at: now,
        deleted_at: null
      })
      .select()
      .single();

    if (error) {
      return errorResponse(error.code === "23505" ? "source_id 已存在。" : error.message, 400);
    }
    return NextResponse.json(data, { status: 201 });
  } catch (error) {
    return errorResponse(error instanceof Error ? error.message : "创建摄像头失败。", 400);
  }
}
