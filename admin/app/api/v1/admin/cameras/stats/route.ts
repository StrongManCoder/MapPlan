import { NextResponse } from "next/server";

import { getAuthenticatedAdmin } from "@/lib/admin";
import { errorResponse } from "@/lib/http";

const pageSize = 1000;

export async function GET() {
  const admin = await getAuthenticatedAdmin();
  if (!admin) return errorResponse("管理员登录已失效。", 401);

  const districts = new Map<string, number>();
  let total = 0;
  let deleted = 0;
  let discarded = 0;
  let ring6In = 0;
  let hasPano = 0;
  let lastUpdatedAt: string | null = null;

  try {
    for (let offset = 0; ; offset += pageSize) {
      const { data, error } = await admin.serviceClient
        .from("camera_positions")
        .select("use_status, permit_zone, district, deleted_at, updated_at, has_pano")
        .order("source_id")
        .range(offset, offset + pageSize - 1);
      if (error) return errorResponse(error.message, 400);

      const rows = data ?? [];
      for (const row of rows) {
        total += 1;
        if (row.deleted_at !== null) {
          deleted += 1;
        } else {
          if (String(row.use_status ?? "").trim().toLowerCase() === "discarded") {
            discarded += 1;
          }
          if (row.permit_zone === "ring6_in") ring6In += 1;
          const district = row.district?.trim() || "未填写";
          districts.set(district, (districts.get(district) ?? 0) + 1);
        }
        if (row.has_pano) hasPano += 1;
        if (row.updated_at && (!lastUpdatedAt || row.updated_at > lastUpdatedAt)) {
          lastUpdatedAt = row.updated_at;
        }
      }
      if (rows.length < pageSize) break;
    }
  } catch (error) {
    return errorResponse(error instanceof Error ? error.message : "读取数据汇总失败。", 400);
  }

  const active = total - deleted;
  const byDistrict = Array.from(districts, ([district, count]) => ({ district, count })).sort(
    (a, b) => b.count - a.count
  );

  return NextResponse.json(
    {
      total,
      active,
      normal: active - discarded,
      discarded,
      deleted,
      ring6In,
      ring6Outside: active - ring6In,
      hasPano,
      byDistrict,
      lastUpdatedAt
    },
    { headers: { "Cache-Control": "private, no-store" } }
  );
}
