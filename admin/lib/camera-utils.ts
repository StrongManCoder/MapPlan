export type NormalizedCamera = {
  source_id: string;
  external_id: string | null;
  name: string;
  longitude: number;
  latitude: number;
  direction: string | null;
  type: string | null;
  data_source: string | null;
  use_status: string | null;
  zone: string | null;
  permit_zone: string | null;
  district: string | null;
  confidence: string | null;
  pano_id: string | null;
  has_pano: boolean;
  created_at: string;
  updated_at: string;
  deleted_at: string | null;
};

export type ImportStats = {
  records: NormalizedCamera[];
  invalid: number;
  duplicate: number;
  total: number;
};

function asString(value: unknown): string | null {
  if (typeof value === "string" || typeof value === "number") {
    const text = String(value).trim();
    return text.length > 0 ? text : null;
  }
  return null;
}

function asNumber(value: unknown): number | null {
  if (typeof value === "number" && Number.isFinite(value)) {
    return value;
  }
  if (typeof value === "string" && value.trim()) {
    const parsed = Number(value.trim());
    return Number.isFinite(parsed) ? parsed : null;
  }
  return null;
}

function asBoolean(value: unknown) {
  if (typeof value === "boolean") return value;
  if (typeof value === "number") return value !== 0;
  return ["true", "1", "yes"].includes(String(value ?? "").toLowerCase());
}

function asDate(value: unknown, fallback = new Date()) {
  if (typeof value === "number" && Number.isFinite(value)) {
    const milliseconds = value > 100_000_000_000 ? value : value * 1000;
    return new Date(milliseconds).toISOString();
  }
  if (typeof value === "string" && value.trim()) {
    const date = new Date(value);
    if (!Number.isNaN(date.valueOf())) {
      return date.toISOString();
    }
  }
  return fallback.toISOString();
}

function asNullableDate(value: unknown) {
  if (value === null || value === undefined || value === "") return null;
  return asDate(value, new Date(0));
}

function sourceIdFor(
  item: Record<string, unknown>,
  externalId: string | null,
  name: string,
  longitude: number,
  latitude: number
) {
  const suppliedSourceId = asString(item.source_id) ?? asString(item.sourceID);
  if (suppliedSourceId) return suppliedSourceId;

  const id =
    asString(item.id) ??
    asString(item.cameraId) ??
    asString(item.camera_id);
  if (id) return `id:${id}`;

  const coordinateKey = `${longitude.toFixed(6)},${latitude.toFixed(6)}`;
  if (externalId) return `external:${externalId}|${coordinateKey}`;
  return `name:${name}|${coordinateKey}`;
}

export function normalizeImportPayload(payload: unknown): ImportStats {
  let rawItems: unknown[] = [];
  if (Array.isArray(payload)) {
    rawItems = payload;
  } else if (payload && typeof payload === "object") {
    const object = payload as Record<string, unknown>;
    if (Array.isArray(object.cameras)) rawItems = object.cameras;
    else if (Array.isArray(object.data)) rawItems = object.data;
  }

  const records: NormalizedCamera[] = [];
  const sourceIds = new Set<string>();
  let invalid = 0;
  let duplicate = 0;

  for (const candidate of rawItems) {
    if (!candidate || typeof candidate !== "object" || Array.isArray(candidate)) {
      invalid += 1;
      continue;
    }

    const item = candidate as Record<string, unknown>;
    const longitude = asNumber(item.longitude ?? item.lng ?? item.lon);
    const latitude = asNumber(item.latitude ?? item.lat);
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
      asString(item.external_id) ??
      asString(item.externalId) ??
      asString(item.externalID) ??
      asString(item.cameraId) ??
      asString(item.camera_id);
    const name = asString(item.name) ?? "未命名摄像头";
    const sourceId = sourceIdFor(item, externalId, name, longitude, latitude);
    if (sourceIds.has(sourceId)) {
      duplicate += 1;
      continue;
    }
    sourceIds.add(sourceId);

    const now = new Date();
    records.push({
      source_id: sourceId,
      external_id: externalId,
      name,
      longitude,
      latitude,
      direction: asString(item.direction ?? item.heading),
      type: asString(item.type ?? item.cameraType),
      data_source: asString(item.data_source ?? item.dataSource ?? item.source),
      use_status: asString(item.use_status ?? item.useStatus ?? item.status),
      zone: asString(item.zone ?? item.area),
      permit_zone: asString(item.permit_zone ?? item.permitZone),
      district: asString(item.district ?? item.districtName),
      confidence: asString(item.confidence),
      pano_id: asString(item.pano_id ?? item.panoId ?? item.panoID),
      has_pano: asBoolean(item.has_pano ?? item.hasPano),
      created_at: asDate(item.created_at ?? item.createdAt ?? item.createDate, now),
      updated_at: now.toISOString(),
      deleted_at: asNullableDate(item.deleted_at ?? item.deletedAt)
    });
  }

  return { records, invalid, duplicate, total: rawItems.length };
}

export function cameraToJsonRecord(camera: NormalizedCamera) {
  return {
    source_id: camera.source_id,
    external_id: camera.external_id,
    name: camera.name,
    longitude: camera.longitude,
    latitude: camera.latitude,
    direction: camera.direction,
    type: camera.type,
    data_source: camera.data_source,
    use_status: camera.use_status,
    zone: camera.zone,
    permit_zone: camera.permit_zone,
    district: camera.district,
    confidence: camera.confidence,
    pano_id: camera.pano_id,
    has_pano: camera.has_pano,
    created_at: camera.created_at,
    updated_at: camera.updated_at,
    deleted_at: camera.deleted_at
  };
}
