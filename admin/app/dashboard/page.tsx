"use client";

import dynamic from "next/dynamic";
import {
  ArchiveRestore,
  Check,
  ChevronRight,
  CircleHelp,
  Download,
  FileUp,
  LogOut,
  MapPin,
  Plus,
  RefreshCw,
  Save,
  Search,
  Trash2,
  Upload,
  X
} from "lucide-react";
import { ChangeEvent, FormEvent, useEffect, useMemo, useRef, useState } from "react";
import { useRouter } from "next/navigation";

import type { CameraFormValues, CameraListResponse, CameraRecord, ImportResponse } from "@/lib/types";

const MapEditor = dynamic(() => import("@/components/MapEditor"), {
  ssr: false,
  loading: () => <div className="map-editor map-loading">正在加载地图...</div>
});

const emptyForm: CameraFormValues = {
  source_id: "",
  external_id: null,
  name: "",
  longitude: 116.4074,
  latitude: 39.9042,
  direction: null,
  type: null,
  data_source: null,
  use_status: null,
  zone: null,
  permit_zone: null,
  district: null,
  confidence: null,
  pano_id: null,
  has_pano: false
};

const fields: Array<{ key: keyof CameraFormValues; label: string; type?: string }> = [
  { key: "external_id", label: "外部 ID" },
  { key: "direction", label: "方向" },
  { key: "type", label: "类型" },
  { key: "data_source", label: "数据来源" },
  { key: "zone", label: "区域" },
  { key: "permit_zone", label: "许可区域" },
  { key: "district", label: "行政区" },
  { key: "confidence", label: "置信度" },
  { key: "pano_id", label: "全景 ID" }
];

function readError(response: Response, fallback: string) {
  return response
    .json()
    .then((body) => (typeof body?.error === "string" ? body.error : fallback))
    .catch(() => fallback);
}

function displayStatus(camera: CameraRecord) {
  if (camera.deleted_at) return "已删除";
  if (camera.use_status?.trim().toLowerCase() === "discarded") return "已废弃";
  return "正常";
}

function formatDate(value: string | null | undefined) {
  if (!value) return "未记录";
  return new Intl.DateTimeFormat("zh-CN", {
    dateStyle: "medium",
    timeStyle: "short"
  }).format(new Date(value));
}

function nullableValue(value: string | null) {
  return value ?? "";
}

