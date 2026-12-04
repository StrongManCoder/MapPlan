# MapPlanPlus

MapPlanPlus 是一个基于高德地图的 iOS 驾车路线规划项目。App 支持搜索起终点、设置避让区域、查看路线距离与预计耗时，以及跳转到高德地图导航。摄像头点位可导入 App 本地数据库，也可由管理后台维护并同步给 App。

## 项目结构

| 路径 | 用途 |
| --- | --- |
| `MapPlanPro/MapPlanPro/` | iOS App：Swift、UIKit、高德地图 SDK，使用 GRDB 存储本地点位 |
| `MapPlanPro/admin/` | Next.js 管理后台：登录、导入和编辑摄像头点位，并提供 App 同步 API |
| `MapPlanPro/supabase/` | Supabase 数据库迁移脚本 |
| `HTML/datahtml/` | 独立静态页面：搜索、筛选和浏览进京证摄像头点位快照 |
| `docs/` | 路线规划技术文档和示例数据 |

> **首次检出：** `MapPlanPro/` 是独立 Git 仓库。本仓库记录了它的 Git 引用，但未提供 `.gitmodules` 映射，不能用 `git submodule update --init` 自动获取。如果该目录为空，请向维护者获取子仓库地址，单独克隆到根目录下的 `MapPlanPro/`。静态页面不需要这一步。

## 运行 iOS App

需要 macOS、Xcode 和 CocoaPods；App 最低支持 iOS 15.6。从根目录执行：

```bash
cd MapPlanPro
pod install
open MapPlanPro.xcworkspace
```

1. 用 `.xcworkspace` 打开工程，不要单独打开 `.xcodeproj`。在 `MapPlanPro/Info.plist`（相对于上面进入的子仓库）中，将 `AMapAPIKey` 填为自己的高德 **iOS SDK Key**，并绑定实际使用的 Bundle ID（工程默认 `com.mapPlan.MapPlanPlus`）。
2. 在 Xcode 选择 `MapPlanPro` scheme 和运行设备，按 `⌘R` 启动。真机运行时，在 **Signing & Capabilities** 中配置签名；若更改 Bundle ID，也要更新高德 Key 的绑定。
3. 在 App 中选定起点和终点，按需添加避让点，再点 **开始规划**。体验基础规划不需要启动管理后台，但地图、搜索和路线规划需要联网。

**可选：加载摄像头点位。** 在 App 的 **设置 → 摄像头数据导入/导出** 页面粘贴 JSON，预览后导入；可使用 [`docs/` 中的示例数据](docs/6环内北七家附近摄像头数据.json)。若要从自己的后台同步，将 `Info.plist` 中的 `CameraAPIBaseURL` 指向 App 可访问的后台根地址（不带 `/api/v1/cameras`），重新运行 App 后在同一页面发起同步。真机访问本地后台时，不能填写 `localhost`，应使用开发机在局域网内可达的地址。

## 运行管理后台

需要 Node.js 22+、npm 和一个 Supabase 项目。

1. 在 Supabase SQL Editor 中执行 [`001_camera_positions.sql`](MapPlanPro/supabase/migrations/001_camera_positions.sql)，初始化点位表和管理员表。
2. 从根目录进入后台目录并准备依赖与配置：

   ```bash
   cd MapPlanPro/admin
   npm ci
   test -e .env.local || cp .env.example .env.local
   ```

   在 `.env.local` 中填写 `NEXT_PUBLIC_SUPABASE_URL`、`NEXT_PUBLIC_SUPABASE_ANON_KEY`、`SUPABASE_SERVICE_ROLE_KEY`，以及首个管理员的 `ADMIN_EMAIL` 和 `ADMIN_PASSWORD`。不要提交 `.env.local`，也不要给 `SUPABASE_SERVICE_ROLE_KEY` 加 `NEXT_PUBLIC_` 前缀。
3. 在同一目录创建首个管理员并启动后台。管理员脚本不会自动读取 `.env.local`，因此显式传入 `--env-file`：

   ```bash
   node --env-file=.env.local scripts/create-admin.mjs
   npm run dev
   ```

4. 打开 <http://localhost:3000> 并登录。按需通过后台的 **导入 JSON** 页面上传点位；不导入也可以启动后台。

## 查看静态页面

直接用浏览器打开 [`HTML/datahtml/index.html`](HTML/datahtml/index.html) 即可。页面读取同目录的 `data.js` 快照，不需要安装依赖，也不依赖管理后台或 Supabase。

## 参考文档

- [高德 iOS 避让点路径规划技术文档](docs/AMap-iOS-Avoidance-Route-Planning.md)
- [管理后台说明：数据导入与部署](MapPlanPro/admin/README.md)
