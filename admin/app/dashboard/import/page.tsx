"use client";

import {
  ArrowLeft,
  Check,
  CircleHelp,
  FileJson,
  FileUp,
  LogOut,
  MapPin,
  RefreshCw,
  Upload,
  X
} from "lucide-react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import {
  ChangeEvent,
  DragEvent,
  useCallback,
  useEffect,
  useRef,
  useState
} from "react";

import { normalizeImportPayload, type ImportStats } from "@/lib/camera-utils";
import type { CameraStatsResponse, ImportResponse } from "@/lib/types";

type Notice = { kind: "success" | "error"; text: string };

const numberFormat = new Intl.NumberFormat("zh-CN");

function readError(response: Response, fallback: string) {
  return response
    .json()
    .then((body) => (typeof body?.error === "string" ? body.error : fallback))
    .catch(() => fallback);
}

function formatDate(value: string | null | undefined) {
  if (!value) return "未记录";
  return new Intl.DateTimeFormat("zh-CN", {
    dateStyle: "medium",
    timeStyle: "short"
  }).format(new Date(value));
}

function formatSize(bytes: number) {
  if (bytes >= 1024 * 1024) return `${(bytes / 1024 / 1024).toFixed(2)} MB`;
  return `${Math.max(1, Math.round(bytes / 1024))} KB`;
}