export default function DashboardPage() {
  const router = useRouter();
  const fileInputRef = useRef<HTMLInputElement>(null);
  const [cameras, setCameras] = useState<CameraRecord[]>([]);
  const [selected, setSelected] = useState<CameraRecord | null>(null);
  const [form, setForm] = useState<CameraFormValues>(emptyForm);
  const [search, setSearch] = useState("");
  const [statusFilter, setStatusFilter] = useState("all");
  const [districtFilter, setDistrictFilter] = useState("");
  const [isLoading, setIsLoading] = useState(true);
  const [isSaving, setIsSaving] = useState(false);
  const [notice, setNotice] = useState<{ kind: "success" | "error"; text: string } | null>(null);
  const [lastLoadedAt, setLastLoadedAt] = useState<string | null>(null);

  const districts = useMemo(
    () =>
      Array.from(
        new Set(cameras.map((camera) => camera.district).filter((value): value is string => Boolean(value)))
      ).sort((a, b) => a.localeCompare(b, "zh-CN")),
    [cameras]
  );

  const filteredCameras = useMemo(() => {
    const keyword = search.trim().toLowerCase();
    return cameras.filter((camera) => {
      const matchesSearch =
        !keyword ||
        [camera.name, camera.source_id, camera.external_id, camera.district]
          .filter(Boolean)
          .some((value) => value!.toLowerCase().includes(keyword));
      const cameraStatus = displayStatus(camera);
      const matchesStatus = statusFilter === "all" || cameraStatus === statusFilter;
      const matchesDistrict = !districtFilter || camera.district === districtFilter;
      return matchesSearch && matchesStatus && matchesDistrict;
    });
  }, [cameras, districtFilter, search, statusFilter]);

  async function loadCameras(showSpinner = true) {
    if (showSpinner) setIsLoading(true);
    try {
      const loaded: CameraRecord[] = [];
      let cursor: string | null = null;
      let snapshot: string | null = null;
      let pageCount = 0;

      do {
        const params = new URLSearchParams({
          limit: "500",
          status: "all",
          include_deleted: "1"
        });
        if (cursor) params.set("cursor", cursor);
        if (snapshot) params.set("snapshot", snapshot);

        const response = await fetch(`/api/v1/cameras?${params.toString()}`, {
          cache: "no-store"
        });
        if (response.status === 401) {
          router.replace("/login");
          return;
        }
        if (!response.ok) throw new Error(await readError(response, "读取摄像头失败。"));

        const result = (await response.json()) as CameraListResponse;
        loaded.push(...result.data);
        snapshot ??= result.snapshot_at ?? null;
        cursor = result.has_more ? result.next_cursor : null;
        pageCount += 1;
        if (pageCount > 100) throw new Error("摄像头数据分页异常，请稍后重试。");
      } while (cursor);

      setCameras(loaded);
      setLastLoadedAt(new Date().toISOString());
    } catch (error) {
      setNotice({ kind: "error", text: error instanceof Error ? error.message : "读取摄像头失败。" });
    } finally {
      setIsLoading(false);
    }
  }

  useEffect(() => {
    void loadCameras();
  }, []);

  function openEditor(camera: CameraRecord | null) {
    setSelected(camera);
    setForm(
      camera
        ? {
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
            has_pano: camera.has_pano
          }
        : { ...emptyForm, source_id: `manual:${crypto.randomUUID()}` }
    );
    setNotice(null);
  }

  function updateForm(key: keyof CameraFormValues, value: string | number | boolean) {
    setForm((current) => ({ ...current, [key]: value }));
  }

  async function saveCamera(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setIsSaving(true);
    setNotice(null);
    try {
      const isNew = !selected;
      const endpoint = isNew
        ? "/api/v1/admin/cameras"
        : `/api/v1/admin/cameras/${encodeURIComponent(form.source_id)}`;
      const response = await fetch(endpoint, {
        method: isNew ? "POST" : "PATCH",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(form)
      });
      if (!response.ok) throw new Error(await readError(response, "保存失败。"));
      const saved = (await response.json()) as CameraRecord;
      setCameras((current) =>
        isNew
          ? [saved, ...current]
          : current.map((camera) => (camera.source_id === saved.source_id ? saved : camera))
      );
      setSelected(saved);
      setForm({
        source_id: saved.source_id,
        external_id: saved.external_id,
        name: saved.name,
        longitude: saved.longitude,
        latitude: saved.latitude,
        direction: saved.direction,
        type: saved.type,
        data_source: saved.data_source,
        use_status: saved.use_status,
        zone: saved.zone,
        permit_zone: saved.permit_zone,
        district: saved.district,
        confidence: saved.confidence,
        pano_id: saved.pano_id,
        has_pano: saved.has_pano
      });
      setNotice({ kind: "success", text: isNew ? "摄像头已创建。" : "摄像头已保存。" });
    } catch (error) {
      setNotice({ kind: "error", text: error instanceof Error ? error.message : "保存失败。" });
    } finally {
      setIsSaving(false);
    }
  }

  async function runAction(
    endpoint: string,
    method: "POST" | "DELETE",
    successText: string
  ) {
    if (!selected) return;
    setIsSaving(true);
    setNotice(null);
    try {
      const response = await fetch(endpoint, { method });
      if (!response.ok) throw new Error(await readError(response, "操作失败。"));
      const changed = (await response.json()) as CameraRecord;
      setCameras((current) => current.map((camera) => (camera.source_id === changed.source_id ? changed : camera)));
      setSelected(changed);
      setForm((current) => ({ ...current, use_status: changed.use_status }));
      setNotice({ kind: "success", text: successText });
    } catch (error) {
      setNotice({ kind: "error", text: error instanceof Error ? error.message : "操作失败。" });
    } finally {
      setIsSaving(false);
    }
  }

  async function importFile(event: ChangeEvent<HTMLInputElement>) {
    const file = event.target.files?.[0];
    event.target.value = "";
    if (!file) return;
    setIsSaving(true);
    setNotice(null);
    try {
      const response = await fetch("/api/v1/admin/cameras/import", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ json: await file.text() })
      });
      if (!response.ok) throw new Error(await readError(response, "导入失败。"));
      const result = (await response.json()) as ImportResponse;
      await loadCameras(false);
      setNotice({
        kind: "success",
        text: `导入完成：新增 ${result.inserted} 条，更新 ${result.updated} 条，重复 ${result.duplicate} 条，无效 ${result.invalid} 条，删除 ${result.deleted} 条。`
      });
    } catch (error) {
      setNotice({ kind: "error", text: error instanceof Error ? error.message : "导入失败。" });
    } finally {
      setIsSaving(false);
    }
  }

  async function exportData(format: "json" | "csv") {
    try {
      const response = await fetch(`/api/v1/admin/cameras/export?format=${format}`, { cache: "no-store" });
      if (!response.ok) throw new Error(await readError(response, "导出失败。"));
      const blob = await response.blob();
      const url = URL.createObjectURL(blob);
      const anchor = document.createElement("a");
      anchor.href = url;
      anchor.download = `mapplanpro-cameras.${format}`;
      anchor.click();
      URL.revokeObjectURL(url);
      setNotice({ kind: "success", text: `已导出 ${format.toUpperCase()} 备份。` });
    } catch (error) {
      setNotice({ kind: "error", text: error instanceof Error ? error.message : "导出失败。" });
    }
  }

  async function signOut() {
    await fetch("/api/auth/logout", { method: "POST" });
    router.replace("/login");
  }

  const selectedStatus = selected ? displayStatus(selected) : "正常";

  return (
    <main className="console-shell">
      <header className="topbar">
        <div className="brand-lockup">
          <div className="brand-mark brand-mark-small">
            <MapPin size={18} aria-hidden="true" />
          </div>
          <div>
            <p className="brand-name">MapPlanPro</p>
            <p className="brand-subtitle">摄像头数据控制台</p>
          </div>
        </div>
        <div className="topbar-actions">
          <span className="sync-status">
            <span className="status-dot status-dot-live" aria-hidden="true" />
            云端主数据
          </span>
          <button className="icon-button" type="button" onClick={() => void signOut()} title="退出登录" aria-label="退出登录">
            <LogOut size={18} aria-hidden="true" />
          </button>
        </div>
      </header>

      <section className="console-content">
        <div className="page-heading">
          <div>
            <p className="eyebrow">Operations / Cameras</p>
            <h1>摄像头数据</h1>
            <p className="page-description">线上编辑会同步到 iOS 的本地缓存，地图端继续支持离线查询与路线避让。</p>
          </div>
          <div className="heading-actions">
            <button className="button button-quiet" type="button" onClick={() => void loadCameras()} disabled={isLoading}>
              <RefreshCw size={16} aria-hidden="true" className={isLoading ? "spin" : ""} />
              刷新
            </button>
            <button className="button button-quiet" type="button" onClick={() => void exportData("json")}>
              <Download size={16} aria-hidden="true" />
              JSON 备份
            </button>
            <button className="button button-primary" type="button" onClick={() => openEditor(null)}>
              <Plus size={17} aria-hidden="true" />
              新建摄像头
            </button>
          </div>
        </div>

        {notice ? (
          <div className={`notice notice-${notice.kind}`} role={notice.kind === "error" ? "alert" : "status"}>
            {notice.kind === "success" ? <Check size={17} aria-hidden="true" /> : <CircleHelp size={17} aria-hidden="true" />}
            <span>{notice.text}</span>
            <button className="notice-close" type="button" onClick={() => setNotice(null)} aria-label="关闭提示">
              <X size={16} aria-hidden="true" />
            </button>
          </div>
        ) : null}

        <div className="metric-strip" aria-label="数据概览">
          <div className="metric">
            <span className="metric-label">记录总数</span>
            <strong>{cameras.length}</strong>
          </div>
          <div className="metric">
            <span className="metric-label">正常</span>
            <strong>{cameras.filter((camera) => displayStatus(camera) === "正常").length}</strong>
          </div>
          <div className="metric">
            <span className="metric-label">已废弃</span>
            <strong>{cameras.filter((camera) => displayStatus(camera) === "已废弃").length}</strong>
          </div>
          <div className="metric metric-last">
            <span className="metric-label">最近读取</span>
            <strong>{lastLoadedAt ? formatDate(lastLoadedAt) : "正在读取"}</strong>
          </div>
        </div>

        <section className="workspace-grid">
          <div className="list-panel">
            <div className="toolbar">
              <label className="search-input">
                <Search size={17} aria-hidden="true" />
                <span className="sr-only">搜索摄像头</span>
                <input
                  type="search"
                  placeholder="搜索名称、ID 或行政区"
                  value={search}
                  onChange={(event) => setSearch(event.target.value)}
                />
              </label>
              <select aria-label="按状态筛选" value={statusFilter} onChange={(event) => setStatusFilter(event.target.value)}>
                <option value="all">全部状态</option>
                <option value="正常">正常</option>
                <option value="已废弃">已废弃</option>
                <option value="已删除">已删除</option>
              </select>
              <select aria-label="按行政区筛选" value={districtFilter} onChange={(event) => setDistrictFilter(event.target.value)}>
                <option value="">全部行政区</option>
                {districts.map((district) => <option key={district} value={district}>{district}</option>)}
              </select>
              <button className="button button-quiet import-button" type="button" onClick={() => fileInputRef.current?.click()}>
                <Upload size={16} aria-hidden="true" />
                导入 JSON
              </button>
              <input ref={fileInputRef} type="file" accept=".json,application/json" onChange={importFile} hidden />
            </div>

            <div className="list-summary">
              <span>显示 {filteredCameras.length} / {cameras.length} 条</span>
              <button className="text-button" type="button" onClick={() => void exportData("csv")}>
                <FileUp size={15} aria-hidden="true" />
                导出 CSV
              </button>
            </div>

            <div className="camera-table-wrap">
              {isLoading ? (
                <div className="empty-state">正在读取云端摄像头...</div>
              ) : filteredCameras.length === 0 ? (
                <div className="empty-state">
                  <MapPin size={28} aria-hidden="true" />
                  <strong>没有匹配记录</strong>
                  <span>调整筛选条件，或新建一条摄像头数据。</span>
                </div>
              ) : (
                <table className="camera-table">
                  <thead>
                    <tr>
                      <th>摄像头</th>
                      <th>位置</th>
                      <th>行政区</th>
                      <th>状态</th>
                      <th>更新时间</th>
                      <th><span className="sr-only">打开</span></th>
                    </tr>
                  </thead>
                  <tbody>
                    {filteredCameras.map((camera) => {
                      const status = displayStatus(camera);
                      const isSelected = selected?.source_id === camera.source_id;
                      return (
                        <tr
                          key={camera.source_id}
                          className={isSelected ? "is-selected" : ""}
                          onClick={() => openEditor(camera)}
                        >
                          <td>
                            <div className="camera-name">{camera.name}</div>
                            <div className="camera-id">{camera.source_id}</div>
                          </td>
                          <td className="coordinates">
                            {camera.latitude.toFixed(6)}
                            <br />
                            {camera.longitude.toFixed(6)}
                          </td>
                          <td>{camera.district || "未填写"}</td>
                          <td><span className={`status-pill status-${status === "正常" ? "normal" : status === "已废弃" ? "discarded" : "deleted"}`}>{status}</span></td>
                          <td className="updated-time">{formatDate(camera.updated_at)}</td>
                          <td className="row-chevron"><ChevronRight size={17} aria-hidden="true" /></td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              )}
            </div>
          </div>

          <aside className={`editor-panel ${selected || form.source_id ? "editor-open" : ""}`} aria-label="摄像头编辑器">
            <div className="editor-header">
              <div>
                <p className="eyebrow">{selected ? "Edit record" : "New record"}</p>
                <h2>{selected ? "编辑摄像头" : "新建摄像头"}</h2>
              </div>
              {(selected || form.source_id) ? (
                <button className="icon-button" type="button" onClick={() => { setSelected(null); setForm(emptyForm); }} title="关闭编辑器" aria-label="关闭编辑器">
                  <X size={18} aria-hidden="true" />
                </button>
              ) : null}
            </div>

            <form className="editor-form" onSubmit={saveCamera}>
              <label htmlFor="source_id">Source ID</label>
              <input id="source_id" value={form.source_id} onChange={(event) => updateForm("source_id", event.target.value)} disabled={Boolean(selected)} required />

              <label htmlFor="name">名称</label>
              <input id="name" value={form.name} onChange={(event) => updateForm("name", event.target.value)} required />

              <div className="form-grid">
                <div>
                  <label htmlFor="latitude">纬度</label>
                  <input id="latitude" type="number" step="0.000001" value={form.latitude} onChange={(event) => updateForm("latitude", Number(event.target.value))} required />
                </div>
                <div>
                  <label htmlFor="longitude">经度</label>
                  <input id="longitude" type="number" step="0.000001" value={form.longitude} onChange={(event) => updateForm("longitude", Number(event.target.value))} required />
                </div>
              </div>

              <MapEditor
                latitude={form.latitude}
                longitude={form.longitude}
                onChange={(latitude, longitude) => {
                  updateForm("latitude", Number(latitude.toFixed(6)));
                  updateForm("longitude", Number(longitude.toFixed(6)));
                }}
              />

              <div className="form-grid">
                {fields.map((field) => (
                  <div key={field.key}>
                    <label htmlFor={field.key}>{field.label}</label>
                    <input
                      id={field.key}
                      type={field.type ?? "text"}
                      value={nullableValue(form[field.key] as string | null)}
                      onChange={(event) => updateForm(field.key, event.target.value || "")}
                    />
                  </div>
                ))}
              </div>

              <label className="checkbox-row">
                <input type="checkbox" checked={form.has_pano} onChange={(event) => updateForm("has_pano", event.target.checked)} />
                有街景全景
              </label>

              <div className="editor-actions">
                <button className="button button-primary button-wide" type="submit" disabled={isSaving}>
                  <Save size={16} aria-hidden="true" />
                  {isSaving ? "正在保存..." : "保存修改"}
                </button>
                {selected && selectedStatus !== "已删除" ? (
                  selectedStatus === "已废弃" ? (
                    <button className="button button-quiet button-wide" type="button" onClick={() => void runAction(`/api/v1/admin/cameras/${encodeURIComponent(selected.source_id)}/restore`, "POST", "摄像头已恢复。")} disabled={isSaving}>
                      <ArchiveRestore size={16} aria-hidden="true" />
                      恢复正常
                    </button>
                  ) : (
                    <button className="button button-warning button-wide" type="button" onClick={() => void runAction(`/api/v1/admin/cameras/${encodeURIComponent(selected.source_id)}/discard`, "POST", "摄像头已设置为废弃。")} disabled={isSaving}>
                      <Trash2 size={16} aria-hidden="true" />
                      设置为废弃
                    </button>
                  )
                ) : null}
                {selected && selectedStatus !== "已删除" ? (
                  <button className="danger-link" type="button" onClick={() => void runAction(`/api/v1/admin/cameras/${encodeURIComponent(selected.source_id)}`, "DELETE", "摄像头已软删除。")} disabled={isSaving}>
                    <Trash2 size={15} aria-hidden="true" />
                    软删除记录
                  </button>
                ) : null}
              </div>
            </form>
          </aside>
        </section>
      </section>
    </main>
  );
}
