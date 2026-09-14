import { NextRequest, NextResponse } from "next/server";

import { getAuthenticatedAdmin } from "@/lib/admin";
import { errorResponse, parseLimit, parseOffset } from "@/lib/http";
import { createSupabaseServiceClient } from "@/lib/supabase-server";
import type { CameraListResponse, CameraRecord } from "@/lib/types";

function normalizeCameraRow(row: Record<string, unknown>): CameraRecord {
  return {
    ...row,
    has_pano: Boolean(row.has_pano),
    deleted_at: row.deleted_at ?? null
  } as CameraRecord;
}

export async function GET(request: NextRequest) {
  try {
    const { searchParams } = request.nextUrl;
    const limit = parseLimit(searchParams.get("limit"));
    const offset = parseOffset(searchParams.get("cursor"));
    const snapshot = searchParams.get("snapshot") ?? new Date().toISOString();
    const query = (searchParams.get("q")?.trim() ?? "")
      .replace(/[\\,()%_*]/g, " ")
      .trim()
      .slice(0, 100);
    const district = searchParams.get("district")?.trim() ?? "";
    const requestedStatus = searchParams.get("status") ?? "active";
    const includeDeletedRequested = searchParams.get("include_deleted") === "1";
    const supportedStatuses = new Set(["active", "all", "normal", "discarded", "deleted"]);
    if (!supportedStatuses.has(requestedStatus)) {
      return errorResponse("不支持的摄像头状态筛选。", 400);
    }

    const adminRequested = includeDeletedRequested || requestedStatus !== "active";
    const admin = adminRequested ? await getAuthenticatedAdmin() : null;
    if (adminRequested && !admin) {
      return errorResponse("管理员登录已失效。", 401);
    }

    const includeDeleted = includeDeletedRequested;
    const status = requestedStatus;

    const client = admin?.serviceClient ?? createSupabaseServiceClient();

    let queryBuilder = client
      .from("camera_positions")
      .select("*", { count: "exact" })
      .lte("updated_at", snapshot)
      .order("source_id", { ascending: true })
      .range(offset, offset + limit - 1);

    if (!includeDeleted) {
      queryBuilder = queryBuilder.is("deleted_at", null);
    }
    if (status === "deleted") {
      queryBuilder = queryBuilder.not("deleted_at", "is", null);
    } else if (status === "discarded") {
      queryBuilder = queryBuilder
        .is("deleted_at", null)
        .ilike("use_status", "discarded");
    } else if (status === "normal") {
      queryBuilder = queryBuilder
        .is("deleted_at", null)
        .or("use_status.is.null,use_status.neq.discarded");
    }
    if (query) {
      queryBuilder = queryBuilder.or(
        `name.ilike.%${query}%,source_id.ilike.%${query}%,external_id.ilike.%${query}%`
      );
    }
    if (district) {
      queryBuilder = queryBuilder.eq("district", district);
    }

    const { data, error, count } = await queryBuilder;
    if (error) {
      return errorResponse(error.message, 500);
    }

    const rows: CameraRecord[] = (data ?? []).map((row) =>
      normalizeCameraRow(row as Record<string, unknown>)
    );
    const hasMore = count === null
      ? rows.length === limit
      : offset + rows.length < count;
    const response: CameraListResponse = {
      data: rows,
      count: count ?? undefined,
      next_cursor: hasMore ? String(offset + rows.length) : null,
      has_more: hasMore,
      snapshot_at: snapshot
    };
    return NextResponse.json(response, {
      headers: {
        "Cache-Control": admin
          ? "private, no-store"
          : "public, max-age=30, stale-while-revalidate=120"
      }
    });
  } catch (error) {
    return errorResponse(error instanceof Error ? error.message : "Unable to load cameras.", 500);
  }
}
