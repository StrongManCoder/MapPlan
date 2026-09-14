import { NextRequest, NextResponse } from "next/server";

import { getAuthenticatedAdmin } from "@/lib/admin";
import { normalizeImportPayload } from "@/lib/camera-utils";
import { errorResponse } from "@/lib/http";

const batchSize = 100;

export async function POST(request: NextRequest) {
  const admin = await getAuthenticatedAdmin();
  if (!admin) return errorResponse("管理员登录已失效。", 401);

  try {
    const body = (await request.json()) as { records?: unknown; json?: string };
    let payload: unknown = body.records;
    if (typeof body.json === "string") {
      payload = JSON.parse(body.json);
    }
    const normalized = normalizeImportPayload(payload);
    if (normalized.records.length === 0) {
      return NextResponse.json({
        inserted: 0,
        updated: 0,
        duplicate: normalized.duplicate,
        invalid: normalized.invalid,
        deleted: 0,
        total: normalized.total
      });
    }

    const deleted = normalized.records.filter((record) => record.deleted_at).length;
    const existingIds = new Set<string>();
    for (let index = 0; index < normalized.records.length; index += batchSize) {
      const ids = normalized.records.slice(index, index + batchSize).map((record) => record.source_id);
      const { data, error } = await admin.serviceClient
        .from("camera_positions")
        .select("source_id")
        .in("source_id", ids);
      if (error) return errorResponse(error.message, 400);
      (data ?? []).forEach((row) => existingIds.add(row.source_id));
    }

    for (let index = 0; index < normalized.records.length; index += batchSize) {
      const batch = normalized.records
        .slice(index, index + batchSize)
        .map(({ deleted_at, ...record }) =>
          deleted_at ? { ...record, deleted_at } : record
        );
      const { error } = await admin.serviceClient
        .from("camera_positions")
        .upsert(batch, { onConflict: "source_id" });
      if (error) return errorResponse(error.message, 400);
    }

    return NextResponse.json({
      inserted: normalized.records.filter((record) => !existingIds.has(record.source_id)).length,
      updated: normalized.records.filter((record) => existingIds.has(record.source_id)).length,
      duplicate: normalized.duplicate,
      invalid: normalized.invalid,
      deleted,
      total: normalized.total
    });
  } catch (error) {
    return errorResponse(error instanceof Error ? error.message : "导入文件无法解析。", 400);
  }
}
