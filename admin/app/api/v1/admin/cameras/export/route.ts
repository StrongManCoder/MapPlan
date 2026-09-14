import { NextRequest, NextResponse } from "next/server";

import { getAuthenticatedAdmin } from "@/lib/admin";
import { cameraToJsonRecord, type NormalizedCamera } from "@/lib/camera-utils";
import { errorResponse } from "@/lib/http";

function csvCell(value: unknown) {
  const text = value == null ? "" : String(value);
  return `"${text.replaceAll('"', '""')}"`;
}

export async function GET(request: NextRequest) {
  const admin = await getAuthenticatedAdmin();
  if (!admin) return errorResponse("管理员登录已失效。", 401);

  const pageSize = 500;
  const data: NormalizedCamera[] = [];
  for (let offset = 0; ; offset += pageSize) {
    const { data: page, error } = await admin.serviceClient
      .from("camera_positions")
      .select("*")
      .order("source_id", { ascending: true })
      .range(offset, offset + pageSize - 1);
    if (error) return errorResponse(error.message, 500);
    data.push(...((page ?? []) as NormalizedCamera[]));
    if (!page || page.length < pageSize) break;
  }

  const records = data.map((row) => cameraToJsonRecord({
    ...row,
    has_pano: Boolean(row.has_pano)
  }));
  const format = request.nextUrl.searchParams.get("format") ?? "json";

  if (format === "csv") {
    const columns = Object.keys(records[0] ?? {
      source_id: "",
      external_id: "",
      name: "",
      longitude: "",
      latitude: "",
      direction: "",
      type: "",
      data_source: "",
      use_status: "",
      zone: "",
      permit_zone: "",
      district: "",
      confidence: "",
      pano_id: "",
      has_pano: "",
      created_at: "",
      updated_at: "",
      deleted_at: ""
    });
    const lines = [
      columns.map(csvCell).join(","),
      ...records.map((record) => columns.map((column) => csvCell(record[column as keyof typeof record])).join(","))
    ];
    return new NextResponse(`\uFEFF${lines.join("\n")}`, {
      headers: {
        "Content-Type": "text/csv; charset=utf-8",
        "Content-Disposition": 'attachment; filename="mapplanpro-cameras.csv"',
        "Cache-Control": "private, no-store"
      }
    });
  }

  return NextResponse.json(
    {
      format: "MapPlanPro.camera_database",
      version: 1,
      exported_at: new Date().toISOString(),
      cameras: records
    },
    { headers: { "Cache-Control": "private, no-store" } }
  );
}