export default function CameraImportPage() {
  const router = useRouter();
  const fileInputRef = useRef<HTMLInputElement>(null);
  const dragDepthRef = useRef(0);
  const [file, setFile] = useState<File | null>(null);
  const [fileText, setFileText] = useState<string | null>(null);
  const [preview, setPreview] = useState<ImportStats | null>(null);
  const [isDragging, setIsDragging] = useState(false);
  const [isImporting, setIsImporting] = useState(false);
  const [importResult, setImportResult] = useState<ImportResponse | null>(null);
  const [stats, setStats] = useState<CameraStatsResponse | null>(null);
  const [isStatsLoading, setIsStatsLoading] = useState(true);
  const [notice, setNotice] = useState<Notice | null>(null);

  const loadStats = useCallback(async () => {
    setIsStatsLoading(true);
    try {
      const response = await fetch("/api/v1/admin/cameras/stats", { cache: "no-store" });
      if (response.status === 401) {
        router.replace("/login");
        return;
      }
      if (!response.ok) throw new Error(await readError(response, "读取数据汇总失败。"));
      setStats((await response.json()) as CameraStatsResponse);
    } catch (error) {
      setNotice({
        kind: "error",
        text: error instanceof Error ? error.message : "读取数据汇总失败。"
      });
    } finally {
      setIsStatsLoading(false);
    }
  }, [router]);

  useEffect(() => {
    void loadStats();
  }, [loadStats]);

  async function pickFile(nextFile: File | undefined | null) {
    if (!nextFile) return;
    try {
      const text = await nextFile.text();
      const normalized = normalizeImportPayload(JSON.parse(text));
      setFile(nextFile);
      setFileText(text);
      setPreview(normalized);
      setImportResult(null);
      setNotice(null);
    } catch {
      setFile(nextFile);
      setFileText(null);
      setPreview(null);
      setImportResult(null);
      setNotice({
        kind: "error",
        text: `文件 ${nextFile.name} 无法解析为 JSON，请检查后重新选择。`
      });
    }
  }

  function onFileChange(event: ChangeEvent<HTMLInputElement>) {
    void pickFile(event.target.files?.[0]);
    event.target.value = "";
  }

  function onDrop(event: DragEvent<HTMLDivElement>) {
    event.preventDefault();
    dragDepthRef.current = 0;
    setIsDragging(false);
    void pickFile(event.dataTransfer.files?.[0]);
  }

  function clearFile() {
    setFile(null);
    setFileText(null);
    setPreview(null);
    setImportResult(null);
    setNotice(null);
  }

  async function startImport() {
    if (!fileText) return;
    setIsImporting(true);
    setNotice(null);
    try {
      const response = await fetch("/api/v1/admin/cameras/import", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ json: fileText })
      });
      if (response.status === 401) {
        router.replace("/login");
        return;
      }
      if (!response.ok) throw new Error(await readError(response, "导入失败。"));
      const result = (await response.json()) as ImportResponse;
      setImportResult(result);
      await loadStats();
      setNotice({
        kind: "success",
        text: `导入完成：新增 ${numberFormat.format(result.inserted)} 条，更新 ${numberFormat.format(result.updated)} 条。`
      });
    } catch (error) {
      setNotice({
        kind: "error",
        text: error instanceof Error ? error.message : "导入失败。"
      });
    } finally {
      setIsImporting(false);
    }
  }

  async function signOut() {
    await fetch("/api/auth/logout", { method: "POST" });
    router.replace("/login");
  }

  const previewDeleted = preview
    ? preview.records.filter((record) => record.deleted_at).length
    : 0;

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

      <section className="console-content import-content">
        <div className="page-heading">
          <div>
            <p className="eyebrow">Operations / Import</p>
            <h1>导入摄像头数据</h1>
            <p className="page-description">
              上传 JSON 文件入库，按 source_id 幂等合并，不会覆盖云端其他记录；导入完成后在下方查看当前云端数据汇总。
            </p>
          </div>
          <div className="heading-actions">
            <Link className="button button-quiet" href="/dashboard">
              <ArrowLeft size={16} aria-hidden="true" />
              返回数据列表
            </Link>
            <button className="button button-quiet" type="button" onClick={() => void loadStats()} disabled={isStatsLoading}>
              <RefreshCw size={16} aria-hidden="true" className={isStatsLoading ? "spin" : ""} />
              刷新汇总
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

        <section className="import-panel" aria-label="上传文件">
          <div className="panel-header">
            <div>
              <p className="eyebrow">Upload</p>
              <h2>上传 JSON 文件</h2>
            </div>
            {file ? (
              <button className="icon-button" type="button" onClick={clearFile} title="移除文件" aria-label="移除文件">
                <X size={18} aria-hidden="true" />
              </button>
            ) : null}
          </div>

          {!file ? (
            <div
              className={`dropzone ${isDragging ? "dropzone-active" : ""}`}
              role="button"
              tabIndex={0}
              onClick={() => fileInputRef.current?.click()}
              onKeyDown={(event) => {
                if (event.key === "Enter" || event.key === " ") {
                  event.preventDefault();
                  fileInputRef.current?.click();
                }
              }}
              onDragEnter={(event) => {
                event.preventDefault();
                dragDepthRef.current += 1;
                setIsDragging(true);
              }}
              onDragOver={(event) => event.preventDefault()}
              onDragLeave={(event) => {
                event.preventDefault();
                dragDepthRef.current -= 1;
                if (dragDepthRef.current <= 0) setIsDragging(false);
              }}
              onDrop={onDrop}
            >
              <FileUp size={34} aria-hidden="true" />
              <strong>点击选择或拖拽 JSON 文件到此处</strong>
              <span>
                {"支持 iOS 导出的 MapPlanPro.camera_database 信封、裸数组或 { data: [...] } 包装格式"}
              </span>
            </div>
          ) : (
            <>
              <div className="file-card">
                <FileJson size={20} aria-hidden="true" />
                <div>
                  <strong className="file-name">{file.name}</strong>
                  <span className="file-size">{formatSize(file.size)}</span>
                </div>
              </div>

              {preview ? (
                <div className="stat-grid" aria-label="文件预览统计">
                  <div className="stat-card">
                    <span>文件总条数</span>
                    <strong>{numberFormat.format(preview.total)}</strong>
                  </div>
                  <div className="stat-card">
                    <span>可入库记录</span>
                    <strong>{numberFormat.format(preview.records.length)}</strong>
                  </div>
                  <div className="stat-card">
                    <span>批内重复</span>
                    <strong>{numberFormat.format(preview.duplicate)}</strong>
                  </div>
                  <div className="stat-card">
                    <span>无效记录</span>
                    <strong>{numberFormat.format(preview.invalid)}</strong>
                  </div>
                  <div className="stat-card">
                    <span>带删除标记</span>
                    <strong>{numberFormat.format(previewDeleted)}</strong>
                  </div>
                </div>
              ) : null}

              <div className="import-actions">
                <button
                  className="button button-primary"
                  type="button"
                  onClick={() => void startImport()}
                  disabled={isImporting || !fileText || !preview || preview.records.length === 0}
                >
                  <Upload size={16} aria-hidden="true" />
                  {isImporting ? "正在导入..." : "开始导入"}
                </button>
                <button
                  className="button button-quiet"
                  type="button"
                  onClick={() => fileInputRef.current?.click()}
                  disabled={isImporting}
                >
                  <FileUp size={16} aria-hidden="true" />
                  重新选择文件
                </button>
              </div>
            </>
          )}
          <input ref={fileInputRef} type="file" accept=".json,application/json" onChange={onFileChange} hidden />
        </section>

        {importResult ? (
          <section className="import-panel" aria-label="导入结果">
            <div className="panel-header">
              <div>
                <p className="eyebrow">Result</p>
                <h2>本次导入结果</h2>
              </div>
            </div>
            <div className="stat-grid">
              <div className="stat-card stat-card-accent">
                <span>新增</span>
                <strong>{numberFormat.format(importResult.inserted)}</strong>
              </div>
              <div className="stat-card">
                <span>更新</span>
                <strong>{numberFormat.format(importResult.updated)}</strong>
              </div>
              <div className="stat-card">
                <span>批内重复</span>
                <strong>{numberFormat.format(importResult.duplicate)}</strong>
              </div>
              <div className="stat-card">
                <span>无效记录</span>
                <strong>{numberFormat.format(importResult.invalid)}</strong>
              </div>
              <div className="stat-card">
                <span>带删除标记</span>
                <strong>{numberFormat.format(importResult.deleted)}</strong>
              </div>
              <div className="stat-card">
                <span>文件总条数</span>
                <strong>{numberFormat.format(importResult.total)}</strong>
              </div>
            </div>
          </section>
        ) : null}

        <section className="import-panel" aria-label="云端数据汇总">
          <div className="panel-header">
            <div>
              <p className="eyebrow">Summary</p>
              <h2>当前云端数据汇总</h2>
            </div>
            <span className="panel-hint">最近更新：{formatDate(stats?.lastUpdatedAt)}</span>
          </div>

          {isStatsLoading && !stats ? (
            <div className="empty-state">正在读取云端数据...</div>
          ) : stats ? (
            <>
              <div className="stat-grid">
                <div className="stat-card stat-card-accent">
                  <span>云端记录总数</span>
                  <strong>{numberFormat.format(stats.total)}</strong>
                </div>
                <div className="stat-card">
                  <span>正常</span>
                  <strong>{numberFormat.format(stats.normal)}</strong>
                </div>
                <div className="stat-card">
                  <span>已废弃</span>
                  <strong>{numberFormat.format(stats.discarded)}</strong>
                </div>
                <div className="stat-card">
                  <span>已删除</span>
                  <strong>{numberFormat.format(stats.deleted)}</strong>
                </div>
                <div className="stat-card">
                  <span>六环内</span>
                  <strong>{numberFormat.format(stats.ring6In)}</strong>
                </div>
                <div className="stat-card">
                  <span>有街景全景</span>
                  <strong>{numberFormat.format(stats.hasPano)}</strong>
                </div>
              </div>

              {stats.byDistrict.length > 0 ? (
                <div className="district-block">
                  <p className="district-title">行政区分布（未删除记录）</p>
                  <div className="district-list">
                    {stats.byDistrict.map(({ district, count }) => {
                      const percent =
                        stats.active > 0 ? Math.round((count / stats.active) * 100) : 0;
                      return (
                        <div className="district-row" key={district}>
                          <span className="district-name">{district}</span>
                          <span className="district-bar-track" aria-hidden="true">
                            <span className="district-bar" style={{ width: `${percent}%` }} />
                          </span>
                          <span className="district-count">
                            {numberFormat.format(count)} · {percent}%
                          </span>
                        </div>
                      );
                    })}
                  </div>
                </div>
              ) : null}
            </>
          ) : (
            <div className="empty-state">暂无汇总数据。</div>
          )}
        </section>
      </section>
    </main>
  );
}
