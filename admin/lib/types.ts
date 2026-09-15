export type CameraRecord = {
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

export type CameraFormValues = Omit<
  CameraRecord,
  "created_at" | "updated_at" | "deleted_at"
>;

export type CameraListResponse = {
  data: CameraRecord[];
  count?: number;
  next_cursor: string | null;
  has_more: boolean;
  snapshot_at?: string;
  server_time?: string;
  deleted_source_ids?: string[];
};

export type ImportResponse = {
  inserted: number;
  updated: number;
  duplicate: number;
  invalid: number;
  deleted: number;
  total: number;
};

export type CameraStatsResponse = {
  total: number;
  active: number;
  normal: number;
  discarded: number;
  deleted: number;
  ring6In: number;
  ring6Outside: number;
  hasPano: number;
  byDistrict: Array<{ district: string; count: number }>;
  lastUpdatedAt: string | null;
};
