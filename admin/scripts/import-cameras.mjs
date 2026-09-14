import { readFile } from "node:fs/promises";
import process from "node:process";
import { createClient } from "@supabase/supabase-js";

const args = new Set(process.argv.slice(2));
const fileIndex = process.argv.indexOf("--file");
const filePath = fileIndex >= 0 ? process.argv[fileIndex + 1] : null;

if (!filePath) {
  console.error("Usage: npm run import:cameras -- --file /path/to/cameras.json [--dry-run]");
  process.exit(1);
}

const requiredEnv = (name) => {
  const value = process.env[name];
  if (!value) {
    console.error(`${name} is required.`);
    process.exit(1);
  }
  return value;
};

const raw = JSON.parse(await readFile(filePath, "utf8"));
const items = Array.isArray(raw) ? raw : Array.isArray(raw?.cameras) ? raw.cameras : raw?.data;
if (!Array.isArray(items)) {
  console.error("Input must be an array or an object containing cameras/data.");
  process.exit(1);
}

const stringValue = (value) => {
  if (typeof value !== "string" && typeof value !== "number") return null;
  const text = String(value).trim();
  return text || null;
};
const numberValue = (value) => {
  const parsed = typeof value === "number" ? value : Number(String(value ?? "").trim());
  return Number.isFinite(parsed) ? parsed : null;
};
const booleanValue = (value) => {
  if (typeof value === "boolean") return value;
  if (typeof value === "number") return value !== 0;
  return ["true", "1", "yes"].includes(String(value ?? "").toLowerCase());
};
const dateValue = (value, fallback) => {
  if (typeof value === "number" && Number.isFinite(value)) {
    return new Date(value > 100_000_000_000 ? value : value * 1000).toISOString();
  }
  const parsed = new Date(String(value ?? ""));
  return Number.isNaN(parsed.valueOf()) ? fallback : parsed.toISOString();
};

const sourceIdValue = (item, externalId, name, longitude, latitude) => {
  const explicit = stringValue(item.source_id) || stringValue(item.sourceID);
  if (explicit) return explicit;
  const id = stringValue(item.id) || stringValue(item.cameraId) || stringValue(item.camera_id);
  if (id) return `id:${id}`;
  const coordinateKey = `${longitude.toFixed(6)},${latitude.toFixed(6)}`;
  return externalId
    ? `external:${externalId}|${coordinateKey}`
    : `name:${name}|${coordinateKey}`;
};

const now = new Date().toISOString();
const records = [];
const sourceIds = new Set();
let invalid = 0;
let duplicate = 0;

for (const item of items) {
  if (!item || typeof item !== "object" || Array.isArray(item)) {
    invalid += 1;
    continue;
  }
  const longitude = numberValue(item.longitude ?? item.lng ?? item.lon);
  const latitude = numberValue(item.latitude ?? item.lat);
  if (
    longitude === null ||
    latitude === null ||
    longitude < -180 ||
    longitude > 180 ||
    latitude < -90 ||
    latitude > 90
  ) {
    invalid += 1;
    continue;
  }
  const externalId =
    stringValue(item.external_id) ||
    stringValue(item.externalId) ||
    stringValue(item.externalID) ||
    stringValue(item.cameraId) ||
    stringValue(item.camera_id);
  const name = stringValue(item.name) || "未命名摄像头";
  const sourceId = sourceIdValue(item, externalId, name, longitude, latitude);
  if (sourceIds.has(sourceId)) {
    duplicate += 1;
    continue;
  }
  sourceIds.add(sourceId);

  records.push({
    source_id: sourceId,
    external_id: externalId,
    name,
    longitude,
    latitude,
    direction: stringValue(item.direction ?? item.heading),
    type: stringValue(item.type ?? item.cameraType),
    data_source: stringValue(item.data_source ?? item.dataSource ?? item.source),
    use_status: stringValue(item.use_status ?? item.useStatus ?? item.status),
    zone: stringValue(item.zone ?? item.area),
    permit_zone: stringValue(item.permit_zone ?? item.permitZone),
    district: stringValue(item.district ?? item.districtName),
    confidence: stringValue(item.confidence),
    pano_id: stringValue(item.pano_id ?? item.panoId ?? item.panoID),
    has_pano: booleanValue(item.has_pano ?? item.hasPano),
    created_at: dateValue(item.created_at ?? item.createdAt ?? item.createDate, now),
    updated_at: now,
    ...(item.deleted_at || item.deletedAt
      ? { deleted_at: dateValue(item.deleted_at ?? item.deletedAt, now) }
      : {})
  });
}

console.log(JSON.stringify({
  total: items.length,
  valid: records.length,
  duplicate,
  invalid,
  deleted: records.filter((record) => record.deleted_at).length,
  dry_run: args.has("--dry-run")
}, null, 2));

if (args.has("--dry-run") || records.length === 0) process.exit(0);

const client = createClient(
  requiredEnv("NEXT_PUBLIC_SUPABASE_URL"),
  requiredEnv("SUPABASE_SERVICE_ROLE_KEY"),
  { auth: { autoRefreshToken: false, persistSession: false } }
);

const existing = new Set();
const batchSize = 100;
for (let index = 0; index < records.length; index += batchSize) {
  const ids = records.slice(index, index + batchSize).map((record) => record.source_id);
  const { data, error } = await client
    .from("camera_positions")
    .select("source_id")
    .in("source_id", ids);
  if (error) {
    throw new Error(`查询已有记录失败（第 ${index + 1} 条起）: ${error.message}`);
  }
  for (const row of data ?? []) existing.add(row.source_id);
}

for (let index = 0; index < records.length; index += batchSize) {
  const { error } = await client
    .from("camera_positions")
    .upsert(records.slice(index, index + batchSize), { onConflict: "source_id" });
  if (error) {
    throw new Error(`写入记录失败（第 ${index + 1} 条起）: ${error.message}`);
  }
}

console.log(JSON.stringify({
  inserted: records.filter((record) => !existing.has(record.source_id)).length,
  updated: records.filter((record) => existing.has(record.source_id)).length,
  duplicate,
  invalid,
  deleted: records.filter((record) => record.deleted_at).length
}, null, 2));
