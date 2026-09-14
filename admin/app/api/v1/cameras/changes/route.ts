import { NextRequest, NextResponse } from "next/server";

import { errorResponse, parseLimit, parseOffset } from "@/lib/http";
import { createSupabaseServiceClient } from "@/lib/supabase-server";
import type { CameraListResponse } from "@/lib/types";

export async function GET(request: NextRequest) {
  try {
    const { searchParams } = request.nextUrl;
    const since = searchParams.get("since");
    if (!since) {
      return errorResponse("The since query parameter is required.");
    }

    const limit = parseLimit(searchParams.get("limit"));
    const offset = parseOffset(searchParams.get("cursor"));
    const snapshot = searchParams.get("snapshot") ?? new Date().toISOString();
    const client = createSupabaseServiceClient();
    const { data, error, count } = await client
      .from("camera_positions")
      .select("*", { count: "exact" })
      .gt("updated_at", since)
      .lte("updated_at", snapshot)
      .order("updated_at", { ascending: true })
      .order("source_id", { ascending: true })
      .range(offset, offset + limit - 1);

    if (error) {
      return errorResponse(error.message, 500);
    }

    const rows = data ?? [];
    const changed = rows.filter((row) => !row.deleted_at).map((row) => ({
      ...row,
      has_pano: Boolean(row.has_pano)
    }));
    const deletedSourceIds = rows
      .filter((row) => row.deleted_at)
      .map((row) => row.source_id);
    const hasMore = count === null
      ? rows.length === limit
      : offset + rows.length < count;
    const response: CameraListResponse = {
      data: changed,
      deleted_source_ids: deletedSourceIds,
      next_cursor: hasMore ? String(offset + rows.length) : null,
      has_more: hasMore,
      server_time: snapshot
    };
    return NextResponse.json(response, {
      headers: { "Cache-Control": "no-store" }
    });
  } catch (error) {
    return errorResponse(error instanceof Error ? error.message : "Unable to load camera changes.", 500);
  }
}
